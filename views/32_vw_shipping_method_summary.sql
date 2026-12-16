USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_ShippingMethodSummary
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_ShippingMethodSummary
AS

WITH MethodMetrics AS
(
    SELECT

        ShippingMethodId,
        CurrencyCode,

        --------------------------------------------------
        -- SHIPMENT COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalShipments,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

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

        --------------------------------------------------
        -- PACKAGE AND PRODUCT METRICS
        --------------------------------------------------

        SUM(CAST(PackageCount AS BIGINT))
            AS TotalPackages,

        SUM(TotalQuantity)
            AS TotalAllocatedQuantity,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM(TotalDeliveredQuantity)
            AS TotalDeliveredQuantity,

        SUM(TotalReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(NetShippedQuantity)
            AS NetShippedQuantity,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN PackageWeightKg
                ELSE 0
            END
        ) AS TotalDispatchedWeightKg,

        AVG
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN PackageWeightKg
                ELSE NULL
            END
        ) AS AverageDispatchedWeightKg,

        --------------------------------------------------
        -- DELIVERY PERFORMANCE
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN DeliveredAt IS NOT NULL

                     AND EstimatedDeliveryEndDate
                         IS NOT NULL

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

                     AND EstimatedDeliveryEndDate
                         IS NOT NULL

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

        SUM
        (
            CASE
                WHEN DeliveryFailedAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShipmentsWithDeliveryFailure,

        --------------------------------------------------
        -- DELIVERY DURATION
        --------------------------------------------------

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
        -- FINANCIAL METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShipmentStatus <> 'CANCELLED'
                    THEN ShippingCharge
                ELSE 0
            END
        ) AS TotalShippingCharges,

        SUM
        (
            COALESCE(ActualShippingCost, 0)
        ) AS TotalActualShippingCost,

        COUNT_BIG(ActualShippingCost)
            AS ShipmentsWithKnownCost,

        AVG(ActualShippingCost)
            AS AverageShippingCost,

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

                WHEN ShipmentStatus <> 'CANCELLED'
                     AND ShippingCharge = 0

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS FreeShippingShipments,

        --------------------------------------------------
        -- CASH ON DELIVERY
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN IsCashOnDelivery = 1
                     AND ShipmentStatus <> 'CANCELLED'

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS CashOnDeliveryShipments,

        SUM
        (
            CASE

                WHEN IsCashOnDelivery = 1
                     AND ShipmentStatus <> 'CANCELLED'

                    THEN CashOnDeliveryAmount

                ELSE 0

            END
        ) AS TotalCashOnDeliveryAmount

    FROM dbo.vw_ShipmentOverview

    GROUP BY
        ShippingMethodId,
        CurrencyCode
)

