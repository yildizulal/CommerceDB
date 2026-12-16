-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Create Categories Table
-- Description: Hierarchical product categories
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.Categories
(
    CategoryId INT IDENTITY(1,1) NOT NULL,

    ParentCategoryId INT NULL,

    CategoryName NVARCHAR(100) NOT NULL,

    Slug NVARCHAR(150) NOT NULL,

    Description NVARCHAR(500) NULL,

    DisplayOrder INT NOT NULL
        CONSTRAINT DF_Categories_DisplayOrder
        DEFAULT (0),

    IsActive BIT NOT NULL
        CONSTRAINT DF_Categories_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Categories_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- PRIMARY KEY

    CONSTRAINT PK_Categories
        PRIMARY KEY (CategoryId),

    -- UNIQUE CONSTRAINT

    CONSTRAINT UQ_Categories_Slug
        UNIQUE (Slug),

    -- SELF-REFERENCING FOREIGN KEY

    CONSTRAINT FK_Categories_ParentCategory
        FOREIGN KEY (ParentCategoryId)
        REFERENCES dbo.Categories(CategoryId),

    -- CHECK CONSTRAINTS

    CONSTRAINT CK_Categories_CategoryName
        CHECK (LEN(TRIM(CategoryName)) > 0),

    CONSTRAINT CK_Categories_Slug
        CHECK (LEN(TRIM(Slug)) > 0),

    CONSTRAINT CK_Categories_DisplayOrder
        CHECK (DisplayOrder >= 0),

    CONSTRAINT CK_Categories_ParentCategory
        CHECK (
            ParentCategoryId IS NULL
            OR ParentCategoryId <> CategoryId
        )
);
GO

-- INDEX

CREATE NONCLUSTERED INDEX IX_Categories_ParentCategoryId
ON dbo.Categories (ParentCategoryId);
GO

PRINT 'Categories table created successfully.';
GO