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
-- PAYMENT TRANSACTIONS SEED DATA
--------------------------------------------------

DECLARE @InsertedRecords INT = 0;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. TRANSACTION SCENARIOS
    --------------------------------------------------

    DECLARE @TransactionSeed TABLE
    (
        StepNumber INT PRIMARY KEY,
        PaymentNumber NVARCHAR(50) NOT NULL,
        TransactionType VARCHAR(20) NOT NULL,
        TransactionStatus VARCHAR(20) NOT NULL,
        AmountPercentage DECIMAL(5,2) NOT NULL,
        ParentStepNumber INT NULL,
        PreviousPaymentStatus VARCHAR(25) NOT NULL,
        NewPaymentStatus VARCHAR(25) NOT NULL,
        FailureReason NVARCHAR(500) NULL
    );

    INSERT INTO @TransactionSeed
    VALUES

    -- PAY-0002: Authorization

    (1, N'PAY-0002', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    -- PAY-0003: Partial capture

    (2, N'PAY-0003', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    (3, N'PAY-0003', 'CAPTURE', 'SUCCESS',
     50, 2, 'AUTHORIZED', 'PARTIALLY_CAPTURED', NULL),

    -- PAY-0004: Debit card sale

    (4, N'PAY-0004', 'SALE', 'SUCCESS',
     100, NULL, 'PENDING', 'CAPTURED', NULL),

    -- PAY-0005: Cash on delivery

    (5, N'PAY-0005', 'SALE', 'SUCCESS',
     100, NULL, 'PENDING', 'CAPTURED', NULL),

    -- PAY-0006: Full credit card capture

    (6, N'PAY-0006', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    (7, N'PAY-0006', 'CAPTURE', 'SUCCESS',
     100, 6, 'AUTHORIZED', 'CAPTURED', NULL),

    -- PAY-0007: Authorization cancellation

    (8, N'PAY-0007', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    (9, N'PAY-0007', 'VOID', 'SUCCESS',
     100, 8, 'AUTHORIZED', 'CANCELLED', NULL),

    -- PAY-0008: Split payment - credit card

    (10, N'PAY-0008', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    (11, N'PAY-0008', 'CAPTURE', 'SUCCESS',
     100, 10, 'AUTHORIZED', 'CAPTURED', NULL),

    -- PAY-0009: Split payment - bank transfer

    (12, N'PAY-0009', 'SALE', 'SUCCESS',
     100, NULL, 'PENDING', 'CAPTURED', NULL),

    -- PAY-0010: Payment before refund

    (13, N'PAY-0010', 'AUTHORIZATION', 'SUCCESS',
     100, NULL, 'PENDING', 'AUTHORIZED', NULL),

    (14, N'PAY-0010', 'CAPTURE', 'SUCCESS',
     100, 13, 'AUTHORIZED', 'CAPTURED', NULL),

    -- PAY-0011: Failed digital wallet payment

    (15, N'PAY-0011', 'SALE', 'FAILED',
     100, NULL, 'PENDING', 'FAILED',
     N'Demo payment declined by provider.');


    --------------------------------------------------
    -- 02. VALIDATE REQUIRED PAYMENTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @TransactionSeed AS S

        LEFT JOIN dbo.Payments AS P
            ON S.PaymentNumber = P.PaymentNumber

        WHERE P.PaymentId IS NULL
    )
    BEGIN

        THROW 53201,
              'Required seed payments are missing.',
              1;

    END;


    --------------------------------------------------
    -- 03. GENERATE TRANSACTION NUMBERS
    --------------------------------------------------

    DECLARE @ExpectedTransactions TABLE
    (
        StepNumber INT PRIMARY KEY,
        TransactionNumber NVARCHAR(50) NOT NULL
    );

    INSERT INTO @ExpectedTransactions
    SELECT

        StepNumber,

        CONCAT
        (
            N'TXN-',
            RIGHT
            (
                '0000' + CAST(StepNumber AS VARCHAR(10)),
                4
            )
        )

    FROM @TransactionSeed;


    --------------------------------------------------
    -- 04. EXISTING SEED PROTECTION
    --------------------------------------------------

    DECLARE @ExistingRecords INT;

    SELECT @ExistingRecords = COUNT(*)

    FROM dbo.PaymentTransactions AS PT
        WITH (UPDLOCK, HOLDLOCK)

    INNER JOIN @ExpectedTransactions AS E
        ON PT.TransactionNumber = E.TransactionNumber;


    IF @ExistingRecords > 0
    BEGIN

        IF @ExistingRecords <>
        (
            SELECT COUNT(*)
            FROM @TransactionSeed
        )
        BEGIN

            THROW 53202,
                  'Partial transaction seed detected.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM @TransactionSeed AS S

            INNER JOIN @ExpectedTransactions AS E
                ON S.StepNumber = E.StepNumber

            INNER JOIN dbo.PaymentTransactions AS PT
                ON E.TransactionNumber =
                   PT.TransactionNumber

            INNER JOIN dbo.Payments AS P
                ON PT.PaymentId = P.PaymentId

            WHERE P.PaymentNumber <> S.PaymentNumber

               OR PT.TransactionType <> S.TransactionType

               OR PT.TransactionStatus <> S.TransactionStatus

               OR PT.CurrencyCode <> P.CurrencyCode

               OR PT.Amount <>
                  ROUND
                  (
                      P.PaymentAmount
                      * S.AmountPercentage / 100.0,
                      2
                  )

               OR ISNULL(PT.PreviousPaymentStatus, '') <>
                  S.PreviousPaymentStatus

               OR ISNULL(PT.NewPaymentStatus, '') <>
                  S.NewPaymentStatus
        )
        BEGIN

            THROW 53203,
                  'Existing transaction seed does not match.',
                  1;

        END;

    END

    ELSE
    BEGIN

        --------------------------------------------------
        -- 05. VALIDATE INITIAL PAYMENT STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments AS P
                WITH (UPDLOCK, HOLDLOCK)

            WHERE EXISTS
            (
                SELECT 1
                FROM @TransactionSeed AS S
                WHERE S.PaymentNumber = P.PaymentNumber
            )

            AND
            (
                P.PaymentStatus <> 'PENDING'

                OR P.AuthorizedAmount <> 0

                OR P.CapturedAmount <> 0

                OR P.RefundedAmount <> 0
            )
        )
        BEGIN

            THROW 53204,
                  'Seed payments must be in their initial state.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions AS PT

            INNER JOIN dbo.Payments AS P
                ON PT.PaymentId = P.PaymentId

            INNER JOIN @TransactionSeed AS S
                ON P.PaymentNumber = S.PaymentNumber
        )
        BEGIN

            THROW 53205,
                  'Seed payments already contain transactions.',
                  1;

        END;


        --------------------------------------------------
        -- 06. TRANSACTION PROCESSING VARIABLES
        --------------------------------------------------

        DECLARE @Step INT = 1;

        DECLARE @MaxStep INT =
        (
            SELECT MAX(StepNumber)
            FROM @TransactionSeed
        );

        DECLARE @PaymentNumber NVARCHAR(50);
        DECLARE @PaymentId BIGINT;
        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @TransactionType VARCHAR(20);
        DECLARE @TransactionStatus VARCHAR(20);
        DECLARE @AmountPercentage DECIMAL(5,2);
        DECLARE @Amount DECIMAL(19,2);
        DECLARE @ParentStepNumber INT;
        DECLARE @ParentTransactionId BIGINT;
        DECLARE @PreviousStatus VARCHAR(25);
        DECLARE @NewStatus VARCHAR(25);
        DECLARE @FailureReason NVARCHAR(500);
        DECLARE @CurrencyCode CHAR(3);
        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @CurrentStatus VARCHAR(25);
        DECLARE @PaymentAmount DECIMAL(19,2);
        DECLARE @Now DATETIME2(0);


        DECLARE @CreatedTransactions TABLE
        (
            StepNumber INT PRIMARY KEY,
            PaymentTransactionId BIGINT NOT NULL
        );


        --------------------------------------------------
        -- 07. PROCESS TRANSACTIONS IN SEQUENCE
        --------------------------------------------------

        WHILE @Step <= @MaxStep
        BEGIN

            SELECT

                @PaymentNumber = S.PaymentNumber,
                @TransactionNumber = E.TransactionNumber,
                @TransactionType = S.TransactionType,
                @TransactionStatus = S.TransactionStatus,
                @AmountPercentage = S.AmountPercentage,
                @ParentStepNumber = S.ParentStepNumber,
                @PreviousStatus = S.PreviousPaymentStatus,
                @NewStatus = S.NewPaymentStatus,
                @FailureReason = S.FailureReason

            FROM @TransactionSeed AS S

            INNER JOIN @ExpectedTransactions AS E
                ON S.StepNumber = E.StepNumber

            WHERE S.StepNumber = @Step;


            SELECT

                @PaymentId = P.PaymentId,
                @PaymentAmount = P.PaymentAmount,
                @CurrencyCode = P.CurrencyCode,
                @ProviderName = P.ProviderName,
                @CurrentStatus = P.PaymentStatus

            FROM dbo.Payments AS P
                WITH (UPDLOCK, HOLDLOCK)

            WHERE P.PaymentNumber = @PaymentNumber;


            SET @Now = SYSUTCDATETIME();

            SET @Amount =
                ROUND
                (
                    @PaymentAmount
                    * @AmountPercentage / 100.0,
                    2
                );


            --------------------------------------------------
            -- VALIDATE PAYMENT STATE
            --------------------------------------------------

            IF @CurrentStatus <> @PreviousStatus
            BEGIN

                THROW 53206,
                      'Unexpected payment status transition.',
                      1;

            END;


            IF @Amount <= 0
            BEGIN

                THROW 53207,
                      'Invalid transaction amount.',
                      1;

            END;


            IF @NewStatus = 'PARTIALLY_CAPTURED'
               AND @Amount >= @PaymentAmount
            BEGIN

                THROW 53208,
                      'Partial capture amount is invalid.',
                      1;

            END;


            --------------------------------------------------
            -- RESOLVE PARENT TRANSACTION
            --------------------------------------------------

            SET @ParentTransactionId = NULL;

            IF @ParentStepNumber IS NOT NULL
            BEGIN

                SELECT

                    @ParentTransactionId =
                        PaymentTransactionId

                FROM @CreatedTransactions

                WHERE StepNumber = @ParentStepNumber;


                IF @ParentTransactionId IS NULL
                BEGIN

                    THROW 53209,
                          'Parent transaction was not found.',
                          1;

                END;

            END;


            --------------------------------------------------
            -- INSERT TRANSACTION HISTORY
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
            OUTPUT

                @Step,
                inserted.PaymentTransactionId

            INTO @CreatedTransactions
            (
                StepNumber,
                PaymentTransactionId
            )
            VALUES
            (
                @TransactionNumber,
                @PaymentId,
                @ParentTransactionId,
                @TransactionType,
                @TransactionStatus,
                @CurrencyCode,
                @Amount,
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

                    WHEN @TransactionStatus = 'SUCCESS'
                        THEN N'00'

                    ELSE N'DECLINED'

                END,

                CASE

                    WHEN @TransactionStatus = 'SUCCESS'
                        THEN N'Demo transaction successful.'

                    ELSE N'Demo transaction failed.'

                END,

                @FailureReason,
                @PreviousStatus,
                @NewStatus,
                1,
                N'CommerceDB demonstration transaction.',
                @Now,
                @Now
            );


            SET @InsertedRecords =
                @InsertedRecords + 1;


            --------------------------------------------------
            -- UPDATE PAYMENT FINANCIAL STATE
            --------------------------------------------------

            UPDATE dbo.Payments

            SET

                PaymentStatus = @NewStatus,

                AuthorizedAmount =
                    CASE

                        WHEN @TransactionType = 'AUTHORIZATION'
                         AND @TransactionStatus = 'SUCCESS'

                            THEN @Amount

                        ELSE AuthorizedAmount

                    END,

                CapturedAmount =
                    CASE

                        WHEN @TransactionType IN
                        (
                            'CAPTURE',
                            'SALE'
                        )

                        AND @TransactionStatus = 'SUCCESS'

                            THEN CapturedAmount + @Amount

                        ELSE CapturedAmount

                    END,

                AuthorizedAt =
                    CASE

                        WHEN @TransactionType = 'AUTHORIZATION'
                         AND @TransactionStatus = 'SUCCESS'

                            THEN @Now

                        ELSE AuthorizedAt

                    END,

                CapturedAt =
                    CASE

                        WHEN @TransactionType IN
                        (
                            'CAPTURE',
                            'SALE'
                        )

                        AND @TransactionStatus = 'SUCCESS'

                            THEN @Now

                        ELSE CapturedAt

                    END,

                FailedAt =
                    CASE

                        WHEN @NewStatus = 'FAILED'
                            THEN @Now

                        ELSE FailedAt

                    END,

                FailureReason =
                    CASE

                        WHEN @NewStatus = 'FAILED'
                            THEN @FailureReason

                        ELSE FailureReason

                    END,

                CancelledAt =
                    CASE

                        WHEN @NewStatus = 'CANCELLED'
                            THEN @Now

                        ELSE CancelledAt

                    END,

                CancellationReason =
                    CASE

                        WHEN @NewStatus = 'CANCELLED'

                            THEN N'Authorization voided following order cancellation.'

                        ELSE CancellationReason

                    END,

                UpdatedAt = @Now

            WHERE PaymentId = @PaymentId;


            SET @Step = @Step + 1;

        END;

    END;


    --------------------------------------------------
    -- 08. FINANCIAL RECONCILIATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Payments AS P

        OUTER APPLY
        (
            SELECT

                SUM
                (
                    CASE

                        WHEN PT.TransactionType = 'AUTHORIZATION'
                         AND PT.TransactionStatus = 'SUCCESS'

                            THEN PT.Amount

                        ELSE 0

                    END
                ) AS LedgerAuthorizedAmount,

                SUM
                (
                    CASE

                        WHEN PT.TransactionType IN
                        (
                            'SALE',
                            'CAPTURE'
                        )

                        AND PT.TransactionStatus = 'SUCCESS'

                            THEN PT.Amount

                        ELSE 0

                    END
                ) AS LedgerCapturedAmount,

                SUM
                (
                    CASE

                        WHEN PT.TransactionType = 'REFUND'
                         AND PT.TransactionStatus = 'SUCCESS'

                            THEN PT.Amount

                        ELSE 0

                    END
                ) AS LedgerRefundedAmount

            FROM dbo.PaymentTransactions AS PT

            WHERE PT.PaymentId = P.PaymentId

        ) AS L

        WHERE EXISTS
        (
            SELECT 1

            FROM @TransactionSeed AS S

            WHERE S.PaymentNumber = P.PaymentNumber
        )

        AND
        (
            P.AuthorizedAmount <>
                ISNULL(L.LedgerAuthorizedAmount, 0)

            OR P.CapturedAmount <>
                ISNULL(L.LedgerCapturedAmount, 0)

            OR P.RefundedAmount <>
                ISNULL(L.LedgerRefundedAmount, 0)
        )
    )
    BEGIN

        THROW 53210,
              'Payment transaction reconciliation failed.',
              1;

    END;


    --------------------------------------------------
    -- 09. COMMIT
    --------------------------------------------------

    COMMIT TRANSACTION;


    SELECT

        @InsertedRecords AS InsertedRecords,

        CASE

            WHEN @InsertedRecords = 0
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