SELECT

    --------------------------------------------------
    -- SHIPPING METHOD INFORMATION
    --------------------------------------------------

    SM.ShippingMethodId,
    SM.MethodCode,
    SM.MethodName,
    SM.ServiceType,
    SM.ShippingScope,

    SM.IsActive AS IsMethodActive,

    --------------------------------------------------
    -- CARRIER INFORMATION
    --------------------------------------------------

    SC.ShippingCarrierId,
    SC.CarrierCode,
    SC.CarrierName,

    SC.IsActive AS IsCarrierActive,

    --------------------------------------------------
    -- SHIPPING METHOD CONFIGURATION
    --------------------------------------------------

    SM.CurrencyCode AS ConfiguredCurrencyCode,

    COALESCE(M.CurrencyCode, SM.CurrencyCode)
        AS CurrencyCode,

    SM.BaseShippingCost,
    SM.AdditionalCostPerKg,
    SM.FreeShippingThreshold,

    SM.MinimumDeliveryDays,
    SM.MaximumDeliveryDays,
    SM.MaximumWeightKg,

    SM.SupportsCashOnDelivery,
    SM.SupportsTracking,
    SM.RequiresSignature,

    --------------------------------------------------
    -- SHIPMENT METRICS
    --------------------------------------------------

    COALESCE(M.TotalShipments, 0)
        AS TotalShipments,

    COALESCE(M.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(M.ActiveShipments, 0)
        AS ActiveShipments,

    COALESCE(M.DispatchedShipments, 0)
        AS DispatchedShipments,

    COALESCE(M.InTransitShipments, 0)
        AS InTransitShipments,

    COALESCE(M.DeliveredShipments, 0)
        AS DeliveredShipments,

    COALESCE(M.HistoricallyDeliveredShipments, 0)
        AS HistoricallyDeliveredShipments,

    COALESCE(M.FailedDeliveryShipments, 0)
        AS FailedDeliveryShipments,

    COALESCE(M.ReturningShipments, 0)
        AS ReturningShipments,

    COALESCE(M.ReturnedShipments, 0)
        AS ReturnedShipments,

    COALESCE(M.CancelledShipments, 0)
        AS CancelledShipments,

    --------------------------------------------------
    -- PACKAGE AND PRODUCT METRICS
    --------------------------------------------------

    COALESCE(M.TotalPackages, 0)
        AS TotalPackages,

    COALESCE(M.TotalAllocatedQuantity, 0)
        AS TotalAllocatedQuantity,

    COALESCE(M.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(M.TotalDeliveredQuantity, 0)
        AS TotalDeliveredQuantity,

    COALESCE(M.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(M.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(M.TotalDispatchedWeightKg, 0)
        AS TotalDispatchedWeightKg,

    CAST
    (
        M.AverageDispatchedWeightKg
        AS DECIMAL(19, 3)

    ) AS AverageDispatchedWeightKg,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    COALESCE(M.OnTimeDeliveries, 0)
        AS OnTimeDeliveries,

    COALESCE(M.LateDeliveries, 0)
        AS LateDeliveries,

    COALESCE(M.OverdueShipments, 0)
        AS OverdueShipments,

    COALESCE(M.ShipmentsWithDeliveryFailure, 0)
        AS ShipmentsWithDeliveryFailure,

    --------------------------------------------------
    -- PERFORMANCE RATES
    --------------------------------------------------

    CAST
    (
        M.HistoricallyDeliveredShipments * 100.0
        / NULLIF(M.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS DeliverySuccessRate,

    CAST
    (
        M.OnTimeDeliveries * 100.0
        / NULLIF
        (
            M.OnTimeDeliveries + M.LateDeliveries,
            0
        )

        AS DECIMAL(9, 2)

    ) AS OnTimeDeliveryRate,

    CAST
    (
        M.ShipmentsWithDeliveryFailure * 100.0
        / NULLIF(M.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS DeliveryFailureRate,

    CAST
    (
        M.ReturnedShipments * 100.0
        / NULLIF(M.DispatchedShipments, 0)

        AS DECIMAL(9, 2)

    ) AS ShipmentReturnRate,

    CAST
    (
        M.CancelledShipments * 100.0
        / NULLIF(M.TotalShipments, 0)

        AS DECIMAL(9, 2)

    ) AS CancellationRate,

    --------------------------------------------------
    -- DELIVERY DURATION
    --------------------------------------------------

    CAST
    (
        M.AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    CAST
    (
        M.AverageDeliverySeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryDays,

    CAST
    (
        M.FastestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestDeliveryHours,

    CAST
    (
        M.SlowestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestDeliveryHours,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    COALESCE(M.TotalShippingCharges, 0)
        AS TotalShippingCharges,

    COALESCE(M.TotalActualShippingCost, 0)
        AS TotalActualShippingCost,

    COALESCE(M.ShipmentsWithKnownCost, 0)
        AS ShipmentsWithKnownCost,

    CAST
    (
        M.AverageShippingCost
        AS DECIMAL(19, 2)

    ) AS AverageShippingCost,

    COALESCE(M.KnownCostShippingGrossProfit, 0)
        AS KnownCostShippingGrossProfit,

    COALESCE(M.FreeShippingShipments, 0)
        AS FreeShippingShipments,

    CAST
    (
        M.FreeShippingShipments * 100.0
        / NULLIF
        (
            M.TotalShipments - M.CancelledShipments,
            0
        )

        AS DECIMAL(9, 2)

    ) AS FreeShippingRate,

    --------------------------------------------------
    -- CASH ON DELIVERY
    --------------------------------------------------

    COALESCE(M.CashOnDeliveryShipments, 0)
        AS CashOnDeliveryShipments,

    COALESCE(M.TotalCashOnDeliveryAmount, 0)
        AS TotalCashOnDeliveryAmount,

    --------------------------------------------------
    -- METHOD AVAILABILITY
    --------------------------------------------------

    CASE

        WHEN SC.IsActive = 0
            THEN 'CARRIER_INACTIVE'

        WHEN SM.IsActive = 0
            THEN 'METHOD_INACTIVE'

        ELSE 'AVAILABLE'

    END AS MethodAvailabilityStatus,

    --------------------------------------------------
    -- METHOD PERFORMANCE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN COALESCE(M.TotalShipments, 0) = 0
            THEN 'NO_SHIPMENT_ACTIVITY'

        WHEN COALESCE(M.DispatchedShipments, 0) = 0
            THEN 'NO_DISPATCH_ACTIVITY'

        WHEN COALESCE(M.OnTimeDeliveries, 0)
             + COALESCE(M.LateDeliveries, 0) < 10
            THEN 'INSUFFICIENT_DELIVERY_DATA'

        WHEN M.OnTimeDeliveries * 100.0
             / NULLIF
             (
                 M.OnTimeDeliveries + M.LateDeliveries,
                 0
             ) >= 95
            THEN 'EXCELLENT'

        WHEN M.OnTimeDeliveries * 100.0
             / NULLIF
             (
                 M.OnTimeDeliveries + M.LateDeliveries,
                 0
             ) >= 85
            THEN 'GOOD'

        WHEN M.OnTimeDeliveries * 100.0
             / NULLIF
             (
                 M.OnTimeDeliveries + M.LateDeliveries,
                 0
             ) >= 70
            THEN 'AVERAGE'

        ELSE 'NEEDS_IMPROVEMENT'

    END AS MethodPerformanceStatus,

    SM.CreatedAt,
    SM.UpdatedAt

FROM dbo.ShippingMethods AS SM

INNER JOIN dbo.ShippingCarriers AS SC
    ON SM.ShippingCarrierId = SC.ShippingCarrierId

LEFT JOIN MethodMetrics AS M
    ON SM.ShippingMethodId = M.ShippingMethodId;
GO

PRINT 'vw_ShippingMethodSummary created successfully.';
GO