USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- PROCESS REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ProcessRefund

    @RefundId BIGINT,

    @ProcessedByUserId INT,

    @IdempotencyKey VARCHAR(100),

    @ProviderRefundId NVARCHAR(150) = NULL,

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

    IF @RefundId IS NULL OR @RefundId <= 0
        THROW 54801, 'Invalid refund identifier.', 1;


    IF @ProcessedByUserId IS NULL
       OR @ProcessedByUserId <= 0
        THROW 54802, 'Invalid user identifier.', 1;


    IF @IdempotencyKey IS NULL
       OR LEN(@IdempotencyKey) = 0
       OR DATALENGTH(@IdempotencyKey) <>
          LEN(@IdempotencyKey)
       OR @IdempotencyKey
          COLLATE Latin1_General_100_BIN2
          LIKE '%[^A-Za-z0-9_-]%'
        THROW 54803, 'Invalid idempotency key.', 1;


    SET @ProviderRefundId =
        NULLIF(TRIM(@ProviderRefundId), N'');

    SET @Notes =
        NULLIF(TRIM(@Notes), N'');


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
        DECLARE @ExistingTransactionId BIGINT;

        DECLARE @ApprovedByUserId INT;
        DECLARE @ApprovedAt DATETIME2(0);

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @RefundProviderName NVARCHAR(100);
        DECLARE @ExistingProviderRefundId NVARCHAR(150);

        DECLARE @SupportsRefund BIT;
        DECLARE @SupportsPartialRefund BIT;
        DECLARE @IsOnlinePayment BIT;

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @CompletedRefundAmount DECIMAL(28,2);
        DECLARE @ActiveRefundAmount DECIMAL(28,2);

        DECLARE @OriginalAllocatedRefundAmount
            DECIMAL(28,2);

        DECLARE @TransactionNumber NVARCHAR(50);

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

            WHERE U.UserId = @ProcessedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
            THROW 54804,
                  'User is not authorized to process refunds.',
                  1;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
            THROW 54805, 'Refund request was not found.', 1;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
            THROW 54806, 'Related payment was not found.', 1;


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
            THROW 54807, 'Related order was not found.', 1;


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
            THROW 54808, 'Payment relationship is invalid.', 1;


        --------------------------------------------------
        -- 08. LOCK REFUND REQUEST
        --------------------------------------------------

        SELECT

            @RefundNumber = RefundNumber,
            @RefundStatus = RefundStatus,
            @RefundAmount = RefundAmount,
            @RefundCurrencyCode = CurrencyCode,
            @RefundReasonCode = RefundReasonCode,
            @OriginalTransactionId = OriginalTransactionId,
            @RefundTransactionId = RefundTransactionId,
            @ApprovedByUserId = ApprovedByUserId,
            @ApprovedAt = ApprovedAt,
            @RefundProviderName = ProviderName,
            @ExistingProviderRefundId = ProviderRefundId

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId
          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
            THROW 54809, 'Refund relationship is invalid.', 1;


        --------------------------------------------------
        -- 09. IDEMPOTENCY CONTROL
        --------------------------------------------------

        SELECT

            @ExistingTransactionId =
                PaymentTransactionId

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE IdempotencyKey =
              @IdempotencyKey
              COLLATE Latin1_General_100_BIN2;


        IF @ExistingTransactionId IS NOT NULL
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions AS PT

                INNER JOIN dbo.Refunds AS RF
                    ON PT.PaymentTransactionId =
                       RF.RefundTransactionId

                WHERE PT.PaymentTransactionId =
                      @ExistingTransactionId

                  AND RF.RefundId = @RefundId

                  AND PT.PaymentId = @PaymentId

                  AND PT.ParentTransactionId =
                      @OriginalTransactionId

                  AND PT.TransactionType = 'REFUND'

                  AND PT.Amount = @RefundAmount

                  AND PT.CurrencyCode =
                      @RefundCurrencyCode

                  AND RF.ProcessedByUserId =
                      @ProcessedByUserId

                  AND RF.RefundStatus IN
                  (
                      'PROCESSING',
                      'COMPLETED',
                      'FAILED'
                  )

                  AND
                  (
                      @ProviderRefundId IS NULL

                      OR RF.ProviderRefundId =
                         @ProviderRefundId
                  )
            )
                THROW 54810,
                      'Idempotency key belongs to a different request.',
                      1;


            SELECT

                RF.RefundId,
                RF.RefundNumber,
                RF.PaymentId,
                RF.OriginalTransactionId,
                RF.RefundTransactionId,
                PT.TransactionNumber,
                RF.RefundStatus,
                PT.TransactionStatus,
                RF.CurrencyCode,
                RF.RefundAmount,
                RF.ProcessedByUserId,
                RF.ProcessingAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.Refunds AS RF

            INNER JOIN dbo.PaymentTransactions AS PT
                ON RF.RefundTransactionId =
                   PT.PaymentTransactionId

            WHERE RF.RefundId = @RefundId;


            COMMIT TRANSACTION;

            RETURN;

        END;


        --------------------------------------------------
        -- 10. VALIDATE REFUND STATUS
        --------------------------------------------------

        IF @RefundStatus <> 'APPROVED'
            THROW 54811,
                  'Only approved refunds can be processed.',
                  1;


        IF @ApprovedByUserId IS NULL
           OR @ApprovedAt IS NULL
            THROW 54812,
                  'Refund approval information is incomplete.',
                  1;


        IF @RefundTransactionId IS NOT NULL
            THROW 54813,
                  'Refund already contains a transaction.',
                  1;


        --------------------------------------------------
        -- 11. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'PARTIALLY_CAPTURED',
            'CAPTURED',
            'PARTIALLY_REFUNDED'
        )
            THROW 54814,
                  'Payment status does not allow refund processing.',
                  1;


        IF @CapturedAmount <= 0
           OR @RefundedAmount >= @CapturedAmount
            THROW 54815,
                  'Payment has no refundable balance.',
                  1;


        --------------------------------------------------
        -- 12. VALIDATE CURRENCIES
        --------------------------------------------------

        IF @RefundCurrencyCode <> @PaymentCurrencyCode
           OR @PaymentCurrencyCode <> @OrderCurrencyCode
            THROW 54816,
                  'Refund currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 13. VALIDATE REFUND REASON
        --------------------------------------------------

        IF @RefundReasonCode = 'ORDER_CANCELLED'
           AND @OrderStatus <> 'CANCELLED'
            THROW 54817,
                  'Order must be cancelled for this refund reason.',
                  1;


        IF @RefundReasonCode = 'PRODUCT_RETURN'
           AND @OrderStatus NOT IN
           (
               'DELIVERED',
               'COMPLETED',
               'RETURNED',
               'PARTIALLY_RETURNED',
               'DELIVERY_FAILED'
           )
            THROW 54818,
                  'Order status does not allow product return processing.',
                  1;


        --------------------------------------------------
        -- 14. VALIDATE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @SupportsRefund = SupportsRefund,

            @SupportsPartialRefund =
                SupportsPartialRefund,

            @IsOnlinePayment = IsOnlinePayment

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @SupportsRefund IS NULL
            THROW 54819, 'Payment method was not found.', 1;


        IF @SupportsRefund = 0
            THROW 54820,
                  'Payment method does not support refunds.',
                  1;


        --------------------------------------------------
        -- 15. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF
        (
            @RefundProviderName <> @ProviderName

            OR
            (
                @RefundProviderName IS NULL
                AND @ProviderName IS NOT NULL
            )

            OR
            (
                @RefundProviderName IS NOT NULL
                AND @ProviderName IS NULL
            )
        )
            THROW 54821,
                  'Refund provider does not match payment provider.',
                  1;


        IF @IsOnlinePayment = 1
           AND @ProviderName IS NULL
            THROW 54822,
                  'Online refunds require a payment provider.',
                  1;


        IF @IsOnlinePayment = 0
           AND
           (
               @ProviderName IS NOT NULL
               OR @ProviderRefundId IS NOT NULL
               OR @ExistingProviderRefundId IS NOT NULL
           )
            THROW 54823,
                  'Offline refunds cannot contain provider references.',
                  1;


        IF @ExistingProviderRefundId IS NOT NULL
           AND @ProviderRefundId IS NOT NULL
           AND @ExistingProviderRefundId <> @ProviderRefundId
            THROW 54824,
                  'Existing provider refund reference cannot be changed.',
                  1;


        SET @ProviderRefundId =
            COALESCE
            (
                @ExistingProviderRefundId,
                @ProviderRefundId
            );


        IF @ProviderRefundId IS NOT NULL
           AND EXISTS
           (
               SELECT 1

               FROM dbo.Refunds
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderRefundId =
                     @ProviderRefundId

                 AND RefundId <> @RefundId
           )
            THROW 54825,
                  'Provider refund reference already exists.',
                  1;


        --------------------------------------------------
        -- 16. VALIDATE ORIGINAL TRANSACTION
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

          AND CurrencyCode = @PaymentCurrencyCode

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
            THROW 54826,
                  'Valid original transaction was not found.',
                  1;


        --------------------------------------------------
        -- 17. VALIDATE TRANSACTION CURRENCIES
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
            THROW 54827,
                  'Payment transaction currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 18. FINANCIAL LEDGER RECONCILIATION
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
            THROW 54828,
                  'Payment financial reconciliation failed.',
                  1;


        --------------------------------------------------
        -- 19. VALIDATE REFUND CURRENCIES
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
            THROW 54829,
                  'Refund currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 20. CALCULATE REFUND COMMITMENTS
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
            THROW 54830,
                  'Completed refund reconciliation failed.',
                  1;


        IF @ActiveRefundAmount >
           @CapturedAmount - @RefundedAmount
            THROW 54831,
                  'Refund commitments exceed refundable balance.',
                  1;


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
            THROW 54832,
                  'Refund commitments exceed original transaction amount.',
                  1;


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
            THROW 54833,
                  'Payment method only supports full refunds.',
                  1;


        --------------------------------------------------
        -- 23. VALIDATE UNFINISHED TRANSACTIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionStatus IN
              (
                  'PENDING',
                  'PROCESSING'
              )

              AND TransactionType <> 'REFUND'
        )
            THROW 54834,
                  'Payment contains an unfinished non-refund transaction.',
                  1;


        --------------------------------------------------
        -- 24. GENERATE TRANSACTION NUMBER
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        SET @TransactionNumber =

            CONCAT
            (
                N'TXN-',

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
        -- 25. INSERT REFUND TRANSACTION
        --------------------------------------------------

        INSERT INTO dbo.PaymentTransactions
        (
            TransactionNumber,
            PaymentId,
            ParentTransactionId,
            TransactionType,
            TransactionStatus,
            CurrencyCode,
            Amount,
            ProviderName,
            ProviderTransactionId,
            IdempotencyKey,
            PreviousPaymentStatus,
            NewPaymentStatus,
            ProcessedByUserId,
            Notes,
            ProcessedAt,
            CreatedAt
        )
        VALUES
        (
            @TransactionNumber,
            @PaymentId,
            @OriginalTransactionId,
            'REFUND',
            'PROCESSING',
            @RefundCurrencyCode,
            @RefundAmount,
            @ProviderName,
            NULL,
            @IdempotencyKey,
            @PaymentStatus,
            NULL,
            @ProcessedByUserId,
            @Notes,
            NULL,
            @Now
        );


        SET @RefundTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 26. UPDATE REFUND STATUS
        --------------------------------------------------

        UPDATE dbo.Refunds

        SET

            RefundStatus = 'PROCESSING',

            RefundTransactionId =
                @RefundTransactionId,

            ProcessedByUserId =
                @ProcessedByUserId,

            ProviderRefundId =
                @ProviderRefundId,

            ProcessingAt = @Now,

            UpdatedAt = @Now

        WHERE RefundId = @RefundId

          AND RefundStatus = 'APPROVED';


        IF @@ROWCOUNT <> 1
            THROW 54835,
                  'Refund processing update failed.',
                  1;


        --------------------------------------------------
        -- 27. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 28. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @RefundId AS RefundId,

            @RefundNumber AS RefundNumber,

            @PaymentId AS PaymentId,

            @OriginalTransactionId
                AS OriginalTransactionId,

            @RefundTransactionId
                AS RefundTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            'PROCESSING' AS RefundStatus,

            'PROCESSING' AS TransactionStatus,

            @RefundCurrencyCode AS CurrencyCode,

            @RefundAmount AS RefundAmount,

            @ProcessedByUserId AS ProcessedByUserId,

            @Now AS ProcessingAt,

            'SUCCESS' AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO