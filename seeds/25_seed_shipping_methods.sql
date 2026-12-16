USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPPING METHODS SEED DATA
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedCount INT;


    --------------------------------------------------
    -- SHIPPING METHOD SEED TABLE
    --------------------------------------------------

    DECLARE @MethodSeed TABLE
    (
        CarrierCode VARCHAR(30)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        MethodCode VARCHAR(30)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        MethodName NVARCHAR(150) NOT NULL,

        ServiceType VARCHAR(30) NOT NULL,

        ShippingScope VARCHAR(20) NOT NULL,

        CurrencyCode CHAR(3) NOT NULL,

        BaseShippingCost DECIMAL(19,2) NOT NULL,

        AdditionalCostPerKg DECIMAL(19,2) NOT NULL,

        FreeShippingThreshold DECIMAL(19,2) NULL,

        MinimumDeliveryDays INT NOT NULL,

        MaximumDeliveryDays INT NOT NULL,

        MaximumWeightKg DECIMAL(10,3) NULL,

        SupportsCashOnDelivery BIT NOT NULL,

        SupportsTracking BIT NOT NULL,

        RequiresSignature BIT NOT NULL,

        IsActive BIT NOT NULL,

        DisplayOrder INT NOT NULL,

        PRIMARY KEY (CarrierCode, MethodCode)
    );


    --------------------------------------------------
    -- SEED DATA
    --------------------------------------------------

    INSERT INTO @MethodSeed
    VALUES

    --------------------------------------------------
    -- YURTICI KARGO
    --------------------------------------------------

    (
        'YURTICI', 'TR_STANDARD',
        N'Türkiye Standard Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        100, 15, 10000,
        2, 4, 30,
        1, 1, 0, 1, 1
    ),

    (
        'YURTICI', 'TR_EXPRESS',
        N'Türkiye Express Delivery',
        'EXPRESS', 'DOMESTIC', 'TRY',
        180, 25, NULL,
        1, 2, 25,
        1, 1, 1, 1, 2
    ),

    (
        'YURTICI', 'TR_SAME_DAY',
        N'Türkiye Same Day Delivery',
        'SAME_DAY', 'DOMESTIC', 'TRY',
        250, 35, NULL,
        0, 0, 10,
        0, 1, 1, 1, 3
    ),


    --------------------------------------------------
    -- ARAS KARGO
    --------------------------------------------------

    (
        'ARAS', 'TR_STANDARD',
        N'Türkiye Standard Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        95, 14, 10000,
        2, 5, 30,
        1, 1, 0, 1, 1
    ),

    (
        'ARAS', 'TR_NEXT_DAY',
        N'Türkiye Next Day Delivery',
        'NEXT_DAY', 'DOMESTIC', 'TRY',
        200, 30, NULL,
        1, 1, 20,
        1, 1, 1, 1, 2
    ),


    --------------------------------------------------
    -- MNG KARGO
    --------------------------------------------------

    (
        'MNG', 'TR_STANDARD',
        N'Türkiye Standard Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        105, 16, 10000,
        2, 4, 30,
        1, 1, 0, 1, 1
    ),

    (
        'MNG', 'TR_ECONOMY',
        N'Türkiye Economy Delivery',
        'ECONOMY', 'DOMESTIC', 'TRY',
        75, 12, 7500,
        4, 7, 40,
        0, 1, 0, 1, 2
    ),


    --------------------------------------------------
    -- PTT KARGO
    --------------------------------------------------

    (
        'PTT', 'TR_STANDARD',
        N'Türkiye Postal Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        80, 10, 10000,
        3, 6, 30,
        1, 1, 0, 1, 1
    ),

    (
        'PTT', 'INT_ECONOMY',
        N'International Economy Delivery',
        'ECONOMY', 'INTERNATIONAL', 'TRY',
        650, 120, NULL,
        7, 15, 20,
        0, 1, 1, 1, 2
    ),


    --------------------------------------------------
    -- DHL EXPRESS
    --------------------------------------------------

    (
        'DHL', 'INT_EXPRESS',
        N'International Express Delivery',
        'EXPRESS', 'INTERNATIONAL', 'TRY',
        1500, 250, NULL,
        2, 5, 30,
        0, 1, 1, 1, 1
    ),

    (
        'DHL', 'EU_EXPRESS',
        N'European Express Delivery',
        'EXPRESS', 'INTERNATIONAL', 'EUR',
        35, 8, NULL,
        1, 3, 30,
        0, 1, 1, 1, 2
    ),


    --------------------------------------------------
    -- UPS
    --------------------------------------------------

    (
        'UPS', 'INT_STANDARD',
        N'International Standard Delivery',
        'STANDARD', 'INTERNATIONAL', 'TRY',
        1100, 180, NULL,
        4, 8, 40,
        0, 1, 1, 1, 1
    ),

    (
        'UPS', 'INT_EXPRESS',
        N'International Express Delivery',
        'EXPRESS', 'INTERNATIONAL', 'TRY',
        1700, 280, NULL,
        2, 4, 30,
        0, 1, 1, 1, 2
    ),


    --------------------------------------------------
    -- FEDEX
    --------------------------------------------------

    (
        'FEDEX', 'INT_EXPRESS',
        N'International Priority Delivery',
        'EXPRESS', 'INTERNATIONAL', 'USD',
        45, 10, NULL,
        2, 5, 30,
        0, 1, 1, 1, 1
    ),


    --------------------------------------------------
    -- BRT
    --------------------------------------------------

    (
        'BRT', 'IT_STANDARD',
        N'Italy Standard Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        250, 40, 10000,
        2, 4, 30,
        1, 1, 0, 1, 1
    ),

    (
        'BRT', 'IT_EXPRESS',
        N'Italy Express Delivery',
        'EXPRESS', 'DOMESTIC', 'EUR',
        12, 3, NULL,
        1, 2, 25,
        1, 1, 1, 1, 2
    ),

    (
        'BRT', 'EU_STANDARD',
        N'European Standard Delivery',
        'STANDARD', 'INTERNATIONAL', 'EUR',
        25, 5, NULL,
        3, 7, 30,
        0, 1, 1, 1, 3
    ),


    --------------------------------------------------
    -- GLS
    --------------------------------------------------

    (
        'GLS', 'IT_STANDARD',
        N'Italy Standard Delivery',
        'STANDARD', 'DOMESTIC', 'TRY',
        230, 35, 10000,
        2, 5, 30,
        0, 1, 0, 1, 1
    ),

    (
        'GLS', 'EU_ECONOMY',
        N'European Economy Delivery',
        'ECONOMY', 'INTERNATIONAL', 'EUR',
        18, 4, NULL,
        5, 10, 30,
        0, 1, 0, 1, 2
    ),


    --------------------------------------------------
    -- SDA - INACTIVE DEMO METHOD
    --------------------------------------------------

    (
        'SDA', 'IT_STANDARD',
        N'Italy Standard Delivery',
        'STANDARD', 'DOMESTIC', 'EUR',
        8, 2, 150,
        2, 5, 30,
        0, 1, 0, 0, 1
    );


    --------------------------------------------------
    -- VALIDATE CARRIER EXISTENCE
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @MethodSeed AS S

        LEFT JOIN dbo.ShippingCarriers AS C
            WITH (UPDLOCK, HOLDLOCK)
            ON S.CarrierCode = C.CarrierCode

        WHERE C.ShippingCarrierId IS NULL
    )
    BEGIN

        THROW 51001,
            'One or more shipping carriers do not exist.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE CARRIER CAPABILITIES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @MethodSeed AS S

        INNER JOIN dbo.ShippingCarriers AS C
            WITH (UPDLOCK, HOLDLOCK)
            ON S.CarrierCode = C.CarrierCode

        WHERE

            (
                S.IsActive = 1
                AND C.IsActive = 0
            )

            OR

            (
                S.ShippingScope IN
                    ('DOMESTIC', 'BOTH')

                AND C.SupportsDomesticShipping = 0
            )

            OR

            (
                S.ShippingScope IN
                    ('INTERNATIONAL', 'BOTH')

                AND C.SupportsInternationalShipping = 0
            )

            OR

            (
                S.SupportsCashOnDelivery = 1

                AND C.SupportsCashOnDelivery = 0
            )

            OR

            (
                S.SupportsTracking = 1

                AND C.SupportsTracking = 0
            )
    )
    BEGIN

        THROW 51002,
            'Shipping method is incompatible with carrier capabilities.',
            1;

    END;


    --------------------------------------------------
    -- INSERT MISSING SHIPPING METHODS
    --------------------------------------------------

    INSERT INTO dbo.ShippingMethods
    (
        ShippingCarrierId,
        MethodCode,
        MethodName,
        Description,
        ServiceType,
        ShippingScope,
        CurrencyCode,
        BaseShippingCost,
        AdditionalCostPerKg,
        FreeShippingThreshold,
        MinimumDeliveryDays,
        MaximumDeliveryDays,
        MaximumWeightKg,
        SupportsCashOnDelivery,
        SupportsTracking,
        RequiresSignature,
        IsActive,
        DisplayOrder,
        CreatedAt
    )

    SELECT
        C.ShippingCarrierId,
        S.MethodCode,
        S.MethodName,

        CONCAT
        (
            N'Demo shipping service provided by ',
            C.CarrierName,
            N'.'
        ),

        S.ServiceType,
        S.ShippingScope,
        S.CurrencyCode,
        S.BaseShippingCost,
        S.AdditionalCostPerKg,
        S.FreeShippingThreshold,
        S.MinimumDeliveryDays,
        S.MaximumDeliveryDays,
        S.MaximumWeightKg,
        S.SupportsCashOnDelivery,
        S.SupportsTracking,
        S.RequiresSignature,
        S.IsActive,
        S.DisplayOrder,
        @Now

    FROM @MethodSeed AS S

    INNER JOIN dbo.ShippingCarriers AS C
        ON S.CarrierCode = C.CarrierCode

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.ShippingMethods AS M
            WITH (UPDLOCK, HOLDLOCK)

        WHERE M.ShippingCarrierId =
              C.ShippingCarrierId

          AND M.MethodCode = S.MethodCode
    );


    SET @InsertedCount = @@ROWCOUNT;


    --------------------------------------------------
    -- COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;


    --------------------------------------------------
    -- SEED RESULT
    --------------------------------------------------

    SELECT
        @InsertedCount AS InsertedMethodCount,

        (
            SELECT COUNT(*)
            FROM dbo.ShippingMethods
        ) AS TotalMethodCount,

        'SUCCESS' AS SeedStatus;


    PRINT 'Shipping methods seeded successfully.';


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    THROW;

END CATCH;

GO