USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- REFUNDS TABLE
--------------------------------------------------

IF OBJECT_ID(N'dbo.Refunds', N'U') IS NULL
BEGIN

    CREATE TABLE dbo.Refunds
    (
        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        RefundId BIGINT IDENTITY(1,1) NOT NULL,

        RefundNumber NVARCHAR(50) NOT NULL,

        --------------------------------------------------
        -- RELATIONSHIPS
        --------------------------------------------------

        PaymentId BIGINT NOT NULL,

        OriginalTransactionId BIGINT NOT NULL,

        RefundTransactionId BIGINT NULL,

        --------------------------------------------------
        -- REFUND INFORMATION
        --------------------------------------------------

        RefundStatus VARCHAR(20) NOT NULL

            CONSTRAINT DF_Refunds_Status
            DEFAULT ('PENDING'),

        CurrencyCode CHAR(3) NOT NULL

            CONSTRAINT DF_Refunds_Currency
            DEFAULT ('TRY'),

        RefundAmount DECIMAL(19,2) NOT NULL,

        RefundReasonCode VARCHAR(30) NOT NULL,

        RefundReason NVARCHAR(500) NOT NULL,

        --------------------------------------------------
        -- USER INFORMATION
        --------------------------------------------------

        RequestedByUserId INT NULL,

        ApprovedByUserId INT NULL,

        ProcessedByUserId INT NULL,

        RejectedByUserId INT NULL,

        CancelledByUserId INT NULL,

        --------------------------------------------------
        -- REFUND PROVIDER INFORMATION
        --------------------------------------------------

        ProviderName NVARCHAR(100) NULL,

        ProviderRefundId NVARCHAR(150) NULL,

        --------------------------------------------------
        -- ADDITIONAL INFORMATION
        --------------------------------------------------

        FailureReason NVARCHAR(500) NULL,

        RejectionReason NVARCHAR(500) NULL,

        CancellationReason NVARCHAR(500) NULL,

        Notes NVARCHAR(1000) NULL,

        --------------------------------------------------
        -- REFUND LIFECYCLE TIMESTAMPS
        --------------------------------------------------

        RequestedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_Refunds_RequestedAt
            DEFAULT (SYSUTCDATETIME()),

        ApprovedAt DATETIME2(0) NULL,

        ProcessingAt DATETIME2(0) NULL,

        CompletedAt DATETIME2(0) NULL,

        FailedAt DATETIME2(0) NULL,

        RejectedAt DATETIME2(0) NULL,

        CancelledAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- AUDIT INFORMATION
        --------------------------------------------------

        CreatedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_Refunds_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        CONSTRAINT PK_Refunds

            PRIMARY KEY CLUSTERED
            (
                RefundId
            ),

        --------------------------------------------------
        -- UNIQUE CONSTRAINT
        --------------------------------------------------

        CONSTRAINT UQ_Refunds_RefundNumber

            UNIQUE
            (
                RefundNumber
            ),

        --------------------------------------------------
        -- FOREIGN KEY CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT FK_Refunds_Payments

            FOREIGN KEY (PaymentId)

            REFERENCES dbo.Payments(PaymentId),

        CONSTRAINT FK_Refunds_OriginalTransaction

            FOREIGN KEY
            (
                PaymentId,
                OriginalTransactionId
            )

            REFERENCES dbo.PaymentTransactions
            (
                PaymentId,
                PaymentTransactionId
            ),

        CONSTRAINT FK_Refunds_RefundTransaction

            FOREIGN KEY
            (
                PaymentId,
                RefundTransactionId
            )

            REFERENCES dbo.PaymentTransactions
            (
                PaymentId,
                PaymentTransactionId
            ),

        CONSTRAINT FK_Refunds_RequestedByUser

            FOREIGN KEY (RequestedByUserId)

            REFERENCES dbo.Users(UserId),

        CONSTRAINT FK_Refunds_ApprovedByUser

            FOREIGN KEY (ApprovedByUserId)

            REFERENCES dbo.Users(UserId),

        CONSTRAINT FK_Refunds_ProcessedByUser

            FOREIGN KEY (ProcessedByUserId)

            REFERENCES dbo.Users(UserId),

        CONSTRAINT FK_Refunds_RejectedByUser

            FOREIGN KEY (RejectedByUserId)

            REFERENCES dbo.Users(UserId),

        CONSTRAINT FK_Refunds_CancelledByUser

            FOREIGN KEY (CancelledByUserId)

            REFERENCES dbo.Users(UserId),

        --------------------------------------------------
        -- REFUND NUMBER VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Number

            CHECK
            (
                LEN(TRIM(RefundNumber)) > 0
            ),

        --------------------------------------------------
        -- REFUND STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Status

            CHECK
            (
                RefundStatus
                COLLATE Latin1_General_100_BIN2

                IN
                (
                    'PENDING',
                    'APPROVED',
                    'PROCESSING',
                    'COMPLETED',
                    'FAILED',
                    'REJECTED',
                    'CANCELLED'
                )
            ),

        --------------------------------------------------
        -- CURRENCY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Currency

            CHECK
            (
                CurrencyCode
                COLLATE Latin1_General_100_BIN2

                IN ('TRY', 'USD', 'EUR')
            ),

        --------------------------------------------------
        -- REFUND AMOUNT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Amount

            CHECK
            (
                RefundAmount > 0
            ),

        --------------------------------------------------
        -- REFUND REASON CODE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_ReasonCode

            CHECK
            (
                RefundReasonCode
                COLLATE Latin1_General_100_BIN2

                IN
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
            ),

        --------------------------------------------------
        -- REFUND REASON VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Reason

            CHECK
            (
                LEN(TRIM(RefundReason)) > 0
            ),

        --------------------------------------------------
        -- TRANSACTION RELATIONSHIP VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_TransactionRelationship

            CHECK
            (
                RefundTransactionId IS NULL

                OR RefundTransactionId >
                   OriginalTransactionId
            ),

        --------------------------------------------------
        -- PROVIDER INFORMATION VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_Refunds_ProviderInformation

            CHECK
            (
                (
                    ProviderName IS NULL

                    OR LEN(TRIM(ProviderName)) > 0
                )

                AND

                (
                    ProviderRefundId IS NULL

                    OR
                    (
                        ProviderName IS NOT NULL

                        AND LEN(TRIM(ProviderRefundId)) > 0
                    )
                )
            ),

        --------------------------------------------------
        -- APPROVAL CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Approval

            CHECK
            (
                (
                    ApprovedAt IS NULL

                    AND ApprovedByUserId IS NULL
                )

                OR

                (
                    ApprovedAt IS NOT NULL

                    AND ApprovedByUserId IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- PROCESSING CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Processing

            CHECK
            (
                (
                    ProcessingAt IS NULL

                    AND ProcessedByUserId IS NULL
                )

                OR

                (
                    ProcessingAt IS NOT NULL

                    AND ApprovedAt IS NOT NULL
                )
            ),

        --------------------------------------------------
        -- FAILURE CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Failure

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
        -- REJECTION CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Rejection

            CHECK
            (
                (
                    RejectedAt IS NULL

                    AND RejectedByUserId IS NULL

                    AND RejectionReason IS NULL
                )

                OR

                (
                    RejectedAt IS NOT NULL

                    AND RejectedByUserId IS NOT NULL

                    AND RejectionReason IS NOT NULL

                    AND LEN(TRIM(RejectionReason)) > 0
                )
            ),

        --------------------------------------------------
        -- CANCELLATION CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Cancellation

            CHECK
            (
                (
                    CancelledAt IS NULL

                    AND CancelledByUserId IS NULL

                    AND CancellationReason IS NULL
                )

                OR

                (
                    CancelledAt IS NOT NULL

                    AND CancelledByUserId IS NOT NULL

                    AND CancellationReason IS NOT NULL

                    AND LEN(TRIM(CancellationReason)) > 0
                )
            ),

        --------------------------------------------------
        -- STATUS AND LIFECYCLE CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_StatusConsistency

            CHECK
            (
                --------------------------------------------------
                -- PENDING
                --------------------------------------------------

                (
                    RefundStatus = 'PENDING'

                    AND ApprovedAt IS NULL
                    AND ProcessingAt IS NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NULL
                )

                OR

                --------------------------------------------------
                -- APPROVED
                --------------------------------------------------

                (
                    RefundStatus = 'APPROVED'

                    AND ApprovedAt IS NOT NULL
                    AND ProcessingAt IS NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NULL
                )

                OR

                --------------------------------------------------
                -- PROCESSING
                --------------------------------------------------

                (
                    RefundStatus = 'PROCESSING'

                    AND ApprovedAt IS NOT NULL
                    AND ProcessingAt IS NOT NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NOT NULL
                )

                OR

                --------------------------------------------------
                -- COMPLETED
                --------------------------------------------------

                (
                    RefundStatus = 'COMPLETED'

                    AND ApprovedAt IS NOT NULL
                    AND ProcessingAt IS NOT NULL
                    AND CompletedAt IS NOT NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NOT NULL
                )

                OR

                --------------------------------------------------
                -- FAILED
                --------------------------------------------------

                (
                    RefundStatus = 'FAILED'

                    AND ApprovedAt IS NOT NULL
                    AND ProcessingAt IS NOT NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NOT NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NOT NULL
                )

                OR

                --------------------------------------------------
                -- REJECTED
                --------------------------------------------------

                (
                    RefundStatus = 'REJECTED'

                    AND ApprovedAt IS NULL
                    AND ProcessingAt IS NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NOT NULL
                    AND CancelledAt IS NULL
                    AND RefundTransactionId IS NULL
                )

                OR

                --------------------------------------------------
                -- CANCELLED
                --------------------------------------------------

                (
                    RefundStatus = 'CANCELLED'

                    AND ProcessingAt IS NULL
                    AND CompletedAt IS NULL
                    AND FailedAt IS NULL
                    AND RejectedAt IS NULL
                    AND CancelledAt IS NOT NULL
                    AND RefundTransactionId IS NULL
                )
            ),

        --------------------------------------------------
        -- TIMESTAMP CHRONOLOGY
        --------------------------------------------------

        CONSTRAINT CK_Refunds_Timestamps

            CHECK
            (
                RequestedAt >= CreatedAt

                AND

                (
                    ApprovedAt IS NULL

                    OR ApprovedAt >= RequestedAt
                )

                AND

                (
                    ProcessingAt IS NULL

                    OR
                    (
                        ApprovedAt IS NOT NULL

                        AND ProcessingAt >= ApprovedAt
                    )
                )

                AND

                (
                    CompletedAt IS NULL

                    OR
                    (
                        ProcessingAt IS NOT NULL

                        AND CompletedAt >= ProcessingAt
                    )
                )

                AND

                (
                    FailedAt IS NULL

                    OR
                    (
                        ProcessingAt IS NOT NULL

                        AND FailedAt >= ProcessingAt
                    )
                )

                AND

                (
                    RejectedAt IS NULL

                    OR RejectedAt >= RequestedAt
                )

                AND

                (
                    CancelledAt IS NULL

                    OR
                    (
                        CancelledAt >= RequestedAt

                        AND
                        (
                            ApprovedAt IS NULL

                            OR CancelledAt >= ApprovedAt
                        )
                    )
                )

                AND

                (
                    UpdatedAt IS NULL

                    OR UpdatedAt >= CreatedAt
                )
            )
    );

    PRINT 'Refunds table created successfully.';

END

ELSE
BEGIN

    PRINT 'Refunds table already exists.';

END;

GO