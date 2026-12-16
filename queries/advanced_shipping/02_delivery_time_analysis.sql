USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Delivery Time Analysis
-- MODULE: Shipping Management
--------------------------------------------------

WITH DeliveryData AS
(
    SELECT

        ShipmentId,
        ShipmentNumber,
        OrderId,
        OrderNumber,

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
        ShipmentStatus,

        OrderDate,
        CreatedAt,
        PreparingAt,
        ReadyToShipAt,
        ShippedAt,
        DeliveredAt,

        EstimatedDeliveryStartDate,
        EstimatedDeliveryEndDate,

        --------------------------------------------------
        -- ORDER TO SHIPMENT CREATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            OrderDate,
            CreatedAt

        ) AS OrderToShipmentSeconds,

        --------------------------------------------------
        -- PREPARATION DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            PreparingAt,
            ReadyToShipAt

        ) AS PreparationSeconds,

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
        -- TOTAL PROCESSING DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            CreatedAt,
            ShippedAt

        ) AS ShipmentProcessingSeconds,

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
        -- TOTAL ORDER TO DELIVERY DURATION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            OrderDate,
            DeliveredAt

        ) AS OrderToDeliverySeconds,

        --------------------------------------------------
        -- DELIVERY SCHEDULE DIFFERENCE
        --------------------------------------------------

        DATEDIFF
        (
            DAY,
            EstimatedDeliveryEndDate,
            CAST(DeliveredAt AS DATE)

        ) AS DeliveryScheduleDifferenceDays,

        --------------------------------------------------
        -- DELIVERY SCHEDULE CLASSIFICATION
        --------------------------------------------------

        CASE

            WHEN EstimatedDeliveryEndDate IS NULL
                THEN 'NO_ESTIMATE'

            WHEN CAST(DeliveredAt AS DATE)
                 > EstimatedDeliveryEndDate
                THEN 'LATE'

            WHEN EstimatedDeliveryStartDate IS NOT NULL

                 AND CAST(DeliveredAt AS DATE)
                     < EstimatedDeliveryStartDate
                THEN 'EARLY'

            ELSE 'ON_TIME'

        END AS DeliveryScheduleStatus

    FROM dbo.vw_ShipmentOverview

    WHERE ShippedAt IS NOT NULL
      AND DeliveredAt IS NOT NULL
),

--------------------------------------------------
-- STATISTICAL DELIVERY ANALYSIS
--------------------------------------------------

DeliveryStatistics AS
(
    SELECT

        *,

        PERCENTILE_CONT(0.50)
        WITHIN GROUP
        (
            ORDER BY DeliverySeconds
        )
        OVER
        (
            PARTITION BY
                ShippingCarrierId,
                ShippingMethodId,
                ShippingScope,
                CurrencyCode

        ) AS MedianDeliverySeconds,

        PERCENTILE_CONT(0.90)
        WITHIN GROUP
        (
            ORDER BY DeliverySeconds
        )
        OVER
        (
            PARTITION BY
                ShippingCarrierId,
                ShippingMethodId,
                ShippingScope,
                CurrencyCode

        ) AS P90DeliverySeconds

    FROM DeliveryData
),

--------------------------------------------------
-- AGGREGATED DELIVERY METRICS
--------------------------------------------------

