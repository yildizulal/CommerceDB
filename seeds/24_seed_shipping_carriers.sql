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
-- SHIPPING CARRIERS SEED DATA
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedCount INT;


    --------------------------------------------------
    -- SHIPPING CARRIER SEED DATA
    --------------------------------------------------

    DECLARE @CarrierSeed TABLE
    (
        CarrierCode VARCHAR(30)
            COLLATE Latin1_General_100_BIN2
            PRIMARY KEY,

        CarrierName NVARCHAR(150),

        Description NVARCHAR(500),

        SupportsDomesticShipping BIT,

        SupportsInternationalShipping BIT,

        SupportsCashOnDelivery BIT,

        SupportsTracking BIT,

        IsActive BIT,

        DisplayOrder INT
    );


    INSERT INTO @CarrierSeed
    (
        CarrierCode,
        CarrierName,
        Description,
        SupportsDomesticShipping,
        SupportsInternationalShipping,
        SupportsCashOnDelivery,
        SupportsTracking,
        IsActive,
        DisplayOrder
    )

    VALUES

    (
        'YURTICI',
        N'Yurtiçi Kargo',
        N'Demo carrier for domestic shipments in Türkiye.',
        1, 0, 1, 1, 1, 1
    ),

    (
        'ARAS',
        N'Aras Kargo',
        N'Demo domestic parcel delivery carrier in Türkiye.',
        1, 0, 1, 1, 1, 2
    ),

    (
        'MNG',
        N'MNG Kargo',
        N'Demo carrier for standard and express domestic delivery.',
        1, 0, 1, 1, 1, 3
    ),

    (
        'PTT',
        N'PTT Kargo',
        N'Demo postal carrier for domestic and international shipments.',
        1, 1, 1, 1, 1, 4
    ),

    (
        'DHL',
        N'DHL Express',
        N'Demo carrier for express and international logistics.',
        1, 1, 0, 1, 1, 5
    ),

    (
        'UPS',
        N'UPS',
        N'Demo carrier for domestic and international parcel delivery.',
        1, 1, 0, 1, 1, 6
    ),

    (
        'FEDEX',
        N'FedEx',
        N'Demo carrier for express and international shipments.',
        1, 1, 0, 1, 1, 7
    ),

    (
        'BRT',
        N'BRT',
        N'Demo carrier for domestic and European shipments from Italy.',
        1, 1, 1, 1, 1, 8
    ),

    (
        'GLS',
        N'GLS',
        N'Demo carrier for domestic and cross-border European delivery.',
        1, 1, 0, 1, 1, 9
    ),

    (
        'SDA',
        N'SDA Express Courier',
        N'Inactive demo carrier for shipping availability scenarios.',
        1, 0, 0, 1, 0, 10
    );


    --------------------------------------------------
    -- INSERT MISSING SHIPPING CARRIERS
    --------------------------------------------------

    INSERT INTO dbo.ShippingCarriers
    (
        CarrierCode,
        CarrierName,
        Description,
        WebsiteUrl,
        TrackingUrlTemplate,
        SupportEmail,
        SupportPhone,
        SupportsDomesticShipping,
        SupportsInternationalShipping,
        SupportsCashOnDelivery,
        SupportsTracking,
        IsActive,
        DisplayOrder,
        CreatedAt
    )

    SELECT
        S.CarrierCode,
        S.CarrierName,
        S.Description,

        NULL AS WebsiteUrl,

        NULL AS TrackingUrlTemplate,

        NULL AS SupportEmail,

        NULL AS SupportPhone,

        S.SupportsDomesticShipping,
        S.SupportsInternationalShipping,
        S.SupportsCashOnDelivery,
        S.SupportsTracking,
        S.IsActive,
        S.DisplayOrder,
        @Now

    FROM @CarrierSeed AS S

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.ShippingCarriers AS C
            WITH (UPDLOCK, HOLDLOCK)

        WHERE C.CarrierCode = S.CarrierCode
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
        @InsertedCount AS InsertedCarrierCount,

        (
            SELECT COUNT(*)
            FROM dbo.ShippingCarriers
        ) AS TotalCarrierCount,

        'SUCCESS' AS SeedStatus;


    PRINT 'Shipping carrier seed completed successfully.';


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    THROW;

END CATCH;

GO