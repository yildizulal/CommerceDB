USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Warehouse Shipping Performance
-- MODULE: Shipping Management
--------------------------------------------------

DECLARE @CurrentDateTime DATETIME2(0) = SYSUTCDATETIME();

--------------------------------------------------
-- WAREHOUSE SHIPMENT DATA
--------------------------------------------------

;WITH WarehouseShipmentData AS
(
    SELECT

        ShipmentId,
        OrderId,

        WarehouseId,
        ShippingCarrierId,
        ShippingMethodId,

        CurrencyCode,
        ShipmentStatus,
        ShippingScope,

        PackageCount,
        PackageWeightKg,

        TotalQuantity,
        TotalShippedQuantity,
        TotalDeliveredQuantity,
        TotalReturnedQuantity,
        NetShippedQuantity,
        RemainingShipmentQuantity,

        ShippingCharge,
        ActualShippingCost,
        ShippingGrossProfit,

        IsActiveShipment,
        IsCancelled,
        IsReturning,
        IsReturned,
        IsDeliveryFailed,

        DeliveryPerformanceStatus,

        CreatedAt,
        PreparingAt,
        ReadyToShipAt,
        ShippedAt,
        DeliveredAt,

        --------------------------------------------------
        -- WAREHOUSE PREPARATION DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            PreparingAt,
            ReadyToShipAt

        ) AS PreparationSeconds,

        --------------------------------------------------
        -- WAREHOUSE DISPATCH DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            CreatedAt,
            ShippedAt

        ) AS DispatchProcessingSeconds,

        --------------------------------------------------
        -- READY TO DISPATCH DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            ReadyToShipAt,
            ShippedAt

        ) AS ReadyToDispatchSeconds,

        --------------------------------------------------
        -- DELIVERY DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            ShippedAt,
            DeliveredAt

        ) AS DeliverySeconds,

        --------------------------------------------------
        -- WAREHOUSE BACKLOG DURATION
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus IN
            (
                'PENDING',
                'PREPARING',
                'READY_TO_SHIP'
            )

            THEN DATEDIFF_BIG
            (
                SECOND,
                CreatedAt,
                @CurrentDateTime
            )

        END AS BacklogAgeSeconds

    FROM dbo.vw_ShipmentOverview
),

--------------------------------------------------
-- WAREHOUSE PERFORMANCE METRICS
--------------------------------------------------

