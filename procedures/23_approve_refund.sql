USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- APPROVE REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ApproveRefund

    @RefundId BIGINT,

    @ApprovedByUserId INT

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

    IF @RefundId IS NULL OR @RefundId <= 0
    BEGIN

        THROW 54701,
              'Invalid refund identifier.',
              1;

    END;


    IF @ApprovedByUserId IS NULL
       OR @ApprovedByUserId <= 0
    BEGIN

        THROW 54702,
              'Invalid user identifier.',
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

        DECLARE @PaymentId BIGINT;
        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentMethodId INT;
        DECLARE @PaymentCurrencyCode CHAR(3);

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @RefundNumber NVARCHAR(50);
        DECLARE @RefundStatus VARCHAR(20);
        DECLARE @RefundAmount DECIMAL(19,2);
        DECLARE @RefundCurrencyCode CHAR(3);
        DECLARE @RefundReasonCode VARCHAR(30);

        DECLARE @OriginalTransactionId BIGINT;
        DECLARE @OriginalTransactionAmount DECIMAL(19,2);
        DECLARE @RefundTransactionId BIGINT;

        DECLARE @ProviderName NVARCHAR(100);

        DECLARE @SupportsRefund BIT;
        DECLARE @SupportsPartialRefund BIT;

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @CompletedRefundAmount DECIMAL(28,2);
        DECLARE @ActiveRefundAmount DECIMAL(28,2);

        DECLARE @OriginalAllocatedRefundAmount
            DECIMAL(28,2);

        DECLARE @ExistingApprovedByUserId INT;

        DECLARE @Now DATETIME2(0);


        --------------------------------------------------
        -- 03. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @ApprovedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54703,
                  'User is not authorized to approve refunds.',
                  1;

        END;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT

            @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
        BEGIN

            THROW 54704,
                  'Refund request was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 54705,
                  'Related payment was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 06. LOCK ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus,

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL
        BEGIN

            THROW 54706,
                  'Related order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 07. LOCK PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentStatus = PaymentStatus,

            @PaymentMethodId = PaymentMethodId,

            @PaymentCurrencyCode = CurrencyCode,

            @CapturedAmount = CapturedAmount,

            @RefundedAmount = RefundedAmount,

            @ProviderName = ProviderName

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OrderId = @OrderId;


        IF @PaymentStatus IS NULL
        BEGIN

            THROW 54707,
                  'Payment relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 08. LOCK REFUND REQUEST
        --------------------------------------------------

        SELECT

            @RefundNumber = RefundNumber,

            @RefundStatus = RefundStatus,

            @RefundAmount = RefundAmount,

            @RefundCurrencyCode = CurrencyCode,

            @RefundReasonCode = RefundReasonCode,

            @OriginalTransactionId =
                OriginalTransactionId,

            @RefundTransactionId =
                RefundTransactionId,

            @ExistingApprovedByUserId =
                ApprovedByUserId

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId

          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
        BEGIN

            THROW 54708,
                  'Refund relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 09. DUPLICATE APPROVAL PROTECTION
        --------------------------------------------------

        IF @RefundStatus = 'APPROVED'

           AND @ExistingApprovedByUserId =
               @ApprovedByUserId
        BEGIN

            COMMIT TRANSACTION;


            SELECT

                RefundId,

                RefundNumber,

                PaymentId,

                RefundStatus,

                CurrencyCode,

                RefundAmount,

                ApprovedByUserId,

                ApprovedAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.Refunds

            WHERE RefundId = @RefundId;


            RETURN;

        END;


        --------------------------------------------------
        -- 10. VALIDATE REFUND STATUS
        --------------------------------------------------

        IF @RefundStatus <> 'PENDING'
        BEGIN

            THROW 54709,
                  'Only pending refunds can be approved.',
                  1;

        END;


        IF @RefundTransactionId IS NOT NULL
        BEGIN

            THROW 54710,
                  'Refund already contains a transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'PARTIALLY_CAPTURED',
            'CAPTURED',
            'PARTIALLY_REFUNDED'
        )
        BEGIN

            THROW 54711,
                  'Payment status does not allow refund approval.',
                  1;

        END;


        IF @CapturedAmount <= 0

           OR @RefundedAmount >= @CapturedAmount
        BEGIN

            THROW 54712,
                  'Payment has no refundable balance.',
                  1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE CURRENCIES
        --------------------------------------------------

        IF @RefundCurrencyCode <>
           @PaymentCurrencyCode

           OR @PaymentCurrencyCode <>
              @OrderCurrencyCode
        BEGIN

            THROW 54713,
                  'Refund currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE REFUND REASON
        --------------------------------------------------

        IF @RefundReasonCode = 'ORDER_CANCELLED'

           AND @OrderStatus <> 'CANCELLED'
        BEGIN

            THROW 54714,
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

            THROW 54715,
                'Order status does not allow product return approval.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE PAYMENT METHOD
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

            THROW 54716,
                  'Payment method was not found.',
                  1;

        END;


        IF @SupportsRefund = 0
        BEGIN

            THROW 54717,
                  'Payment method does not support refunds.',
                  1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE ORIGINAL TRANSACTION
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

          AND CurrencyCode =
              @PaymentCurrencyCode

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

            THROW 54718,
                  'Valid original transaction was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE TRANSACTION CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <>
                  @PaymentCurrencyCode
        )
        BEGIN

            THROW 54719,
                  'Payment transaction currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 17. FINANCIAL LEDGER RECONCILIATION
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

            THROW 54720,
                  'Payment financial reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 18. VALIDATE REFUND CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <>
                  @PaymentCurrencyCode
        )
        BEGIN

            THROW 54721,
                  'Refund currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 19. CALCULATE REFUND COMMITMENTS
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

            THROW 54722,
                  'Completed refund reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 20. VALIDATE PAYMENT REFUND LIMIT
        --------------------------------------------------

        IF @ActiveRefundAmount >
           @CapturedAmount - @RefundedAmount
        BEGIN

            THROW 54723,
                  'Refund commitments exceed refundable balance.',
                  1;

        END;


        --------------------------------------------------
        -- 21. VALIDATE ORIGINAL TRANSACTION LIMIT
        --------------------------------------------------

        SELECT

            @OriginalAllocatedRefundAmount =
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


        IF @OriginalAllocatedRefundAmount >
           @OriginalTransactionAmount
        BEGIN

            THROW 54724,
                  'Refund commitments exceed original transaction amount.',
                  1;

        END;


        --------------------------------------------------
        -- 22. VALIDATE PARTIAL REFUND SUPPORT
        --------------------------------------------------

        IF @SupportsPartialRefund = 0

           AND
           (
               @RefundAmount <> @CapturedAmount

               OR @RefundAmount <>
                  @OriginalTransactionAmount

               OR @RefundedAmount <> 0

               OR @ActiveRefundAmount <>
                  @RefundAmount
           )
        BEGIN

            THROW 54725,
                  'Payment method only supports full refunds.',
                  1;

        END;


        --------------------------------------------------
        -- 23. APPROVE REFUND
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        UPDATE dbo.Refunds

        SET

            RefundStatus = 'APPROVED',

            ApprovedByUserId =
                @ApprovedByUserId,

            ApprovedAt = @Now,

            UpdatedAt = @Now

        WHERE RefundId = @RefundId

          AND RefundStatus = 'PENDING';


        IF @@ROWCOUNT <> 1
        BEGIN

            THROW 54726,
                  'Refund approval update failed.',
                  1;

        END;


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

            @PaymentId AS PaymentId,

            'APPROVED' AS RefundStatus,

            @RefundCurrencyCode AS CurrencyCode,

            @RefundAmount AS RefundAmount,

            @ApprovedByUserId AS ApprovedByUserId,

            @Now AS ApprovedAt,

            'SUCCESS' AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO