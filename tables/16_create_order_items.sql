USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: OrderItems
-- MODULE: Order Management
--------------------------------------------------

IF OBJECT_ID('dbo.OrderItems', 'U') IS NULL
BEGIN

    CREATE TABLE dbo.OrderItems
    (
        OrderItemId BIGINT IDENTITY(1,1) NOT NULL,

        OrderId BIGINT NOT NULL,

        ProductId INT NOT NULL,

        WarehouseId INT NOT NULL,

        --------------------------------------------------
        -- PRODUCT SNAPSHOT
        --------------------------------------------------

        ProductName NVARCHAR(255) NOT NULL,

        SKU NVARCHAR(100) NOT NULL,

        --------------------------------------------------
        -- QUANTITY INFORMATION
        --------------------------------------------------

        Quantity INT NOT NULL,

        ReservedQuantity INT NOT NULL
            CONSTRAINT DF_OrderItems_ReservedQuantity
            DEFAULT (0),

        ShippedQuantity INT NOT NULL
            CONSTRAINT DF_OrderItems_ShippedQuantity
            DEFAULT (0),

        ReturnedQuantity INT NOT NULL
            CONSTRAINT DF_OrderItems_ReturnedQuantity
            DEFAULT (0),

        --------------------------------------------------
        -- FINANCIAL INFORMATION
        --------------------------------------------------

        UnitCost DECIMAL(19,2) NOT NULL,

        UnitPrice DECIMAL(19,2) NOT NULL,

        DiscountAmount DECIMAL(19,2) NOT NULL
            CONSTRAINT DF_OrderItems_DiscountAmount
            DEFAULT (0),

        TaxAmount DECIMAL(19,2) NOT NULL
            CONSTRAINT DF_OrderItems_TaxAmount
            DEFAULT (0),

        --------------------------------------------------
        -- COMPUTED FINANCIAL COLUMNS
        --------------------------------------------------

        LineSubtotal AS
        (
            CAST
            (
                Quantity * UnitPrice
                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        LineTotal AS
        (
            CAST
            (
                (Quantity * UnitPrice)
                - DiscountAmount
                + TaxAmount

                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        LineCost AS
        (
            CAST
            (
                Quantity * UnitCost
                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        LineGrossProfit AS
        (
            CAST
            (
                (Quantity * UnitPrice)
                - DiscountAmount
                - (Quantity * UnitCost)

                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        --------------------------------------------------
        -- ADDITIONAL INFORMATION
        --------------------------------------------------

        Notes NVARCHAR(500) NULL,

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_OrderItems_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        CONSTRAINT PK_OrderItems
            PRIMARY KEY CLUSTERED (OrderItemId),

        --------------------------------------------------
        -- UNIQUE CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT UQ_OrderItems_Order_Product_Warehouse
            UNIQUE
            (
                OrderId,
                ProductId,
                WarehouseId
            ),

        --------------------------------------------------
        -- FOREIGN KEYS
        --------------------------------------------------

        CONSTRAINT FK_OrderItems_Orders
            FOREIGN KEY (OrderId)
            REFERENCES dbo.Orders(OrderId),

        CONSTRAINT FK_OrderItems_Products
            FOREIGN KEY (ProductId)
            REFERENCES dbo.Products(ProductId),

        CONSTRAINT FK_OrderItems_Warehouses
            FOREIGN KEY (WarehouseId)
            REFERENCES dbo.Warehouses(WarehouseId),

        CONSTRAINT FK_OrderItems_Inventory
            FOREIGN KEY (ProductId, WarehouseId)
            REFERENCES dbo.Inventory
            (
                ProductId,
                WarehouseId
            ),

        --------------------------------------------------
        -- PRODUCT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderItems_ProductName
            CHECK
            (
                LEN(TRIM(ProductName)) > 0
            ),

        CONSTRAINT CK_OrderItems_SKU
            CHECK
            (
                LEN(TRIM(SKU)) > 0
            ),

        --------------------------------------------------
        -- QUANTITY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderItems_Quantity
            CHECK (Quantity > 0),

        CONSTRAINT CK_OrderItems_ReservedQuantity
            CHECK
            (
                ReservedQuantity >= 0
                AND ReservedQuantity <= Quantity
            ),

        CONSTRAINT CK_OrderItems_ShippedQuantity
            CHECK
            (
                ShippedQuantity >= 0
                AND ShippedQuantity <= Quantity
            ),

        CONSTRAINT CK_OrderItems_ReturnedQuantity
            CHECK
            (
                ReturnedQuantity >= 0
                AND ReturnedQuantity <= ShippedQuantity
            ),

        CONSTRAINT CK_OrderItems_QuantityConsistency
            CHECK
            (
                CAST(ReservedQuantity AS BIGINT)
                + ShippedQuantity <= Quantity
            ),

        --------------------------------------------------
        -- FINANCIAL VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderItems_UnitCost
            CHECK (UnitCost >= 0),

        CONSTRAINT CK_OrderItems_UnitPrice
            CHECK (UnitPrice >= 0),

        CONSTRAINT CK_OrderItems_DiscountAmount
            CHECK
            (
                DiscountAmount >= 0

                AND DiscountAmount <=
                    (Quantity * UnitPrice)
            ),

        CONSTRAINT CK_OrderItems_TaxAmount
            CHECK (TaxAmount >= 0),

        CONSTRAINT CK_OrderItems_LineTotal
            CHECK (LineTotal >= 0),

        --------------------------------------------------
        -- DATE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderItems_UpdatedAt
            CHECK
            (
                UpdatedAt IS NULL
                OR UpdatedAt >= CreatedAt
            )
    );

    PRINT 'OrderItems table created successfully.';

END
ELSE
BEGIN

    PRINT 'OrderItems table already exists.';

END;

GO