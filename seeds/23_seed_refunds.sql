USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- REFUNDS SEED DATA
--------------------------------------------------

DECLARE @InsertedRefunds INT = 0;
DECLARE @InsertedTransactions INT = 0;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. REFUND SCENARIOS
    --------------------------------------------------

    DECLARE @RefundSeed TABLE
    (
        StepNumber INT PRIMARY KEY,
        RefundNumber NVARCHAR(50) NOT NULL,
        PaymentNumber NVARCHAR(50) NOT NULL,
        OriginalTransactionNumber NVARCHAR(50) NOT NULL,
        RefundPercentage DECIMAL(5,2) NOT NULL,
        TargetStatus VARCHAR(20) NOT NULL,
        RefundReasonCode VARCHAR(30) NOT NULL,
        RefundReason NVARCHAR(500) NOT NULL
    );

    INSERT INTO @RefundSeed
    VALUES

    (
        1,
        N'REF-0001',
        N'PAY-0010',
        N'TXN-0014',
        100,
        'COMPLETED',
        'PRODUCT_RETURN',
        N'Full refund following product return.'
    ),

    (
        2,
        N'REF-0002',
        N'PAY-0006',
        N'TXN-0007',
        10,
        'COMPLETED',
        'PRICE_ADJUSTMENT',
        N'Partial refund following an approved price adjustment.'
    ),

    (
        3,
        N'REF-0003',
        N'PAY-0004',
        N'TXN-0004',
        20,
        'PENDING',
        'CUSTOMER_REQUEST',
        N'Customer requested a partial refund.'
    ),

    (
        4,
        N'REF-0004',
        N'PAY-0008',
        N'TXN-0011',
        15,
        'FAILED',
        'CUSTOMER_REQUEST',
        N'Partial refund attempt failed at the provider.'
    ),

    (
        5,
        N'REF-0005',
        N'PAY-0009',
        N'TXN-0012',
        10,
        'REJECTED',
        'CUSTOMER_REQUEST',
        N'Customer requested a bank transfer refund.'
    ),

    (
        6,
        N'REF-0006',
        N'PAY-0005',
        N'TXN-0005',
        100,
        'CANCELLED',
        'CUSTOMER_REQUEST',
        N'Customer cancelled the full refund request.'
    ),

    (
        7,
        N'REF-0007',
        N'PAY-0006',
        N'TXN-0007',
        5,
        'APPROVED',
        'PRICE_ADJUSTMENT',
        N'Additional price adjustment approved.'
    ),

    (
        8,
        N'REF-0008',
        N'PAY-0008',
        N'TXN-0011',
        5,
        'PROCESSING',
        'PRICE_ADJUSTMENT',
        N'Partial refund awaiting provider confirmation.'
    );


    --------------------------------------------------
    -- 02. VALIDATE ORIGINAL TRANSACTIONS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @RefundSeed AS S

        LEFT JOIN dbo.Payments AS P
            ON S.PaymentNumber = P.PaymentNumber

        LEFT JOIN dbo.PaymentTransactions AS PT
            ON S.OriginalTransactionNumber =
               PT.TransactionNumber

           AND P.PaymentId = PT.PaymentId

        WHERE P.PaymentId IS NULL

           OR PT.PaymentTransactionId IS NULL

           OR PT.TransactionStatus <> 'SUCCESS'

           OR PT.TransactionType NOT IN
              ('SALE', 'CAPTURE')

           OR PT.CurrencyCode <> P.CurrencyCode
    )
    BEGIN

        THROW 53301,
              'Invalid original payment transaction.',
              1;

    END;


    --------------------------------------------------
    -- 03. EXISTING SEED PROTECTION
    --------------------------------------------------

    DECLARE @ExistingRecords INT;

    SELECT @ExistingRecords = COUNT(*)

    FROM dbo.Refunds AS R
        WITH (UPDLOCK, HOLDLOCK)

    INNER JOIN @RefundSeed AS S
        ON R.RefundNumber = S.RefundNumber;


    IF @ExistingRecords > 0
    BEGIN

        IF @ExistingRecords <>
        (
            SELECT COUNT(*)
            FROM @RefundSeed
        )
        BEGIN

            THROW 53302,
                  'Partial refund seed detected.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM @RefundSeed AS S

            INNER JOIN dbo.Refunds AS R
                ON S.RefundNumber = R.RefundNumber

            INNER JOIN dbo.Payments AS P
                ON R.PaymentId = P.PaymentId

            INNER JOIN dbo.PaymentTransactions AS PT
                ON R.OriginalTransactionId =
                   PT.PaymentTransactionId

            WHERE P.PaymentNumber <> S.PaymentNumber

               OR PT.TransactionNumber <>
                  S.OriginalTransactionNumber

               OR R.CurrencyCode <> P.CurrencyCode

               OR R.RefundAmount <>
                  ROUND
                  (
                      PT.Amount
                      * S.RefundPercentage / 100.0,
                      2
                  )

               OR R.RefundReasonCode <>
                  S.RefundReasonCode
        )
        BEGIN

            THROW 53303,
                  'Existing refund seed does not match.',
                  1;

        END;

    END

    ELSE
    BEGIN

        --------------------------------------------------
        -- 04. PROTECT EXISTING REFUND DATA
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds AS R

            INNER JOIN dbo.Payments AS P
                ON R.PaymentId = P.PaymentId

            INNER JOIN @RefundSeed AS S
                ON P.PaymentNumber = S.PaymentNumber
        )
        BEGIN

            THROW 53304,
                  'Target payments already contain refunds.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments AS P

            INNER JOIN @RefundSeed AS S
                ON P.PaymentNumber = S.PaymentNumber

            WHERE P.PaymentStatus <> 'CAPTURED'

               OR P.RefundedAmount <> 0
        )
        BEGIN

            THROW 53305,
                  'Unexpected initial payment state.',
                  1;

        END;


        --------------------------------------------------
        -- 05. PROCESSING VARIABLES
        --------------------------------------------------

        DECLARE @Step INT = 1;

        DECLARE @MaxStep INT =
        (
            SELECT MAX(StepNumber)
            FROM @RefundSeed
        );

        DECLARE @RefundNumber NVARCHAR(50);
        DECLARE @PaymentNumber NVARCHAR(50);
        DECLARE @OriginalTransactionNumber NVARCHAR(50);

        DECLARE @PaymentId BIGINT;
        DECLARE @OriginalTransactionId BIGINT;
        DECLARE @RefundTransactionId BIGINT;

        DECLARE @RefundPercentage DECIMAL(5,2);
        DECLARE @RefundAmount DECIMAL(19,2);
        DECLARE @OriginalAmount DECIMAL(19,2);

        DECLARE @TargetStatus VARCHAR(20);
        DECLARE @RefundReasonCode VARCHAR(30);
        DECLARE @RefundReason NVARCHAR(500);

        DECLARE @CurrencyCode CHAR(3);
        DECLARE @ProviderName NVARCHAR(100);

        DECLARE @RequestedByUserId INT;

        DECLARE @SupportsRefund BIT;
        DECLARE @SupportsPartialRefund BIT;

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @ReservedRefundAmount DECIMAL(38,2);
        DECLARE @OriginalReservedAmount DECIMAL(38,2);

        DECLARE @PreviousPaymentStatus VARCHAR(25);
        DECLARE @NewPaymentStatus VARCHAR(25);

        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @TransactionStatus VARCHAR(20);

        DECLARE @Now DATETIME2(0);


        --------------------------------------------------
        -- 06. PROCESS REFUND SCENARIOS
        --------------------------------------------------

        WHILE @Step <= @MaxStep
        BEGIN

            SELECT

                @RefundNumber = RefundNumber,
                @PaymentNumber = PaymentNumber,

                @OriginalTransactionNumber =
                    OriginalTransactionNumber,

                @RefundPercentage = RefundPercentage,
                @TargetStatus = TargetStatus,
                @RefundReasonCode = RefundReasonCode,
                @RefundReason = RefundReason

            FROM @RefundSeed

            WHERE StepNumber = @Step;


            SELECT

                @PaymentId = P.PaymentId,
                @CurrencyCode = P.CurrencyCode,
                @ProviderName = P.ProviderName,
                @CapturedAmount = P.CapturedAmount,
                @RefundedAmount = P.RefundedAmount,
                @PreviousPaymentStatus = P.PaymentStatus,

                @RequestedByUserId = O.CreatedByUserId,

                @SupportsRefund = PM.SupportsRefund,

                @SupportsPartialRefund =
                    PM.SupportsPartialRefund

            FROM dbo.Payments AS P
                WITH (UPDLOCK, HOLDLOCK)

            INNER JOIN dbo.PaymentMethods AS PM
                ON P.PaymentMethodId = PM.PaymentMethodId

            INNER JOIN dbo.Orders AS O
                ON P.OrderId = O.OrderId

            WHERE P.PaymentNumber = @PaymentNumber;


            SELECT

                @OriginalTransactionId =
                    PaymentTransactionId,

                @OriginalAmount = Amount

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE TransactionNumber =
                  @OriginalTransactionNumber

              AND PaymentId = @PaymentId;


            SET @Now = SYSUTCDATETIME();

            SET @RefundAmount =
                ROUND
                (
                    @OriginalAmount
                    * @RefundPercentage / 100.0,
                    2
                );

            SET @RefundTransactionId = NULL;

            SET @NewPaymentStatus =
                @PreviousPaymentStatus;


            --------------------------------------------------
            -- 07. VALIDATE REFUND CAPABILITIES
            --------------------------------------------------

            IF @SupportsRefund = 0
            BEGIN

                THROW 53306,
                      'Payment method does not support refunds.',
                      1;

            END;


            IF @RefundAmount <= 0

               OR @RefundAmount > @OriginalAmount
            BEGIN

                THROW 53307,
                      'Invalid refund amount.',
                      1;

            END;


            IF @SupportsPartialRefund = 0

               AND
               (
                   @RefundAmount <> @CapturedAmount

                   OR @RefundedAmount <> 0
               )
            BEGIN

                THROW 53308,
                      'Partial refund is not supported.',
                      1;

            END;


            --------------------------------------------------
            -- 08. PAYMENT LEVEL REFUND LIMIT
            --------------------------------------------------

            SELECT

                @ReservedRefundAmount =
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


            IF @RefundAmount + @ReservedRefundAmount
               > @CapturedAmount - @RefundedAmount
            BEGIN

                THROW 53309,
                      'Payment refund limit exceeded.',
                      1;

            END;


            --------------------------------------------------
            -- 09. ORIGINAL TRANSACTION REFUND LIMIT
            --------------------------------------------------

            SELECT

                @OriginalReservedAmount =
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


            IF @RefundAmount + @OriginalReservedAmount
               > @OriginalAmount
            BEGIN

                THROW 53310,
                      'Original transaction refund limit exceeded.',
                      1;

            END;


            --------------------------------------------------
            -- 10. DETERMINE NEW PAYMENT STATUS
            --------------------------------------------------

            IF @TargetStatus = 'COMPLETED'
            BEGIN

                SET @NewPaymentStatus =

                    CASE

                        WHEN @RefundedAmount
                             + @RefundAmount
                             = @CapturedAmount

                            THEN 'REFUNDED'

                        ELSE 'PARTIALLY_REFUNDED'

                    END;

            END;


            --------------------------------------------------
            -- 11. CREATE REFUND TRANSACTION
            --------------------------------------------------

            IF @TargetStatus IN
            (
                'COMPLETED',
                'FAILED',
                'PROCESSING'
            )
            BEGIN

                SET @TransactionNumber =
                    CONCAT
                    (
                        N'TXN-REF-',
                        RIGHT
                        (
                            '0000'
                            + CAST(@Step AS VARCHAR(10)),
                            4
                        )
                    );


                SET @TransactionStatus =

                    CASE

                        WHEN @TargetStatus = 'COMPLETED'
                            THEN 'SUCCESS'

                        WHEN @TargetStatus = 'FAILED'
                            THEN 'FAILED'

                        ELSE 'PROCESSING'

                    END;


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
                    ResponseCode,
                    ResponseMessage,
                    FailureReason,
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
                    @TransactionStatus,
                    @CurrencyCode,
                    @RefundAmount,
                    @ProviderName,

                    CASE

                        WHEN @ProviderName IS NOT NULL

                            THEN CONCAT
                            (
                                N'DEMO-',
                                @TransactionNumber
                            )

                        ELSE NULL

                    END,

                    CONCAT('SEED-', @TransactionNumber),

                    CASE

                        WHEN @TargetStatus = 'COMPLETED'
                            THEN N'00'

                        WHEN @TargetStatus = 'FAILED'
                            THEN N'REFUND_FAILED'

                        ELSE NULL

                    END,

                    CASE

                        WHEN @TargetStatus = 'COMPLETED'
                            THEN N'Demo refund successful.'

                        WHEN @TargetStatus = 'FAILED'
                            THEN N'Demo refund failed.'

                        ELSE N'Awaiting provider confirmation.'

                    END,

                    CASE

                        WHEN @TargetStatus = 'FAILED'
                            THEN N'Demo provider rejected refund.'

                        ELSE NULL

                    END,

                    @PreviousPaymentStatus,

                    CASE

                        WHEN @TargetStatus = 'PROCESSING'
                            THEN NULL

                        ELSE @NewPaymentStatus

                    END,

                    1,
                    N'CommerceDB demonstration refund.',

                    CASE

                        WHEN @TargetStatus IN
                             ('COMPLETED', 'FAILED')

                            THEN @Now

                        ELSE NULL

                    END,

                    @Now
                );


                SET @RefundTransactionId =
                    CAST(SCOPE_IDENTITY() AS BIGINT);

                SET @InsertedTransactions =
                    @InsertedTransactions + 1;

            END;


            --------------------------------------------------
            -- 12. INSERT REFUND REQUEST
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
                ApprovedByUserId,
                ProcessedByUserId,
                RejectedByUserId,
                CancelledByUserId,
                ProviderName,
                ProviderRefundId,
                FailureReason,
                RejectionReason,
                CancellationReason,
                Notes,
                RequestedAt,
                ApprovedAt,
                ProcessingAt,
                CompletedAt,
                FailedAt,
                RejectedAt,
                CancelledAt,
                CreatedAt,
                UpdatedAt
            )
            VALUES
            (
                @RefundNumber,
                @PaymentId,
                @OriginalTransactionId,
                @RefundTransactionId,
                @TargetStatus,
                @CurrencyCode,
                @RefundAmount,
                @RefundReasonCode,
                @RefundReason,
                @RequestedByUserId,

                CASE

                    WHEN @TargetStatus IN
                    (
                        'APPROVED',
                        'PROCESSING',
                        'COMPLETED',
                        'FAILED'
                    )
                        THEN 1

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus IN
                    (
                        'PROCESSING',
                        'COMPLETED',
                        'FAILED'
                    )
                        THEN 1

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'REJECTED'
                        THEN 1

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'CANCELLED'
                        THEN @RequestedByUserId

                    ELSE NULL

                END,

                @ProviderName,

                CASE

                    WHEN @ProviderName IS NOT NULL

                     AND @RefundTransactionId IS NOT NULL

                        THEN CONCAT
                        (
                            N'DEMO-',
                            @RefundNumber
                        )

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'FAILED'
                        THEN N'Demo provider rejected refund.'

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'REJECTED'
                        THEN N'Refund request was not approved.'

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'CANCELLED'
                        THEN N'Customer withdrew refund request.'

                    ELSE NULL

                END,

                N'CommerceDB refund seed scenario.',

                @Now,

                CASE

                    WHEN @TargetStatus IN
                    (
                        'APPROVED',
                        'PROCESSING',
                        'COMPLETED',
                        'FAILED'
                    )
                        THEN @Now

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus IN
                    (
                        'PROCESSING',
                        'COMPLETED',
                        'FAILED'
                    )
                        THEN @Now

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'COMPLETED'
                        THEN @Now

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'FAILED'
                        THEN @Now

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'REJECTED'
                        THEN @Now

                    ELSE NULL

                END,

                CASE

                    WHEN @TargetStatus = 'CANCELLED'
                        THEN @Now

                    ELSE NULL

                END,

                @Now,
                @Now
            );


            SET @InsertedRefunds =
                @InsertedRefunds + 1;


            --------------------------------------------------
            -- 13. UPDATE SUCCESSFUL REFUND BALANCE
            --------------------------------------------------

            IF @TargetStatus = 'COMPLETED'
            BEGIN

                UPDATE dbo.Payments

                SET

                    RefundedAmount =
                        RefundedAmount + @RefundAmount,

                    PaymentStatus = @NewPaymentStatus,

                    LastRefundedAt = @Now,

                    UpdatedAt = @Now

                WHERE PaymentId = @PaymentId;

            END;


            SET @Step = @Step + 1;

        END;

    END;


    --------------------------------------------------
    -- 14. REFUND FINANCIAL RECONCILIATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Payments AS P

        OUTER APPLY
        (
            SELECT

                SUM(R.RefundAmount)
                    AS CompletedRefundAmount

            FROM dbo.Refunds AS R

            WHERE R.PaymentId = P.PaymentId

              AND R.RefundStatus = 'COMPLETED'

        ) AS R

        OUTER APPLY
        (
            SELECT

                SUM(PT.Amount)
                    AS SuccessfulRefundAmount

            FROM dbo.PaymentTransactions AS PT

            WHERE PT.PaymentId = P.PaymentId

              AND PT.TransactionType = 'REFUND'

              AND PT.TransactionStatus = 'SUCCESS'

        ) AS PT

        WHERE EXISTS
        (
            SELECT 1

            FROM @RefundSeed AS S

            WHERE S.PaymentNumber = P.PaymentNumber
        )

        AND
        (
            P.RefundedAmount <>
                ISNULL(R.CompletedRefundAmount, 0)

            OR P.RefundedAmount <>
                ISNULL(PT.SuccessfulRefundAmount, 0)
        )
    )
    BEGIN

        THROW 53311,
              'Refund financial reconciliation failed.',
              1;

    END;


    --------------------------------------------------
    -- 15. VALIDATE REFUND TRANSACTION RELATIONSHIPS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Refunds AS R

        INNER JOIN @RefundSeed AS S
            ON R.RefundNumber = S.RefundNumber

        INNER JOIN dbo.PaymentTransactions AS PT
            ON R.RefundTransactionId =
               PT.PaymentTransactionId

        WHERE PT.TransactionType <> 'REFUND'

           OR PT.Amount <> R.RefundAmount

           OR PT.CurrencyCode <> R.CurrencyCode

           OR PT.ParentTransactionId IS NULL

           OR PT.ParentTransactionId <>
              R.OriginalTransactionId

           OR PT.TransactionStatus <>

              CASE

                  WHEN R.RefundStatus = 'COMPLETED'
                      THEN 'SUCCESS'

                  WHEN R.RefundStatus = 'FAILED'
                      THEN 'FAILED'

                  WHEN R.RefundStatus = 'PROCESSING'
                      THEN 'PROCESSING'

                  ELSE 'INVALID'

              END
    )
    BEGIN

        THROW 53312,
              'Refund transaction relationship is invalid.',
              1;

    END;


    --------------------------------------------------
    -- 16. COMMIT
    --------------------------------------------------

    COMMIT TRANSACTION;


    SELECT

        @InsertedRefunds AS InsertedRefunds,

        @InsertedTransactions AS InsertedTransactions,

        CASE

            WHEN @InsertedRefunds = 0
                THEN 'ALREADY_SEEDED'

            ELSE 'SUCCESS'

        END AS SeedStatus;


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO