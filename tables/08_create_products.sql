-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Create Products Table
-- Description: Product catalog management
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.Products
(
    ProductId INT IDENTITY(1,1) NOT NULL,

    CategoryId INT NOT NULL,

    BrandId INT NULL,

    ProductName NVARCHAR(200) NOT NULL,

    SKU NVARCHAR(50) NOT NULL,

    Barcode NVARCHAR(50) NULL,

    Slug NVARCHAR(250) NOT NULL,

    ShortDescription NVARCHAR(500) NULL,

    Description NVARCHAR(MAX) NULL,

    CostPrice DECIMAL(18,2) NOT NULL,

    SalePrice DECIMAL(18,2) NOT NULL,

    DiscountPrice DECIMAL(18,2) NULL,

    Weight DECIMAL(10,3) NULL,

    IsFeatured BIT NOT NULL
        CONSTRAINT DF_Products_IsFeatured
        DEFAULT (0),

    IsActive BIT NOT NULL
        CONSTRAINT DF_Products_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Products_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- PRIMARY KEY

    CONSTRAINT PK_Products
        PRIMARY KEY (ProductId),

    -- FOREIGN KEYS

    CONSTRAINT FK_Products_Categories
        FOREIGN KEY (CategoryId)
        REFERENCES dbo.Categories(CategoryId),

    CONSTRAINT FK_Products_Brands
        FOREIGN KEY (BrandId)
        REFERENCES dbo.Brands(BrandId),

    -- UNIQUE CONSTRAINTS

    CONSTRAINT UQ_Products_SKU
        UNIQUE (SKU),

    CONSTRAINT UQ_Products_Slug
        UNIQUE (Slug),

    -- CHECK CONSTRAINTS

    CONSTRAINT CK_Products_ProductName
        CHECK (LEN(TRIM(ProductName)) > 0),

    CONSTRAINT CK_Products_SKU
        CHECK (LEN(TRIM(SKU)) > 0),

    CONSTRAINT CK_Products_Slug
        CHECK (LEN(TRIM(Slug)) > 0),

    CONSTRAINT CK_Products_Barcode
        CHECK (
            Barcode IS NULL
            OR LEN(TRIM(Barcode)) > 0
        ),

    CONSTRAINT CK_Products_CostPrice
        CHECK (CostPrice >= 0),

    CONSTRAINT CK_Products_SalePrice
        CHECK (SalePrice > 0),

    CONSTRAINT CK_Products_DiscountPrice
        CHECK (
            DiscountPrice IS NULL
            OR (
                DiscountPrice > 0
                AND DiscountPrice < SalePrice
            )
        ),

    CONSTRAINT CK_Products_Weight
        CHECK (
            Weight IS NULL
            OR Weight > 0
        )
);
GO

-- =============================================
-- INDEXES
-- =============================================

CREATE NONCLUSTERED INDEX IX_Products_CategoryId
ON dbo.Products (CategoryId);
GO

CREATE NONCLUSTERED INDEX IX_Products_BrandId
ON dbo.Products (BrandId);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_Products_Barcode
ON dbo.Products (Barcode)
WHERE Barcode IS NOT NULL;
GO

PRINT 'Products table created successfully.';
GO