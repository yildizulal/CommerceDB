USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

--------------------------------------------------
-- MODULE: ORDER MANAGEMENT
-- INDEXES
--------------------------------------------------

--------------------------------------------------
-- 01. CUSTOMER ORDER HISTORY
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.Orders')
      AND name = 'IX_Orders_Customer_OrderDate'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_Orders_Customer_OrderDate

    ON dbo.Orders
    (
        CustomerId,
        OrderDate DESC
    )

    INCLUDE
    (
        OrderNumber,
        OrderStatus,
        CurrencyCode,
        TotalAmount
    );

END;

GO

--------------------------------------------------
-- 02. ORDER STATUS FILTERING
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.Orders')
      AND name = 'IX_Orders_Status_OrderDate'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_Orders_Status_OrderDate

    ON dbo.Orders
    (
        OrderStatus,
        OrderDate DESC
    )

    INCLUDE
    (
        OrderNumber,
        CustomerId,
        CurrencyCode,
        TotalAmount
    );

END;

GO

--------------------------------------------------
-- 03. DATE-BASED SALES REPORTING
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.Orders')
      AND name = 'IX_Orders_OrderDate'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_Orders_OrderDate

    ON dbo.Orders
    (
        OrderDate DESC
    )

    INCLUDE
    (
        CustomerId,
        OrderStatus,
        CurrencyCode,
        Subtotal,
        DiscountAmount,
        TaxAmount,
        ShippingAmount,
        TotalAmount
    );

END;

GO

--------------------------------------------------
-- 04. ORDER CREATOR
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.Orders')
      AND name = 'IX_Orders_CreatedByUserId'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_Orders_CreatedByUserId

    ON dbo.Orders
    (
        CreatedByUserId
    )

    WHERE CreatedByUserId IS NOT NULL;

END;

GO

--------------------------------------------------
-- 05. PRODUCT SALES ANALYSIS
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderItems')
      AND name = 'IX_OrderItems_Product_Order'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderItems_Product_Order

    ON dbo.OrderItems
    (
        ProductId,
        OrderId
    )

    INCLUDE
    (
        WarehouseId,
        Quantity,
        ShippedQuantity,
        ReturnedQuantity,
        LineSubtotal,
        LineTotal,
        LineCost,
        LineGrossProfit
    );

END;

GO

--------------------------------------------------
-- 06. WAREHOUSE ORDER MANAGEMENT
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderItems')
      AND name = 'IX_OrderItems_Warehouse_Product'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderItems_Warehouse_Product

    ON dbo.OrderItems
    (
        WarehouseId,
        ProductId
    )

    INCLUDE
    (
        OrderId,
        Quantity,
        ReservedQuantity,
        ShippedQuantity,
        ReturnedQuantity
    );

END;

GO

--------------------------------------------------
-- 07. ACTIVE STOCK RESERVATIONS
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderItems')
      AND name = 'IX_OrderItems_ActiveReservations'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderItems_ActiveReservations

    ON dbo.OrderItems
    (
        ProductId,
        WarehouseId,
        OrderId
    )

    INCLUDE
    (
        ReservedQuantity
    )

    WHERE ReservedQuantity > 0;

END;

GO

--------------------------------------------------
-- 08. ORDER STATUS TIMELINE
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderStatusHistory')
      AND name = 'IX_OrderStatusHistory_Order_CreatedAt'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderStatusHistory_Order_CreatedAt

    ON dbo.OrderStatusHistory
    (
        OrderId,
        CreatedAt DESC,
        OrderStatusHistoryId DESC
    )

    INCLUDE
    (
        PreviousStatus,
        NewStatus,
        ChangedByUserId,
        ChangeSource
    );

END;

GO

--------------------------------------------------
-- 09. USER STATUS CHANGE HISTORY
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderStatusHistory')
      AND name = 'IX_OrderStatusHistory_ChangedByUserId'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderStatusHistory_ChangedByUserId

    ON dbo.OrderStatusHistory
    (
        ChangedByUserId,
        CreatedAt DESC
    )

    INCLUDE
    (
        OrderId,
        PreviousStatus,
        NewStatus
    )

    WHERE ChangedByUserId IS NOT NULL;

END;

GO

--------------------------------------------------
-- 10. SOURCE ADDRESS RELATIONSHIP
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderAddresses')
      AND name = 'IX_OrderAddresses_SourceAddressId'
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_OrderAddresses_SourceAddressId

    ON dbo.OrderAddresses
    (
        SourceAddressId
    );

END;

GO