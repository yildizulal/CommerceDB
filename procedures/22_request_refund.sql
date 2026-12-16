USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- REQUEST REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_RequestRefund

    @PaymentId BIGINT,

    @OriginalTransactionId BIGINT,

    @RefundAmount DECIMAL(19,2),

    @RefundReasonCode VARCHAR(30),

    @RefundReason NVARCHAR(500),

    @RequestedByUserId INT,

    @Notes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;


    --------------------------------------------------
    -- 01. INPUT VALIDATION
    --------------------------------------------------

    IF @PaymentId IS NULL OR @PaymentId <= 0
    BEGIN

        THROW 54601,
              'Invalid payment identifier.',
              1;

    END;


    IF @OriginalTransactionId IS NULL
       OR @OriginalTransactionId <= 0
    BEGIN

        THROW 54602,
              'Invalid original transaction identifier.',
              1;

    END;


    IF @RefundAmount IS NULL OR @RefundAmount <= 0
    BEGIN

        THROW 54603,
              'Refund amount must be greater than zero.',
              1;

    END;


    IF @RequestedByUserId IS NULL
       OR @RequestedByUserId <= 0
    BEGIN

        THROW 54604,
              'Invalid user identifier.',
              1;

    END;


    SET @RefundReasonCode =

        UPPER
        (
            TRIM(@RefundReasonCode)
            COLLATE Latin1_General_100_CI_AS
        );


    SET @RefundReason =
        NULLIF(TRIM(@RefundReason), N'');

    SET @Notes =
        NULLIF(TRIM(@Notes), N'');


    IF @RefundReason IS NULL
    BEGIN

        THROW 54605,
              'Refund reason is required.',
              1;

    END;


    IF @RefundReasonCode IS NULL

       OR @RefundReasonCode
          COLLATE Latin1_General_100_BIN2 NOT IN
       (
           'ORDER_CANCELLED',
           'PRODUCT_RETURN',
           'DAMAGED_PRODUCT',
           'WRONG_PRODUCT',
           'DUPLICATE_PAYMENT',
           'OVERPAYMENT',
           'CUSTOMER_REQUEST',
           'PRICE_ADJUSTMENT',
           'OTHER'
       )
    BEGIN

        THROW 54606,
              'Invalid refund reason code.',
              1;

    END;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @CustomerId INT;
        DECLARE @CustomerUserId INT;

        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentMethodId INT;

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @CurrencyCode CHAR(3);

        DECLARE @ProviderName NVARCHAR(100);

        DECLARE @SupportsRefund BIT;
        DECLARE @SupportsPartialRefund BIT;

        DECLARE @OriginalTransactionAmount DECIMAL(19,2);

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @CompletedRefundAmount DECIMAL(28,2);

        DECLARE @ActiveRefundAmount DECIMAL(28,2);

        DECLARE @OriginalTransactionRefundAmount
            DECIMAL(28,2);

        DECLARE @RemainingPaymentRefundAmount
            DECIMAL(28,2);

        DECLARE @RemainingTransactionRefundAmount
            DECIMAL(28,2);

        DECLARE @IsAdmin BIT = 0;
        DECLARE @IsSalesManager BIT = 0;
        DECLARE @IsOrderOwner BIT = 0;

        DECLARE @RefundId BIGINT;
        DECLARE @RefundNumber NVARCHAR(50);

        DECLARE @Now DATETIME2(0);


        --------------------------------------------------
        -- 03. VALIDATE ACTIVE USER
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @RequestedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 54607,
                  'User was not found or is inactive.',
                  1;

        END;


        --------------------------------------------------
        -- 04. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 54608,
                  'Payment was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 05. LOCK ORDER
        --------------------------------------------------

        SELECT

            @CustomerId = CustomerId,

            @OrderStatus = OrderStatus,

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL
        BEGIN

            THROW 54609,
                  'Related order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 06. RESOLVE ORDER OWNER
        --------------------------------------------------

        SELECT

            @CustomerUserId = UserId

        FROM dbo.Customers

        WHERE CustomerId = @CustomerId;


        IF @CustomerUserId = @RequestedByUserId
        BEGIN

            SET @IsOrderOwner = 1;

        END;


        --------------------------------------------------
        -- 07. ROLE AUTHORIZATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @RequestedByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @IsAdmin = 1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @RequestedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @IsSalesManager = 1;

        END;


        IF @IsAdmin = 0

           AND @IsSalesManager = 0

           AND @IsOrderOwner = 0
        BEGIN

            THROW 54610,
                  'User is not authorized to request this refund.',
                  1;

        END;


        --------------------------------------------------
        -- 08. LOCK PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentStatus = PaymentStatus,

            @PaymentMethodId = PaymentMethodId,

            @CapturedAmount = CapturedAmount,

            @RefundedAmount = RefundedAmount,

            @CurrencyCode = CurrencyCode,

            @ProviderName = ProviderName

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OrderId = @OrderId;


        IF @PaymentStatus IS NULL
        BEGIN

            THROW 54611,
                  'Payment relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'PARTIALLY_CAPTURED',
            'CAPTURED',
            'PARTIALLY_REFUNDED'
        )
        BEGIN

            THROW 54612,
                  'Payment status does not allow refunds.',
                  1;

        END;


        IF @CapturedAmount <= 0

           OR @RefundedAmount >= @CapturedAmount
        BEGIN

            THROW 54613,
                  'Payment has no refundable balance.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54614,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE REFUND REASON
        --------------------------------------------------

        IF @RefundReasonCode = 'ORDER_CANCELLED'

           AND @OrderStatus <> 'CANCELLED'
        BEGIN

            THROW 54615,
                  'Order must be cancelled for this refund reason.',
                  1;

        END;


        IF @RefundReasonCode = 'PRODUCT_RETURN'

           AND @OrderStatus NOT IN
           (
               'DELIVERED',
               'COMPLETED',
               'RETURNED',
               'PARTIALLY_RETURNED',
               'DELIVERY_FAILED'
           )
        BEGIN

            THROW 54616,
                'Order status does not allow a product return request.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @SupportsRefund =
                SupportsRefund,

            @SupportsPartialRefund =
                SupportsPartialRefund

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @SupportsRefund IS NULL
        BEGIN

            THROW 54617,
                  'Payment method was not found.',
                  1;

        END;


        IF @SupportsRefund = 0
        BEGIN

            THROW 54618,
                  'Payment method does not support refunds.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE ORIGINAL TRANSACTION
        --------------------------------------------------

        SELECT

            @OriginalTransactionAmount = Amount

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentTransactionId =
              @OriginalTransactionId

          AND PaymentId = @PaymentId

          AND TransactionType IN
          (
              'CAPTURE',
              'SALE'
          )

          AND TransactionStatus = 'SUCCESS'

          AND CurrencyCode = @CurrencyCode

          AND
          (
              ProviderName = @ProviderName

              OR
              (
                  ProviderName IS NULL

                  AND @ProviderName IS NULL
              )
          );


        IF @OriginalTransactionAmount IS NULL
        BEGIN

            THROW 54619,
                  'Valid original payment transaction was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE TRANSACTION CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @CurrencyCode
        )
        BEGIN

            THROW 54620,
                  'Payment transaction currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 15. FINANCIAL LEDGER RECONCILIATION
        --------------------------------------------------

        SELECT

            @LedgerCapturedAmount =

                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN TransactionType IN
                            (
                                'CAPTURE',
                                'SALE'
                            )

                            AND TransactionStatus = 'SUCCESS'

                                THEN Amount

                            ELSE 0

                        END
                    ),
                    0
                ),

            @LedgerRefundedAmount =

                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN TransactionType = 'REFUND'

                             AND TransactionStatus = 'SUCCESS'

                                THEN Amount

                            ELSE 0

                        END
                    ),
                    0
                )

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId;


        IF @LedgerCapturedAmount <> @CapturedAmount

           OR @LedgerRefundedAmount <> @RefundedAmount
        BEGIN

            THROW 54621,
                  'Payment financial reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE REFUND CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @CurrencyCode
        )
        BEGIN

            THROW 54622,
                  'Refund currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 17. CALCULATE EXISTING REFUNDS
        --------------------------------------------------

        SELECT

            @CompletedRefundAmount =

                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN RefundStatus = 'COMPLETED'

                                THEN RefundAmount

                            ELSE 0

                        END
                    ),
                    0
                ),

            @ActiveRefundAmount =

                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN RefundStatus IN
                            (
                                'PENDING',
                                'APPROVED',
                                'PROCESSING'
                            )

                                THEN RefundAmount

                            ELSE 0

                        END
                    ),
                    0
                )

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId;


        IF @CompletedRefundAmount <> @RefundedAmount
        BEGIN

            THROW 54623,
                  'Completed refund reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 18. CALCULATE PAYMENT REFUND LIMIT
        --------------------------------------------------

        SET @RemainingPaymentRefundAmount =

            CAST(@CapturedAmount AS DECIMAL(28,2))

            - CAST(@RefundedAmount AS DECIMAL(28,2))

            - @ActiveRefundAmount;


        IF @RemainingPaymentRefundAmount <= 0
        BEGIN

            THROW 54624,
                  'Payment refundable balance is fully allocated.',
                  1;

        END;


        IF @RefundAmount > @RemainingPaymentRefundAmount
        BEGIN

            THROW 54625,
                  'Refund amount exceeds remaining payment balance.',
                  1;

        END;


        --------------------------------------------------
        -- 19. CALCULATE ORIGINAL TRANSACTION LIMIT
        --------------------------------------------------

        SELECT

            @OriginalTransactionRefundAmount =
                ISNULL(SUM(RefundAmount), 0)

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OriginalTransactionId =
              @OriginalTransactionId

          AND RefundStatus IN
          (
              'PENDING',
              'APPROVED',
              'PROCESSING',
              'COMPLETED'
          );


        SET @RemainingTransactionRefundAmount =

        CAST(@OriginalTransactionAmount AS DECIMAL(28,2))

        - @OriginalTransactionRefundAmount;


        IF @RefundAmount >
           @RemainingTransactionRefundAmount
        BEGIN

            THROW 54626,
                  'Refund exceeds original transaction balance.',
                  1;

        END;


        --------------------------------------------------
        -- 20. VALIDATE PARTIAL REFUND SUPPORT
        --------------------------------------------------

        IF @SupportsPartialRefund = 0

           AND
           (
               @RefundAmount <> @CapturedAmount

               OR @RefundedAmount <> 0

               OR @ActiveRefundAmount <> 0

               OR @RefundAmount <>
                  @OriginalTransactionAmount
           )
        BEGIN

            THROW 54627,
                  'Payment method only supports full refunds.',
                  1;

        END;


        --------------------------------------------------
        -- 21. PREVENT DUPLICATE ACTIVE REQUEST
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND OriginalTransactionId =
                  @OriginalTransactionId

              AND RefundAmount = @RefundAmount

              AND RefundReasonCode = @RefundReasonCode

              AND RefundReason = @RefundReason

              AND RequestedByUserId =
                  @RequestedByUserId

              AND RefundStatus IN
              (
                  'PENDING',
                  'APPROVED',
                  'PROCESSING'
              )
        )
        BEGIN

            THROW 54628,
                  'An identical active refund request already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 22. GENERATE REFUND NUMBER
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        SET @RefundNumber =

            CONCAT
            (
                N'REF-',

                CONVERT(CHAR(8), @Now, 112),

                N'-',

                REPLACE
                (
                    CONVERT(VARCHAR(36), NEWID()),
                    '-',
                    ''
                )
            );


        --------------------------------------------------
        -- 23. INSERT REFUND REQUEST
        --------------------------------------------------

        INSERT INTO dbo.Refunds
        (
            RefundNumber,
            PaymentId,
            OriginalTransactionId,
            RefundTransactionId,
            RefundStatus,
            CurrencyCode,
            RefundAmount,
            RefundReasonCode,
            RefundReason,
            RequestedByUserId,
            ProviderName,
            Notes,
            RequestedAt,
            CreatedAt
        )
        VALUES
        (
            @RefundNumber,
            @PaymentId,
            @OriginalTransactionId,
            NULL,
            'PENDING',
            @CurrencyCode,
            @RefundAmount,
            @RefundReasonCode,
            @RefundReason,
            @RequestedByUserId,
            @ProviderName,
            @Notes,
            @Now,
            @Now
        );


        SET @RefundId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 24. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 25. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @RefundId AS RefundId,

            @RefundNumber AS RefundNumber,

            @OrderId AS OrderId,

            @PaymentId AS PaymentId,

            @OriginalTransactionId
                AS OriginalTransactionId,

            'PENDING' AS RefundStatus,

            @PaymentStatus AS PaymentStatus,

            @CurrencyCode AS CurrencyCode,

            @CapturedAmount AS CapturedAmount,

            @RefundedAmount AS PreviouslyRefundedAmount,

            @ActiveRefundAmount
                AS PreviouslyAllocatedRefundAmount,

            @RefundAmount AS RequestedRefundAmount,

            @RemainingPaymentRefundAmount - @RefundAmount
                AS RemainingPaymentRefundAmount,

            @RemainingTransactionRefundAmount - @RefundAmount
                AS RemainingTransactionRefundAmount,

            @RefundReasonCode AS RefundReasonCode,

            @Now AS RequestedAt,

            'SUCCESS' AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO