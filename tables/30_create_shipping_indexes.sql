USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- INDEXES & CONSTRAINTS
--------------------------------------------------


--------------------------------------------------
-- 01. ACTIVE SHIPPING CARRIERS
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShippingCarriers_Active

ON dbo.ShippingCarriers
(
    DisplayOrder,
    CarrierName
)

INCLUDE
(
    CarrierCode,
    SupportsDomesticShipping,
    SupportsInternationalShipping,
    SupportsCashOnDelivery,
    SupportsTracking
)

WHERE IsActive = 1;

GO


--------------------------------------------------
-- 02. SHIPPING METHODS BY CARRIER
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShippingMethods_Carrier_Active

ON dbo.ShippingMethods
(
    ShippingCarrierId,
    DisplayOrder
)

INCLUDE
(
    MethodCode,
    MethodName,
    ServiceType,
    ShippingScope,
    CurrencyCode,
    BaseShippingCost,
    MinimumDeliveryDays,
    MaximumDeliveryDays
)

WHERE IsActive = 1;

GO


--------------------------------------------------
-- 03. SHIPPING METHOD SERVICE SEARCH
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShippingMethods_Service_Scope_Currency

ON dbo.ShippingMethods
(
    ServiceType,
    ShippingScope,
    CurrencyCode
)

INCLUDE
(
    ShippingCarrierId,
    MethodName,
    BaseShippingCost,
    AdditionalCostPerKg,
    FreeShippingThreshold,
    MaximumWeightKg,
    MinimumDeliveryDays,
    MaximumDeliveryDays,
    SupportsCashOnDelivery
)

WHERE IsActive = 1;

GO


--------------------------------------------------
-- 04. SHIPMENTS BY ORDER
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_OrderId

ON dbo.Shipments
(
    OrderId,
    CreatedAt DESC
)

INCLUDE
(
    ShipmentNumber,
    WarehouseId,
    ShippingMethodId,
    ShipmentStatus,
    TrackingNumber,
    ShippingCharge,
    ShippedAt,
    DeliveredAt
);

GO


--------------------------------------------------
-- 05. SHIPMENTS BY WAREHOUSE
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_Warehouse_Status

ON dbo.Shipments
(
    WarehouseId,
    ShipmentStatus,
    CreatedAt
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    ShippingMethodId,
    PackageCount,
    PackageWeightKg,
    ReadyToShipAt,
    ShippedAt
);

GO


--------------------------------------------------
-- 06. SHIPMENTS BY SHIPPING METHOD
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_ShippingMethod_Status

ON dbo.Shipments
(
    ShippingMethodId,
    ShipmentStatus,
    CreatedAt
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    CurrencyCode,
    ShippingCharge,
    ActualShippingCost,
    ShippedAt,
    DeliveredAt
);

GO


--------------------------------------------------
-- 07. TRACKING NUMBER SEARCH
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_TrackingNumber

ON dbo.Shipments
(
    TrackingNumber
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    ShippingMethodId,
    ShipmentStatus,
    ShippedAt,
    DeliveredAt
)

WHERE TrackingNumber IS NOT NULL;

GO


--------------------------------------------------
-- 08. ACTIVE SHIPMENTS
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_Active_Status

ON dbo.Shipments
(
    ShipmentStatus,
    CreatedAt
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    WarehouseId,
    ShippingMethodId,
    TrackingNumber,
    EstimatedDeliveryEndDate,
    UpdatedAt
)

WHERE ShipmentStatus IN
(
    'PENDING',
    'PREPARING',
    'READY_TO_SHIP',
    'SHIPPED',
    'IN_TRANSIT',
    'OUT_FOR_DELIVERY',
    'DELIVERY_FAILED',
    'RETURNING'
);

GO


--------------------------------------------------
-- 09. DELIVERY DEADLINE MONITORING
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_EstimatedDelivery

ON dbo.Shipments
(
    EstimatedDeliveryEndDate,
    ShipmentStatus
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    ShippingMethodId,
    TrackingNumber,
    ShippedAt,
    DeliveredAt
)

WHERE EstimatedDeliveryEndDate IS NOT NULL

  AND ShipmentStatus IN
  (
      'SHIPPED',
      'IN_TRANSIT',
      'OUT_FOR_DELIVERY',
      'DELIVERY_FAILED'
  );

GO


--------------------------------------------------
-- 10. DELIVERED SHIPMENT REPORTING
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_DeliveredAt

ON dbo.Shipments
(
    DeliveredAt,
    ShippingMethodId
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    WarehouseId,
    CurrencyCode,
    ShippingCharge,
    ActualShippingCost,
    ShippedAt,
    EstimatedDeliveryEndDate
)

WHERE DeliveredAt IS NOT NULL;

GO


--------------------------------------------------
-- 11. CASH ON DELIVERY SHIPMENTS
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_CashOnDelivery

ON dbo.Shipments
(
    ShipmentStatus,
    CurrencyCode,
    CreatedAt
)

INCLUDE
(
    ShipmentNumber,
    OrderId,
    ShippingMethodId,
    CashOnDeliveryAmount,
    DeliveredAt
)

WHERE IsCashOnDelivery = 1;

GO


--------------------------------------------------
-- 12. SHIPMENT FINANCIAL REPORTING
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_Shipments_Currency_CreatedAt

ON dbo.Shipments
(
    CurrencyCode,
    CreatedAt
)

INCLUDE
(
    ShipmentStatus,
    ShippingMethodId,
    WarehouseId,
    ShippingCharge,
    ActualShippingCost,
    ShippingGrossProfit
);

GO


--------------------------------------------------
-- 13. SHIPMENT ITEMS BY ORDER ITEM
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShipmentItems_OrderItemId

ON dbo.ShipmentItems
(
    OrderItemId,
    ShipmentId
)

INCLUDE
(
    OrderId,
    WarehouseId,
    Quantity,
    ShippedQuantity,
    DeliveredQuantity,
    ReturnedQuantity
);

GO


--------------------------------------------------
-- 14. SHIPMENT ITEMS BY ORDER
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShipmentItems_Order_Warehouse

ON dbo.ShipmentItems
(
    OrderId,
    WarehouseId
)

INCLUDE
(
    ShipmentId,
    OrderItemId,
    Quantity,
    ShippedQuantity,
    DeliveredQuantity,
    ReturnedQuantity,
    TotalWeightKg
);

GO


--------------------------------------------------
-- 15. SHIPMENT TRACKING TIMELINE
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShipmentTrackingHistory_Timeline

ON dbo.ShipmentTrackingHistory
(
    ShipmentId,
    EventAt DESC,
    ShipmentTrackingHistoryId DESC
)

INCLUDE
(
    PreviousStatus,
    NewStatus,
    EventType,
    EventSource,
    Country,
    City,
    LocationName,
    EventDescription,
    IsCustomerVisible
);

GO


--------------------------------------------------
-- 16. CUSTOMER VISIBLE TRACKING EVENTS
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShipmentTrackingHistory_CustomerVisible

ON dbo.ShipmentTrackingHistory
(
    ShipmentId,
    EventAt DESC,
    ShipmentTrackingHistoryId DESC
)

INCLUDE
(
    NewStatus,
    EventType,
    Country,
    City,
    LocationName,
    EventDescription
)

WHERE IsCustomerVisible = 1;

GO


--------------------------------------------------
-- 17. SHIPMENT STATUS CHANGE HISTORY
--------------------------------------------------

CREATE NONCLUSTERED INDEX
    IX_ShipmentTrackingHistory_StatusChanges

ON dbo.ShipmentTrackingHistory
(
    ShipmentId,
    EventAt DESC,
    ShipmentTrackingHistoryId DESC
)

INCLUDE
(
    PreviousStatus,
    NewStatus,
    EventSource,
    ChangedByUserId,
    Reason
)

WHERE EventType = 'STATUS_CHANGE';

GO


--------------------------------------------------
-- 18. EXTERNAL EVENT IDEMPOTENCY
--------------------------------------------------

CREATE UNIQUE NONCLUSTERED INDEX
    UX_ShipmentTrackingHistory_ExternalEvent

ON dbo.ShipmentTrackingHistory
(
    ShipmentId,
    EventSource,
    ExternalEventId
)

WHERE ExternalEventId IS NOT NULL;

GO


--------------------------------------------------
-- COMPLETION
--------------------------------------------------

PRINT 'Shipping indexes created successfully.';

GO