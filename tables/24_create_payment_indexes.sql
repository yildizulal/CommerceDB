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

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- INDEXES AND ADDITIONAL CONSTRAINTS
--------------------------------------------------

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. ACTIVE PAYMENT METHODS
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id =
              OBJECT_ID(N'dbo.PaymentMethods')
          AND name =
              N'IX_PaymentMethods_Active_DisplayOrder'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_PaymentMethods_Active_DisplayOrder

        ON dbo.PaymentMethods
        (
            DisplayOrder,
            PaymentMethodId
        )

        INCLUDE
        (
            PaymentMethodCode,
            PaymentMethodName,
            IsOnlinePayment,
            RequiresManualConfirmation,
            SupportsRefund,
            SupportsPartialRefund
        )

        WHERE IsActive = 1;

    END;


    --------------------------------------------------
    -- 02. PAYMENTS BY ORDER AND STATUS
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Payments')
          AND name = N'IX_Payments_Order_Status'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Payments_Order_Status

        ON dbo.Payments
        (
            OrderId,
            PaymentStatus
        )

        INCLUDE
        (
            PaymentNumber,
            PaymentMethodId,
            CurrencyCode,
            PaymentAmount,
            AuthorizedAmount,
            CapturedAmount,
            RefundedAmount,
            NetPaidAmount,
            RemainingCaptureAmount,
            CreatedAt
        );

    END;


    --------------------------------------------------
    -- 03. PAYMENT STATUS REPORTING
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Payments')
          AND name = N'IX_Payments_Status_CreatedAt'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Payments_Status_CreatedAt

        ON dbo.Payments
        (
            PaymentStatus,
            CreatedAt DESC
        )

        INCLUDE
        (
            OrderId,
            PaymentNumber,
            PaymentMethodId,
            CurrencyCode,
            PaymentAmount,
            CapturedAmount,
            RefundedAmount,
            NetPaidAmount
        );

    END;


    --------------------------------------------------
    -- 04. PAYMENT METHOD PERFORMANCE
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Payments')
          AND name = N'IX_Payments_Method_CreatedAt'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Payments_Method_CreatedAt

        ON dbo.Payments
        (
            PaymentMethodId,
            CreatedAt DESC
        )

        INCLUDE
        (
            OrderId,
            PaymentStatus,
            CurrencyCode,
            PaymentAmount,
            CapturedAmount,
            RefundedAmount,
            NetPaidAmount
        );

    END;


    --------------------------------------------------
    -- 05. UNIQUE PROVIDER PAYMENT REFERENCE
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Payments')
          AND name = N'UX_Payments_ProviderReference'
    )
    BEGIN

        CREATE UNIQUE NONCLUSTERED INDEX
            UX_Payments_ProviderReference

        ON dbo.Payments
        (
            ProviderName,
            ProviderPaymentId
        )

        WHERE ProviderName IS NOT NULL
          AND ProviderPaymentId IS NOT NULL;

    END;


    --------------------------------------------------
    -- 06. PAYMENTS BY CREATED USER
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Payments')
          AND name = N'IX_Payments_CreatedByUser'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Payments_CreatedByUser

        ON dbo.Payments
        (
            CreatedByUserId,
            CreatedAt DESC
        )

        INCLUDE
        (
            OrderId,
            PaymentStatus,
            CurrencyCode,
            PaymentAmount
        )

        WHERE CreatedByUserId IS NOT NULL;

    END;


    --------------------------------------------------
    -- 07. PAYMENT TRANSACTION HISTORY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id =
              OBJECT_ID(N'dbo.PaymentTransactions')
          AND name =
              N'IX_PaymentTransactions_Payment_CreatedAt'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_PaymentTransactions_Payment_CreatedAt

        ON dbo.PaymentTransactions
        (
            PaymentId,
            CreatedAt DESC,
            PaymentTransactionId DESC
        )

        INCLUDE
        (
            TransactionNumber,
            TransactionType,
            TransactionStatus,
            CurrencyCode,
            Amount,
            PreviousPaymentStatus,
            NewPaymentStatus,
            ProcessedAt
        );

    END;


    --------------------------------------------------
    -- 08. FINANCIAL TRANSACTION REPORTING
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id =
              OBJECT_ID(N'dbo.PaymentTransactions')
          AND name =
              N'IX_PaymentTransactions_Type_Status_ProcessedAt'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_PaymentTransactions_Type_Status_ProcessedAt

        ON dbo.PaymentTransactions
        (
            TransactionType,
            TransactionStatus,
            ProcessedAt DESC
        )

        INCLUDE
        (
            PaymentId,
            CurrencyCode,
            Amount,
            ProviderName
        );

    END;


    --------------------------------------------------
    -- 09. PARENT TRANSACTION LOOKUP
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id =
              OBJECT_ID(N'dbo.PaymentTransactions')
          AND name =
              N'IX_PaymentTransactions_ParentTransaction'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_PaymentTransactions_ParentTransaction

        ON dbo.PaymentTransactions
        (
            PaymentId,
            ParentTransactionId
        )

        INCLUDE
        (
            TransactionType,
            TransactionStatus,
            CurrencyCode,
            Amount
        )

        WHERE ParentTransactionId IS NOT NULL;

    END;


    --------------------------------------------------
    -- 10. UNIQUE PROVIDER TRANSACTION REFERENCE
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id =
              OBJECT_ID(N'dbo.PaymentTransactions')
          AND name =
              N'UX_PaymentTransactions_ProviderReference'
    )
    BEGIN

        CREATE UNIQUE NONCLUSTERED INDEX
            UX_PaymentTransactions_ProviderReference

        ON dbo.PaymentTransactions
        (
            ProviderName,
            ProviderTransactionId
        )

        WHERE ProviderName IS NOT NULL
          AND ProviderTransactionId IS NOT NULL;

    END;


    --------------------------------------------------
    -- 11. REFUNDS BY PAYMENT
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Refunds')
          AND name = N'IX_Refunds_Payment_Status'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Refunds_Payment_Status

        ON dbo.Refunds
        (
            PaymentId,
            RefundStatus
        )

        INCLUDE
        (
            RefundNumber,
            OriginalTransactionId,
            RefundTransactionId,
            CurrencyCode,
            RefundAmount,
            RefundReasonCode,
            RequestedAt,
            CompletedAt
        );

    END;


    --------------------------------------------------
    -- 12. REFUNDS BY ORIGINAL TRANSACTION
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Refunds')
          AND name = N'IX_Refunds_OriginalTransaction'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Refunds_OriginalTransaction

        ON dbo.Refunds
        (
            PaymentId,
            OriginalTransactionId,
            RefundStatus
        )

        INCLUDE
        (
            RefundAmount,
            CurrencyCode,
            RefundTransactionId
        );

    END;


    --------------------------------------------------
    -- 13. REFUND REQUEST MANAGEMENT
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Refunds')
          AND name = N'IX_Refunds_Status_RequestedAt'
    )
    BEGIN

        CREATE NONCLUSTERED INDEX
            IX_Refunds_Status_RequestedAt

        ON dbo.Refunds
        (
            RefundStatus,
            RequestedAt DESC
        )

        INCLUDE
        (
            PaymentId,
            RefundNumber,
            CurrencyCode,
            RefundAmount,
            RefundReasonCode,
            RequestedByUserId,
            ApprovedAt,
            CompletedAt
        );

    END;


    --------------------------------------------------
    -- 14. UNIQUE REFUND TRANSACTION RELATIONSHIP
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Refunds')
          AND name = N'UX_Refunds_RefundTransaction'
    )
    BEGIN

        CREATE UNIQUE NONCLUSTERED INDEX
            UX_Refunds_RefundTransaction

        ON dbo.Refunds
        (
            RefundTransactionId
        )

        WHERE RefundTransactionId IS NOT NULL;

    END;


    --------------------------------------------------
    -- 15. UNIQUE PROVIDER REFUND REFERENCE
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.Refunds')
          AND name = N'UX_Refunds_ProviderReference'
    )
    BEGIN

        CREATE UNIQUE NONCLUSTERED INDEX
            UX_Refunds_ProviderReference

        ON dbo.Refunds
        (
            ProviderName,
            ProviderRefundId
        )

        WHERE ProviderName IS NOT NULL
          AND ProviderRefundId IS NOT NULL;

    END;


    --------------------------------------------------
    -- COMMIT
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Payment indexes created successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO

