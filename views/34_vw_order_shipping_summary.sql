USE CommerceDB;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

 
-- VIEW: vw_OrderShippingSummary | MODULE: Shipping Management

    CREATE OR ALTER VIEW dbo.vw_OrderShippingSummary AS
    WITH OrderItemMetrics AS (
    SELECT
    OrderId,
    COUNT_BIG(*) AS TotalOrderItems,
    SUM(CAST(Quantity AS BIGINT))
    AS TotalOrderedQuantity,
    SUM(CAST(ReservedQuantity AS BIGINT))
    AS TotalReservedQuantity,
    SUM(CAST(ShippedQuantity AS BIGINT))
    AS TotalOrderShippedQuantity,
    SUM(CAST(ReturnedQuantity AS BIGINT))
    AS TotalOrderReturnedQuantity
    FROM dbo.OrderItems
    GROUP BY OrderId ),
    
-- SHIPMENT METRICS

    ShipmentMetrics AS (
    SELECT
    OrderId,
    COUNT_BIG(*) AS TotalShipments,
    COUNT
    (
    DISTINCT CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN ShippingCarrierId
    END
    ) AS TotalCarriers,
    COUNT
    (
    DISTINCT CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN WarehouseId
    END
    ) AS TotalShippingWarehouses,
    SUM(CAST(IsActiveShipment AS BIGINT))
    AS ActiveShipments,
    SUM(CAST(IsInTransit AS BIGINT))
    AS InTransitShipments,
    SUM(CAST(IsCancelled AS BIGINT))
    AS CancelledShipments,
    SUM(CAST(IsReturned AS BIGINT))
    AS ReturnedShipments,
    SUM(CAST(IsReturning AS BIGINT))
    AS ReturningShipments,
    SUM(CAST(IsDeliveryFailed AS BIGINT))
    AS FailedDeliveryShipments,
    SUM
    (
    CASE
    WHEN ShipmentStatus IN
    (
    'PENDING',
    'PREPARING',
    'READY_TO_SHIP'
    )
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS AwaitingDispatchShipments,
    SUM
    (
    CASE
    WHEN ShippedAt IS NOT NULL
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS DispatchedShipments,
    SUM
    (
    CASE
    WHEN ShipmentStatus = 'DELIVERED'
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS DeliveredShipments,
    SUM
    (
    CASE
    WHEN DeliveredAt IS NOT NULL
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS HistoricallyDeliveredShipments,
    
-- PACKAGE METRICS

    SUM
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN CAST(PackageCount AS BIGINT)
    ELSE 0
    END
    ) AS TotalPackages,
    SUM
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN PackageWeightKg
    ELSE 0
    END
    ) AS TotalPackageWeightKg,
    
-- PRODUCT QUANTITIES

    SUM
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN TotalQuantity
    ELSE 0
    END
    ) AS TotalAllocatedQuantity,
    SUM(TotalShippedQuantity)
    AS TotalShipmentShippedQuantity,
    SUM(TotalDeliveredQuantity)
    AS TotalDeliveredQuantity,
    SUM(TotalReturnedQuantity)
    AS TotalShipmentReturnedQuantity,
    SUM(NetShippedQuantity)
    AS NetShipmentQuantity,
    SUM(RemainingShipmentQuantity)
    AS RemainingShipmentQuantity,
    
-- DELIVERY PERFORMANCE

    SUM
    (
    CASE
    WHEN DeliveryPerformanceStatus = 'OVERDUE'
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS OverdueShipments,
    SUM
    (
    CASE
    WHEN DeliveredAt IS NOT NULL
    AND EstimatedDeliveryEndDate IS NOT NULL
    AND CAST(DeliveredAt AS DATE)
    <= EstimatedDeliveryEndDate
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS OnTimeDeliveries,
    SUM
    (
    CASE
    WHEN DeliveredAt IS NOT NULL
    AND EstimatedDeliveryEndDate IS NOT NULL
    AND CAST(DeliveredAt AS DATE)
    > EstimatedDeliveryEndDate
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS LateDeliveries,
    
-- TRACKING METRICS

    SUM
    (
    CASE
    WHEN TrackingNumber IS NOT NULL
    AND ShippedAt IS NOT NULL
    THEN CAST(1 AS BIGINT)
    ELSE 0
    END
    ) AS TrackedShipments,
    
-- FINANCIAL METRICS

    SUM
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN ShippingCharge
    ELSE 0
    END
    ) AS TotalShippingCharges,
    SUM(COALESCE(ActualShippingCost, 0))
    AS TotalActualShippingCost,
    COUNT_BIG(ActualShippingCost)
    AS ShipmentsWithKnownCost,
    SUM
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    AND ActualShippingCost IS NOT NULL
    THEN ShippingGrossProfit
    ELSE 0
    END
    ) AS KnownCostShippingGrossProfit,
    SUM
    (
    CASE
    WHEN IsCashOnDelivery = 1
    AND ShipmentStatus <> 'CANCELLED'
    THEN CashOnDeliveryAmount
    ELSE 0
    END
    ) AS TotalCashOnDeliveryAmount,
    
-- SHIPMENT DATES

    MIN(CreatedAt)
    AS FirstShipmentCreatedAt,
    MIN(ShippedAt)
    AS FirstShipmentDispatchedAt,
    MAX(ShippedAt)
    AS LastShipmentDispatchedAt,
    MIN(DeliveredAt)
    AS FirstShipmentDeliveredAt,
    MAX(DeliveredAt)
    AS LastShipmentDeliveredAt,
    MAX(ReturnedAt)
    AS LastShipmentReturnedAt,
    MAX
    (
    CASE
    WHEN ShipmentStatus <> 'CANCELLED'
    THEN EstimatedDeliveryEndDate
    END
    ) AS LatestEstimatedDeliveryDate
    FROM dbo.vw_ShipmentOverview
    GROUP BY OrderId ),
    
-- CURRENCY CONSISTENCY

    CurrencyValidation AS (
    SELECT
    S.OrderId,
    COUNT_BIG(*) AS CurrencyMismatchCount
    FROM dbo.Shipments AS S
    INNER JOIN dbo.Orders AS O
    ON S.OrderId = O.OrderId
    WHERE S.CurrencyCode COLLATE Latin1_General_100_BIN2
    <> O.CurrencyCode COLLATE Latin1_General_100_BIN2
    GROUP BY S.OrderId )
    SELECT
    
-- ORDER INFORMATION

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CustomerId,
    O.CurrencyCode,
    O.OrderDate,
    
-- ORDER QUANTITIES

    COALESCE(I.TotalOrderItems, 0)
    AS TotalOrderItems,
    COALESCE(I.TotalOrderedQuantity, 0)
    AS TotalOrderedQuantity,
    COALESCE(I.TotalReservedQuantity, 0)
    AS TotalReservedQuantity,
    COALESCE(I.TotalOrderShippedQuantity, 0)
    AS TotalOrderShippedQuantity,
    COALESCE(I.TotalOrderReturnedQuantity, 0)
    AS TotalOrderReturnedQuantity,
    
-- SHIPMENT COUNTS

    COALESCE(S.TotalShipments, 0)
    AS TotalShipments,
    COALESCE(S.TotalCarriers, 0)
    AS TotalCarriers,
    COALESCE(S.TotalShippingWarehouses, 0)
    AS TotalShippingWarehouses,
    COALESCE(S.ActiveShipments, 0)
    AS ActiveShipments,
    COALESCE(S.AwaitingDispatchShipments, 0)
    AS AwaitingDispatchShipments,
    COALESCE(S.DispatchedShipments, 0)
    AS DispatchedShipments,
    COALESCE(S.InTransitShipments, 0)
    AS InTransitShipments,
    COALESCE(S.DeliveredShipments, 0)
    AS DeliveredShipments,
    COALESCE(S.HistoricallyDeliveredShipments, 0)
    AS HistoricallyDeliveredShipments,
    COALESCE(S.FailedDeliveryShipments, 0)
    AS FailedDeliveryShipments,
    COALESCE(S.ReturningShipments, 0)
    AS ReturningShipments,
    COALESCE(S.ReturnedShipments, 0)
    AS ReturnedShipments,
    COALESCE(S.CancelledShipments, 0)
    AS CancelledShipments,
    
-- PACKAGE METRICS

    COALESCE(S.TotalPackages, 0)
    AS TotalPackages,
    COALESCE(S.TotalPackageWeightKg, 0)
    AS TotalPackageWeightKg,
    
-- SHIPMENT QUANTITIES

    COALESCE(S.TotalAllocatedQuantity, 0)
    AS TotalAllocatedQuantity,
    COALESCE(S.TotalShipmentShippedQuantity, 0)
    AS TotalShipmentShippedQuantity,
    COALESCE(S.TotalDeliveredQuantity, 0)
    AS TotalDeliveredQuantity,
    COALESCE(S.TotalShipmentReturnedQuantity, 0)
    AS TotalShipmentReturnedQuantity,
    COALESCE(S.NetShipmentQuantity, 0)
    AS NetShipmentQuantity,
    COALESCE(S.RemainingShipmentQuantity, 0)
    AS RemainingShipmentQuantity,
    
-- UNALLOCATED QUANTITY

    CASE
    WHEN O.OrderStatus IN
    (
    'CANCELLED',
    'RETURNED',
    'DELIVERY_FAILED',
    'PARTIALLY_RETURNED'
    )
    THEN 0
    WHEN COALESCE(I.TotalOrderedQuantity, 0)
    > COALESCE(S.TotalAllocatedQuantity, 0)
    THEN
    COALESCE(I.TotalOrderedQuantity, 0)
    - COALESCE(S.TotalAllocatedQuantity, 0)
    ELSE 0
    END AS UnallocatedQuantity,
    
-- FULFILLMENT RATES

    CAST
    (
    COALESCE(S.TotalAllocatedQuantity, 0) * 100.0
    / NULLIF(I.TotalOrderedQuantity, 0)
    AS DECIMAL(19, 2)
    ) AS ShipmentAllocationRate,
    CAST
    (
    COALESCE(I.TotalOrderShippedQuantity, 0) * 100.0
    / NULLIF(I.TotalOrderedQuantity, 0)
    AS DECIMAL(9, 2)
    ) AS OrderShipmentRate,
    CAST
    (
    COALESCE(S.TotalDeliveredQuantity, 0) * 100.0
    / NULLIF(I.TotalOrderedQuantity, 0)
    AS DECIMAL(9, 2)
    ) AS OrderDeliveryRate,
    CAST
    (
    COALESCE(I.TotalOrderReturnedQuantity, 0) * 100.0
    / NULLIF(I.TotalOrderShippedQuantity, 0)
    AS DECIMAL(9, 2)
    ) AS OrderReturnRate,
    
-- DELIVERY PERFORMANCE

    COALESCE(S.OverdueShipments, 0)
    AS OverdueShipments,
    COALESCE(S.OnTimeDeliveries, 0)
    AS OnTimeDeliveries,
    COALESCE(S.LateDeliveries, 0)
    AS LateDeliveries,
    CAST
    (
    S.OnTimeDeliveries * 100.0
    / NULLIF
    (
    S.OnTimeDeliveries + S.LateDeliveries,
    0
    )
    AS DECIMAL(9, 2)
    ) AS OnTimeDeliveryRate,
    
-- TRACKING METRICS

    COALESCE(S.TrackedShipments, 0)
    AS TrackedShipments,
    CAST
    (
    S.TrackedShipments * 100.0
    / NULLIF(S.DispatchedShipments, 0)
    AS DECIMAL(9, 2)
    ) AS TrackingCoverageRate,
    
-- FINANCIAL INFORMATION

    O.TotalAmount AS OrderTotalAmount,
    O.ShippingAmount AS OrderShippingAmount,
    CASE
    WHEN COALESCE(C.CurrencyMismatchCount, 0) = 0
    THEN COALESCE(S.TotalShippingCharges, 0)
    ELSE NULL
    END AS TotalShippingCharges,
    CASE
    WHEN COALESCE(C.CurrencyMismatchCount, 0) = 0
    THEN COALESCE(S.TotalActualShippingCost, 0)
    ELSE NULL
    END AS TotalActualShippingCost,
    COALESCE(S.ShipmentsWithKnownCost, 0)
    AS ShipmentsWithKnownCost,
    CASE
    WHEN COALESCE(C.CurrencyMismatchCount, 0) = 0
    THEN COALESCE(S.KnownCostShippingGrossProfit, 0)
    ELSE NULL
    END AS KnownCostShippingGrossProfit,
    CASE
    WHEN COALESCE(C.CurrencyMismatchCount, 0) = 0
    THEN COALESCE(S.TotalCashOnDeliveryAmount, 0)
    ELSE NULL
    END AS TotalCashOnDeliveryAmount,
    
-- OPERATIONAL FLAGS

    CAST
    (
    CASE
    WHEN COALESCE(S.TotalShipments, 0) > 0
    THEN 1
    ELSE 0
    END AS BIT
    ) AS HasShipment,
    CAST
    (
    CASE
    WHEN COALESCE(S.TotalShipments, 0)
    - COALESCE(S.CancelledShipments, 0) > 1
    THEN 1
    ELSE 0
    END AS BIT
    ) AS IsSplitShipment,
    CAST
    (
    CASE
    WHEN COALESCE(S.TotalShippingWarehouses, 0) > 1
    THEN 1
    ELSE 0
    END AS BIT
    ) AS IsMultiWarehouseShipment,
    CAST
    (
    CASE
    WHEN COALESCE(I.TotalOrderReturnedQuantity, 0) > 0
    THEN 1
    ELSE 0
    END AS BIT
    ) AS HasReturn,
    
-- ORDER AND SHIPMENT CONSISTENCY

    CASE
    WHEN COALESCE(C.CurrencyMismatchCount, 0) > 0
    THEN 'CURRENCY_MISMATCH'
    WHEN COALESCE(S.TotalShipments, 0) = 0
    AND COALESCE(I.TotalOrderShippedQuantity, 0) > 0
    THEN 'LEGACY_ORDER'
    WHEN COALESCE(S.TotalAllocatedQuantity, 0)
    > COALESCE(I.TotalOrderedQuantity, 0)
    THEN 'OVER_ALLOCATED'
    WHEN COALESCE(S.TotalShipmentShippedQuantity, 0)
    <> COALESCE(I.TotalOrderShippedQuantity, 0)
    THEN 'SHIPPED_QUANTITY_MISMATCH'
    WHEN COALESCE(S.TotalShipmentReturnedQuantity, 0)
    <> COALESCE(I.TotalOrderReturnedQuantity, 0)
    THEN 'RETURNED_QUANTITY_MISMATCH'
    WHEN O.OrderStatus IN
    (
    'CANCELLED',
    'RETURNED',
    'DELIVERY_FAILED'
    )
    AND COALESCE(I.TotalReservedQuantity, 0) > 0
    THEN 'RESERVATION_REVIEW'
    WHEN O.OrderStatus IN
    (
    'PROCESSING',
    'SHIPPED'
    )
    AND COALESCE(I.TotalOrderReturnedQuantity, 0) > 0
    THEN 'RETURN_STATUS_REVIEW'
    ELSE 'CONSISTENT'
    END AS ShippingConsistencyStatus,
    
-- ORDER SHIPPING STATUS

    CASE
    WHEN O.OrderStatus = 'CANCELLED'
    THEN 'ORDER_CANCELLED'
    WHEN O.OrderStatus = 'RETURNED'
    THEN 'FULLY_RETURNED'
    WHEN O.OrderStatus = 'DELIVERY_FAILED'
    THEN 'DELIVERY_FAILED'
    WHEN COALESCE(S.ReturningShipments, 0) > 0
    THEN 'RETURN_IN_PROGRESS'
    WHEN COALESCE(S.FailedDeliveryShipments, 0) > 0
    THEN 'DELIVERY_EXCEPTION'
    WHEN O.OrderStatus = 'PARTIALLY_RETURNED'
    THEN 'PARTIALLY_RETURNED'
    WHEN COALESCE(I.TotalOrderReturnedQuantity, 0) > 0
    THEN 'RETURN_REVIEW_REQUIRED'
    WHEN COALESCE(S.TotalShipments, 0) = 0
    AND COALESCE(I.TotalOrderShippedQuantity, 0) > 0
    THEN 'LEGACY_ORDER'
    WHEN COALESCE(S.TotalShipments, 0) = 0
    THEN 'NO_SHIPMENT_CREATED'
    WHEN S.TotalShipments = S.CancelledShipments
    THEN 'ALL_SHIPMENTS_CANCELLED'
    WHEN COALESCE(I.TotalOrderedQuantity, 0) > 0
    AND S.TotalDeliveredQuantity =
    I.TotalOrderedQuantity
    AND S.ActiveShipments = 0
    THEN 'FULLY_DELIVERED'
    WHEN COALESCE(S.TotalDeliveredQuantity, 0) > 0
    THEN 'PARTIALLY_DELIVERED'
    WHEN COALESCE(I.TotalOrderedQuantity, 0) > 0
    AND S.TotalShipmentShippedQuantity =
    I.TotalOrderedQuantity
    THEN 'FULLY_DISPATCHED'
    WHEN COALESCE(S.TotalShipmentShippedQuantity, 0) > 0
    THEN 'PARTIALLY_DISPATCHED'
    WHEN COALESCE(S.ActiveShipments, 0) > 0
    THEN 'AWAITING_DISPATCH'
    ELSE 'REVIEW_REQUIRED'
    END AS OrderShippingStatus,
    
-- LIFECYCLE DATES

    O.ConfirmedAt,
    O.ProcessingAt,
    O.ShippedAt,
    O.DeliveredAt,
    O.CompletedAt,
    O.CancelledAt,
    O.ReturnedAt,
    S.FirstShipmentCreatedAt,
    S.FirstShipmentDispatchedAt,
    S.LastShipmentDispatchedAt,
    S.FirstShipmentDeliveredAt,
    S.LastShipmentDeliveredAt,
    S.LastShipmentReturnedAt,
    S.LatestEstimatedDeliveryDate,
    -- Campaign-aware order shipping financials
    O.BaseShippingAmount AS OrderBaseShippingAmount,
    O.ShippingDiscountAmount AS OrderShippingDiscountAmount,
    O.BaseProductDiscountAmount,
    O.CampaignDiscountAmount,
    O.TotalCampaignSavings,
    CAST(O.ShippingDiscountAmount * 100.0 / NULLIF(O.BaseShippingAmount, 0) AS DECIMAL(19,2)) AS OrderShippingDiscountRate,
    CAST(CASE WHEN O.ShippingDiscountAmount > 0 THEN 1 ELSE 0 END AS BIT) AS HasShippingDiscount,
    CAST(CASE WHEN O.BaseShippingAmount > 0 AND O.ShippingAmount = 0 THEN 1 ELSE 0 END AS BIT) AS HasFreeShippingCampaign,
    CAST(CASE WHEN O.OrderStatus = 'PARTIALLY_RETURNED' THEN 1 ELSE 0 END AS BIT) AS IsPartiallyReturnedOrder,
    CAST(CASE WHEN O.OrderStatus = 'DELIVERY_FAILED' THEN 1 ELSE 0 END AS BIT) AS IsDeliveryFailedOrder,
    CAST(CASE WHEN O.OrderStatus IN ('PARTIALLY_RETURNED','DELIVERY_FAILED','RETURNED','CANCELLED') AND COALESCE(I.TotalReservedQuantity,0) > 0 THEN 1 ELSE 0 END AS BIT) AS RequiresReservationReview,
    CASE WHEN COALESCE(C.CurrencyMismatchCount,0) = 0 AND COALESCE(S.TotalShipments,0) > COALESCE(S.CancelledShipments,0)
         THEN CAST(O.ShippingAmount AS DECIMAL(28,2)) - CAST(COALESCE(S.TotalShippingCharges,0) AS DECIMAL(28,2)) END AS OrderShipmentShippingChargeDifference,
    CASE WHEN COALESCE(C.CurrencyMismatchCount,0) = 0 AND COALESCE(S.TotalShipments,0) > COALESCE(S.CancelledShipments,0)
         AND COALESCE(S.ShipmentsWithKnownCost,0) = COALESCE(S.TotalShipments,0)
         THEN CAST(O.ShippingAmount AS DECIMAL(28,2)) - CAST(COALESCE(S.TotalActualShippingCost,0) AS DECIMAL(28,2)) END AS OrderShippingContributionAfterCampaign,
    CAST(CASE WHEN O.ShippingAmount = O.BaseShippingAmount - O.ShippingDiscountAmount THEN 1 ELSE 0 END AS BIT) AS IsOrderShippingFinanciallyConsistent,
    CAST(CASE WHEN COALESCE(C.CurrencyMismatchCount,0) = 0 THEN 1 ELSE 0 END AS BIT) AS IsShipmentCurrencyConsistent
FROM dbo.Orders AS O
    LEFT JOIN OrderItemMetrics AS I
    ON O.OrderId = I.OrderId
    LEFT JOIN ShipmentMetrics AS S
    ON O.OrderId = S.OrderId
    LEFT JOIN CurrencyValidation AS C
    ON O.OrderId = C.OrderId; 
GO

SELECT OrderId, OrderNumber, OrderStatus, CurrencyCode, OrderBaseShippingAmount, OrderShippingDiscountAmount, OrderShippingAmount, TotalShippingCharges, TotalActualShippingCost, OrderShipmentShippingChargeDifference, OrderShippingContributionAfterCampaign, ShippingConsistencyStatus, RequiresReservationReview, IsOrderShippingFinanciallyConsistent, IsShipmentCurrencyConsistent, CASE WHEN IsOrderShippingFinanciallyConsistent = 1 AND IsShipmentCurrencyConsistent = 1 THEN 'PASSED' ELSE 'FAILED' END AS FinancialIntegrationStatus
FROM dbo.vw_OrderShippingSummary
ORDER BY OrderId;
GO
