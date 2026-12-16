-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Create Inventory Table
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.Inventory
(
    InventoryId INT IDENTITY(1,1) NOT NULL,

    ProductId INT NOT NULL,

    WarehouseId INT NOT NULL,

    StockQuantity INT NOT NULL
        CONSTRAINT DF_Inventory_StockQuantity
        DEFAULT (0),

    ReservedQuantity INT NOT NULL
        CONSTRAINT DF_Inventory_ReservedQuantity
        DEFAULT (0),

    AvailableQuantity AS
        (StockQuantity - ReservedQuantity) PERSISTED,

    MinimumStockLevel INT NOT NULL
        CONSTRAINT DF_Inventory_MinimumStockLevel
        DEFAULT (0),

    MaximumStockLevel INT NULL,

    ReorderLevel INT NOT NULL
        CONSTRAINT DF_Inventory_ReorderLevel
        DEFAULT (0),

    LastStockMovementAt DATETIME2(0) NULL,

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Inventory_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    RowVersion ROWVERSION NOT NULL,

    -- Primary Key

    CONSTRAINT PK_Inventory
        PRIMARY KEY CLUSTERED (InventoryId),

    -- Foreign Keys

    CONSTRAINT FK_Inventory_Products
        FOREIGN KEY (ProductId)
        REFERENCES dbo.Products(ProductId),

    CONSTRAINT FK_Inventory_Warehouses
        FOREIGN KEY (WarehouseId)
        REFERENCES dbo.Warehouses(WarehouseId),

    -- Unique Constraints

    CONSTRAINT UQ_Inventory_Product_Warehouse
        UNIQUE (ProductId, WarehouseId),

    -- Check Constraints

    CONSTRAINT CK_Inventory_StockQuantity
        CHECK (StockQuantity >= 0),

    CONSTRAINT CK_Inventory_ReservedQuantity
        CHECK (ReservedQuantity >= 0),

    CONSTRAINT CK_Inventory_Reservation
        CHECK (ReservedQuantity <= StockQuantity),

    CONSTRAINT CK_Inventory_MinimumStockLevel
        CHECK (MinimumStockLevel >= 0),

    CONSTRAINT CK_Inventory_MaximumStockLevel
        CHECK
        (
            MaximumStockLevel IS NULL
            OR MaximumStockLevel >= MinimumStockLevel
        ),

    CONSTRAINT CK_Inventory_ReorderLevel
        CHECK
        (
            ReorderLevel >= MinimumStockLevel
            AND
            (
                MaximumStockLevel IS NULL
                OR ReorderLevel <= MaximumStockLevel
            )
        )
);
GO

-- Indexes

CREATE NONCLUSTERED INDEX IX_Inventory_WarehouseId
ON dbo.Inventory (WarehouseId);
GO

CREATE NONCLUSTERED INDEX IX_Inventory_AvailableQuantity
ON dbo.Inventory (AvailableQuantity)
INCLUDE
(
    ProductId,
    WarehouseId,
    MinimumStockLevel,
    ReorderLevel
);
GO

PRINT 'Inventory table created successfully.';
GO