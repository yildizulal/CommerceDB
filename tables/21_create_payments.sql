USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- PAYMENTS TABLE
--------------------------------------------------

IF OBJECT_ID(N'dbo.Payments', N'U') IS NULL
BEGIN

    CREATE TABLE dbo.Payments
    (
        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        PaymentId BIGINT IDENTITY(1,1) NOT NULL,

        PaymentNumber NVARCHAR(50) NOT NULL,

        --------------------------------------------------
        -- RELATIONSHIPS
        --------------------------------------------------

        OrderId BIGINT NOT NULL,

        PaymentMethodId INT NOT NULL,

        --------------------------------------------------
        -- PAYMENT STATUS
        --------------------------------------------------

        PaymentStatus VARCHAR(25) NOT NULL

            CONSTRAINT DF_Payments_Status
            DEFAULT ('PENDING'),

        CurrencyCode CHAR(3) NOT NULL

            CONSTRAINT DF_Payments_CurrencyCode
            DEFAULT ('TRY'),

        --------------------------------------------------
        -- PAYMENT AMOUNTS
        --------------------------------------------------

        PaymentAmount DECIMAL(19,2) NOT NULL,

        AuthorizedAmount DECIMAL(19,2) NOT NULL

            CONSTRAINT DF_Payments_AuthorizedAmount
            DEFAULT (0),

        CapturedAmount DECIMAL(19,2) NOT NULL

            CONSTRAINT DF_Payments_CapturedAmount
            DEFAULT (0),

        RefundedAmount DECIMAL(19,2) NOT NULL

            CONSTRAINT DF_Payments_RefundedAmount
            DEFAULT (0),

        --------------------------------------------------
        -- COMPUTED FINANCIAL COLUMNS
        --------------------------------------------------

        NetPaidAmount AS
        (
            CAST
            (
                CapturedAmount - RefundedAmount
                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        RemainingCaptureAmount AS
        (
            CAST
            (
                CASE

                    WHEN PaymentStatus IN
                    (
                        'FAILED',
                        'CANCELLED',
                        'PARTIALLY_REFUNDED',
                        'REFUNDED'
                    )
                        THEN 0

                    ELSE PaymentAmount - CapturedAmount

                END

                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        --------------------------------------------------
        -- PAYMENT PROVIDER INFORMATION
        --------------------------------------------------

        ProviderName NVARCHAR(100) NULL,

        ProviderPaymentId NVARCHAR(150) NULL,

        --------------------------------------------------
        -- PAYMENT DETAILS
        --------------------------------------------------

        FailureReason NVARCHAR(500) NULL,

        CancellationReason NVARCHAR(500) NULL,

        Notes NVARCHAR(1000) NULL,

        CreatedByUserId INT NULL,

        --------------------------------------------------
        -- PAYMENT LIFECYCLE TIMESTAMPS
        --------------------------------------------------

        AuthorizedAt DATETIME2(0) NULL,

        CapturedAt DATETIME2(0) NULL,

        FailedAt DATETIME2(0) NULL,

        CancelledAt DATETIME2(0) NULL,

        LastRefundedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- AUDIT INFORMATION
        --------------------------------------------------

        CreatedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_Payments_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- PRIMARY KEY CONSTRAINT
        --------------------------------------------------

        CONSTRAINT PK_Payments

            PRIMARY KEY CLUSTERED
            (
                PaymentId
            ),

        --------------------------------------------------
        -- UNIQUE CONSTRAINT
        --------------------------------------------------

        CONSTRAINT UQ_Payments_PaymentNumber

            UNIQUE
            (
                PaymentNumber
            ),

        --------------------------------------------------
        -- FOREIGN KEY CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT FK_Payments_Orders

            FOREIGN KEY (OrderId)

            REFERENCES dbo.Orders(OrderId),

        CONSTRAINT FK_Payments_PaymentMethods

            FOREIGN KEY (PaymentMethodId)

            REFERENCES dbo.PaymentMethods(PaymentMethodId),

        CONSTRAINT FK_Payments_CreatedByUser

            FOREIGN KEY (CreatedByUserId)

            REFERENCES dbo.Users(UserId),

        --------------------------------------------------
        -- PAYMENT NUMBER VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Payments_PaymentNumber

            CHECK
            (
                LEN(TRIM(PaymentNumber)) > 0
            ),

        --------------------------------------------------
        -- PAYMENT STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Payments_Status

            CHECK
            (
                PaymentStatus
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
        -- CURRENCY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Payments_CurrencyCode

            CHECK
            (
                CurrencyCode
                COLLATE Latin1_General_100_BIN2

                IN ('TRY', 'USD', 'EUR')
            ),

        --------------------------------------------------
        -- PAYMENT AMOUNT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Payments_Amounts

            CHECK
            (
                PaymentAmount > 0

                AND AuthorizedAmount >= 0

                AND AuthorizedAmount <= PaymentAmount

                AND CapturedAmount >= 0

                AND CapturedAmount <= PaymentAmount

                AND RefundedAmount >= 0

                AND RefundedAmount <= CapturedAmount

                AND
                (
                    AuthorizedAmount = 0

                    OR CapturedAmount <= AuthorizedAmount
                )
            ),

        --------------------------------------------------
        -- PROVIDER INFORMATION VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Payments_ProviderInformation

            CHECK
            (
                (
                    ProviderName IS NULL

                    OR LEN(TRIM(ProviderName)) > 0
                )

                AND

                (
                    ProviderPaymentId IS NULL

                    OR
                    (
                        ProviderName IS NOT NULL

                        AND LEN(TRIM(ProviderPaymentId)) > 0
                    )
                )
            ),

        --------------------------------------------------
        -- AUTHORIZATION CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Authorization

            CHECK
            (
                (
                    AuthorizedAmount = 0

                    AND AuthorizedAt IS NULL
                )

                OR

                (
                    AuthorizedAmount > 0

                    AND AuthorizedAt IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- CAPTURE CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Capture

            CHECK
            (
                (
                    CapturedAmount = 0

                    AND CapturedAt IS NULL
                )

                OR

                (
                    CapturedAmount > 0

                    AND CapturedAt IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- REFUND CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Refund

            CHECK
            (
                (
                    RefundedAmount = 0

                    AND LastRefundedAt IS NULL
                )

                OR

                (
                    RefundedAmount > 0

                    AND LastRefundedAt IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- FAILURE CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Failure

            CHECK
            (
                (
                    FailedAt IS NULL

                    AND FailureReason IS NULL
                )

                OR

                (
                    FailedAt IS NOT NULL

                    AND FailureReason IS NOT NULL

                    AND LEN(TRIM(FailureReason)) > 0
                )
            ),

        --------------------------------------------------
        -- CANCELLATION CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Cancellation

            CHECK
            (
                (
                    CancelledAt IS NULL

                    AND CancellationReason IS NULL
                )

                OR

                (
                    CancelledAt IS NOT NULL

                    AND CancellationReason IS NOT NULL

                    AND LEN(TRIM(CancellationReason)) > 0
                )
            ),

        --------------------------------------------------
        -- PAYMENT STATUS AND AMOUNT CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_StatusAmounts

            CHECK
            (
                (
                    PaymentStatus = 'PENDING'

                    AND AuthorizedAmount = 0

                    AND CapturedAmount = 0

                    AND RefundedAmount = 0
                )

                OR

                (
                    PaymentStatus = 'AUTHORIZED'

                    AND AuthorizedAmount > 0

                    AND CapturedAmount = 0

                    AND RefundedAmount = 0
                )

                OR

                (
                    PaymentStatus = 'PARTIALLY_CAPTURED'

                    AND CapturedAmount > 0

                    AND CapturedAmount < PaymentAmount

                    AND RefundedAmount = 0
                )

                OR

                (
                    PaymentStatus = 'CAPTURED'

                    AND CapturedAmount = PaymentAmount

                    AND RefundedAmount = 0
                )

                OR

                (
                    PaymentStatus IN
                    (
                        'FAILED',
                        'CANCELLED'
                    )

                    AND CapturedAmount = 0

                    AND RefundedAmount = 0
                )

                OR

                (
                    PaymentStatus = 'PARTIALLY_REFUNDED'

                    AND CapturedAmount > 0

                    AND RefundedAmount > 0

                    AND RefundedAmount < CapturedAmount
                )

                OR

                (
                    PaymentStatus = 'REFUNDED'

                    AND CapturedAmount > 0

                    AND RefundedAmount = CapturedAmount
                )
            ),

        --------------------------------------------------
        -- PAYMENT STATUS AND TIMESTAMP CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Payments_StatusTimestamps

            CHECK
            (
                (
                    PaymentStatus = 'FAILED'

                    AND FailedAt IS NOT NULL

                    AND CancelledAt IS NULL
                )

                OR

                (
                    PaymentStatus = 'CANCELLED'

                    AND CancelledAt IS NOT NULL

                    AND FailedAt IS NULL
                )

                OR

                (
                    PaymentStatus NOT IN
                    (
                        'FAILED',
                        'CANCELLED'
                    )

                    AND FailedAt IS NULL

                    AND CancelledAt IS NULL
                )
            ),

        --------------------------------------------------
        -- TIMESTAMP CHRONOLOGY
        --------------------------------------------------

        CONSTRAINT CK_Payments_Timestamps

            CHECK
            (
                (
                    AuthorizedAt IS NULL

                    OR AuthorizedAt >= CreatedAt
                )

                AND

                (
                    CapturedAt IS NULL

                    OR
                    (
                        CapturedAt >= CreatedAt

                        AND
                        (
                            AuthorizedAt IS NULL

                            OR CapturedAt >= AuthorizedAt
                        )
                    )
                )

                AND

                (
                    FailedAt IS NULL

                    OR
                    (
                        FailedAt >= CreatedAt

                        AND
                        (
                            AuthorizedAt IS NULL

                            OR FailedAt >= AuthorizedAt
                        )
                    )
                )

                AND

                (
                    CancelledAt IS NULL

                    OR
                    (
                        CancelledAt >= CreatedAt

                        AND
                        (
                            AuthorizedAt IS NULL

                            OR CancelledAt >= AuthorizedAt
                        )
                    )
                )

                AND

                (
                    LastRefundedAt IS NULL

                    OR
                    (
                        CapturedAt IS NOT NULL

                        AND LastRefundedAt >= CapturedAt
                    )
                )

                AND

                (
                    UpdatedAt IS NULL

                    OR UpdatedAt >= CreatedAt
                )
            )
    );

    PRINT 'Payments table created successfully.';

END

ELSE
BEGIN

    PRINT 'Payments table already exists.';

END;

GO