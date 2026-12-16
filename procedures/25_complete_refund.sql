USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- COMPLETE REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CompleteRefund

    @RefundId BIGINT,

    @CompletedByUserId INT,

    @ProviderRefundId NVARCHAR(150) = NULL,

    @ProviderTransactionId NVARCHAR(150) = NULL,

    @ResponseCode NVARCHAR(50) = N'00',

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
        THROW 54901, 'Invalid refund identifier.', 1;


    IF @CompletedByUserId IS NULL
       OR @CompletedByUserId <= 0
        THROW 54902, 'Invalid user identifier.', 1;


    SET @ProviderRefundId =
        NULLIF(TRIM(@ProviderRefundId), N'');

    SET @ProviderTransactionId =
        NULLIF(TRIM(@ProviderTransactionId), N'');

    SET @ResponseCode =
        NULLIF(TRIM(@ResponseCode), N'');

    SET @ResponseMessage =
        NULLIF(TRIM(@ResponseMessage), N'');


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @PaymentId BIGINT;
        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @NewPaymentStatus VARCHAR(25);

        DECLARE @PaymentMethodId INT;
        DECLARE @PaymentCurrencyCode CHAR(3);

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);
        DECLARE @NewRefundedAmount DECIMAL(19,2);

        DECLARE @RefundNumber NVARCHAR(50);
        DECLARE @RefundStatus VARCHAR(20);
        DECLARE @RefundAmount DECIMAL(19,2);
        DECLARE @RefundCurrencyCode CHAR(3);

        DECLARE @OriginalTransactionId BIGINT;
        DECLARE @OriginalTransactionAmount DECIMAL(19,2);

        DECLARE @RefundTransactionId BIGINT;
        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @TransactionStatus VARCHAR(20);

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @RefundProviderName NVARCHAR(100);

        DECLARE @ExistingProviderRefundId NVARCHAR(150);
        DECLARE @ExistingProviderTransactionId NVARCHAR(150);

        DECLARE @IsOnlinePayment BIT;

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @CompletedRefundAmount DECIMAL(28,2);
        DECLARE @ActiveRefundAmount DECIMAL(28,2);

        DECLARE @OriginalAllocatedRefundAmount
            DECIMAL(28,2);

        DECLARE @OriginalLedgerRefundedAmount
            DECIMAL(28,2);

        DECLARE @OriginalCompletedRefundAmount
            DECIMAL(28,2);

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

            WHERE U.UserId = @CompletedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
            THROW 54903,
                  'User is not authorized to complete refunds.',
                  1;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
            THROW 54904, 'Refund request was not found.', 1;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
            THROW 54905, 'Related payment was not found.', 1;


        --------------------------------------------------
        -- 06. LOCK ORDER
        --------------------------------------------------

        SELECT

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderCurrencyCode IS NULL
            THROW 54906, 'Related order was not found.', 1;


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
            THROW 54907, 'Payment relationship is invalid.', 1;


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
            @ExistingProviderRefundId = ProviderRefundId

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId
          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
            THROW 54908, 'Refund relationship is invalid.', 1;


        IF @RefundTransactionId IS NULL
            THROW 54909,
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

        WHERE PaymentTransactionId =
              @RefundTransactionId

          AND PaymentId = @PaymentId

          AND ParentTransactionId =
              @OriginalTransactionId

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
            THROW 54910,
                  'Refund transaction relationship is invalid.',
                  1;


        --------------------------------------------------
        -- 10. DUPLICATE COMPLETION PROTECTION
        --------------------------------------------------

        IF @RefundStatus = 'COMPLETED'
        BEGIN

            IF @TransactionStatus <> 'SUCCESS'
                THROW 54911,
                      'Completed refund transaction is inconsistent.',
                      1;


            IF @ProviderRefundId IS NOT NULL

               AND
               (
                   @ExistingProviderRefundId IS NULL

                   OR @ExistingProviderRefundId <>
                      @ProviderRefundId
               )
                THROW 54912,
                      'Provider refund reference does not match.',
                      1;


            IF @ProviderTransactionId IS NOT NULL

               AND
               (
                   @ExistingProviderTransactionId IS NULL

                   OR @ExistingProviderTransactionId <>
                      @ProviderTransactionId
               )
                THROW 54913,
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
                P.CapturedAmount,
                P.RefundedAmount,
                P.NetPaidAmount,
                P.PaymentStatus,
                RF.CompletedAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.Refunds AS RF

            INNER JOIN dbo.Payments AS P
                ON RF.PaymentId = P.PaymentId

            INNER JOIN dbo.PaymentTransactions AS PT
                ON RF.RefundTransactionId =
                   PT.PaymentTransactionId

            WHERE RF.RefundId = @RefundId;


            COMMIT TRANSACTION;

            RETURN;

        END;


        --------------------------------------------------
        -- 11. VALIDATE REFUND STATUS
        --------------------------------------------------

        IF @RefundStatus <> 'PROCESSING'
            THROW 54914,
                  'Only processing refunds can be completed.',
                  1;


        IF @TransactionStatus <> 'PROCESSING'
            THROW 54915,
                  'Refund transaction is not processing.',
                  1;


        --------------------------------------------------
        -- 12. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'PARTIALLY_CAPTURED',
            'CAPTURED',
            'PARTIALLY_REFUNDED'
        )
            THROW 54916,
                  'Payment status does not allow refund completion.',
                  1;


        IF @CapturedAmount <= 0
           OR @RefundedAmount >= @CapturedAmount
            THROW 54917,
                  'Payment has no refundable balance.',
                  1;


        --------------------------------------------------
        -- 13. VALIDATE CURRENCIES
        --------------------------------------------------

        IF @RefundCurrencyCode <> @PaymentCurrencyCode
           OR @PaymentCurrencyCode <> @OrderCurrencyCode
            THROW 54918,
                  'Refund currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 14. RESOLVE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @IsOnlinePayment = IsOnlinePayment

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @IsOnlinePayment IS NULL
            THROW 54919,
                  'Payment method was not found.',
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
            THROW 54920,
                  'Refund provider does not match payment provider.',
                  1;


        IF @ExistingProviderRefundId IS NOT NULL
           AND @ProviderRefundId IS NOT NULL
           AND @ExistingProviderRefundId <> @ProviderRefundId
            THROW 54921,
                  'Existing provider refund reference cannot be changed.',
                  1;


        IF @ExistingProviderTransactionId IS NOT NULL
           AND @ProviderTransactionId IS NOT NULL
           AND @ExistingProviderTransactionId <>
               @ProviderTransactionId
            THROW 54922,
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

           AND
           (
               @ProviderName IS NULL

               OR @ProviderRefundId IS NULL

               OR @ProviderTransactionId IS NULL
           )
            THROW 54923,
                  'Online refunds require provider references.',
                  1;


        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderRefundId IS NOT NULL

               OR @ProviderTransactionId IS NOT NULL
           )
            THROW 54924,
                  'Offline refunds cannot contain provider references.',
                  1;


        --------------------------------------------------
        -- 16. PREVENT DUPLICATE PROVIDER REFERENCES
        --------------------------------------------------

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
            THROW 54925,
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
            THROW 54926,
                  'Provider transaction reference already exists.',
                  1;


        --------------------------------------------------
        -- 17. VALIDATE ORIGINAL TRANSACTION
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
            THROW 54927,
                  'Valid original transaction was not found.',
                  1;


        --------------------------------------------------
        -- 18. VALIDATE TRANSACTION CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @PaymentCurrencyCode
        )
            THROW 54928,
                  'Payment transaction currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 19. FINANCIAL LEDGER RECONCILIATION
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
            THROW 54929,
                  'Payment financial reconciliation failed.',
                  1;


        --------------------------------------------------
        -- 20. VALIDATE REFUND CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND CurrencyCode <> @PaymentCurrencyCode
        )
            THROW 54930,
                  'Refund currency mismatch detected.',
                  1;


        --------------------------------------------------
        -- 21. CALCULATE REFUND COMMITMENTS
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
            THROW 54931,
                  'Completed refund reconciliation failed.',
                  1;


        IF @ActiveRefundAmount >
           @CapturedAmount - @RefundedAmount
            THROW 54932,
                  'Refund commitments exceed refundable balance.',
                  1;


        --------------------------------------------------
        -- 22. VALIDATE ORIGINAL TRANSACTION LIMIT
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
            THROW 54933,
                  'Refund commitments exceed original transaction amount.',
                  1;


        --------------------------------------------------
        -- 23. RECONCILE ORIGINAL REFUND HISTORY
        --------------------------------------------------

        SELECT

            @OriginalLedgerRefundedAmount =
                ISNULL(SUM(Amount), 0)

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND ParentTransactionId =
              @OriginalTransactionId

          AND TransactionType = 'REFUND'

          AND TransactionStatus = 'SUCCESS';


        SELECT

            @OriginalCompletedRefundAmount =
                ISNULL(SUM(RefundAmount), 0)

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OriginalTransactionId =
              @OriginalTransactionId

          AND RefundStatus = 'COMPLETED';


        IF @OriginalLedgerRefundedAmount <>
           @OriginalCompletedRefundAmount
            THROW 54934,
                  'Original transaction refund reconciliation failed.',
                  1;


        IF CAST(@RefundAmount AS DECIMAL(28,2)) >

           CAST(@OriginalTransactionAmount AS DECIMAL(28,2))

           - @OriginalLedgerRefundedAmount

            THROW 54935,
                  'Refund exceeds original transaction balance.',
                  1;


        --------------------------------------------------
        -- 24. CALCULATE NEW REFUNDED AMOUNT
        --------------------------------------------------

        IF @RefundAmount >
           @CapturedAmount - @RefundedAmount
            THROW 54936,
                  'Refund amount exceeds remaining payment balance.',
                  1;


        SET @NewRefundedAmount =
            @RefundedAmount + @RefundAmount;


        --------------------------------------------------
        -- 25. DETERMINE NEW PAYMENT STATUS
        --------------------------------------------------

        SET @NewPaymentStatus =

            CASE

                WHEN @NewRefundedAmount = @CapturedAmount

                    THEN 'REFUNDED'

                ELSE 'PARTIALLY_REFUNDED'

            END;


        SET @Now = SYSUTCDATETIME();


        --------------------------------------------------
        -- 26. COMPLETE REFUND TRANSACTION
        --------------------------------------------------

        UPDATE dbo.PaymentTransactions

        SET

            TransactionStatus = 'SUCCESS',

            ProviderTransactionId =
                @ProviderTransactionId,

            ResponseCode =
                ISNULL(@ResponseCode, N'00'),

            ResponseMessage =
                ISNULL
                (
                    @ResponseMessage,
                    N'Refund successfully completed.'
                ),

            PreviousPaymentStatus =
                @PaymentStatus,

            NewPaymentStatus =
                @NewPaymentStatus,

            ProcessedByUserId =
                @CompletedByUserId,

            ProcessedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentTransactionId =
              @RefundTransactionId

          AND TransactionStatus = 'PROCESSING';


        IF @@ROWCOUNT <> 1
            THROW 54937,
                  'Refund transaction completion failed.',
                  1;


        --------------------------------------------------
        -- 27. COMPLETE REFUND REQUEST
        --------------------------------------------------

        UPDATE dbo.Refunds

        SET

            RefundStatus = 'COMPLETED',

            ProviderRefundId =
                @ProviderRefundId,

            CompletedAt = @Now,

            UpdatedAt = @Now

        WHERE RefundId = @RefundId

          AND RefundStatus = 'PROCESSING';


        IF @@ROWCOUNT <> 1
            THROW 54938,
                  'Refund completion update failed.',
                  1;


        --------------------------------------------------
        -- 28. UPDATE PAYMENT FINANCIAL STATE
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus =
                @NewPaymentStatus,

            RefundedAmount =
                @NewRefundedAmount,

            LastRefundedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        IF @@ROWCOUNT <> 1
            THROW 54939,
                  'Payment financial update failed.',
                  1;


        --------------------------------------------------
        -- 29. FINAL FINANCIAL RECONCILIATION
        --------------------------------------------------

        IF
        (
            SELECT ISNULL(SUM(Amount), 0)

            FROM dbo.PaymentTransactions

            WHERE PaymentId = @PaymentId

              AND TransactionType = 'REFUND'

              AND TransactionStatus = 'SUCCESS'
        ) <> @NewRefundedAmount
            THROW 54940,
                  'Final refund transaction reconciliation failed.',
                  1;


        IF
        (
            SELECT ISNULL(SUM(RefundAmount), 0)

            FROM dbo.Refunds

            WHERE PaymentId = @PaymentId

              AND RefundStatus = 'COMPLETED'
        ) <> @NewRefundedAmount
            THROW 54941,
                  'Final completed refund reconciliation failed.',
                  1;


        --------------------------------------------------
        -- 30. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 31. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @RefundId AS RefundId,

            @RefundNumber AS RefundNumber,

            @PaymentId AS PaymentId,

            @RefundTransactionId
                AS RefundTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            'COMPLETED' AS RefundStatus,

            'SUCCESS' AS TransactionStatus,

            @RefundCurrencyCode AS CurrencyCode,

            @RefundAmount AS RefundAmount,

            @CapturedAmount AS CapturedAmount,

            @NewRefundedAmount AS RefundedAmount,

            @CapturedAmount - @NewRefundedAmount
                AS NetPaidAmount,

            @NewPaymentStatus AS PaymentStatus,

            @Now AS CompletedAt,

            'SUCCESS' AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO