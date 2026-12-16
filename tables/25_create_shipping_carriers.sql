USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPPING CARRIERS TABLE
--------------------------------------------------

CREATE TABLE dbo.ShippingCarriers
(
    ShippingCarrierId INT IDENTITY(1,1) NOT NULL,

    CarrierCode VARCHAR(30)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CarrierName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(500) NULL,

    WebsiteUrl NVARCHAR(500) NULL,

    TrackingUrlTemplate NVARCHAR(1000) NULL,

    SupportEmail NVARCHAR(255) NULL,

    SupportPhone NVARCHAR(30) NULL,

    SupportsDomesticShipping BIT NOT NULL
        CONSTRAINT DF_ShippingCarriers_Domestic
        DEFAULT (1),

    SupportsInternationalShipping BIT NOT NULL
        CONSTRAINT DF_ShippingCarriers_International
        DEFAULT (0),

    SupportsCashOnDelivery BIT NOT NULL
        CONSTRAINT DF_ShippingCarriers_CashOnDelivery
        DEFAULT (0),

    SupportsTracking BIT NOT NULL
        CONSTRAINT DF_ShippingCarriers_Tracking
        DEFAULT (1),

    IsActive BIT NOT NULL
        CONSTRAINT DF_ShippingCarriers_IsActive
        DEFAULT (1),

    DisplayOrder INT NOT NULL
        CONSTRAINT DF_ShippingCarriers_DisplayOrder
        DEFAULT (0),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ShippingCarriers_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,


    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CONSTRAINT PK_ShippingCarriers
        PRIMARY KEY CLUSTERED (ShippingCarrierId),


    --------------------------------------------------
    -- UNIQUE CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT UQ_ShippingCarriers_CarrierCode
        UNIQUE (CarrierCode),


    --------------------------------------------------
    -- CARRIER CODE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_CarrierCode
        CHECK
        (
            LEN(CarrierCode) > 0

            AND CarrierCode NOT LIKE
                '%[^A-Z0-9_]%'

            AND DATALENGTH(CarrierCode) =
                LEN(CarrierCode)
        ),


    --------------------------------------------------
    -- CARRIER NAME VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_CarrierName
        CHECK
        (
            LEN(TRIM(CarrierName)) > 0
        ),


    --------------------------------------------------
    -- DESCRIPTION VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_Description
        CHECK
        (
            Description IS NULL

            OR LEN(TRIM(Description)) > 0
        ),


    --------------------------------------------------
    -- WEBSITE URL VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_WebsiteUrl
        CHECK
        (
            WebsiteUrl IS NULL

            OR WebsiteUrl LIKE N'https://%'
        ),


    --------------------------------------------------
    -- TRACKING URL VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_TrackingUrl
        CHECK
        (
            TrackingUrlTemplate IS NULL

            OR
            (
                SupportsTracking = 1

                AND TrackingUrlTemplate
                    LIKE N'https://%'

                AND CHARINDEX
                (
                    N'{tracking_number}',
                    TrackingUrlTemplate
                        COLLATE Latin1_General_100_BIN2
                ) > 0
            )
        ),


    --------------------------------------------------
    -- SUPPORT EMAIL VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_SupportEmail
        CHECK
        (
            SupportEmail IS NULL

            OR LEN(TRIM(SupportEmail)) > 0
        ),


    --------------------------------------------------
    -- SUPPORT PHONE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_SupportPhone
        CHECK
        (
            SupportPhone IS NULL

            OR LEN(TRIM(SupportPhone)) > 0
        ),


    --------------------------------------------------
    -- SHIPPING CAPABILITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_Capabilities
        CHECK
        (
            SupportsDomesticShipping = 1

            OR SupportsInternationalShipping = 1
        ),


    --------------------------------------------------
    -- DISPLAY ORDER VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_DisplayOrder
        CHECK
        (
            DisplayOrder >= 0
        ),


    --------------------------------------------------
    -- TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingCarriers_Timestamps
        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'ShippingCarriers table created successfully.';

GO