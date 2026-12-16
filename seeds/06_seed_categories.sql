-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Seed Categories
-- Description: Sample hierarchical categories
-- =============================================

USE CommerceDB;
GO

SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    -- =========================================
    -- LEVEL 1: ROOT CATEGORIES
    -- =========================================

    INSERT INTO dbo.Categories
    (
        CategoryName,
        Slug,
        Description,
        DisplayOrder
    )
    VALUES
    (
        N'Electronics',
        N'electronics',
        N'Electronic devices and technology products',
        1
    ),
    (
        N'Fashion',
        N'fashion',
        N'Clothing, footwear and fashion products',
        2
    ),
    (
        N'Home & Living',
        N'home-living',
        N'Home furniture and household products',
        3
    ),
    (
        N'Sports & Outdoors',
        N'sports-outdoors',
        N'Sports and outdoor equipment',
        4
    ),
    (
        N'Books & Stationery',
        N'books-stationery',
        N'Books and office supplies',
        5
    );

    -- =========================================
    -- LEVEL 2: SUBCATEGORIES
    -- =========================================

    INSERT INTO dbo.Categories
    (
        ParentCategoryId,
        CategoryName,
        Slug,
        DisplayOrder
    )
    SELECT
        C.CategoryId,
        V.CategoryName,
        V.Slug,
        V.DisplayOrder
    FROM
    (
        VALUES
        (N'electronics', N'Computers', N'computers', 1),
        (N'electronics', N'Smartphones', N'smartphones', 2),
        (N'electronics', N'Accessories', N'accessories', 3),

        (N'fashion', N'Women', N'women', 1),
        (N'fashion', N'Men', N'men', 2),
        (N'fashion', N'Shoes', N'shoes', 3),

        (N'home-living', N'Furniture', N'furniture', 1),
        (N'home-living', N'Kitchen', N'kitchen', 2),
        (N'home-living', N'Home Decoration', N'home-decoration', 3),

        (N'sports-outdoors', N'Fitness', N'fitness', 1),
        (N'sports-outdoors', N'Outdoor Equipment', N'outdoor-equipment', 2),

        (N'books-stationery', N'Books', N'books', 1),
        (N'books-stationery', N'Stationery', N'stationery', 2)

    ) AS V
    (
        ParentSlug,
        CategoryName,
        Slug,
        DisplayOrder
    )

    INNER JOIN dbo.Categories AS C
        ON C.Slug = V.ParentSlug;

    -- =========================================
    -- LEVEL 3: NESTED SUBCATEGORIES
    -- =========================================

    INSERT INTO dbo.Categories
    (
        ParentCategoryId,
        CategoryName,
        Slug,
        DisplayOrder
    )
    SELECT
        C.CategoryId,
        V.CategoryName,
        V.Slug,
        V.DisplayOrder
    FROM
    (
        VALUES
        (N'computers', N'Laptops', N'laptops', 1),
        (N'computers', N'Desktop Computers', N'desktop-computers', 2),
        (N'accessories', N'Keyboards', N'keyboards', 1),
        (N'accessories', N'Mice', N'mice', 2)

    ) AS V
    (
        ParentSlug,
        CategoryName,
        Slug,
        DisplayOrder
    )

    INNER JOIN dbo.Categories AS C
        ON C.Slug = V.ParentSlug;

    COMMIT TRANSACTION;

    PRINT 'Categories seeded successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO