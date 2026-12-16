-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Create StockTransferItems Table
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.StockTransferItems
(
    TransferItemId BIGINT IDENTITY(1,1) NOT NULL,

    TransferId BIGINT NOT NULL,

    ProductId INT NOT NULL,

    RequestedQuantity INT NOT NULL,

    ShippedQuantity INT NOT NULL
        CONSTRAINT DF_StockTransferItems_ShippedQuantity
        DEFAULT (0),

    ReceivedQuantity INT NOT NULL
        CONSTRAINT DF_StockTransferItems_ReceivedQuantity
        DEFAULT (0),

    Notes NVARCHAR(500) NULL,

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_StockTransferItems_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    -- Primary Key

    CONSTRAINT PK_StockTransferItems
        PRIMARY KEY CLUSTERED (TransferItemId),

    -- Unique Constraint

    CONSTRAINT UQ_StockTransferItems_Transfer_Product
        UNIQUE (TransferId, ProductId),

    -- Foreign Keys

    CONSTRAINT FK_StockTransferItems_StockTransfers
        FOREIGN KEY (TransferId)
        REFERENCES dbo.StockTransfers(TransferId),

    CONSTRAINT FK_StockTransferItems_Products
        FOREIGN KEY (ProductId)
        REFERENCES dbo.Products(ProductId),

    -- Check Constraints

    CONSTRAINT CK_StockTransferItems_RequestedQuantity
        CHECK (RequestedQuantity > 0),

    CONSTRAINT CK_StockTransferItems_ShippedQuantity
        CHECK
        (
            ShippedQuantity >= 0
            AND ShippedQuantity <= RequestedQuantity
        ),

    CONSTRAINT CK_StockTransferItems_ReceivedQuantity
        CHECK
        (
            ReceivedQuantity >= 0
            AND ReceivedQuantity <= ShippedQuantity
        )
);
GO

-- Indexes

CREATE NONCLUSTERED INDEX
    IX_StockTransferItems_ProductId

ON dbo.StockTransferItems
(
    ProductId
);
GO

PRINT 'StockTransferItems table created successfully.';
GO