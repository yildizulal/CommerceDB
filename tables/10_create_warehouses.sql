-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Create Warehouses Table
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.Warehouses
(
    WarehouseId INT IDENTITY(1,1) NOT NULL,

    WarehouseCode NVARCHAR(30) NOT NULL,

    WarehouseName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(500) NULL,

    Country NVARCHAR(100) NOT NULL,

    City NVARCHAR(100) NOT NULL,

    District NVARCHAR(100) NULL,

    AddressLine NVARCHAR(500) NOT NULL,

    PostalCode NVARCHAR(20) NULL,

    Phone NVARCHAR(30) NULL,

    Email NVARCHAR(254) NULL,

    IsActive BIT NOT NULL
        CONSTRAINT DF_Warehouses_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Warehouses_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- Primary Key

    CONSTRAINT PK_Warehouses
        PRIMARY KEY CLUSTERED (WarehouseId),

    -- Unique Constraints

    CONSTRAINT UQ_Warehouses_WarehouseCode
        UNIQUE (WarehouseCode),

    -- Check Constraints

    CONSTRAINT CK_Warehouses_WarehouseCode
        CHECK (LEN(TRIM(WarehouseCode)) > 0),

    CONSTRAINT CK_Warehouses_WarehouseName
        CHECK (LEN(TRIM(WarehouseName)) > 0),

    CONSTRAINT CK_Warehouses_Country
        CHECK (LEN(TRIM(Country)) > 0),

    CONSTRAINT CK_Warehouses_City
        CHECK (LEN(TRIM(City)) > 0),

    CONSTRAINT CK_Warehouses_AddressLine
        CHECK (LEN(TRIM(AddressLine)) > 0),

    CONSTRAINT CK_Warehouses_Email
        CHECK
        (
            Email IS NULL
            OR Email LIKE N'%_@_%._%'
        )
);
GO

-- Indexes

CREATE NONCLUSTERED INDEX IX_Warehouses_Location
ON dbo.Warehouses
(
    Country,
    City
);
GO

PRINT 'Warehouses table created successfully.';
GO