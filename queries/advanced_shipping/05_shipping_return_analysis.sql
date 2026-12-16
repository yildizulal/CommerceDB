USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Shipping Return Analysis
-- MODULE: Shipping Management
--------------------------------------------------

DECLARE @CurrentDateTime DATETIME2(0) = SYSUTCDATETIME();

--------------------------------------------------
-- SHIPMENT RETURN DATA
--------------------------------------------------

;WITH ShipmentReturnData AS
(
    SELECT

        ShipmentId,
        ShipmentNumber,
        ShipmentStatus,

        OrderId,
        OrderNumber,
        CustomerId,

        ShippingCarrierId,
        CarrierCode,
        CarrierName,

        ShippingMethodId,
        MethodCode,
        MethodName,

        ServiceType,
        ShippingScope,

        WarehouseId,
        WarehouseName,

        CurrencyCode,

        TotalShippedQuantity,
        TotalDeliveredQuantity,
        TotalReturnedQuantity,
        NetShippedQuantity,

        ShippingCharge,
        ActualShippingCost,
        ShippingGrossProfit,

        DeliveryFailureReason,
        ReturnReason,

        ShippedAt,
        DeliveredAt,
        DeliveryFailedAt,
        ReturningAt,
        ReturnedAt,

        --------------------------------------------------
        -- RETURN CLASSIFICATION
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus IN
            (
                'RETURNING',
                'RETURNED'
            )

            AND DeliveredAt IS NOT NULL

                THEN 'POST_DELIVERY_RETURN'

            WHEN ShipmentStatus IN
            (
                'RETURNING',
                'RETURNED'
            )

            AND DeliveredAt IS NULL

                THEN 'PRE_DELIVERY_RETURN'

            ELSE 'NO_RETURN'

        END AS ReturnCategory,

        --------------------------------------------------
        -- RETURN PROCESSING DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            ReturningAt,
            ReturnedAt

        ) AS ReturnProcessingSeconds,

        --------------------------------------------------
        -- DELIVERY TO RETURN DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            DeliveredAt,
            ReturningAt

        ) AS DeliveryToReturnSeconds,

        --------------------------------------------------
        -- TOTAL SHIPMENT LIFECYCLE
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            ShippedAt,
            ReturnedAt

        ) AS ShipmentReturnLifecycleSeconds,

        --------------------------------------------------
        -- ACTIVE RETURN DURATION
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus = 'RETURNING'

                THEN DATEDIFF_BIG
                (
                    SECOND,
                    ReturningAt,
                    @CurrentDateTime
                )

        END AS ActiveReturnSeconds

    FROM dbo.vw_ShipmentOverview

    WHERE ShippedAt IS NOT NULL
      AND ShipmentStatus <> 'CANCELLED'
),

--------------------------------------------------
-- RETURN METRICS
--------------------------------------------------

ReturnMetrics AS
(
    SELECT

        ShippingCarrierId,
        CarrierCode,
        CarrierName,

        ShippingMethodId,
        MethodCode,
        MethodName,

        ServiceType,
        ShippingScope,
        CurrencyCode,

        --------------------------------------------------
        -- SHIPMENT VOLUME
        --------------------------------------------------

        COUNT_BIG(*) AS DispatchedShipments,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        SUM
        (
            CASE
                WHEN DeliveredAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS HistoricallyDeliveredShipments,

        --------------------------------------------------
        -- RETURN VOLUME
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShipmentStatus IN
                (
                    'RETURNING',
                    'RETURNED'
                )
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS TotalReturnInitiatedShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNING'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS ActiveReturnShipments,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS CompletedReturnShipments,

        COUNT
        (
            DISTINCT CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN OrderId
            END

        ) AS OrdersWithCompletedShipmentReturns,

        --------------------------------------------------
        -- RETURN CLASSIFICATION
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ReturnCategory = 'PRE_DELIVERY_RETURN'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS PreDeliveryReturns,

        SUM
        (
            CASE
                WHEN ReturnCategory = 'POST_DELIVERY_RETURN'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS PostDeliveryReturns,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                     AND DeliveredAt IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS CompletedPostDeliveryReturns,

        SUM
        (
            CASE
                WHEN ShipmentStatus IN
                (
                    'RETURNING',
                    'RETURNED'
                )
                AND DeliveryFailedAt IS NOT NULL

                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS ReturnsWithDeliveryFailureHistory,

        --------------------------------------------------
        -- PRODUCT QUANTITIES
        --------------------------------------------------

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
                WHEN ShipmentStatus = 'RETURNING'

                    THEN
                        TotalShippedQuantity
                        - TotalReturnedQuantity

                ELSE 0
            END

        ) AS PendingReturnQuantity,

        --------------------------------------------------
        -- RETURN PROCESSING PERFORMANCE
        --------------------------------------------------

        AVG
        (
            CAST
            (
                ReturnProcessingSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageReturnProcessingSeconds,

        MIN(ReturnProcessingSeconds)
            AS FastestReturnProcessingSeconds,

        MAX(ReturnProcessingSeconds)
            AS SlowestReturnProcessingSeconds,

        AVG
        (
            CAST
            (
                DeliveryToReturnSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageDeliveryToReturnSeconds,

        AVG
        (
            CAST
            (
                ShipmentReturnLifecycleSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageReturnLifecycleSeconds,

        MAX(ActiveReturnSeconds)
            AS LongestActiveReturnSeconds,

        --------------------------------------------------
        -- OVERDUE RETURN PROCESSES
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ActiveReturnSeconds >= 259200
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS OverdueReturnShipments,

        --------------------------------------------------
        -- FINANCIAL METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN ShippingCharge
                ELSE 0
            END

        ) AS ReturnedShipmentShippingCharges,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN ActualShippingCost
            END

        ) AS ReturnedShipmentShippingCost,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                     AND ActualShippingCost IS NOT NULL

                    THEN ShippingGrossProfit
            END

        ) AS KnownCostReturnedShipmentGrossProfit,

        AVG
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN ActualShippingCost
            END

        ) AS AverageReturnedShipmentCost,

        --------------------------------------------------
        -- COST DATA COMPLETENESS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                     AND ActualShippingCost IS NOT NULL

                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS ReturnedShipmentsWithKnownCost,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                     AND ActualShippingCost IS NULL

                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS ReturnedShipmentsWithUnknownCost,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        MIN(ReturningAt)
            AS FirstReturnInitiatedAt,

        MAX(ReturningAt)
            AS LatestReturnInitiatedAt,

        MAX(ReturnedAt)
            AS LatestReturnCompletedAt

    FROM ShipmentReturnData

    GROUP BY

        ShippingCarrierId,
        CarrierCode,
        CarrierName,

        ShippingMethodId,
        MethodCode,
        MethodName,

        ServiceType,
        ShippingScope,
        CurrencyCode
),

--------------------------------------------------
-- RETURN RATE CALCULATIONS
--------------------------------------------------

ReturnRates AS
(
    SELECT

        *,

        --------------------------------------------------
        -- RETURN INITIATION RATE
        --------------------------------------------------

        CAST
        (
            TotalReturnInitiatedShipments * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS ReturnInitiationRate,

        --------------------------------------------------
        -- COMPLETED SHIPMENT RETURN RATE
        --------------------------------------------------

        CAST
        (
            CompletedReturnShipments * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS ShipmentReturnRate,

        --------------------------------------------------
        -- PRODUCT RETURN RATE
        --------------------------------------------------

        CAST
        (
            TotalReturnedQuantity * 100.0

            / NULLIF(TotalShippedQuantity, 0)

            AS DECIMAL(9, 2)

        ) AS ProductReturnRate,

        --------------------------------------------------
        -- RETURN COMPLETION RATE
        --------------------------------------------------

        CAST
        (
            CompletedReturnShipments * 100.0

            / NULLIF
            (
                TotalReturnInitiatedShipments,
                0
            )

            AS DECIMAL(9, 2)

        ) AS ReturnCompletionRate,

        --------------------------------------------------
        -- POST DELIVERY RETURN RATE
        --------------------------------------------------

        CAST
        (
            CompletedPostDeliveryReturns * 100.0

            / NULLIF
            (
                HistoricallyDeliveredShipments,
                0
            )

            AS DECIMAL(9, 2)

        ) AS PostDeliveryReturnRate,

        --------------------------------------------------
        -- RETURN COST COVERAGE
        --------------------------------------------------

        CAST
        (
            ReturnedShipmentsWithKnownCost * 100.0

            / NULLIF(CompletedReturnShipments, 0)

            AS DECIMAL(9, 2)

        ) AS ReturnCostCoverageRate

    FROM ReturnMetrics
),

--------------------------------------------------
-- RETURN PERFORMANCE RANKINGS
--------------------------------------------------

ReturnRankings AS
(
    SELECT

        *,

        DENSE_RANK() OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType

            ORDER BY ShipmentReturnRate ASC

        ) AS ReturnPerformanceRank,

        CASE

            WHEN AverageReturnProcessingSeconds IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY

                    CurrencyCode,
                    ShippingScope,
                    ServiceType

                ORDER BY

                    CASE
                        WHEN AverageReturnProcessingSeconds IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    AverageReturnProcessingSeconds ASC
            )

        END AS ReturnProcessingSpeedRank

    FROM ReturnRates
)

--------------------------------------------------
-- FINAL SHIPPING RETURN REPORT
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- CARRIER AND METHOD INFORMATION
    --------------------------------------------------

    CarrierCode,
    CarrierName,

    MethodCode,
    MethodName,

    ServiceType,
    ShippingScope,
    CurrencyCode,

    --------------------------------------------------
    -- SHIPMENT VOLUME
    --------------------------------------------------

    DispatchedShipments,
    TotalOrders,
    HistoricallyDeliveredShipments,

    --------------------------------------------------
    -- RETURN VOLUME
    --------------------------------------------------

    TotalReturnInitiatedShipments,
    ActiveReturnShipments,
    CompletedReturnShipments,
    OrdersWithCompletedShipmentReturns,

    PreDeliveryReturns,
    PostDeliveryReturns,
    CompletedPostDeliveryReturns,
    ReturnsWithDeliveryFailureHistory,

    --------------------------------------------------
    -- PRODUCT QUANTITIES
    --------------------------------------------------

    TotalShippedQuantity,
    TotalDeliveredQuantity,
    TotalReturnedQuantity,
    NetShippedQuantity,
    PendingReturnQuantity,

    --------------------------------------------------
    -- RETURN RATES
    --------------------------------------------------

    ReturnInitiationRate,
    ShipmentReturnRate,
    ProductReturnRate,
    ReturnCompletionRate,
    PostDeliveryReturnRate,

    --------------------------------------------------
    -- RETURN PROCESSING PERFORMANCE
    --------------------------------------------------

    CAST
    (
        AverageReturnProcessingSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageReturnProcessingHours,

    CAST
    (
        AverageReturnProcessingSeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageReturnProcessingDays,

    CAST
    (
        FastestReturnProcessingSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestReturnProcessingHours,

    CAST
    (
        SlowestReturnProcessingSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestReturnProcessingHours,

    CAST
    (
        AverageDeliveryToReturnSeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryToReturnDays,

    CAST
    (
        AverageReturnLifecycleSeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageReturnLifecycleDays,

    CAST
    (
        LongestActiveReturnSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS LongestActiveReturnHours,

    OverdueReturnShipments,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    ReturnedShipmentShippingCharges,

    ReturnedShipmentShippingCost,

    KnownCostReturnedShipmentGrossProfit,

    CAST
    (
        AverageReturnedShipmentCost
        AS DECIMAL(19, 2)

    ) AS AverageReturnedShipmentCost,

    ReturnedShipmentsWithKnownCost,
    ReturnedShipmentsWithUnknownCost,
    ReturnCostCoverageRate,

    --------------------------------------------------
    -- PERFORMANCE RANKINGS
    --------------------------------------------------

    ReturnPerformanceRank,
    ReturnProcessingSpeedRank,

    --------------------------------------------------
    -- DATA RELIABILITY
    --------------------------------------------------

    CASE

        WHEN DispatchedShipments < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN DispatchedShipments < 30
            THEN 'LIMITED_SAMPLE'

        WHEN DispatchedShipments < 100
            THEN 'MODERATE_SAMPLE'

        ELSE 'LARGE_SAMPLE'

    END AS DataReliabilityStatus,

    --------------------------------------------------
    -- RETURN PERFORMANCE STATUS
    --------------------------------------------------

    CASE

        WHEN OverdueReturnShipments > 0
            THEN 'OVERDUE_RETURN_PROCESS'

        WHEN ActiveReturnShipments > 0
            THEN 'RETURNS_IN_PROGRESS'

        WHEN ReturnedShipmentsWithUnknownCost > 0
            THEN 'INCOMPLETE_COST_DATA'

        WHEN DispatchedShipments < 10
            THEN 'PRELIMINARY_RESULT'

        WHEN TotalReturnInitiatedShipments = 0
            THEN 'NO_RECORDED_RETURNS'

        WHEN ShipmentReturnRate >= 20
            THEN 'CRITICAL_RETURN_RATE'

        WHEN ShipmentReturnRate >= 10
            THEN 'HIGH_RETURN_RATE'

        WHEN ShipmentReturnRate >= 5
            THEN 'MODERATE_RETURN_RATE'

        ELSE 'LOW_RETURN_RATE'

    END AS ReturnPerformanceStatus,

    --------------------------------------------------
    -- BUSINESS RECOMMENDATION
    --------------------------------------------------

    CASE

        WHEN OverdueReturnShipments > 0
            THEN 'EXPEDITE_RETURN_PROCESS'

        WHEN ActiveReturnShipments > 0
            THEN 'MONITOR_ACTIVE_RETURNS'

        WHEN ReturnedShipmentsWithUnknownCost > 0
            THEN 'COMPLETE_RETURN_COST_DATA'

        WHEN DispatchedShipments < 10
            THEN 'COLLECT_MORE_DATA'

        WHEN ShipmentReturnRate >= 20
            THEN 'INVESTIGATE_RETURN_ROOT_CAUSES'

        WHEN ShipmentReturnRate >= 10
            THEN 'REVIEW_SHIPPING_AND_RETURN_PROCESS'

        WHEN ShipmentReturnRate >= 5
            THEN 'MONITOR_RETURN_TRENDS'

        ELSE 'CONTINUE_NORMAL_MONITORING'

    END AS BusinessRecommendation,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    FirstReturnInitiatedAt,
    LatestReturnInitiatedAt,
    LatestReturnCompletedAt,

    @CurrentDateTime AS ReportGeneratedAt

FROM ReturnRankings

ORDER BY

    CurrencyCode,
    ShippingScope,
    ServiceType,
    ShipmentReturnRate DESC,
    CarrierName,
    MethodName;
GO