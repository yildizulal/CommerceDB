USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_ShipmentItemDetails
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_ShipmentItemDetails
AS

SELECT

    --------------------------------------------------
    -- SHIPMENT ITEM INFORMATION
    --------------------------------------------------

    SI.ShipmentItemId,
    SI.ShipmentId,

    S.ShipmentNumber,
    S.ShipmentStatus,
    S.TrackingNumber,
    S.ShippingScope,

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CustomerId,

    OI.OrderItemId,

    --------------------------------------------------
    -- PRODUCT INFORMATION
    --------------------------------------------------

    OI.ProductId,
    OI.ProductName,
    OI.SKU,

    --------------------------------------------------
    -- WAREHOUSE INFORMATION
    --------------------------------------------------

    W.WarehouseId,
    W.WarehouseName,

    --------------------------------------------------
    -- SHIPPING CARRIER AND METHOD
    --------------------------------------------------

    SC.ShippingCarrierId,
    SC.CarrierCode,
    SC.CarrierName,

    SM.ShippingMethodId,
    SM.MethodCode,
    SM.MethodName,
    SM.ServiceType,

    --------------------------------------------------
    -- ORDER ITEM QUANTITIES
    --------------------------------------------------

    OI.Quantity AS OrderItemQuantity,

    OI.ReservedQuantity
        AS OrderItemReservedQuantity,

    OI.ShippedQuantity
        AS OrderItemShippedQuantity,

    OI.ReturnedQuantity
        AS OrderItemReturnedQuantity,

    --------------------------------------------------
    -- SHIPMENT ITEM QUANTITIES
    --------------------------------------------------

    SI.Quantity AS ShipmentQuantity,

    SI.ShippedQuantity,
    SI.DeliveredQuantity,
    SI.ReturnedQuantity,
    SI.NetShippedQuantity,

    CASE
        WHEN S.ShipmentStatus = 'CANCELLED'
            THEN 0
        ELSE SI.RemainingShipmentQuantity
    END AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- PENDING DELIVERY QUANTITY
    --------------------------------------------------

    CASE

        WHEN S.ShipmentStatus IN
        (
            'CANCELLED',
            'RETURNING',
            'RETURNED'
        )
            THEN 0

        ELSE SI.RemainingDeliveryQuantity

    END AS PendingDeliveryQuantity,

    --------------------------------------------------
    -- ALLOCATION RATE
    --------------------------------------------------

    CAST
    (
        SI.Quantity * 100.0
        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(9, 2)

    ) AS OrderItemAllocationRate,

    --------------------------------------------------
    -- SHIPMENT COMPLETION RATE
    --------------------------------------------------

    CAST
    (
        SI.ShippedQuantity * 100.0
        / NULLIF(SI.Quantity, 0)

        AS DECIMAL(9, 2)

    ) AS ShipmentCompletionRate,

    --------------------------------------------------
    -- DELIVERY COMPLETION RATE
    --------------------------------------------------

    CAST
    (
        SI.DeliveredQuantity * 100.0
        / NULLIF(SI.ShippedQuantity, 0)

        AS DECIMAL(9, 2)

    ) AS DeliveryCompletionRate,

    --------------------------------------------------
    -- RETURN RATE
    --------------------------------------------------

    CAST
    (
        SI.ReturnedQuantity * 100.0
        / NULLIF(SI.ShippedQuantity, 0)

        AS DECIMAL(9, 2)

    ) AS ReturnRate,

    --------------------------------------------------
    -- WEIGHT INFORMATION
    --------------------------------------------------

    SI.UnitWeightKg,
    SI.TotalWeightKg,

    CAST
    (
        SI.ShippedQuantity * SI.UnitWeightKg
        AS DECIMAL(19, 3)

    ) AS ShippedWeightKg,

    CAST
    (
        SI.ReturnedQuantity * SI.UnitWeightKg
        AS DECIMAL(19, 3)

    ) AS ReturnedWeightKg,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    O.CurrencyCode,

    OI.UnitPrice,
    OI.UnitCost,

    CAST
    (
        SI.Quantity * OI.UnitPrice
        AS DECIMAL(19, 2)

    ) AS AllocatedProductValue,

    CAST
    (
        SI.ShippedQuantity * OI.UnitPrice
        AS DECIMAL(19, 2)

    ) AS ShippedProductValue,

    CAST
    (
        SI.ReturnedQuantity * OI.UnitPrice
        AS DECIMAL(19, 2)

    ) AS ReturnedProductValue,

    CAST
    (
        SI.NetShippedQuantity * OI.UnitCost
        AS DECIMAL(19, 2)

    ) AS NetShippedProductCost,

    --------------------------------------------------
    -- ITEM FULFILLMENT STATUS
    --------------------------------------------------

    CASE

        WHEN S.ShipmentStatus = 'CANCELLED'
            THEN 'CANCELLED'

        WHEN SI.ReturnedQuantity > 0
             AND SI.ReturnedQuantity = SI.ShippedQuantity
            THEN 'RETURNED'

        WHEN SI.ReturnedQuantity > 0
            THEN 'PARTIALLY_RETURNED'

        WHEN S.ShipmentStatus = 'RETURNING'
            THEN 'RETURNING'

        WHEN S.ShipmentStatus = 'DELIVERY_FAILED'
            THEN 'DELIVERY_FAILED'

        WHEN SI.DeliveredQuantity = SI.Quantity
            THEN 'DELIVERED'

        WHEN SI.DeliveredQuantity > 0
            THEN 'PARTIALLY_DELIVERED'

        WHEN SI.ShippedQuantity = SI.Quantity
            THEN 'SHIPPED'

        WHEN SI.ShippedQuantity > 0
            THEN 'PARTIALLY_SHIPPED'

        ELSE 'AWAITING_SHIPMENT'

    END AS ItemFulfillmentStatus,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN S.ShipmentStatus = 'CANCELLED'
                THEN 0
            ELSE 1
        END AS BIT

    ) AS IsValidAllocation,

    CAST
    (
        CASE
            WHEN SI.ShippedQuantity = SI.Quantity
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsFullyShipped,

    CAST
    (
        CASE
            WHEN SI.DeliveredQuantity = SI.Quantity
                THEN 1
            ELSE 0
        END AS BIT

    ) AS WasFullyDelivered,

    CAST
    (
        CASE
            WHEN SI.ReturnedQuantity > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasReturn,

    --------------------------------------------------
    -- ADDITIONAL INFORMATION
    --------------------------------------------------

    SI.Notes,

    S.ShippedAt,
    S.DeliveredAt,
    S.ReturnedAt,

    SI.CreatedAt,
    SI.UpdatedAt

FROM dbo.ShipmentItems AS SI

INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId

INNER JOIN dbo.Orders AS O
    ON SI.OrderId = O.OrderId

INNER JOIN dbo.OrderItems AS OI
    ON SI.OrderItemId = OI.OrderItemId

INNER JOIN dbo.Warehouses AS W
    ON SI.WarehouseId = W.WarehouseId

INNER JOIN dbo.ShippingMethods AS SM
    ON S.ShippingMethodId = SM.ShippingMethodId

INNER JOIN dbo.ShippingCarriers AS SC
    ON SM.ShippingCarrierId = SC.ShippingCarrierId;
GO

PRINT 'vw_ShipmentItemDetails created successfully.';
GO
