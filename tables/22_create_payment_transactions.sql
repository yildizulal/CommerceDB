USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- PAYMENT TRANSACTIONS TABLE
--------------------------------------------------

IF OBJECT_ID(N'dbo.PaymentTransactions', N'U') IS NULL
BEGIN

    CREATE TABLE dbo.PaymentTransactions
    (
        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        PaymentTransactionId BIGINT IDENTITY(1,1) NOT NULL,

        TransactionNumber NVARCHAR(50) NOT NULL,

        --------------------------------------------------
        -- RELATIONSHIPS
        --------------------------------------------------

        PaymentId BIGINT NOT NULL,

        ParentTransactionId BIGINT NULL,

        --------------------------------------------------
        -- TRANSACTION INFORMATION
        --------------------------------------------------

        TransactionType VARCHAR(20) NOT NULL,

        TransactionStatus VARCHAR(20) NOT NULL

            CONSTRAINT DF_PaymentTransactions_Status
            DEFAULT ('PENDING'),

        CurrencyCode CHAR(3) NOT NULL

            CONSTRAINT DF_PaymentTransactions_Currency
            DEFAULT ('TRY'),

        Amount DECIMAL(19,2) NOT NULL,

        --------------------------------------------------
        -- PAYMENT PROVIDER INFORMATION
        --------------------------------------------------

        ProviderName NVARCHAR(100) NULL,

        ProviderTransactionId NVARCHAR(150) NULL,

        --------------------------------------------------
        -- IDEMPOTENCY PROTECTION
        --------------------------------------------------

        IdempotencyKey VARCHAR(100)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        --------------------------------------------------
        -- TRANSACTION RESPONSE INFORMATION
        --------------------------------------------------

        ResponseCode NVARCHAR(50) NULL,

        ResponseMessage NVARCHAR(500) NULL,

        FailureReason NVARCHAR(500) NULL,

        CancellationReason NVARCHAR(500) NULL,

        --------------------------------------------------
        -- PAYMENT STATUS SNAPSHOTS
        --------------------------------------------------

        PreviousPaymentStatus VARCHAR(25) NULL,

        NewPaymentStatus VARCHAR(25) NULL,

        --------------------------------------------------
        -- ACTOR INFORMATION
        --------------------------------------------------

        ProcessedByUserId INT NULL,

        Notes NVARCHAR(1000) NULL,

        --------------------------------------------------
        -- TIMESTAMPS
        --------------------------------------------------

        ProcessedAt DATETIME2(0) NULL,

        CreatedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_PaymentTransactions_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        CONSTRAINT PK_PaymentTransactions

            PRIMARY KEY CLUSTERED
            (
                PaymentTransactionId
            ),

        --------------------------------------------------
        -- UNIQUE CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT UQ_PaymentTransactions_Number

            UNIQUE
            (
                TransactionNumber
            ),

        CONSTRAINT UQ_PaymentTransactions_IdempotencyKey

            UNIQUE
            (
                IdempotencyKey
            ),

        CONSTRAINT UQ_PaymentTransactions_Payment_Transaction

            UNIQUE
            (
                PaymentId,
                PaymentTransactionId
            ),

        --------------------------------------------------
        -- FOREIGN KEY CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT FK_PaymentTransactions_Payments

            FOREIGN KEY (PaymentId)

            REFERENCES dbo.Payments(PaymentId),

        CONSTRAINT FK_PaymentTransactions_ParentTransaction

            FOREIGN KEY
            (
                PaymentId,
                ParentTransactionId
            )

            REFERENCES dbo.PaymentTransactions
            (
                PaymentId,
                PaymentTransactionId
            ),

        CONSTRAINT FK_PaymentTransactions_ProcessedByUser

            FOREIGN KEY (ProcessedByUserId)

            REFERENCES dbo.Users(UserId),

        --------------------------------------------------
        -- TRANSACTION NUMBER VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Number

            CHECK
            (
                LEN(TRIM(TransactionNumber)) > 0
            ),

        --------------------------------------------------
        -- TRANSACTION TYPE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Type

            CHECK
            (
                TransactionType
                COLLATE Latin1_General_100_BIN2

                IN
                (
                    'AUTHORIZATION',
                    'CAPTURE',
                    'SALE',
                    'VOID',
                    'REFUND'
                )
            ),

        --------------------------------------------------
        -- TRANSACTION STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Status

            CHECK
            (
                TransactionStatus
                COLLATE Latin1_General_100_BIN2

                IN
                (
                    'PENDING',
                    'PROCESSING',
                    'SUCCESS',
                    'FAILED',
                    'CANCELLED'
                )
            ),

        --------------------------------------------------
        -- CURRENCY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Currency

            CHECK
            (
                CurrencyCode
                COLLATE Latin1_General_100_BIN2

                IN ('TRY', 'USD', 'EUR')
            ),

        --------------------------------------------------
        -- TRANSACTION AMOUNT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Amount

            CHECK
            (
                Amount > 0
            ),

        --------------------------------------------------
        -- IDEMPOTENCY KEY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_IdempotencyKey

            CHECK
            (
                LEN(TRIM(IdempotencyKey)) > 0

                AND IdempotencyKey
                    NOT LIKE '%[^A-Za-z0-9_-]%'

                AND DATALENGTH(IdempotencyKey)
                    = LEN(IdempotencyKey)
            ),

        --------------------------------------------------
        -- PROVIDER INFORMATION VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Provider

            CHECK
            (
                (
                    ProviderName IS NULL

                    OR LEN(TRIM(ProviderName)) > 0
                )

                AND

                (
                    ProviderTransactionId IS NULL

                    OR
                    (
                        ProviderName IS NOT NULL

                        AND LEN(TRIM(ProviderTransactionId)) > 0
                    )
                )
            ),

        --------------------------------------------------
        -- PARENT TRANSACTION VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Parent

            CHECK
            (
                (
                    TransactionType IN
                    (
                        'AUTHORIZATION',
                        'SALE'
                    )

                    AND ParentTransactionId IS NULL
                )

                OR

                (
                    TransactionType IN
                    (
                        'CAPTURE',
                        'VOID',
                        'REFUND'
                    )

                    AND ParentTransactionId IS NOT NULL

                    AND ParentTransactionId
                        < PaymentTransactionId
                )
            ),

        --------------------------------------------------
        -- PREVIOUS PAYMENT STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_PreviousStatus

            CHECK
            (
                PreviousPaymentStatus IS NULL

                OR PreviousPaymentStatus
                   COLLATE Latin1_General_100_BIN2

                   IN
                   (
                       'PENDING',
                       'AUTHORIZED',
                       'PARTIALLY_CAPTURED',
                       'CAPTURED',
                       'FAILED',
                       'CANCELLED',
                       'PARTIALLY_REFUNDED',
                       'REFUNDED'
                   )
            ),

        --------------------------------------------------
        -- NEW PAYMENT STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_NewStatus

            CHECK
            (
                NewPaymentStatus IS NULL

                OR NewPaymentStatus
                   COLLATE Latin1_General_100_BIN2

                   IN
                   (
                       'PENDING',
                       'AUTHORIZED',
                       'PARTIALLY_CAPTURED',
                       'CAPTURED',
                       'FAILED',
                       'CANCELLED',
                       'PARTIALLY_REFUNDED',
                       'REFUNDED'
                   )
            ),

        --------------------------------------------------
        -- PAYMENT STATUS SNAPSHOT CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_StatusSnapshots

            CHECK
            (
                (
                    TransactionStatus IN
                    (
                        'PENDING',
                        'PROCESSING'
                    )

                    AND NewPaymentStatus IS NULL
                )

                OR

                (
                    TransactionStatus IN
                    (
                        'SUCCESS',
                        'FAILED',
                        'CANCELLED'
                    )

                    AND PreviousPaymentStatus IS NOT NULL

                    AND NewPaymentStatus IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- FAILURE REASON CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Failure

            CHECK
            (
                (
                    TransactionStatus = 'FAILED'

                    AND FailureReason IS NOT NULL

                    AND LEN(TRIM(FailureReason)) > 0
                )

                OR

                (
                    TransactionStatus <> 'FAILED'

                    AND FailureReason IS NULL
                )
            ),

        --------------------------------------------------
        -- CANCELLATION REASON CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Cancellation

            CHECK
            (
                (
                    TransactionStatus = 'CANCELLED'

                    AND CancellationReason IS NOT NULL

                    AND LEN(TRIM(CancellationReason)) > 0
                )

                OR

                (
                    TransactionStatus <> 'CANCELLED'

                    AND CancellationReason IS NULL
                )
            ),

        --------------------------------------------------
        -- PROCESSING TIMESTAMP CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_ProcessedAt

            CHECK
            (
                (
                    TransactionStatus IN
                    (
                        'PENDING',
                        'PROCESSING'
                    )

                    AND ProcessedAt IS NULL
                )

                OR

                (
                    TransactionStatus IN
                    (
                        'SUCCESS',
                        'FAILED',
                        'CANCELLED'
                    )

                    AND ProcessedAt IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- TIMESTAMP CHRONOLOGY
        --------------------------------------------------

        CONSTRAINT CK_PaymentTransactions_Timestamps

            CHECK
            (
                (
                    ProcessedAt IS NULL

                    OR ProcessedAt >= CreatedAt
                )

                AND

                (
                    UpdatedAt IS NULL

                    OR
                    (
                        UpdatedAt >= CreatedAt

                        AND
                        (
                            ProcessedAt IS NULL

                            OR UpdatedAt >= ProcessedAt
                        )
                    )
                )
            )
    );

    PRINT 'PaymentTransactions table created successfully.';

END

ELSE
BEGIN

    PRINT 'PaymentTransactions table already exists.';

END;

GO