DeliveryMetrics AS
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
        -- DELIVERY VOLUME
        --------------------------------------------------

        COUNT_BIG(*) AS TotalDeliveries,

        COUNT(DISTINCT OrderId)
            AS TotalDeliveredOrders,

        COUNT(DISTINCT WarehouseId)
            AS TotalShippingWarehouses,

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS SubsequentlyReturnedShipments,

        --------------------------------------------------
        -- ORDER PROCESSING METRICS
        --------------------------------------------------

        AVG
        (
            CAST
            (
                OrderToShipmentSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageOrderToShipmentSeconds,

        AVG
        (
            CAST
            (
                PreparationSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AveragePreparationSeconds,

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
                ShipmentProcessingSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageProcessingSeconds,

        --------------------------------------------------
        -- DELIVERY DURATION METRICS
        --------------------------------------------------

        AVG
        (
            CAST
            (
                DeliverySeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageDeliverySeconds,

        MIN(DeliverySeconds)
            AS MinimumDeliverySeconds,

        MAX(DeliverySeconds)
            AS MaximumDeliverySeconds,

        MAX(MedianDeliverySeconds)
            AS MedianDeliverySeconds,

        MAX(P90DeliverySeconds)
            AS P90DeliverySeconds,

        STDEV(CAST(DeliverySeconds AS FLOAT))
            AS DeliveryStandardDeviationSeconds,

        AVG
        (
            CAST
            (
                OrderToDeliverySeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageOrderToDeliverySeconds,

        --------------------------------------------------
        -- DELIVERY SCHEDULE METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN DeliveryScheduleStatus = 'EARLY'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS EarlyDeliveries,

        SUM
        (
            CASE
                WHEN DeliveryScheduleStatus = 'ON_TIME'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS OnTimeDeliveries,

        SUM
        (
            CASE
                WHEN DeliveryScheduleStatus = 'LATE'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS LateDeliveries,

        SUM
        (
            CASE
                WHEN DeliveryScheduleStatus = 'NO_ESTIMATE'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS DeliveriesWithoutEstimate,

        --------------------------------------------------
        -- DELAY METRICS
        --------------------------------------------------

        AVG
        (
            CASE

                WHEN DeliveryScheduleDifferenceDays > 0

                    THEN CAST
                    (
                        DeliveryScheduleDifferenceDays
                        AS DECIMAL(19, 2)
                    )

            END

        ) AS AverageDelayDays,

        MAX
        (
            CASE
                WHEN DeliveryScheduleDifferenceDays > 0
                    THEN DeliveryScheduleDifferenceDays
                ELSE 0
            END

        ) AS MaximumDelayDays,

        --------------------------------------------------
        -- DELIVERY DATE RANGE
        --------------------------------------------------

        MIN(DeliveredAt)
            AS FirstDeliveryAt,

        MAX(DeliveredAt)
            AS LatestDeliveryAt

    FROM DeliveryStatistics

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
-- PERFORMANCE CALCULATIONS
--------------------------------------------------

PerformanceMetrics AS
(
    SELECT

        *,

        EarlyDeliveries
        + OnTimeDeliveries
        + LateDeliveries
            AS MeasurableDeliveries,

        CAST
        (
            (EarlyDeliveries + OnTimeDeliveries) * 100.0

            / NULLIF
            (
                EarlyDeliveries
                + OnTimeDeliveries
                + LateDeliveries,
                0
            )

            AS DECIMAL(9, 2)

        ) AS OnTimeDeliveryRate,

        CAST
        (
            LateDeliveries * 100.0

            / NULLIF
            (
                EarlyDeliveries
                + OnTimeDeliveries
                + LateDeliveries,
                0
            )

            AS DECIMAL(9, 2)

        ) AS LateDeliveryRate

    FROM DeliveryMetrics
),

--------------------------------------------------
-- DELIVERY PERFORMANCE RANKINGS
--------------------------------------------------

DeliveryRankings AS
(
    SELECT

        *,

        DENSE_RANK() OVER
        (
            PARTITION BY
                CurrencyCode,
                ShippingScope,
                ServiceType

            ORDER BY AverageDeliverySeconds ASC

        ) AS DeliverySpeedRank,

        CASE

            WHEN OnTimeDeliveryRate IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY
                    CurrencyCode,
                    ShippingScope,
                    ServiceType

                ORDER BY

                    CASE
                        WHEN OnTimeDeliveryRate IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    OnTimeDeliveryRate DESC
            )

        END AS OnTimeDeliveryRank

    FROM PerformanceMetrics
)

--------------------------------------------------
-- FINAL DELIVERY TIME REPORT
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
    -- DELIVERY VOLUME
    --------------------------------------------------

    TotalDeliveries,
    TotalDeliveredOrders,
    TotalShippingWarehouses,
    SubsequentlyReturnedShipments,

    --------------------------------------------------
    -- PROCESSING PERFORMANCE
    --------------------------------------------------

    CAST
    (
        AverageOrderToShipmentSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageOrderToShipmentHours,

    CAST
    (
        AveragePreparationSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AveragePreparationHours,

    CAST
    (
        AverageReadyToDispatchSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageReadyToDispatchHours,

    CAST
    (
        AverageProcessingSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageProcessingHours,

    --------------------------------------------------
    -- DELIVERY TIME PERFORMANCE
    --------------------------------------------------

    CAST
    (
        AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    CAST
    (
        AverageDeliverySeconds / 86400.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryDays,

    CAST
    (
        MinimumDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestDeliveryHours,

    CAST
    (
        MaximumDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestDeliveryHours,

    CAST
    (
        MedianDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS MedianDeliveryHours,

    CAST
    (
        P90DeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS P90DeliveryHours,

    CAST
    (
        DeliveryStandardDeviationSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS DeliveryStandardDeviationHours,

    CAST
    (
        AverageOrderToDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageOrderToDeliveryHours,

    --------------------------------------------------
    -- DELIVERY SCHEDULE PERFORMANCE
    --------------------------------------------------

    EarlyDeliveries,
    OnTimeDeliveries,
    LateDeliveries,
    DeliveriesWithoutEstimate,
    MeasurableDeliveries,

    OnTimeDeliveryRate,
    LateDeliveryRate,

    CAST
    (
        AverageDelayDays
        AS DECIMAL(19, 2)

    ) AS AverageDelayDays,

    MaximumDelayDays,

    --------------------------------------------------
    -- PERFORMANCE RANKINGS
    --------------------------------------------------

    DeliverySpeedRank,
    OnTimeDeliveryRank,

    --------------------------------------------------
    -- DATA RELIABILITY
    --------------------------------------------------

    CASE

        WHEN TotalDeliveries < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN TotalDeliveries < 30
            THEN 'LIMITED_SAMPLE'

        WHEN TotalDeliveries < 100
            THEN 'MODERATE_SAMPLE'

        ELSE 'LARGE_SAMPLE'

    END AS DataReliabilityStatus,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN MeasurableDeliveries = 0
            THEN 'NO_ESTIMATE_DATA'

        WHEN MeasurableDeliveries < 10
            THEN 'PRELIMINARY_RESULT'

        WHEN OnTimeDeliveryRate >= 95
            THEN 'EXCELLENT'

        WHEN OnTimeDeliveryRate >= 85
            THEN 'GOOD'

        WHEN OnTimeDeliveryRate >= 70
            THEN 'AVERAGE'

        ELSE 'NEEDS_IMPROVEMENT'

    END AS DeliveryPerformanceStatus,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    FirstDeliveryAt,
    LatestDeliveryAt

FROM DeliveryRankings

ORDER BY

    CurrencyCode,
    ShippingScope,
    ServiceType,
    DeliverySpeedRank,
    CarrierName,
    MethodName;
GO