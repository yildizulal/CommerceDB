USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed DiscountCategories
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

    CategorySlug NVARCHAR(200)
        COLLATE DATABASE_DEFAULT NOT NULL,

    IncludeSubcategories BIT NOT NULL,

    PRIMARY KEY (DiscountCode, CategorySlug)
);

INSERT INTO @SeedData
(
    DiscountCode,
    CategorySlug,
    IncludeSubcategories
)
VALUES
    ('ELECTRONICS15', N'electronics', 1),
    ('ACCESSORIES10', N'accessories', 1);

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
        THROW 55005,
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

        WHERE D.DiscountScope <> 'CATEGORY'
    )
    BEGIN
        THROW 55006,
            'Only CATEGORY scope discounts can be assigned.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE CATEGORY REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        WHERE
        (
            SELECT COUNT_BIG(*)
            FROM dbo.Categories AS C
            WHERE C.Slug COLLATE DATABASE_DEFAULT
                = S.CategorySlug
        ) <> 1
    )
    BEGIN
        THROW 55007,
            'Category slug is missing or ambiguous.',
            1;
    END;

    --------------------------------------------------
    -- INSERT DISCOUNT CATEGORY RELATIONSHIPS
    --------------------------------------------------

    INSERT INTO dbo.DiscountCategories
    (
        DiscountId,
        CategoryId,
        IncludeSubcategories
    )
    SELECT
        D.DiscountId,
        C.CategoryId,
        S.IncludeSubcategories

    FROM @SeedData AS S

    INNER JOIN dbo.Discounts AS D
        ON D.DiscountCode = S.DiscountCode

    INNER JOIN dbo.Categories AS C
        ON C.Slug COLLATE DATABASE_DEFAULT
            = S.CategorySlug

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.DiscountCategories AS DC

        WHERE DC.DiscountId = D.DiscountId

          AND DC.CategoryId = C.CategoryId
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'DiscountCategories seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO