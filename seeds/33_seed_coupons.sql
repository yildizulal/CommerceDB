USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed Coupons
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

--------------------------------------------------
-- SEED DATA
--------------------------------------------------

DECLARE @SeedData TABLE
(
    DiscountCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CouponCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CouponName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(1000) NULL,

    MaximumUsageCount INT NULL,

    MaximumUsagePerCustomer INT NULL,

    IsCustomerRestricted BIT NOT NULL,

    IsFirstOrderOnly BIT NOT NULL,

    ValidityDays INT NULL,

    IsActive BIT NOT NULL,

    PRIMARY KEY (CouponCode)
);

INSERT INTO @SeedData
(
    DiscountCode,
    CouponCode,
    CouponName,
    Description,
    MaximumUsageCount,
    MaximumUsagePerCustomer,
    IsCustomerRestricted,
    IsFirstOrderOnly,
    ValidityDays,
    IsActive
)
VALUES

    --------------------------------------------------
    -- 01. WELCOME COUPON
    --------------------------------------------------

    (
        'WELCOME10',
        'WELCOME10',
        N'Welcome Coupon',
        N'Ten percent discount on the first order.',
        500,
        1,
        0,
        1,
        180,
        1
    ),

    --------------------------------------------------
    -- 02. NEW CUSTOMER COUPON
    --------------------------------------------------

    (
        'WELCOME10',
        'NEWCUSTOMER10',
        N'New Customer Coupon',
        N'Alternative welcome coupon for new customers.',
        250,
        1,
        0,
        1,
        90,
        1
    ),

    --------------------------------------------------
    -- 03. VIP CUSTOMER COUPON
    --------------------------------------------------

    (
        'VIP25',
        'VIP25',
        N'VIP Customer Coupon',
        N'Exclusive coupon for authorized VIP customers.',
        50,
        1,
        1,
        0,
        90,
        1
    ),

    --------------------------------------------------
    -- 04. VIP SPECIAL COUPON
    --------------------------------------------------

    (
        'VIP25',
        'VIPSPECIAL25',
        N'VIP Special Coupon',
        N'Special promotional coupon for selected customers.',
        25,
        2,
        1,
        0,
        60,
        1
    ),

    --------------------------------------------------
    -- 05. ACCESSORIES COUPON
    --------------------------------------------------

    (
        'ACCESSORIES10',
        'ACCESSORY10',
        N'Accessories Coupon',
        N'Ten percent discount on eligible accessories.',
        300,
        2,
        0,
        0,
        60,
        1
    ),

    --------------------------------------------------
    -- 06. TECHNOLOGY ACCESSORIES COUPON
    --------------------------------------------------

    (
        'ACCESSORIES10',
        'TECHACCESS10',
        N'Technology Accessories Coupon',
        N'Alternative promotional accessories coupon.',
        100,
        1,
        0,
        0,
        30,
        1
    ),

    --------------------------------------------------
    -- 07. FIXED PRODUCT COUPON
    --------------------------------------------------

    (
        'PRODUCT750',
        'PRODUCT750',
        N'750 TRY Product Coupon',
        N'Fixed discount on selected eligible products.',
        200,
        1,
        0,
        0,
        60,
        1
    ),

    --------------------------------------------------
    -- 08. BRAND COUPON
    --------------------------------------------------

    (
        'BRAND15',
        'BRAND15',
        N'Brand Discount Coupon',
        N'Fifteen percent discount on selected brands.',
        500,
        2,
        0,
        0,
        90,
        1
    ),

    --------------------------------------------------
    -- 09. FREE SHIPPING COUPON
    --------------------------------------------------

    (
        'SHIPPINGCOUPON',
        'FREESHIP',
        N'Free Shipping Coupon',
        N'Free shipping for qualifying orders.',
        500,
        3,
        0,
        0,
        180,
        1
    ),

    --------------------------------------------------
    -- 10. ALTERNATIVE SHIPPING COUPON
    --------------------------------------------------

    (
        'SHIPPINGCOUPON',
        'DELIVERYFREE',
        N'Free Delivery Coupon',
        N'Alternative free shipping promotional code.',
        250,
        2,
        0,
        0,
        90,
        1
    ),

    --------------------------------------------------
    -- 11. EXPIRED COUPON
    --------------------------------------------------

    (
        'EXPIRED20',
        'OLD20',
        N'Expired Promotional Coupon',
        N'Historical coupon linked to an expired campaign.',
        100,
        1,
        0,
        0,
        NULL,
        1
    ),

    --------------------------------------------------
    -- 12. LOYALTY CUSTOMER COUPON
    --------------------------------------------------

    (
        'LOYALTY200',
        'LOYALTY200',
        N'Loyalty Customer Coupon',
        N'Fixed discount for authorized loyalty customers.',
        250,
        3,
        1,
        0,
        NULL,
        1
    );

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
        THROW 55011,
            'Seed user does not exist.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE DISCOUNT REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        LEFT JOIN dbo.Discounts AS D
            ON D.DiscountCode = S.DiscountCode

        WHERE D.DiscountId IS NULL
    )
    BEGIN
        THROW 55012,
            'One or more discount campaigns do not exist.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE APPLICATION TYPE
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        INNER JOIN dbo.Discounts AS D
            ON D.DiscountCode = S.DiscountCode

        WHERE D.ApplicationType <> 'COUPON'
    )
    BEGIN
        THROW 55013,
            'Coupons can only be assigned to COUPON campaigns.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE USAGE LIMITS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        INNER JOIN dbo.Discounts AS D
            ON D.DiscountCode = S.DiscountCode

        WHERE
        (
            D.MaximumUsageCount IS NOT NULL

            AND
            (
                S.MaximumUsageCount IS NULL

                OR S.MaximumUsageCount
                    > D.MaximumUsageCount
            )
        )

        OR

        (
            D.MaximumUsagePerCustomer IS NOT NULL

            AND
            (
                S.MaximumUsagePerCustomer IS NULL

                OR S.MaximumUsagePerCustomer
                    > D.MaximumUsagePerCustomer
            )
        )
    )
    BEGIN
        THROW 55014,
            'Coupon usage limits exceed campaign limits.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE EXISTING COUPON REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        INNER JOIN dbo.Coupons AS C
            ON C.CouponCode = S.CouponCode

        INNER JOIN dbo.Discounts AS D
            ON D.DiscountCode = S.DiscountCode

        WHERE C.DiscountId <> D.DiscountId
    )
    BEGIN
        THROW 55015,
            'An existing coupon belongs to another campaign.',
            1;
    END;

    --------------------------------------------------
    -- INSERT COUPONS
    --------------------------------------------------

    INSERT INTO dbo.Coupons
    (
        DiscountId,
        CouponCode,
        CouponName,
        Description,
        MaximumUsageCount,
        MaximumUsagePerCustomer,
        IsCustomerRestricted,
        IsFirstOrderOnly,
        StartDate,
        EndDate,
        IsActive,
        CreatedByUserId
    )
    SELECT
        D.DiscountId,
        S.CouponCode,
        S.CouponName,
        S.Description,
        S.MaximumUsageCount,
        S.MaximumUsagePerCustomer,
        S.IsCustomerRestricted,
        S.IsFirstOrderOnly,

        D.StartDate,

        CASE

            WHEN S.ValidityDays IS NULL
                THEN D.EndDate

            WHEN D.EndDate IS NULL
                THEN DATEADD(DAY, S.ValidityDays, @Now)

            WHEN D.EndDate
                < DATEADD(DAY, S.ValidityDays, @Now)
                THEN D.EndDate

            ELSE DATEADD(DAY, S.ValidityDays, @Now)

        END,

        S.IsActive,

        @AdminUserId

    FROM @SeedData AS S

    INNER JOIN dbo.Discounts AS D
        ON D.DiscountCode = S.DiscountCode

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Coupons AS C

        WHERE C.CouponCode = S.CouponCode
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'Coupons seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO