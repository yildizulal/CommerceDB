-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Create ProductImages Table
-- Description: Product image management
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.ProductImages
(
    ProductImageId INT IDENTITY(1,1) NOT NULL,

    ProductId INT NOT NULL,

    ImageUrl NVARCHAR(1000) NOT NULL,

    AltText NVARCHAR(250) NULL,

    DisplayOrder INT NOT NULL
        CONSTRAINT DF_ProductImages_DisplayOrder
        DEFAULT (0),

    IsPrimary BIT NOT NULL
        CONSTRAINT DF_ProductImages_IsPrimary
        DEFAULT (0),

    IsActive BIT NOT NULL
        CONSTRAINT DF_ProductImages_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ProductImages_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- PRIMARY KEY

    CONSTRAINT PK_ProductImages
        PRIMARY KEY (ProductImageId),

    -- FOREIGN KEY

    CONSTRAINT FK_ProductImages_Products
        FOREIGN KEY (ProductId)
        REFERENCES dbo.Products(ProductId)
        ON DELETE CASCADE,

    -- CHECK CONSTRAINTS

    CONSTRAINT CK_ProductImages_ImageUrl
        CHECK (LEN(TRIM(ImageUrl)) > 0),

    CONSTRAINT CK_ProductImages_DisplayOrder
        CHECK (DisplayOrder >= 0),

    CONSTRAINT CK_ProductImages_PrimaryActive
        CHECK (IsPrimary = 0 OR IsActive = 1)
);
GO

-- =============================================
-- INDEXES
-- =============================================

CREATE NONCLUSTERED INDEX IX_ProductImages_ProductId
ON dbo.ProductImages (ProductId);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_ProductImages_Primary
ON dbo.ProductImages (ProductId)
WHERE IsPrimary = 1;
GO

PRINT 'ProductImages table created successfully.';
GO