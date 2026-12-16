USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPMENT ITEMS TABLE
--------------------------------------------------

--------------------------------------------------
-- ORDER ITEMS COMPOSITE UNIQUE CONSTRAINT
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.key_constraints

    WHERE parent_object_id =
          OBJECT_ID('dbo.OrderItems')

      AND name =
          'UQ_OrderItems_Id_Order_Warehouse'
)
BEGIN

    ALTER TABLE dbo.OrderItems

    ADD CONSTRAINT UQ_OrderItems_Id_Order_Warehouse
        UNIQUE
        (
            OrderItemId,
            OrderId,
            WarehouseId
        );

END;

GO

--------------------------------------------------
-- CREATE SHIPMENT ITEMS TABLE
--------------------------------------------------

CREATE TABLE dbo.ShipmentItems
(
    ShipmentItemId BIGINT IDENTITY(1,1) NOT NULL,

    ShipmentId BIGINT NOT NULL,

    OrderItemId BIGINT NOT NULL,

    OrderId BIGINT NOT NULL,

    WarehouseId INT NOT NULL,

    Quantity INT NOT NULL,

    ShippedQuantity INT NOT NULL
        CONSTRAINT DF_ShipmentItems_ShippedQuantity
        DEFAULT (0),

    DeliveredQuantity INT NOT NULL
        CONSTRAINT DF_ShipmentItems_DeliveredQuantity
        DEFAULT (0),

    ReturnedQuantity INT NOT NULL
        CONSTRAINT DF_ShipmentItems_ReturnedQuantity
        DEFAULT (0),

    RemainingShipmentQuantity AS
    (
        Quantity - ShippedQuantity
    ) PERSISTED,

    RemainingDeliveryQuantity AS
    (
        ShippedQuantity - DeliveredQuantity
    ) PERSISTED,

    NetShippedQuantity AS
    (
        ShippedQuantity - ReturnedQuantity
    ) PERSISTED,

    UnitWeightKg DECIMAL(10,3) NULL,

    TotalWeightKg AS
    (
        CAST
        (
            Quantity * UnitWeightKg
            AS DECIMAL(19,3)
        )
    ) PERSISTED,

    Notes NVARCHAR(500) NULL,

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ShipmentItems_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,


    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CONSTRAINT PK_ShipmentItems
        PRIMARY KEY CLUSTERED (ShipmentItemId),


    --------------------------------------------------
    -- SHIPMENT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_ShipmentItems_Shipments
        FOREIGN KEY
        (
            ShipmentId,
            OrderId,
            WarehouseId
        )

        REFERENCES dbo.Shipments
        (
            ShipmentId,
            OrderId,
            WarehouseId
        ),


    --------------------------------------------------
    -- ORDER ITEM FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_ShipmentItems_OrderItems
        FOREIGN KEY
        (
            OrderItemId,
            OrderId,
            WarehouseId
        )

        REFERENCES dbo.OrderItems
        (
            OrderItemId,
            OrderId,
            WarehouseId
        ),


    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_ShipmentItems_Shipment_OrderItem
        UNIQUE
        (
            ShipmentId,
            OrderItemId
        ),


    --------------------------------------------------
    -- QUANTITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_Quantity
        CHECK
        (
            Quantity > 0
        ),


    --------------------------------------------------
    -- SHIPPED QUANTITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_ShippedQuantity
        CHECK
        (
            ShippedQuantity >= 0

            AND ShippedQuantity <= Quantity
        ),


    --------------------------------------------------
    -- DELIVERED QUANTITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_DeliveredQuantity
        CHECK
        (
            DeliveredQuantity >= 0

            AND DeliveredQuantity <= ShippedQuantity
        ),


    --------------------------------------------------
    -- RETURNED QUANTITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_ReturnedQuantity
        CHECK
        (
            ReturnedQuantity >= 0

            AND ReturnedQuantity <= ShippedQuantity
        ),


    --------------------------------------------------
    -- UNIT WEIGHT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_UnitWeight
        CHECK
        (
            UnitWeightKg IS NULL

            OR UnitWeightKg > 0
        ),


    --------------------------------------------------
    -- NOTES VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_Notes
        CHECK
        (
            Notes IS NULL

            OR LEN(TRIM(Notes)) > 0
        ),


    --------------------------------------------------
    -- TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentItems_Timestamps
        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'ShipmentItems table created successfully.';

GO