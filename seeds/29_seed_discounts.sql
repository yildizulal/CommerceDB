USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed Discounts
--------------------------------------------------

SET NOCOUNT ON;
SET XACT_ABORT ON;

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;

DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

DECLARE @AdminUserId INT = 1;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- VALIDATE ADMIN USER
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Users
        WHERE UserId = @AdminUserId
    )
    BEGIN
        THROW 55001, 'Seed user does not exist.', 1;
    END;

    --------------------------------------------------
    -- INSERT DISCOUNTS
    --------------------------------------------------

    INSERT INTO dbo.Discounts
    (
        DiscountCode,
        DiscountName,
        Description,
        DiscountType,
        DiscountScope,
        ApplicationType,
        CurrencyCode,
        DiscountValue,
        MinimumOrderAmount,
        MaximumDiscountAmount,
        MaximumUsageCount,
        MaximumUsagePerCustomer,
        StartDate,
        EndDate,
        Priority,
        IsStackable,
        IsActive,
        CreatedByUserId
    )
    SELECT
        S.DiscountCode,
        S.DiscountName,
        S.Description,
        S.DiscountType,
        S.DiscountScope,
        S.ApplicationType,
        S.CurrencyCode,
        S.DiscountValue,
        S.MinimumOrderAmount,
        S.MaximumDiscountAmount,
        S.MaximumUsageCount,
        S.MaximumUsagePerCustomer,
        S.StartDate,
        S.EndDate,
        S.Priority,
        S.IsStackable,
        S.IsActive,
        @AdminUserId
    FROM
    (
        VALUES

        --------------------------------------------------
        -- 01. WELCOME DISCOUNT
        --------------------------------------------------

        (
            'WELCOME10',
            N'Welcome Discount',
            N'Welcome campaign for new customers.',
            'PERCENTAGE',
            'ORDER',
            'COUPON',
            'TRY',
            10.00,
            1000.00,
            1500.00,
            1000,
            1,
            DATEADD(DAY, -30, @Now),
            DATEADD(DAY, 365, @Now),
            20,
            0,
            1
        ),

        --------------------------------------------------
        -- 02. ELECTRONICS CAMPAIGN
        --------------------------------------------------

        (
            'ELECTRONICS15',
            N'Electronics Campaign',
            N'Automatic discount on selected electronics categories.',
            'PERCENTAGE',
            'CATEGORY',
            'AUTOMATIC',
            'TRY',
            15.00,
            2000.00,
            5000.00,
            2000,
            3,
            DATEADD(DAY, -15, @Now),
            DATEADD(DAY, 180, @Now),
            30,
            0,
            1
        ),

        --------------------------------------------------
        -- 03. SELECTED PRODUCTS
        --------------------------------------------------

        (
            'SELECTEDPRODUCTS20',
            N'Selected Products Campaign',
            N'Twenty percent discount on selected products.',
            'PERCENTAGE',
            'PRODUCT',
            'AUTOMATIC',
            'TRY',
            20.00,
            0.00,
            4000.00,
            500,
            2,
            DATEADD(DAY, -10, @Now),
            DATEADD(DAY, 90, @Now),
            10,
            0,
            1
        ),

        --------------------------------------------------
        -- 04. PREMIUM BRAND CAMPAIGN
        --------------------------------------------------

        (
            'PREMIUMBRAND10',
            N'Premium Brand Campaign',
            N'Automatic discount on selected premium brands.',
            'PERCENTAGE',
            'BRAND',
            'AUTOMATIC',
            'TRY',
            10.00,
            1500.00,
            3000.00,
            NULL,
            NULL,
            DATEADD(DAY, -20, @Now),
            DATEADD(DAY, 180, @Now),
            40,
            0,
            1
        ),

        --------------------------------------------------
        -- 05. FIXED ORDER DISCOUNT
        --------------------------------------------------

        (
            'ORDER500',
            N'500 TRY Order Discount',
            N'Fixed discount for qualifying orders.',
            'FIXED_AMOUNT',
            'ORDER',
            'AUTOMATIC',
            'TRY',
            500.00,
            7500.00,
            NULL,
            1000,
            5,
            DATEADD(DAY, -30, @Now),
            DATEADD(DAY, 180, @Now),
            50,
            1,
            1
        ),

        --------------------------------------------------
        -- 06. AUTOMATIC FREE SHIPPING
        --------------------------------------------------

        (
            'FREESHIPPING',
            N'Free Shipping Campaign',
            N'Automatic free shipping for qualifying orders.',
            'FREE_SHIPPING',
            'SHIPPING',
            'AUTOMATIC',
            'TRY',
            0.00,
            3000.00,
            NULL,
            NULL,
            NULL,
            DATEADD(DAY, -60, @Now),
            NULL,
            100,
            1,
            1
        ),

        --------------------------------------------------
        -- 07. VIP CUSTOMER CAMPAIGN
        --------------------------------------------------

        (
            'VIP25',
            N'VIP Customer Campaign',
            N'Exclusive discount for authorized customers.',
            'PERCENTAGE',
            'ORDER',
            'COUPON',
            'TRY',
            25.00,
            5000.00,
            7500.00,
            100,
            2,
            DATEADD(DAY, -10, @Now),
            DATEADD(DAY, 120, @Now),
            5,
            0,
            1
        ),

        --------------------------------------------------
        -- 08. ACCESSORIES CAMPAIGN
        --------------------------------------------------

        (
            'ACCESSORIES10',
            N'Accessories Coupon Campaign',
            N'Coupon discount on selected accessory categories.',
            'PERCENTAGE',
            'CATEGORY',
            'COUPON',
            'TRY',
            10.00,
            500.00,
            1000.00,
            500,
            3,
            DATEADD(DAY, -15, @Now),
            DATEADD(DAY, 90, @Now),
            60,
            1,
            1
        ),

        --------------------------------------------------
        -- 09. FIXED PRODUCT DISCOUNT
        --------------------------------------------------

        (
            'PRODUCT750',
            N'Selected Product Fixed Discount',
            N'Fixed 750 TRY discount on eligible products.',
            'FIXED_AMOUNT',
            'PRODUCT',
            'COUPON',
            'TRY',
            750.00,
            3000.00,
            NULL,
            300,
            2,
            DATEADD(DAY, -5, @Now),
            DATEADD(DAY, 90, @Now),
            25,
            0,
            1
        ),

        --------------------------------------------------
        -- 10. BRAND COUPON CAMPAIGN
        --------------------------------------------------

        (
            'BRAND15',
            N'Brand Coupon Campaign',
            N'Coupon discount on selected brands.',
            'PERCENTAGE',
            'BRAND',
            'COUPON',
            'TRY',
            15.00,
            1000.00,
            2500.00,
            750,
            3,
            DATEADD(DAY, -20, @Now),
            DATEADD(DAY, 180, @Now),
            35,
            0,
            1
        ),

        --------------------------------------------------
        -- 11. FREE SHIPPING COUPON
        --------------------------------------------------

        (
            'SHIPPINGCOUPON',
            N'Free Shipping Coupon',
            N'Free shipping with an eligible coupon code.',
            'FREE_SHIPPING',
            'SHIPPING',
            'COUPON',
            'TRY',
            0.00,
            500.00,
            NULL,
            1000,
            5,
            DATEADD(DAY, -30, @Now),
            DATEADD(DAY, 365, @Now),
            110,
            1,
            1
        ),

        --------------------------------------------------
        -- 12. EXPIRED CAMPAIGN
        --------------------------------------------------

        (
            'EXPIRED20',
            N'Expired Campaign',
            N'Historical campaign with an expired validity period.',
            'PERCENTAGE',
            'ORDER',
            'COUPON',
            'TRY',
            20.00,
            1000.00,
            2000.00,
            500,
            1,
            DATEADD(DAY, -120, @Now),
            DATEADD(DAY, -30, @Now),
            50,
            0,
            1
        ),

        --------------------------------------------------
        -- 13. UPCOMING CAMPAIGN
        --------------------------------------------------

        (
            'UPCOMING30',
            N'Upcoming Campaign',
            N'Scheduled future promotional campaign.',
            'PERCENTAGE',
            'ORDER',
            'AUTOMATIC',
            'TRY',
            30.00,
            5000.00,
            10000.00,
            1000,
            2,
            DATEADD(DAY, 30, @Now),
            DATEADD(DAY, 60, @Now),
            5,
            0,
            1
        ),

        --------------------------------------------------
        -- 14. INACTIVE CAMPAIGN
        --------------------------------------------------

        (
            'INACTIVE15',
            N'Inactive Campaign',
            N'Disabled promotional campaign.',
            'PERCENTAGE',
            'ORDER',
            'AUTOMATIC',
            'TRY',
            15.00,
            1000.00,
            2000.00,
            NULL,
            NULL,
            DATEADD(DAY, -30, @Now),
            DATEADD(DAY, 180, @Now),
            80,
            0,
            0
        ),

        --------------------------------------------------
        -- 15. LOYALTY CAMPAIGN
        --------------------------------------------------

        (
            'LOYALTY200',
            N'Loyalty Customer Discount',
            N'Fixed discount for selected loyalty customers.',
            'FIXED_AMOUNT',
            'ORDER',
            'COUPON',
            'TRY',
            200.00,
            1500.00,
            NULL,
            500,
            5,
            DATEADD(DAY, -30, @Now),
            NULL,
            70,
            1,
            1
        )

    ) AS S
    (
        DiscountCode,
        DiscountName,
        Description,
        DiscountType,
        DiscountScope,
        ApplicationType,
        CurrencyCode,
        DiscountValue,
        MinimumOrderAmount,
        MaximumDiscountAmount,
        MaximumUsageCount,
        MaximumUsagePerCustomer,
        StartDate,
        EndDate,
        Priority,
        IsStackable,
        IsActive
    )
    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Discounts AS D
        WHERE D.DiscountCode =
            S.DiscountCode COLLATE Latin1_General_100_BIN2
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'Discount seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO