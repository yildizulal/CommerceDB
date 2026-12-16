USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed DiscountBrands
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

--------------------------------------------------
-- SEED DATA
--------------------------------------------------

DECLARE @SeedData TABLE
(
    DiscountCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    BrandSlug NVARCHAR(200)
        COLLATE DATABASE_DEFAULT NOT NULL,

    PRIMARY KEY (DiscountCode, BrandSlug)
);

INSERT INTO @SeedData
(
    DiscountCode,
    BrandSlug
)
VALUES

    --------------------------------------------------
    -- PREMIUM BRAND CAMPAIGN
    --------------------------------------------------

    ('PREMIUMBRAND10', N'apple'),
    ('PREMIUMBRAND10', N'samsung'),
    ('PREMIUMBRAND10', N'sony'),

    --------------------------------------------------
    -- BRAND COUPON CAMPAIGN
    --------------------------------------------------

    ('BRAND15', N'samsung'),
    ('BRAND15', N'lenovo'),
    ('BRAND15', N'logitech'),
    ('BRAND15', N'asus');

BEGIN TRY

    BEGIN TRANSACTION;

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
        THROW 55008,
            'One or more discount campaigns do not exist.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE DISCOUNT SCOPE
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        INNER JOIN dbo.Discounts AS D
            ON D.DiscountCode = S.DiscountCode

        WHERE D.DiscountScope <> 'BRAND'
    )
    BEGIN
        THROW 55009,
            'Only BRAND scope discounts can be assigned.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE BRAND REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        WHERE
        (
            SELECT COUNT_BIG(*)
            FROM dbo.Brands AS B

            WHERE B.Slug COLLATE DATABASE_DEFAULT
                = S.BrandSlug
        ) <> 1
    )
    BEGIN
        THROW 55010,
            'Brand slug is missing or ambiguous.',
            1;
    END;

    --------------------------------------------------
    -- INSERT DISCOUNT BRAND RELATIONSHIPS
    --------------------------------------------------

    INSERT INTO dbo.DiscountBrands
    (
        DiscountId,
        BrandId
    )
    SELECT
        D.DiscountId,
        B.BrandId

    FROM @SeedData AS S

    INNER JOIN dbo.Discounts AS D
        ON D.DiscountCode = S.DiscountCode

    INNER JOIN dbo.Brands AS B
        ON B.Slug COLLATE DATABASE_DEFAULT
            = S.BrandSlug

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.DiscountBrands AS DB

        WHERE DB.DiscountId = D.DiscountId

          AND DB.BrandId = B.BrandId
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'DiscountBrands seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO