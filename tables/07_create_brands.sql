-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Create Brands Table
-- Description: Product brand management
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.Brands
(
    BrandId INT IDENTITY(1,1) NOT NULL,

    BrandName NVARCHAR(100) NOT NULL,

    Slug NVARCHAR(150) NOT NULL,

    Description NVARCHAR(500) NULL,

    LogoUrl NVARCHAR(500) NULL,

    WebsiteUrl NVARCHAR(500) NULL,

    IsActive BIT NOT NULL
        CONSTRAINT DF_Brands_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Brands_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- PRIMARY KEY

    CONSTRAINT PK_Brands
        PRIMARY KEY (BrandId),

    -- UNIQUE CONSTRAINTS

    CONSTRAINT UQ_Brands_BrandName
        UNIQUE (BrandName),

    CONSTRAINT UQ_Brands_Slug
        UNIQUE (Slug),

    -- CHECK CONSTRAINTS

    CONSTRAINT CK_Brands_BrandName
        CHECK (LEN(TRIM(BrandName)) > 0),

    CONSTRAINT CK_Brands_Slug
        CHECK (LEN(TRIM(Slug)) > 0)
);
GO

PRINT 'Brands table created successfully.';
GO