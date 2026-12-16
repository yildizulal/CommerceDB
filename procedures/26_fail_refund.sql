USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- FAIL REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_FailRefund

    @RefundId BIGINT,

    @FailedByUserId INT,

    @FailureReason NVARCHAR(500),

    @ProviderRefundId NVARCHAR(150) = NULL,

    @ProviderTransactionId NVARCHAR(150) = NULL,

    @ResponseCode NVARCHAR(50) = NULL,

    @ResponseMessage NVARCHAR(500) = NULL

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
        THROW 55001, 'Invalid refund identifier.', 1;

    IF @FailedByUserId IS NULL
       OR @FailedByUserId <= 0
        THROW 55002, 'Invalid user identifier.', 1;


    SET @FailureReason =
        NULLIF(TRIM(@FailureReason), N'');

    SET @ProviderRefundId =
        NULLIF(TRIM(@ProviderRefundId), N'');

    SET @ProviderTransactionId =
        NULLIF(TRIM(@ProviderTransactionId), N'');

    SET @ResponseCode =
        NULLIF(TRIM(@ResponseCode), N'');

    SET @ResponseMessage =
        NULLIF(TRIM(@ResponseMessage), N'');


    IF @FailureReason IS NULL
        THROW 55003, 'Refund failure reason is required.', 1;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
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

        DECLARE @OriginalTransactionId BIGINT;
        DECLARE @RefundTransactionId BIGINT;

        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @TransactionStatus VARCHAR(20);

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @RefundProviderName NVARCHAR(100);

        DECLARE @ExistingProviderRefundId NVARCHAR(150);
        DECLARE @ExistingProviderTransactionId NVARCHAR(150);

        DECLARE @ExistingFailureReason NVARCHAR(500);

        DECLARE @IsOnlinePayment BIT;

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);
        DECLARE @CompletedRefundAmount DECIMAL(28,2);

        DECLARE @ActiveRefundAmount DECIMAL(28,2);
        DECLARE @RemainingRefundBalance DECIMAL(28,2);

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

            WHERE U.UserId = @FailedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
            THROW 55004,
                  'User is not authorized to fail refunds.',
                  1;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
            THROW 55005, 'Refund request was not found.', 1;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
            THROW 55006, 'Related payment was not found.', 1;


        --------------------------------------------------
        -- 06. LOCK ORDER
        --------------------------------------------------

        SELECT
            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderCurrencyCode IS NULL
            THROW 55007, 'Related order was not found.', 1;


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
            THROW 55008, 'Payment relationship is invalid.', 1;


        --------------------------------------------------
        -- 08. LOCK REFUND REQUEST
        --------------------------------------------------

        SELECT

            @RefundNumber = RefundNumber,
            @RefundStatus = RefundStatus,
            @RefundAmount = RefundAmount,
            @RefundCurrencyCode = CurrencyCode,
            @OriginalTransactionId = OriginalTransactionId,
            @RefundTransactionId = RefundTransactionId,
            @RefundProviderName = ProviderName,
            @ExistingProviderRefundId = ProviderRefundId,
            @ExistingFailureReason = FailureReason

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId
          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
            THROW 55009, 'Refund relationship is invalid.', 1;


        IF @RefundTransactionId IS NULL
            THROW 55010,
                  'Refund transaction was not found.',
                  1;


        --------------------------------------------------
        -- 09. LOCK REFUND TRANSACTION
        --------------------------------------------------

        SELECT

            @TransactionNumber = TransactionNumber,

            @TransactionStatus = TransactionStatus,

            @ExistingProviderTransactionId =
                ProviderTransactionId

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentTransactionId = @RefundTransactionId

          AND PaymentId = @PaymentId

          AND ParentTransactionId = @OriginalTransactionId

          AND TransactionType = 'REFUND'

          AND Amount = @RefundAmount

          AND CurrencyCode = @RefundCurrencyCode

          AND
          (
              ProviderName = @ProviderName

              OR
              (
                  ProviderName IS NULL
                  AND @ProviderName IS NULL
              )
          );


        IF @TransactionStatus IS NULL
            THROW 55011,
                  'Refund transaction relationship is invalid.',
                  1;


        --------------------------------------------------
        -- 10. DUPLICATE FAILURE PROTECTION
        --------------------------------------------------

        IF @RefundStatus = 'FAILED'
        BEGIN

            IF @TransactionStatus <> 'FAILED'
                THROW 55012,
                      'Failed refund transaction is inconsistent.',
                      1;


            IF @ExistingFailureReason IS NULL
               OR @ExistingFailureReason <> @FailureReason
                THROW 55013,
                      'Refund failure reason does not match.',
                      1;


            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions

                WHERE PaymentTransactionId =
                      @RefundTransactionId

                  AND FailureReason = @FailureReason

                  AND ProcessedByUserId = @FailedByUserId

                  AND PreviousPaymentStatus =
                      NewPaymentStatus
            )
                THROW 55014,
                      'Existing failure request does not match.',
                      1;


            IF @ProviderRefundId IS NOT NULL

               AND
               (
                   @ExistingProviderRefundId IS NULL

                   OR @ExistingProviderRefundId <>
                      @ProviderRefundId
               )
                THROW 55015,
                      'Provider refund reference does not match.',
                      1;


            IF @ProviderTransactionId IS NOT NULL

               AND
               (
                   @ExistingProviderTransactionId IS NULL

                   OR @ExistingProviderTransactionId <>
                      @ProviderTransactionId
               )
                THROW 55016,
                      'Provider transaction reference does not match.',
                      1;


            SELECT

                RF.RefundId,
                RF.RefundNumber,
                RF.PaymentId,
                RF.RefundTransactionId,
                PT.TransactionNumber,
                RF.RefundStatus,
                PT.TransactionStatus,
                RF.CurrencyCode,
                RF.RefundAmount,
                RF.FailureReason,
                P.PaymentStatus,
                P.CapturedAmount,
                P.RefundedAmount,
                P.NetPaidAmount,

                CAST(P.CapturedAmount AS DECIMAL(28,2))

                - CAST(P.RefundedAmount AS DECIMAL(28,2))

                - CAST(A.ActiveRefundAmount AS DECIMAL(28,2))

                    AS RemainingRefundBalance,

                RF.FailedAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.Refunds AS RF

            INNER JOIN dbo.Payments AS P
                ON RF.PaymentId = P.PaymentId

            INNER JOIN dbo.PaymentTransactions AS PT
                ON RF.RefundTransactionId =
                   PT.PaymentTransactionId

            CROSS APPLY
            (
                SELECT
                    ISNULL(SUM(R.RefundAmount), 0)
                        AS ActiveRefundAmount

                FROM dbo.Refunds AS R

                WHERE R.PaymentId = RF.PaymentId

                  AND R.RefundStatus IN
                  (
                      'PENDING',
                      'APPROVED',
                      'PROCESSING'
                  )
            ) AS A

            WHERE RF.RefundId = @RefundId;


            COMMIT TRANSACTION;

            RETURN;

        END;


        --------------------------------------------------
        -- 11. VALIDATE REFUND STATUS
        --------------------------------------------------

        IF @RefundStatus <> 'PROCESSING'
            THROW 55017,
                  'Only processing refunds can be marked as failed.',
                  1;


        IF @TransactionStatus <> 'PROCESSING'
            THROW 55018,
                  'Refund transaction is not processing.',
                  1;


        --------------------------------------------------
        -- 12. VALIDATE CURRENCIES
        --------------------------------------------------

        IF @RefundCurrencyCode <> @PaymentCurrencyCode

           OR @PaymentCurrencyCode <> @OrderCurrencyCode

            THROW 55019,
                  'Refund currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 13. RESOLVE PAYMENT METHOD
        --------------------------------------------------

        SELECT
            @IsOnlinePayment = IsOnlinePayment

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @IsOnlinePayment IS NULL
            THROW 55020, 'Payment method was not found.', 1;


        --------------------------------------------------
        -- 14. VALIDATE PROVIDER INFORMATION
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
            THROW 55021,
                  'Refund provider does not match payment provider.',
                  1;


        IF @ExistingProviderRefundId IS NOT NULL

           AND @ProviderRefundId IS NOT NULL

           AND @ExistingProviderRefundId <> @ProviderRefundId

            THROW 55022,
                  'Existing provider refund reference cannot be changed.',
                  1;


        IF @ExistingProviderTransactionId IS NOT NULL

           AND @ProviderTransactionId IS NOT NULL

           AND @ExistingProviderTransactionId <>
               @ProviderTransactionId

            THROW 55023,
                  'Existing provider transaction reference cannot be changed.',
                  1;


        SET @ProviderRefundId =
            COALESCE
            (
                @ExistingProviderRefundId,
                @ProviderRefundId
            );


        SET @ProviderTransactionId =
            COALESCE
            (
                @ExistingProviderTransactionId,
                @ProviderTransactionId
            );


        IF @IsOnlinePayment = 1
           AND @ProviderName IS NULL

            THROW 55024,
                  'Online refunds require a payment provider.',
                  1;


        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderRefundId IS NOT NULL

               OR @ProviderTransactionId IS NOT NULL
           )

            THROW 55025,
                  'Offline refunds cannot contain provider references.',
                  1;


        --------------------------------------------------
        -- 15. PREVENT DUPLICATE PROVIDER REFERENCES
        --------------------------------------------------

        IF @ProviderRefundId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.Refunds
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderRefundId = @ProviderRefundId

                 AND RefundId <> @RefundId
           )

            THROW 55026,
                  'Provider refund reference already exists.',
                  1;


        IF @ProviderTransactionId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.PaymentTransactions
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderTransactionId =
                     @ProviderTransactionId

                 AND PaymentTransactionId <>
                     @RefundTransactionId
           )

            THROW 55027,
                  'Provider transaction reference already exists.',
                  1;


        --------------------------------------------------
        -- 16. VALIDATE ORIGINAL TRANSACTION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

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

              AND Amount >= @RefundAmount

              AND
              (
                  ProviderName = @ProviderName

                  OR
                  (
                      ProviderName IS NULL
                      AND @ProviderName IS NULL
                  )
              )
        )

            THROW 55028,
                  'Valid original transaction was not found.',
                  1;


        --------------------------------------------------
        -- 17. VALIDATE RELATED CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @PaymentCurrencyCode
        )

            THROW 55029,
                  'Payment transaction currency mismatch detected.',
                  1;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @PaymentCurrencyCode
        )

            THROW 55030,
                  'Refund currency mismatch detected.',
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

            THROW 55031,
                  'Payment financial reconciliation failed.',
                  1;


        --------------------------------------------------
        -- 19. VALIDATE COMPLETED REFUNDS
        --------------------------------------------------

        SELECT

            @CompletedRefundAmount =
                ISNULL(SUM(RefundAmount), 0)

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND RefundStatus = 'COMPLETED';


        IF @CompletedRefundAmount <> @RefundedAmount

            THROW 55032,
                  'Completed refund reconciliation failed.',
                  1;


        --------------------------------------------------
        -- 20. FAIL REFUND TRANSACTION
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        UPDATE dbo.PaymentTransactions

        SET

            TransactionStatus = 'FAILED',

            ProviderTransactionId =
                @ProviderTransactionId,

            ResponseCode =
                ISNULL(@ResponseCode, N'FAILED'),

            ResponseMessage =
                ISNULL
                (
                    @ResponseMessage,
                    N'Refund operation failed.'
                ),

            FailureReason = @FailureReason,

            PreviousPaymentStatus = @PaymentStatus,

            NewPaymentStatus = @PaymentStatus,

            ProcessedByUserId = @FailedByUserId,

            ProcessedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentTransactionId =
              @RefundTransactionId

          AND TransactionStatus = 'PROCESSING';


        IF @@ROWCOUNT <> 1

            THROW 55033,
                  'Refund transaction failure update failed.',
                  1;


        --------------------------------------------------
        -- 21. FAIL REFUND REQUEST
        --------------------------------------------------

        UPDATE dbo.Refunds

        SET

            RefundStatus = 'FAILED',

            ProviderRefundId = @ProviderRefundId,

            FailureReason = @FailureReason,

            FailedAt = @Now,

            UpdatedAt = @Now

        WHERE RefundId = @RefundId

          AND RefundStatus = 'PROCESSING';


        IF @@ROWCOUNT <> 1

            THROW 55034,
                  'Refund failure update failed.',
                  1;


        --------------------------------------------------
        -- 22. RECALCULATE ACTIVE REFUND COMMITMENTS
        --------------------------------------------------

        SELECT

            @ActiveRefundAmount =
                ISNULL(SUM(RefundAmount), 0)

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND RefundStatus IN
          (
              'PENDING',
              'APPROVED',
              'PROCESSING'
          );


        SET @RemainingRefundBalance =

            CAST(@CapturedAmount AS DECIMAL(28,2))

            - CAST(@RefundedAmount AS DECIMAL(28,2))

            - @ActiveRefundAmount;


        --------------------------------------------------
        -- 23. FINAL FINANCIAL RECONCILIATION
        --------------------------------------------------

        IF
        (
            SELECT ISNULL(SUM(Amount), 0)

            FROM dbo.PaymentTransactions

            WHERE PaymentId = @PaymentId

              AND TransactionType = 'REFUND'

              AND TransactionStatus = 'SUCCESS'

        ) <> @RefundedAmount

            THROW 55035,
                  'Final refund transaction reconciliation failed.',
                  1;


        IF
        (
            SELECT ISNULL(SUM(RefundAmount), 0)

            FROM dbo.Refunds

            WHERE PaymentId = @PaymentId

              AND RefundStatus = 'COMPLETED'

        ) <> @RefundedAmount

            THROW 55036,
                  'Final completed refund reconciliation failed.',
                  1;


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

            @RefundTransactionId AS RefundTransactionId,

            @TransactionNumber AS TransactionNumber,

            'FAILED' AS RefundStatus,

            'FAILED' AS TransactionStatus,

            @RefundCurrencyCode AS CurrencyCode,

            @RefundAmount AS RefundAmount,

            @FailureReason AS FailureReason,

            @PaymentStatus AS PaymentStatus,

            @CapturedAmount AS CapturedAmount,

            @RefundedAmount AS RefundedAmount,

            @CapturedAmount - @RefundedAmount
                AS NetPaidAmount,

            @RemainingRefundBalance
                AS RemainingRefundBalance,

            @Now AS FailedAt,

            'SUCCESS' AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO