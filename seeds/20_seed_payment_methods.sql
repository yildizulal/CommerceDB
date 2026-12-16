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
-- PAYMENT METHODS SEED DATA
--------------------------------------------------

DECLARE @InsertedRecords INT = 0;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. SEED DATA DEFINITION
    --------------------------------------------------

    DECLARE @PaymentMethodSeed TABLE
    (
        PaymentMethodCode VARCHAR(30) PRIMARY KEY,
        PaymentMethodName NVARCHAR(100) NOT NULL,
        Description NVARCHAR(500) NOT NULL,
        IsOnlinePayment BIT NOT NULL,
        RequiresManualConfirmation BIT NOT NULL,
        SupportsRefund BIT NOT NULL,
        SupportsPartialRefund BIT NOT NULL,
        IsActive BIT NOT NULL,
        DisplayOrder INT NOT NULL
    );

    INSERT INTO @PaymentMethodSeed
    (
        PaymentMethodCode,
        PaymentMethodName,
        Description,
        IsOnlinePayment,
        RequiresManualConfirmation,
        SupportsRefund,
        SupportsPartialRefund,
        IsActive,
        DisplayOrder
    )
    VALUES

    --------------------------------------------------
    -- CREDIT CARD
    --------------------------------------------------

    (
        'CREDIT_CARD',
        N'Credit Card',
        N'Credit card payments supporting authorization,
          capture and full or partial refunds.',
        1,
        0,
        1,
        1,
        1,
        1
    ),

    --------------------------------------------------
    -- DEBIT CARD
    --------------------------------------------------

    (
        'DEBIT_CARD',
        N'Debit Card',
        N'Debit card payments supporting direct
          collection and refunds.',
        1,
        0,
        1,
        1,
        1,
        2
    ),

    --------------------------------------------------
    -- BANK TRANSFER
    --------------------------------------------------

    (
        'BANK_TRANSFER',
        N'Bank Transfer',
        N'Bank transfer payments requiring manual
          payment confirmation.',
        0,
        1,
        1,
        1,
        1,
        3
    ),

    --------------------------------------------------
    -- CASH ON DELIVERY
    --------------------------------------------------

    (
        'CASH_ON_DELIVERY',
        N'Cash on Delivery',
        N'Payments collected upon order delivery
          and confirmed manually.',
        0,
        1,
        1,
        0,
        1,
        4
    ),

    --------------------------------------------------
    -- DIGITAL WALLET
    --------------------------------------------------

    (
        'DIGITAL_WALLET',
        N'Digital Wallet',
        N'Online payments through supported
          digital wallet providers.',
        1,
        0,
        1,
        1,
        1,
        5
    ),

    --------------------------------------------------
    -- STORE CREDIT
    --------------------------------------------------

    (
        'STORE_CREDIT',
        N'Store Credit',
        N'Payments using internal customer credit.
          Reserved for future implementation.',
        0,
        0,
        1,
        1,
        0,
        6
    );


    --------------------------------------------------
    -- 02. INSERT PAYMENT METHODS
    --------------------------------------------------

    INSERT INTO dbo.PaymentMethods
    (
        PaymentMethodCode,
        PaymentMethodName,
        Description,
        IsOnlinePayment,
        RequiresManualConfirmation,
        SupportsRefund,
        SupportsPartialRefund,
        IsActive,
        DisplayOrder
    )
    SELECT

        S.PaymentMethodCode,
        S.PaymentMethodName,
        S.Description,
        S.IsOnlinePayment,
        S.RequiresManualConfirmation,
        S.SupportsRefund,
        S.SupportsPartialRefund,
        S.IsActive,
        S.DisplayOrder

    FROM @PaymentMethodSeed AS S

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.PaymentMethods AS PM
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PM.PaymentMethodCode =
              S.PaymentMethodCode
    );

    SET @InsertedRecords = @@ROWCOUNT;


    --------------------------------------------------
    -- 03. SEED VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @PaymentMethodSeed AS S

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.PaymentMethods AS PM

            WHERE PM.PaymentMethodCode =
                  S.PaymentMethodCode
        )
    )
    BEGIN

        THROW 53001,
              'Required payment methods are missing.',
              1;

    END;


    --------------------------------------------------
    -- 04. COMMIT
    --------------------------------------------------

    COMMIT TRANSACTION;


    --------------------------------------------------
    -- 05. SEED EXECUTION RESULT
    --------------------------------------------------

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


--------------------------------------------------
-- 06. PAYMENT METHODS OVERVIEW
--------------------------------------------------

SELECT

    PaymentMethodId,
    PaymentMethodCode,
    PaymentMethodName,
    IsOnlinePayment,
    RequiresManualConfirmation,
    SupportsRefund,
    SupportsPartialRefund,
    IsActive,
    DisplayOrder,
    CreatedAt

FROM dbo.PaymentMethods

ORDER BY

    DisplayOrder,
    PaymentMethodId;


--------------------------------------------------
-- 07. PAYMENT METHODS SUMMARY
--------------------------------------------------

SELECT

    COUNT(*) AS TotalPaymentMethods,

    SUM
    (
        CAST(IsActive AS INT)
    ) AS ActivePaymentMethods,

    SUM
    (
        CASE WHEN IsActive = 0
            THEN 1 ELSE 0
        END
    ) AS InactivePaymentMethods,

    SUM
    (
        CAST(IsOnlinePayment AS INT)
    ) AS OnlinePaymentMethods,

    SUM
    (
        CAST(RequiresManualConfirmation AS INT)
    ) AS ManualConfirmationMethods,

    SUM
    (
        CAST(SupportsRefund AS INT)
    ) AS RefundSupportedMethods,

    SUM
    (
        CAST(SupportsPartialRefund AS INT)
    ) AS PartialRefundSupportedMethods

FROM dbo.PaymentMethods;

GO