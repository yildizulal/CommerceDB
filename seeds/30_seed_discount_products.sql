USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed DiscountProducts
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

    ProductId INT NOT NULL,

    PRIMARY KEY (DiscountCode, ProductId)
);

INSERT INTO @SeedData
(
    DiscountCode,
    ProductId
)
VALUES

    --------------------------------------------------
    -- SELECTED PRODUCTS CAMPAIGN
    --------------------------------------------------

    ('SELECTEDPRODUCTS20', 2),
    ('SELECTEDPRODUCTS20', 3),
    ('SELECTEDPRODUCTS20', 5),
    ('SELECTEDPRODUCTS20', 8),
    ('SELECTEDPRODUCTS20', 18),

    --------------------------------------------------
    -- FIXED PRODUCT COUPON CAMPAIGN
    --------------------------------------------------

    ('PRODUCT750', 1),
    ('PRODUCT750', 3),
    ('PRODUCT750', 4),
    ('PRODUCT750', 6);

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
        THROW 55002,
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

        WHERE D.DiscountScope <> 'PRODUCT'
    )
    BEGIN
        THROW 55003,
            'Only PRODUCT scope discounts can be assigned.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE PRODUCT REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        LEFT JOIN dbo.Products AS P
            ON P.ProductId = S.ProductId

        WHERE P.ProductId IS NULL
    )
    BEGIN
        THROW 55004,
            'One or more products do not exist.',
            1;
    END;

    --------------------------------------------------
    -- INSERT DISCOUNT PRODUCT RELATIONSHIPS
    --------------------------------------------------

    INSERT INTO dbo.DiscountProducts
    (
        DiscountId,
        ProductId
    )
    SELECT
        D.DiscountId,
        S.ProductId

    FROM @SeedData AS S

    INNER JOIN dbo.Discounts AS D
        ON D.DiscountCode = S.DiscountCode

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.DiscountProducts AS DP

        WHERE DP.DiscountId = D.DiscountId

          AND DP.ProductId = S.ProductId
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'DiscountProducts seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO