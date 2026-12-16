USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPPING METHODS TABLE
--------------------------------------------------

CREATE TABLE dbo.ShippingMethods
(
    ShippingMethodId INT IDENTITY(1,1) NOT NULL,

    ShippingCarrierId INT NOT NULL,

    MethodCode VARCHAR(30)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    MethodName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(500) NULL,

    ServiceType VARCHAR(30)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    ShippingScope VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CurrencyCode CHAR(3)
        COLLATE Latin1_General_100_BIN2 NOT NULL
        CONSTRAINT DF_ShippingMethods_CurrencyCode
        DEFAULT ('TRY'),

    BaseShippingCost DECIMAL(19,2) NOT NULL
        CONSTRAINT DF_ShippingMethods_BaseCost
        DEFAULT (0),

    AdditionalCostPerKg DECIMAL(19,2) NOT NULL
        CONSTRAINT DF_ShippingMethods_AdditionalCost
        DEFAULT (0),

    FreeShippingThreshold DECIMAL(19,2) NULL,

    MinimumDeliveryDays INT NOT NULL,

    MaximumDeliveryDays INT NOT NULL,

    MaximumWeightKg DECIMAL(10,3) NULL,

    SupportsCashOnDelivery BIT NOT NULL
        CONSTRAINT DF_ShippingMethods_CashOnDelivery
        DEFAULT (0),

    SupportsTracking BIT NOT NULL
        CONSTRAINT DF_ShippingMethods_Tracking
        DEFAULT (1),

    RequiresSignature BIT NOT NULL
        CONSTRAINT DF_ShippingMethods_Signature
        DEFAULT (0),

    IsActive BIT NOT NULL
        CONSTRAINT DF_ShippingMethods_IsActive
        DEFAULT (1),

    DisplayOrder INT NOT NULL
        CONSTRAINT DF_ShippingMethods_DisplayOrder
        DEFAULT (0),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ShippingMethods_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,


    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CONSTRAINT PK_ShippingMethods
        PRIMARY KEY CLUSTERED (ShippingMethodId),


    --------------------------------------------------
    -- FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_ShippingMethods_ShippingCarriers
        FOREIGN KEY (ShippingCarrierId)

        REFERENCES dbo.ShippingCarriers
        (
            ShippingCarrierId
        ),


    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_ShippingMethods_Carrier_MethodCode
        UNIQUE
        (
            ShippingCarrierId,
            MethodCode
        ),


    --------------------------------------------------
    -- METHOD CODE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_MethodCode
        CHECK
        (
            LEN(MethodCode) > 0

            AND MethodCode NOT LIKE
                '%[^A-Z0-9_]%'

            AND DATALENGTH(MethodCode) =
                LEN(MethodCode)
        ),


    --------------------------------------------------
    -- METHOD NAME VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_MethodName
        CHECK
        (
            LEN(TRIM(MethodName)) > 0
        ),


    --------------------------------------------------
    -- DESCRIPTION VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_Description
        CHECK
        (
            Description IS NULL

            OR LEN(TRIM(Description)) > 0
        ),


    --------------------------------------------------
    -- SERVICE TYPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_ServiceType
        CHECK
        (
            ServiceType IN
            (
                'STANDARD',
                'EXPRESS',
                'SAME_DAY',
                'NEXT_DAY',
                'ECONOMY'
            )
        ),


    --------------------------------------------------
    -- SHIPPING SCOPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_ShippingScope
        CHECK
        (
            ShippingScope IN
            (
                'DOMESTIC',
                'INTERNATIONAL',
                'BOTH'
            )
        ),


    --------------------------------------------------
    -- CURRENCY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_CurrencyCode
        CHECK
        (
            CurrencyCode IN
            (
                'TRY',
                'USD',
                'EUR'
            )
        ),


    --------------------------------------------------
    -- SHIPPING COST VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_ShippingCosts
        CHECK
        (
            BaseShippingCost >= 0

            AND AdditionalCostPerKg >= 0
        ),


    --------------------------------------------------
    -- FREE SHIPPING VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_FreeShipping
        CHECK
        (
            FreeShippingThreshold IS NULL

            OR FreeShippingThreshold > 0
        ),


    --------------------------------------------------
    -- DELIVERY DAYS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_DeliveryDays
        CHECK
        (
            MinimumDeliveryDays >= 0

            AND MaximumDeliveryDays >=
                MinimumDeliveryDays

            AND MaximumDeliveryDays <= 365
        ),


    --------------------------------------------------
    -- SAME DAY DELIVERY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_SameDay
        CHECK
        (
            ServiceType <> 'SAME_DAY'

            OR
            (
                MinimumDeliveryDays = 0

                AND MaximumDeliveryDays = 0

                AND ShippingScope = 'DOMESTIC'
            )
        ),


    --------------------------------------------------
    -- NEXT DAY DELIVERY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_NextDay
        CHECK
        (
            ServiceType <> 'NEXT_DAY'

            OR
            (
                MinimumDeliveryDays = 1

                AND MaximumDeliveryDays = 1
            )
        ),


    --------------------------------------------------
    -- MAXIMUM WEIGHT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_MaximumWeight
        CHECK
        (
            MaximumWeightKg IS NULL

            OR MaximumWeightKg > 0
        ),


    --------------------------------------------------
    -- DISPLAY ORDER VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_DisplayOrder
        CHECK
        (
            DisplayOrder >= 0
        ),


    --------------------------------------------------
    -- TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShippingMethods_Timestamps
        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'ShippingMethods table created successfully.';

GO