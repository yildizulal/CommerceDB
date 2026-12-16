-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Seed Products
-- Description: Sample e-commerce product data
-- =============================================

USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Products TABLE
    (
        CategorySlug NVARCHAR(150),
        BrandSlug NVARCHAR(150),
        ProductName NVARCHAR(200),
        SKU NVARCHAR(50) PRIMARY KEY,
        Barcode NVARCHAR(50),
        Slug NVARCHAR(250),
        ShortDescription NVARCHAR(500),
        Description NVARCHAR(MAX),
        CostPrice DECIMAL(18,2),
        SalePrice DECIMAL(18,2),
        DiscountPrice DECIMAL(18,2),
        Weight DECIMAL(10,3),
        IsFeatured BIT,
        IsActive BIT
    );

    INSERT INTO @Products
    VALUES

    -- APPLE

    (
        N'smartphones',
        N'apple',
        N'iPhone 16 Pro',
        N'APL-001',
        N'DEMO-000001',
        N'iphone-16-pro',
        N'Premium Apple smartphone',
        N'High-performance smartphone with advanced camera features.',
        62000, 79999, 75999, 0.199, 1, 1
    ),
    (
        N'laptops',
        N'apple',
        N'MacBook Air M3',
        N'APL-002',
        N'DEMO-000002',
        N'macbook-air-m3',
        N'Lightweight Apple laptop',
        N'Portable laptop designed for productivity and everyday use.',
        38000, 49999, NULL, 1.240, 1, 1
    ),

    -- SAMSUNG

    (
        N'smartphones',
        N'samsung',
        N'Galaxy S24 Ultra',
        N'SAM-001',
        N'DEMO-000003',
        N'galaxy-s24-ultra',
        N'Flagship Samsung smartphone',
        N'Premium Android smartphone with advanced display and camera.',
        45000, 59999, 56999, 0.232, 1, 1
    ),
    (
        N'computers',
        N'samsung',
        N'Samsung 27 Inch Monitor',
        N'SAM-002',
        N'DEMO-000004',
        N'samsung-27-inch-monitor',
        N'27-inch computer monitor',
        N'High-resolution monitor suitable for office and home use.',
        6000, 8999, NULL, 4.500, 0, 1
    ),

    -- LENOVO

    (
        N'laptops',
        N'lenovo',
        N'ThinkPad E14',
        N'LEN-001',
        N'DEMO-000005',
        N'lenovo-thinkpad-e14',
        N'Professional business laptop',
        N'Reliable laptop designed for business and productivity.',
        25000, 32999, 30999, 1.430, 0, 1
    ),

    -- HP

    (
        N'laptops',
        N'hp',
        N'HP Pavilion 15',
        N'HP-001',
        N'DEMO-000006',
        N'hp-pavilion-15',
        N'Everyday performance laptop',
        N'Laptop suitable for students, professionals and home users.',
        21000, 27999, NULL, 1.750, 0, 1
    ),

    -- DELL

    (
        N'laptops',
        N'dell',
        N'Dell Inspiron 15',
        N'DEL-001',
        N'DEMO-000007',
        N'dell-inspiron-15',
        N'Versatile Dell laptop',
        N'General-purpose laptop for work and entertainment.',
        22000, 29999, 27999, 1.650, 0, 1
    ),

    -- LOGITECH

    (
        N'mice',
        N'logitech',
        N'MX Master 3S',
        N'LOG-001',
        N'DEMO-000008',
        N'logitech-mx-master-3s',
        N'Professional wireless mouse',
        N'Ergonomic wireless mouse designed for productivity.',
        2200, 3499, 3199, 0.141, 1, 1
    ),
    (
        N'mice',
        N'logitech',
        N'Logitech G502',
        N'LOG-002',
        N'DEMO-000009',
        N'logitech-g502',
        N'High-performance gaming mouse',
        N'Precision gaming mouse with customizable controls.',
        1500, 2499, NULL, 0.121, 0, 1
    ),

    -- ASUS

    (
        N'laptops',
        N'asus',
        N'ASUS ROG Strix',
        N'ASUS-001',
        N'DEMO-000010',
        N'asus-rog-strix',
        N'High-performance gaming laptop',
        N'Gaming laptop designed for demanding applications.',
        49000, 64999, 61999, 2.500, 1, 1
    ),

    -- SONY

    (
        N'accessories',
        N'sony',
        N'Sony WH-1000XM5',
        N'SON-001',
        N'DEMO-000011',
        N'sony-wh-1000xm5',
        N'Wireless noise-cancelling headphones',
        N'Premium wireless headphones for music and travel.',
        8500, 12999, 11999, 0.250, 1, 1
    ),

    -- NIKE

    (
        N'shoes',
        N'nike',
        N'Nike Air Max',
        N'NIK-001',
        N'DEMO-000012',
        N'nike-air-max',
        N'Comfortable lifestyle sneakers',
        N'Sports-inspired footwear suitable for everyday use.',
        3200, 5499, 4999, 0.850, 1, 1
    ),

    -- ADIDAS

    (
        N'shoes',
        N'adidas',
        N'Adidas Ultraboost',
        N'ADI-001',
        N'DEMO-000013',
        N'adidas-ultraboost',
        N'Performance running shoes',
        N'Running shoes designed for comfort and athletic performance.',
        3900, 6499, NULL, 0.700, 0, 1
    ),

    -- PUMA

    (
        N'shoes',
        N'puma',
        N'Puma Running Shoes',
        N'PUM-001',
        N'DEMO-000014',
        N'puma-running-shoes',
        N'Lightweight running shoes',
        N'Comfortable sports shoes for daily training.',
        1800, 3299, 2999, 0.650, 0, 1
    ),

    -- IKEA

    (
        N'furniture',
        N'ikea',
        N'IKEA Office Chair',
        N'IKE-001',
        N'DEMO-000015',
        N'ikea-office-chair',
        N'Ergonomic office chair',
        N'Comfortable chair designed for office and home workspaces.',
        4800, 7999, NULL, 12.500, 0, 1
    ),

    -- PHILIPS

    (
        N'kitchen',
        N'philips',
        N'Philips Airfryer',
        N'PHI-001',
        N'DEMO-000016',
        N'philips-airfryer',
        N'Modern kitchen air fryer',
        N'Kitchen appliance designed for convenient cooking.',
        4200, 6999, 6499, 5.200, 1, 1
    ),

    -- BOSCH

    (
        N'kitchen',
        N'bosch',
        N'Bosch Coffee Machine',
        N'BOS-001',
        N'DEMO-000017',
        N'bosch-coffee-machine',
        N'Automatic coffee machine',
        N'Coffee machine suitable for home and office environments.',
        9500, 14999, NULL, 7.800, 0, 1
    ),

    -- FABER-CASTELL

    (
        N'stationery',
        N'faber-castell',
        N'Faber-Castell Pencil Set',
        N'FAB-001',
        N'DEMO-000018',
        N'faber-castell-pencil-set',
        N'Professional pencil set',
        N'Quality stationery set for drawing and writing.',
        220, 499, 449, 0.300, 0, 0
    );


    -- Validate category and brand relationships

    IF EXISTS
    (
        SELECT 1
        FROM @Products AS P

        LEFT JOIN dbo.Categories AS C
            ON C.Slug = P.CategorySlug
            AND C.IsActive = 1

        LEFT JOIN dbo.Brands AS B
            ON B.Slug = P.BrandSlug
            AND B.IsActive = 1

        WHERE C.CategoryId IS NULL
           OR B.BrandId IS NULL
    )
    BEGIN

        THROW 50001,
        'Invalid or inactive category or brand detected.',
        1;

    END;


    -- Insert products

    INSERT INTO dbo.Products
    (
        CategoryId,
        BrandId,
        ProductName,
        SKU,
        Barcode,
        Slug,
        ShortDescription,
        Description,
        CostPrice,
        SalePrice,
        DiscountPrice,
        Weight,
        IsFeatured,
        IsActive
    )

    SELECT
        C.CategoryId,
        B.BrandId,
        P.ProductName,
        P.SKU,
        P.Barcode,
        P.Slug,
        P.ShortDescription,
        P.Description,
        P.CostPrice,
        P.SalePrice,
        P.DiscountPrice,
        P.Weight,
        P.IsFeatured,
        P.IsActive

    FROM @Products AS P

    INNER JOIN dbo.Categories AS C
        ON C.Slug = P.CategorySlug

    INNER JOIN dbo.Brands AS B
        ON B.Slug = P.BrandSlug

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Products AS ExistingProduct
        WHERE ExistingProduct.SKU = P.SKU
    );


    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        @InsertedCount,
        ' product(s) inserted successfully.'
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO