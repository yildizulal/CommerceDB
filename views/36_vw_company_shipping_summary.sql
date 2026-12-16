USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_CompanyShippingSummary
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_CompanyShippingSummary
AS

WITH Currencies AS
(
    SELECT CurrencyCode

    FROM
    (
        VALUES
            ('TRY'),
            ('USD'),
            ('EUR')

    ) AS C(CurrencyCode)
),

--------------------------------------------------
-- COMPANY CARRIER METRICS
--------------------------------------------------

CarrierMetrics AS
(
    SELECT

        COUNT_BIG(*) AS TotalCarriers,

        SUM
        (
            CASE
                WHEN IsActive = 1
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ActiveCarriers,

        SUM
        (
            CASE
                WHEN IsActive = 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS InactiveCarriers

    FROM dbo.ShippingCarriers
),

--------------------------------------------------
-- SHIPPING METHOD METRICS
--------------------------------------------------

MethodMetrics AS
(
    SELECT

        COUNT_BIG(*) AS TotalShippingMethods,

        SUM
        (
            CASE
                WHEN SM.IsActive = 1
                     AND SC.IsActive = 1
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS AvailableShippingMethods

    FROM dbo.ShippingMethods AS SM

    INNER JOIN dbo.ShippingCarriers AS SC
        ON SM.ShippingCarrierId = SC.ShippingCarrierId
),

--------------------------------------------------
-- ORDER SHIPPING METRICS
--------------------------------------------------

OrderMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalOrders,

        SUM(CAST(HasShipment AS BIGINT))
            AS OrdersWithShipments,

        SUM
        (
            CASE
                WHEN HasShipment = 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OrdersWithoutShipments,

        SUM(CAST(IsSplitShipment AS BIGINT))
            AS SplitShipmentOrders,

        SUM(CAST(IsMultiWarehouseShipment AS BIGINT))
            AS MultiWarehouseOrders,

        SUM
        (
            CASE
                WHEN OrderShippingStatus = 'FULLY_DELIVERED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS FullyDeliveredOrders,

        SUM
        (
            CASE
                WHEN OrderShippingStatus = 'PARTIALLY_DELIVERED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PartiallyDeliveredOrders,

        SUM
        (
            CASE
                WHEN OrderShippingStatus = 'AWAITING_DISPATCH'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OrdersAwaitingDispatch,

        SUM
        (
            CASE
                WHEN OrderShippingStatus = 'FULLY_RETURNED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS FullyReturnedOrders,

        SUM
        (
            CASE
                WHEN OrderShippingStatus = 'PARTIALLY_RETURNED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PartiallyReturnedOrders,

        SUM
        (
            CASE
                WHEN ShippingConsistencyStatus NOT IN
                (
                    'CONSISTENT',
                    'LEGACY_ORDER'
                )
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OrdersRequiringConsistencyReview,

        SUM
        (
            CASE
                WHEN ShippingConsistencyStatus = 'LEGACY_ORDER'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS LegacyOrders,

        SUM(TotalOrderedQuantity)
            AS TotalOrderedQuantity,

        SUM(TotalReservedQuantity)
            AS TotalReservedQuantity,

        SUM(UnallocatedQuantity)
            AS TotalUnallocatedQuantity

    FROM dbo.vw_OrderShippingSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- COMPANY SHIPMENT METRICS
--------------------------------------------------

ShipmentMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalShipments,

        COUNT(DISTINCT ShippingCarrierId)
            AS UsedCarriers,

        COUNT(DISTINCT ShippingMethodId)
            AS UsedShippingMethods,

        COUNT(DISTINCT WarehouseId)
            AS UsedWarehouses,

        --------------------------------------------------
        -- SHIPMENT STATUS COUNTS
        --------------------------------------------------

        SUM(CAST(IsActiveShipment AS BIGINT))
            AS ActiveShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'PENDING'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PendingShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'PREPARING'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PreparingShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'READY_TO_SHIP'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ReadyToShipShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'SHIPPED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShippedStatusShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'IN_TRANSIT'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS InTransitStatusShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'OUT_FOR_DELIVERY'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OutForDeliveryShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'DELIVERED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DeliveredShipments,

        SUM(CAST(IsDeliveryFailed AS BIGINT))
            AS FailedDeliveryShipments,

        SUM(CAST(IsReturning AS BIGINT))
            AS ReturningShipments,

        SUM(CAST(IsReturned AS BIGINT))
            AS ReturnedShipments,

        SUM(CAST(IsCancelled AS BIGINT))
            AS CancelledShipments,

        --------------------------------------------------
        -- HISTORICAL LIFECYCLE METRICS
        --------------------------------------------------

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
                WHEN DeliveredAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyDeliveredShipments,

        SUM
        (
            CASE
                WHEN DeliveryFailedAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShipmentsWithDeliveryFailure,

        --------------------------------------------------
        -- SHIPPING SCOPE
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShippingScope = 'DOMESTIC'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DomesticShipments,

        SUM
        (
            CASE
                WHEN ShippingScope = 'INTERNATIONAL'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS InternationalShipments,

        --------------------------------------------------
        -- PACKAGE METRICS
        --------------------------------------------------

        SUM(CAST(PackageCount AS BIGINT))
            AS TotalRecordedPackages,

        SUM
        (
            CASE
                WHEN ShipmentStatus <> 'CANCELLED'
                    THEN CAST(PackageCount AS BIGINT)
                ELSE 0
            END
        ) AS TotalNonCancelledPackages,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN PackageWeightKg
                ELSE 0
            END
        ) AS TotalDispatchedWeightKg,

        --------------------------------------------------
        -- PRODUCT QUANTITIES
        --------------------------------------------------

        SUM(TotalShipmentItems)
            AS TotalShipmentItems,

        SUM(TotalQuantity)
            AS TotalRecordedAllocatedQuantity,

        SUM
        (
            CASE
                WHEN ShipmentStatus <> 'CANCELLED'
                    THEN TotalQuantity
                ELSE 0
            END
        ) AS TotalAllocatedQuantity,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM(TotalDeliveredQuantity)
            AS TotalDeliveredQuantity,

        SUM(TotalReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(NetShippedQuantity)
            AS NetShippedQuantity,

        SUM(RemainingShipmentQuantity)
            AS RemainingShipmentQuantity,

        --------------------------------------------------
        -- DELIVERY PERFORMANCE
        --------------------------------------------------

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

        SUM
        (
            CASE
                WHEN DeliveryPerformanceStatus = 'OVERDUE'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OverdueShipments,

        AVG
        (
            CAST
            (
                DeliveryDurationSeconds
                AS DECIMAL(19, 2)
            )
        ) AS AverageDeliverySeconds,

        MIN(DeliveryDurationSeconds)
            AS FastestDeliverySeconds,

        MAX(DeliveryDurationSeconds)
            AS SlowestDeliverySeconds,

        --------------------------------------------------
        -- TRACKING METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN TrackingNumber IS NOT NULL
                     AND ShippedAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS TrackedShipments,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        MIN(CreatedAt)
            AS FirstShipmentCreatedAt,

        MAX(CreatedAt)
            AS LatestShipmentCreatedAt,

        MAX(ShippedAt)
            AS LatestShipmentDispatchedAt,

        MAX(DeliveredAt)
            AS LatestShipmentDeliveredAt

    FROM dbo.vw_ShipmentOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- TRACKING HISTORY METRICS
--------------------------------------------------

TrackingMetrics AS
(
    SELECT

        S.CurrencyCode,

        COUNT_BIG(*) AS TotalTrackingEvents,

        SUM(CAST(H.IsStatusChange AS BIGINT))
            AS TotalStatusChangeEvents,

        SUM(CAST(H.IsCustomerVisible AS BIGINT))
            AS CustomerVisibleEvents,

        SUM(CAST(H.IsDeliveryAttempt AS BIGINT))
            AS TotalDeliveryAttempts,

        SUM(CAST(H.IsFailureEvent AS BIGINT))
            AS TotalFailureEvents,

        MAX(H.EventAt)
            AS LatestTrackingEventAt

    FROM dbo.vw_ShipmentTrackingHistory AS H

    INNER JOIN dbo.Shipments AS S
        ON H.ShipmentId = S.ShipmentId

    GROUP BY S.CurrencyCode
)

SELECT

    --------------------------------------------------
    -- REPORT INFORMATION
    --------------------------------------------------

    C.CurrencyCode,

    --------------------------------------------------
    -- COMPANY SHIPPING INFRASTRUCTURE
    --------------------------------------------------

    CM.TotalCarriers,

    COALESCE(CM.ActiveCarriers, 0)
        AS ActiveCarriers,

    COALESCE(CM.InactiveCarriers, 0)
        AS InactiveCarriers,

    MM.TotalShippingMethods,

    COALESCE(MM.AvailableShippingMethods, 0)
        AS AvailableShippingMethods,

    COALESCE(S.UsedCarriers, 0)
        AS UsedCarriers,

    COALESCE(S.UsedShippingMethods, 0)
        AS UsedShippingMethods,

    COALESCE(S.UsedWarehouses, 0)
        AS UsedWarehouses,

    --------------------------------------------------
    -- ORDER METRICS
    --------------------------------------------------

    COALESCE(O.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(O.OrdersWithShipments, 0)
        AS OrdersWithShipments,

    COALESCE(O.OrdersWithoutShipments, 0)
        AS OrdersWithoutShipments,

    COALESCE(O.SplitShipmentOrders, 0)
        AS SplitShipmentOrders,

    COALESCE(O.MultiWarehouseOrders, 0)
        AS MultiWarehouseOrders,

    COALESCE(O.FullyDeliveredOrders, 0)
        AS FullyDeliveredOrders,

    COALESCE(O.PartiallyDeliveredOrders, 0)
        AS PartiallyDeliveredOrders,

    COALESCE(O.OrdersAwaitingDispatch, 0)
        AS OrdersAwaitingDispatch,

    COALESCE(O.FullyReturnedOrders, 0)
        AS FullyReturnedOrders,

    COALESCE(O.PartiallyReturnedOrders, 0)
        AS PartiallyReturnedOrders,

    COALESCE(O.OrdersRequiringConsistencyReview, 0)
        AS OrdersRequiringConsistencyReview,

    COALESCE(O.LegacyOrders, 0)
        AS LegacyOrders,

    --------------------------------------------------
    -- SHIPMENT COUNTS
    --------------------------------------------------

    COALESCE(S.TotalShipments, 0)
        AS TotalShipments,

    COALESCE(S.ActiveShipments, 0)
        AS ActiveShipments,

    COALESCE(S.PendingShipments, 0)
        AS PendingShipments,

    COALESCE(S.PreparingShipments, 0)
        AS PreparingShipments,

    COALESCE(S.ReadyToShipShipments, 0)
        AS ReadyToShipShipments,

    COALESCE(S.ShippedStatusShipments, 0)
        AS ShippedStatusShipments,

    COALESCE(S.InTransitStatusShipments, 0)
        AS InTransitStatusShipments,

    COALESCE(S.OutForDeliveryShipments, 0)
        AS OutForDeliveryShipments,

    COALESCE(S.DeliveredShipments, 0)
        AS DeliveredShipments,

    COALESCE(S.FailedDeliveryShipments, 0)
        AS FailedDeliveryShipments,

    COALESCE(S.ReturningShipments, 0)
        AS ReturningShipments,

    COALESCE(S.ReturnedShipments, 0)
        AS ReturnedShipments,

    COALESCE(S.CancelledShipments, 0)
        AS CancelledShipments,

    COALESCE(S.DispatchedShipments, 0)
        AS DispatchedShipments,

    COALESCE(S.HistoricallyDeliveredShipments, 0)
        AS HistoricallyDeliveredShipments,

    COALESCE(S.ShipmentsWithDeliveryFailure, 0)
        AS ShipmentsWithDeliveryFailure,

    --------------------------------------------------
    -- SHIPPING SCOPE
    --------------------------------------------------

    COALESCE(S.DomesticShipments, 0)
        AS DomesticShipments,

    COALESCE(S.InternationalShipments, 0)
        AS InternationalShipments,

    --------------------------------------------------
    -- PACKAGE METRICS
    --------------------------------------------------

    COALESCE(S.TotalRecordedPackages, 0)
        AS TotalRecordedPackages,

    COALESCE(S.TotalNonCancelledPackages, 0)
        AS TotalNonCancelledPackages,

    COALESCE(S.TotalDispatchedWeightKg, 0)
        AS TotalDispatchedWeightKg,

    --------------------------------------------------
    -- PRODUCT QUANTITIES
    --------------------------------------------------

    COALESCE(O.TotalOrderedQuantity, 0)
        AS TotalOrderedQuantity,

    COALESCE(O.TotalReservedQuantity, 0)
        AS TotalReservedQuantity,

    COALESCE(O.TotalUnallocatedQuantity, 0)
        AS TotalUnallocatedQuantity,

    COALESCE(S.TotalShipmentItems, 0)
        AS TotalShipmentItems,

    COALESCE(S.TotalRecordedAllocatedQuantity, 0)
        AS TotalRecordedAllocatedQuantity,

    COALESCE(S.TotalAllocatedQuantity, 0)
        AS TotalAllocatedQuantity,

    COALESCE(S.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(S.TotalDeliveredQuantity, 0)
        AS TotalDeliveredQuantity,

    COALESCE(S.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(S.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(S.RemainingShipmentQuantity, 0)
        AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- OPERATIONAL PERFORMANCE RATES
    --------------------------------------------------

    CAST
    (
        O.OrdersWithShipments * 100.0
        / NULLIF(O.TotalOrders, 0)

        AS DECIMAL(9, 2)

    ) AS OrderShipmentCoverageRate,

    CAST
    (
        O.SplitShipmentOrders * 100.0
        / NULLIF(O.OrdersWithShipments, 0)

        AS DECIMAL(9, 2)

    ) AS SplitShipmentRate,

    CAST
    (
        S.DispatchedShipments * 100.0

        / NULLIF
        (
            S.TotalShipments - S.CancelledShipments,
            0
        )

        AS DECIMAL(9, 2)

    ) AS DispatchCompletionRate,

    CAST
    (
        S.HistoricallyDeliveredShipments * 100.0
        / NULLIF(S.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS DeliverySuccessRate,

    CAST
    (
        S.ReturnedShipments * 100.0
        / NULLIF(S.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS ShipmentReturnRate,

    CAST
    (
        S.CancelledShipments * 100.0
        / NULLIF(S.TotalShipments, 0)

        AS DECIMAL(9, 2)

    ) AS CancellationRate,

    CAST
    (
        S.TotalReturnedQuantity * 100.0
        / NULLIF(S.TotalShippedQuantity, 0)

        AS DECIMAL(9, 2)

    ) AS ProductReturnRate,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    COALESCE(S.OnTimeDeliveries, 0)
        AS OnTimeDeliveries,

    COALESCE(S.LateDeliveries, 0)
        AS LateDeliveries,

    COALESCE(S.OverdueShipments, 0)
        AS OverdueShipments,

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

    CAST
    (
        S.AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    CAST
    (
        S.AverageDeliverySeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryDays,

    CAST
    (
        S.FastestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestDeliveryHours,

    CAST
    (
        S.SlowestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestDeliveryHours,

    --------------------------------------------------
    -- TRACKING PERFORMANCE
    --------------------------------------------------

    COALESCE(S.TrackedShipments, 0)
        AS TrackedShipments,

    CAST
    (
        S.TrackedShipments * 100.0
        / NULLIF(S.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS TrackingCoverageRate,

    COALESCE(T.TotalTrackingEvents, 0)
        AS TotalTrackingEvents,

    COALESCE(T.TotalStatusChangeEvents, 0)
        AS TotalStatusChangeEvents,

    COALESCE(T.CustomerVisibleEvents, 0)
        AS CustomerVisibleEvents,

    COALESCE(T.TotalDeliveryAttempts, 0)
        AS TotalDeliveryAttempts,

    COALESCE(T.TotalFailureEvents, 0)
        AS TotalFailureEvents,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    COALESCE(F.TotalOrderShippingCharges, 0)
        AS TotalOrderShippingCharges,

    COALESCE(F.TotalShippingCharges, 0)
        AS TotalShippingCharges,

    F.ShippingChargeAllocationDifference,

    COALESCE(F.TotalActualShippingCost, 0)
        AS TotalActualShippingCost,

    COALESCE(F.KnownCostShippingGrossProfit, 0)
        AS KnownCostShippingGrossProfit,

    F.ShippingGrossMarginPercentage,

    F.ShippingCostRecoveryRate,

    F.AverageDispatchedShippingCost,

    F.ShippingCostPerProduct,

    F.ShippingCostPerKg,

    F.DispatchedCostCoverageRate,

    COALESCE(F.DispatchedShipmentsWithUnknownCost, 0)
        AS DispatchedShipmentsWithUnknownCost,

    --------------------------------------------------
    -- FREE SHIPPING
    --------------------------------------------------

    COALESCE(F.FreeShippingShipments, 0)
        AS FreeShippingShipments,

    COALESCE(F.FreeShippingCost, 0)
        AS FreeShippingCost,

    F.FreeShippingRate,

    --------------------------------------------------
    -- CASH ON DELIVERY
    --------------------------------------------------

    COALESCE(F.CashOnDeliveryShipments, 0)
        AS CashOnDeliveryShipments,

    COALESCE(F.TotalCashOnDeliveryAmount, 0)
        AS TotalCashOnDeliveryAmount,

    COALESCE(F.DeliveredCashOnDeliveryAmount, 0)
        AS DeliveredCashOnDeliveryAmount,

    COALESCE(F.OutstandingCashOnDeliveryAmount, 0)
        AS OutstandingCashOnDeliveryAmount,

    --------------------------------------------------
    -- DATA CONSISTENCY
    --------------------------------------------------

    COALESCE(F.CurrencyMismatchCount, 0)
        AS CurrencyMismatchCount,

    F.ShippingFinancialStatus,

    --------------------------------------------------
    -- COMPANY SHIPPING HEALTH STATUS
    --------------------------------------------------

    CASE

        WHEN COALESCE(O.OrdersRequiringConsistencyReview, 0) > 0
             OR COALESCE(F.CurrencyMismatchCount, 0) > 0
            THEN 'DATA_REVIEW_REQUIRED'

        WHEN COALESCE(S.TotalShipments, 0) = 0
            THEN 'NO_SHIPPING_ACTIVITY'

        WHEN COALESCE(S.FailedDeliveryShipments, 0) > 0
            THEN 'DELIVERY_EXCEPTIONS'

        WHEN COALESCE(S.OverdueShipments, 0) > 0
            THEN 'OVERDUE_SHIPMENTS'

        WHEN COALESCE(F.DispatchedShipmentsWithUnknownCost, 0) > 0
            THEN 'INCOMPLETE_COST_DATA'

        WHEN COALESCE(S.ReturningShipments, 0) > 0
            THEN 'RETURNS_IN_PROGRESS'

        WHEN COALESCE(O.LegacyOrders, 0) > 0
            THEN 'LEGACY_ORDER_REVIEW'

        WHEN COALESCE(S.ActiveShipments, 0) > 0
            THEN 'ACTIVE_OPERATIONS'

        ELSE 'NO_DETECTED_EXCEPTIONS'

    END AS CompanyShippingHealthStatus,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    S.FirstShipmentCreatedAt,
    S.LatestShipmentCreatedAt,
    S.LatestShipmentDispatchedAt,
    S.LatestShipmentDeliveredAt,
    T.LatestTrackingEventAt,

    SYSUTCDATETIME() AS ReportGeneratedAt

FROM Currencies AS C

CROSS JOIN CarrierMetrics AS CM

CROSS JOIN MethodMetrics AS MM

LEFT JOIN OrderMetrics AS O
    ON C.CurrencyCode COLLATE Latin1_General_100_BIN2
        = O.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN ShipmentMetrics AS S
    ON C.CurrencyCode COLLATE Latin1_General_100_BIN2
        = S.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN TrackingMetrics AS T
    ON C.CurrencyCode COLLATE Latin1_General_100_BIN2
        = T.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN dbo.vw_ShippingFinancialSummary AS F
    ON C.CurrencyCode COLLATE Latin1_General_100_BIN2
        = F.CurrencyCode COLLATE Latin1_General_100_BIN2;
GO

IF OBJECT_ID('dbo.vw_CompanyShippingSummary', 'V') IS NULL
    THROW 52901, 'Company Shipping Summary view was not created.', 1;

PRINT 'vw_CompanyShippingSummary exists.';
GO