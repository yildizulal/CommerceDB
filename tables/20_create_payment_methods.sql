USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- PAYMENT METHODS TABLE
--------------------------------------------------

IF OBJECT_ID(N'dbo.PaymentMethods', N'U') IS NULL
BEGIN

    CREATE TABLE dbo.PaymentMethods
    (
        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        PaymentMethodId INT IDENTITY(1,1) NOT NULL,

        --------------------------------------------------
        -- PAYMENT METHOD INFORMATION
        --------------------------------------------------

        PaymentMethodCode VARCHAR(30) NOT NULL,

        PaymentMethodName NVARCHAR(100) NOT NULL,

        Description NVARCHAR(500) NULL,

        --------------------------------------------------
        -- PAYMENT CAPABILITIES
        --------------------------------------------------

        IsOnlinePayment BIT NOT NULL

            CONSTRAINT DF_PaymentMethods_IsOnlinePayment
            DEFAULT (0),

        RequiresManualConfirmation BIT NOT NULL

            CONSTRAINT DF_PaymentMethods_ManualConfirmation
            DEFAULT (0),

        SupportsRefund BIT NOT NULL

            CONSTRAINT DF_PaymentMethods_SupportsRefund
            DEFAULT (1),

        SupportsPartialRefund BIT NOT NULL

            CONSTRAINT DF_PaymentMethods_PartialRefund
            DEFAULT (0),

        --------------------------------------------------
        -- STATUS AND DISPLAY SETTINGS
        --------------------------------------------------

        IsActive BIT NOT NULL

            CONSTRAINT DF_PaymentMethods_IsActive
            DEFAULT (1),

        DisplayOrder INT NOT NULL

            CONSTRAINT DF_PaymentMethods_DisplayOrder
            DEFAULT (0),

        --------------------------------------------------
        -- AUDIT INFORMATION
        --------------------------------------------------

        CreatedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_PaymentMethods_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- PRIMARY KEY CONSTRAINT
        --------------------------------------------------

        CONSTRAINT PK_PaymentMethods

            PRIMARY KEY CLUSTERED
            (
                PaymentMethodId
            ),

        --------------------------------------------------
        -- UNIQUE CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT UQ_PaymentMethods_Code

            UNIQUE
            (
                PaymentMethodCode
            ),

        --------------------------------------------------
        -- PAYMENT METHOD CODE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_Code

            CHECK
            (
                LEN(TRIM(PaymentMethodCode)) > 0

                AND PaymentMethodCode
                    COLLATE Latin1_General_100_BIN2

                    NOT LIKE '%[^A-Z0-9_]%'

                AND PaymentMethodCode
                    COLLATE Latin1_General_100_BIN2

                    LIKE '[A-Z]%'

                AND DATALENGTH(PaymentMethodCode)
                    = LEN(PaymentMethodCode)
            ),

        --------------------------------------------------
        -- PAYMENT METHOD NAME VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_Name

            CHECK
            (
                LEN(TRIM(PaymentMethodName)) > 0
            ),

        --------------------------------------------------
        -- DESCRIPTION VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_Description

            CHECK
            (
                Description IS NULL

                OR LEN(TRIM(Description)) > 0
            ),

        --------------------------------------------------
        -- REFUND CAPABILITY CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_RefundCapabilities

            CHECK
            (
                SupportsPartialRefund = 0

                OR SupportsRefund = 1
            ),

        --------------------------------------------------
        -- DISPLAY ORDER VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_DisplayOrder

            CHECK
            (
                DisplayOrder >= 0
            ),

        --------------------------------------------------
        -- AUDIT TIMESTAMP VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_PaymentMethods_Timestamps

            CHECK
            (
                UpdatedAt IS NULL

                OR UpdatedAt >= CreatedAt
            )
    );

    PRINT 'PaymentMethods table created successfully.';

END

ELSE
BEGIN

    PRINT 'PaymentMethods table already exists.';

END;

GO