WarehouseMetrics AS
(
    SELECT

        WarehouseId,
        CurrencyCode,

        --------------------------------------------------
        -- SHIPMENT VOLUME
        --------------------------------------------------

        COUNT_BIG(*) AS TotalShipments,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        COUNT(DISTINCT ShippingCarrierId)
            AS UsedCarriers,

        COUNT(DISTINCT ShippingMethodId)
            AS UsedShippingMethods,

        SUM(CAST(IsActiveShipment AS BIGINT))
            AS ActiveShipments,

        SUM(CAST(IsCancelled AS BIGINT))
            AS CancelledShipments,

        SUM(CAST(IsReturning AS BIGINT))
            AS ReturningShipments,

        SUM(CAST(IsReturned AS BIGINT))
            AS ReturnedShipments,

        SUM(CAST(IsDeliveryFailed AS BIGINT))
            AS FailedDeliveryShipments,

        --------------------------------------------------
        -- WAREHOUSE BACKLOG
        --------------------------------------------------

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

                WHEN ShipmentStatus IN
                (
                    'PENDING',
                    'PREPARING',
                    'READY_TO_SHIP'
                )

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS BacklogShipments,

        SUM
        (
            CASE
                WHEN BacklogAgeSeconds >= 86400
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS DelayedBacklogShipments,

        MAX(BacklogAgeSeconds)
            AS OldestBacklogSeconds,

        --------------------------------------------------
        -- DISPATCH AND DELIVERY METRICS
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

        SUM
        (
            CASE
                WHEN DeliveryPerformanceStatus = 'OVERDUE'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS OverdueShipments,

        --------------------------------------------------
        -- PACKAGE AND PRODUCT QUANTITIES
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN CAST(PackageCount AS BIGINT)
                ELSE 0
            END

        ) AS TotalDispatchedPackages,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN PackageWeightKg
                ELSE 0
            END

        ) AS TotalDispatchedWeightKg,

        SUM
        (
            CASE
                WHEN IsCancelled = 0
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
        -- WAREHOUSE PROCESSING PERFORMANCE
        --------------------------------------------------

        AVG
        (
            CASE
                WHEN ShippedAt IS NOT NULL

                    THEN CAST
                    (
                        PreparationSeconds
                        AS DECIMAL(19, 2)
                    )
            END

        ) AS AveragePreparationSeconds,

        AVG
        (
            CAST
            (
                DispatchProcessingSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageDispatchProcessingSeconds,

        MIN(DispatchProcessingSeconds)
            AS FastestDispatchSeconds,

        MAX(DispatchProcessingSeconds)
            AS SlowestDispatchSeconds,

        AVG
        (
            CAST
            (
                ReadyToDispatchSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageReadyToDispatchSeconds,

        AVG
        (
            CAST
            (
                DeliverySeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageDeliverySeconds,

        --------------------------------------------------
        -- DISPATCH SLA PERFORMANCE
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN DispatchProcessingSeconds
                     BETWEEN 0 AND 86400

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS OnTimeDispatchShipments,

        SUM
        (
            CASE
                WHEN DispatchProcessingSeconds > 86400
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS LateDispatchShipments,

        --------------------------------------------------
        -- FINANCIAL PERFORMANCE
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsCancelled = 0
                    THEN ShippingCharge
                ELSE 0
            END

        ) AS TotalShippingCharges,

        SUM(ActualShippingCost)
            AS TotalRecordedShippingCost,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN ActualShippingCost
            END

        ) AS TotalDispatchedShippingCost,

        AVG
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                    THEN ActualShippingCost
            END

        ) AS AverageDispatchedShippingCost,

        SUM
        (
            CASE
                WHEN IsCancelled = 0
                     AND ActualShippingCost IS NOT NULL

                    THEN ShippingGrossProfit
            END

        ) AS KnownCostShippingGrossProfit,

        --------------------------------------------------
        -- COST DATA COMPLETENESS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                     AND ActualShippingCost IS NOT NULL

                    THEN CAST(1 AS BIGINT)

                ELSE 0
            END

        ) AS DispatchedShipmentsWithKnownCost,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                     AND ActualShippingCost IS NULL

                    THEN CAST(1 AS BIGINT)

                ELSE 0
            END

        ) AS DispatchedShipmentsWithUnknownCost,

        SUM
        (
            CASE
                WHEN ShippedAt IS NOT NULL
                     AND ActualShippingCost IS NOT NULL

                    THEN TotalShippedQuantity

                ELSE 0
            END

        ) AS KnownCostShippedQuantity,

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

    FROM WarehouseShipmentData

    GROUP BY
        WarehouseId,
        CurrencyCode
),

--------------------------------------------------
-- PERFORMANCE RATE CALCULATIONS
--------------------------------------------------

PerformanceMetrics AS
(
    SELECT

        *,

        CAST
        (
            DispatchedShipments * 100.0

            / NULLIF
            (
                TotalShipments - CancelledShipments,
                0
            )

            AS DECIMAL(9, 2)

        ) AS DispatchCompletionRate,

        CAST
        (
            OnTimeDispatchShipments * 100.0

            / NULLIF
            (
                OnTimeDispatchShipments
                + LateDispatchShipments,
                0
            )

            AS DECIMAL(9, 2)

        ) AS OnTimeDispatchRate,

        CAST
        (
            HistoricallyDeliveredShipments * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS DeliverySuccessRate,

        CAST
        (
            ReturnedShipments * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS ShipmentReturnRate,

        CAST
        (
            TotalReturnedQuantity * 100.0

            / NULLIF(TotalShippedQuantity, 0)

            AS DECIMAL(9, 2)

        ) AS ProductReturnRate,

        CAST
        (
            DelayedBacklogShipments * 100.0

            / NULLIF(BacklogShipments, 0)

            AS DECIMAL(9, 2)

        ) AS BacklogDelayRate,

        CAST
        (
            DispatchedShipmentsWithKnownCost * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS DispatchedCostCoverageRate,

        CAST
        (
            CAST
            (
                TotalDispatchedShippingCost
                AS DECIMAL(28, 2)
            )

            / NULLIF(KnownCostShippedQuantity, 0)

            AS DECIMAL(19, 2)

        ) AS ShippingCostPerProduct

    FROM WarehouseMetrics
),

--------------------------------------------------
-- WAREHOUSE PERFORMANCE RANKINGS
--------------------------------------------------

WarehouseRankings AS
(
    SELECT

        *,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY DispatchedShipments DESC

        ) AS DispatchVolumeRank,

        CASE

            WHEN AverageDispatchProcessingSeconds
                 IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN AverageDispatchProcessingSeconds
                             IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    AverageDispatchProcessingSeconds ASC
            )

        END AS DispatchSpeedRank,

        CASE

            WHEN OnTimeDispatchRate IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN OnTimeDispatchRate IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    OnTimeDispatchRate DESC
            )

        END AS OnTimeDispatchRank,

        CASE

            WHEN ShippingCostPerProduct IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN ShippingCostPerProduct IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    ShippingCostPerProduct ASC
            )

        END AS ShippingCostEfficiencyRank

    FROM PerformanceMetrics
)

--------------------------------------------------
-- FINAL WAREHOUSE SHIPPING PERFORMANCE REPORT
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- WAREHOUSE INFORMATION
    --------------------------------------------------

    W.WarehouseId,
    W.WarehouseName,
    W.IsActive AS IsWarehouseActive,

    R.CurrencyCode,

    --------------------------------------------------
    -- SHIPMENT VOLUME
    --------------------------------------------------

    COALESCE(R.TotalShipments, 0)
        AS TotalShipments,

    COALESCE(R.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(R.UsedCarriers, 0)
        AS UsedCarriers,

    COALESCE(R.UsedShippingMethods, 0)
        AS UsedShippingMethods,

    COALESCE(R.ActiveShipments, 0)
        AS ActiveShipments,

    COALESCE(R.CancelledShipments, 0)
        AS CancelledShipments,

    --------------------------------------------------
    -- WAREHOUSE BACKLOG
    --------------------------------------------------

    COALESCE(R.PendingShipments, 0)
        AS PendingShipments,

    COALESCE(R.PreparingShipments, 0)
        AS PreparingShipments,

    COALESCE(R.ReadyToShipShipments, 0)
        AS ReadyToShipShipments,

    COALESCE(R.BacklogShipments, 0)
        AS BacklogShipments,

    COALESCE(R.DelayedBacklogShipments, 0)
        AS DelayedBacklogShipments,

    R.BacklogDelayRate,

    CAST
    (
        R.OldestBacklogSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS OldestBacklogHours,

    --------------------------------------------------
    -- DISPATCH AND DELIVERY
    --------------------------------------------------

    COALESCE(R.DispatchedShipments, 0)
        AS DispatchedShipments,

    COALESCE(R.DeliveredShipments, 0)
        AS DeliveredShipments,

    COALESCE(R.HistoricallyDeliveredShipments, 0)
        AS HistoricallyDeliveredShipments,

    COALESCE(R.OverdueShipments, 0)
        AS OverdueShipments,

    COALESCE(R.FailedDeliveryShipments, 0)
        AS FailedDeliveryShipments,

    COALESCE(R.ReturningShipments, 0)
        AS ReturningShipments,

    COALESCE(R.ReturnedShipments, 0)
        AS ReturnedShipments,

    --------------------------------------------------
    -- PACKAGE AND PRODUCT QUANTITIES
    --------------------------------------------------

    COALESCE(R.TotalDispatchedPackages, 0)
        AS TotalDispatchedPackages,

    COALESCE(R.TotalDispatchedWeightKg, 0)
        AS TotalDispatchedWeightKg,

    COALESCE(R.TotalAllocatedQuantity, 0)
        AS TotalAllocatedQuantity,

    COALESCE(R.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(R.TotalDeliveredQuantity, 0)
        AS TotalDeliveredQuantity,

    COALESCE(R.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(R.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(R.RemainingShipmentQuantity, 0)
        AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- PROCESSING PERFORMANCE
    --------------------------------------------------

    CAST
    (
        R.AveragePreparationSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AveragePreparationHours,

    CAST
    (
        R.AverageDispatchProcessingSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDispatchProcessingHours,

    CAST
    (
        R.FastestDispatchSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestDispatchHours,

    CAST
    (
        R.SlowestDispatchSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestDispatchHours,

    CAST
    (
        R.AverageReadyToDispatchSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageReadyToDispatchHours,

    CAST
    (
        R.AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    --------------------------------------------------
    -- DISPATCH SLA PERFORMANCE
    --------------------------------------------------

    COALESCE(R.OnTimeDispatchShipments, 0)
        AS OnTimeDispatchShipments,

    COALESCE(R.LateDispatchShipments, 0)
        AS LateDispatchShipments,

    R.OnTimeDispatchRate,
    R.DispatchCompletionRate,
    R.DeliverySuccessRate,
    R.ShipmentReturnRate,
    R.ProductReturnRate,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    COALESCE(R.TotalShippingCharges, 0)
        AS TotalShippingCharges,

    R.TotalRecordedShippingCost,
    R.TotalDispatchedShippingCost,

    CAST
    (
        R.AverageDispatchedShippingCost
        AS DECIMAL(19, 2)

    ) AS AverageDispatchedShippingCost,

    R.KnownCostShippingGrossProfit,
    R.ShippingCostPerProduct,

    COALESCE(R.DispatchedShipmentsWithKnownCost, 0)
        AS DispatchedShipmentsWithKnownCost,

    COALESCE(R.DispatchedShipmentsWithUnknownCost, 0)
        AS DispatchedShipmentsWithUnknownCost,

    R.DispatchedCostCoverageRate,

    --------------------------------------------------
    -- PERFORMANCE RANKINGS
    --------------------------------------------------

    R.DispatchVolumeRank,
    R.DispatchSpeedRank,
    R.OnTimeDispatchRank,
    R.ShippingCostEfficiencyRank,

    --------------------------------------------------
    -- DATA RELIABILITY
    --------------------------------------------------

    CASE

        WHEN COALESCE(R.TotalShipments, 0) = 0
            THEN 'NO_SHIPPING_DATA'

        WHEN R.DispatchedShipments < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN R.DispatchedShipments < 30
            THEN 'LIMITED_SAMPLE'

        WHEN R.DispatchedShipments < 100
            THEN 'MODERATE_SAMPLE'

        ELSE 'LARGE_SAMPLE'

    END AS DataReliabilityStatus,

    --------------------------------------------------
    -- WAREHOUSE PERFORMANCE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN W.IsActive = 0
             AND COALESCE(R.ActiveShipments, 0) > 0

            THEN 'INACTIVE_WAREHOUSE_WITH_ACTIVE_SHIPMENTS'

        WHEN W.IsActive = 0
            THEN 'WAREHOUSE_INACTIVE'

        WHEN COALESCE(R.TotalShipments, 0) = 0
            THEN 'NO_SHIPPING_ACTIVITY'

        WHEN R.DelayedBacklogShipments > 0
            THEN 'DISPATCH_BACKLOG_DELAY'

        WHEN R.FailedDeliveryShipments > 0
            THEN 'DELIVERY_EXCEPTIONS'

        WHEN R.OverdueShipments > 0
            THEN 'OVERDUE_SHIPMENTS'

        WHEN R.DispatchedShipmentsWithUnknownCost > 0
            THEN 'INCOMPLETE_COST_DATA'

        WHEN R.DispatchedShipments < 10
            THEN 'PRELIMINARY_RESULT'

        WHEN R.OnTimeDispatchRate >= 95
            THEN 'EXCELLENT'

        WHEN R.OnTimeDispatchRate >= 85
            THEN 'GOOD'

        WHEN R.OnTimeDispatchRate >= 70
            THEN 'AVERAGE'

        ELSE 'NEEDS_IMPROVEMENT'

    END AS WarehouseShippingPerformanceStatus,

    --------------------------------------------------
    -- OPERATIONAL RECOMMENDATION
    --------------------------------------------------

    CASE

        WHEN W.IsActive = 0
             AND COALESCE(R.ActiveShipments, 0) > 0

            THEN 'REVIEW_ACTIVE_SHIPMENT_ASSIGNMENTS'

        WHEN W.IsActive = 0
            THEN 'WAREHOUSE_NOT_AVAILABLE'

        WHEN COALESCE(R.TotalShipments, 0) = 0
            THEN 'MONITOR_FUTURE_SHIPPING_ACTIVITY'

        WHEN R.DelayedBacklogShipments > 0
            THEN 'EXPEDITE_WAREHOUSE_DISPATCH'

        WHEN R.FailedDeliveryShipments > 0
             OR R.OverdueShipments > 0

            THEN 'COORDINATE_WITH_SHIPPING_CARRIER'

        WHEN R.DispatchedShipmentsWithUnknownCost > 0
            THEN 'COMPLETE_SHIPPING_COST_DATA'

        WHEN R.DispatchedShipments < 10
            THEN 'COLLECT_MORE_DATA'

        WHEN R.OnTimeDispatchRate < 70
            THEN 'REVIEW_WAREHOUSE_PROCESSING_WORKFLOW'

        WHEN R.OnTimeDispatchRate < 95
            THEN 'OPTIMIZE_DISPATCH_PROCESS'

        ELSE 'MAINTAIN_CURRENT_OPERATIONS'

    END AS OperationalRecommendation,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    R.FirstShipmentCreatedAt,
    R.LatestShipmentCreatedAt,
    R.LatestShipmentDispatchedAt,
    R.LatestShipmentDeliveredAt,

    @CurrentDateTime AS ReportGeneratedAt

FROM dbo.Warehouses AS W

LEFT JOIN WarehouseRankings AS R
    ON W.WarehouseId = R.WarehouseId

ORDER BY

    W.IsActive DESC,

    CASE
        WHEN R.TotalShipments IS NULL
            THEN 1
        ELSE 0
    END,

    R.CurrencyCode,
    R.DispatchVolumeRank,
    W.WarehouseId;
GO