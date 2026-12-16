USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Carrier Performance Ranking
-- MODULE: Shipping Management
--------------------------------------------------

WITH CarrierData AS
(
    SELECT

        ShippingCarrierId,
        CarrierCode,
        CarrierName,
        CurrencyCode,
        IsCarrierActive,

        TotalShipments,
        DispatchedShipments,
        DeliveredShipments,
        HistoricallyDeliveredShipments,

        ReturnedShipments,
        CancelledShipments,
        ShipmentsWithDeliveryFailure,

        OnTimeDeliveries,
        LateDeliveries,
        OverdueShipments,

        DeliverySuccessRate,
        OnTimeDeliveryRate,
        DeliveryFailureRate,
        ShipmentReturnRate,
        CancellationRate,
        TrackingCoverageRate,

        AverageDeliveryHours,
        AverageDeliveryDays,

        TotalShippingCharges,
        TotalActualShippingCost,
        AverageShippingCost,
        KnownCostShippingGrossProfit,

        CarrierPerformanceStatus,

        OnTimeDeliveries + LateDeliveries
            AS MeasurableDeliveries

    FROM dbo.vw_ShippingCarrierPerformance

    WHERE DispatchedShipments > 0
),

--------------------------------------------------
-- INDIVIDUAL PERFORMANCE RANKINGS
--------------------------------------------------

CarrierRankings AS
(
    SELECT

        *,

        --------------------------------------------------
        -- DELIVERY SUCCESS RANK
        --------------------------------------------------

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY DeliverySuccessRate DESC

        ) AS DeliverySuccessRank,

        --------------------------------------------------
        -- ON-TIME DELIVERY RANK
        --------------------------------------------------

        CASE

            WHEN OnTimeDeliveryRate IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN OnTimeDeliveryRate IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    OnTimeDeliveryRate DESC
            )

        END AS OnTimeDeliveryRank,

        --------------------------------------------------
        -- DELIVERY SPEED RANK
        --------------------------------------------------

        CASE

            WHEN AverageDeliveryHours IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN AverageDeliveryHours IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    AverageDeliveryHours ASC
            )

        END AS DeliverySpeedRank,

        --------------------------------------------------
        -- SHIPPING COST RANK
        --------------------------------------------------

        CASE

            WHEN AverageShippingCost IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN AverageShippingCost IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    AverageShippingCost ASC
            )

        END AS ShippingCostRank,

        --------------------------------------------------
        -- RETURN PERFORMANCE RANK
        --------------------------------------------------

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY ShipmentReturnRate ASC

        ) AS ReturnPerformanceRank,

        --------------------------------------------------
        -- SHIPMENT VOLUME RANK
        --------------------------------------------------

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY DispatchedShipments DESC

        ) AS ShipmentVolumeRank

    FROM CarrierData
),

--------------------------------------------------
-- WEIGHTED PERFORMANCE SCORE
--------------------------------------------------

PerformanceScores AS
(
    SELECT

        *,

        --------------------------------------------------
        -- DELIVERY SUCCESS: 35%
        --------------------------------------------------

        CAST
        (
            DeliverySuccessRate * 0.35
            AS DECIMAL(9, 2)

        ) AS DeliverySuccessScore,

        --------------------------------------------------
        -- ON-TIME DELIVERY: 30%
        --------------------------------------------------

        CAST
        (
            OnTimeDeliveryRate * 0.30
            AS DECIMAL(9, 2)

        ) AS OnTimeDeliveryScore,

        --------------------------------------------------
        -- RETURN PERFORMANCE: 15%
        --------------------------------------------------

        CAST
        (
            (100.0 - ShipmentReturnRate) * 0.15
            AS DECIMAL(9, 2)

        ) AS ReturnPerformanceScore,

        --------------------------------------------------
        -- DELIVERY RELIABILITY: 10%
        --------------------------------------------------

        CAST
        (
            (100.0 - DeliveryFailureRate) * 0.10
            AS DECIMAL(9, 2)

        ) AS DeliveryReliabilityScore,

        --------------------------------------------------
        -- TRACKING COVERAGE: 10%
        --------------------------------------------------

        CAST
        (
            TrackingCoverageRate * 0.10
            AS DECIMAL(9, 2)

        ) AS TrackingScore

    FROM CarrierRankings
),

--------------------------------------------------
-- TOTAL PERFORMANCE SCORE
--------------------------------------------------

FinalScores AS
(
    SELECT

        *,

        CAST
        (
            DeliverySuccessScore
            + OnTimeDeliveryScore
            + ReturnPerformanceScore
            + DeliveryReliabilityScore
            + TrackingScore

            AS DECIMAL(9, 2)

        ) AS OverallPerformanceScore

    FROM PerformanceScores
),

--------------------------------------------------
-- FINAL PERFORMANCE RANKING
--------------------------------------------------

FinalRankings AS
(
    SELECT

        *,

        CASE

            WHEN OverallPerformanceScore IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                PARTITION BY CurrencyCode

                ORDER BY

                    CASE
                        WHEN OverallPerformanceScore IS NULL
                            THEN 1
                        ELSE 0
                    END,

                    OverallPerformanceScore DESC
            )

        END AS OverallPerformanceRank,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY

                CASE
                    WHEN OverallPerformanceScore IS NULL
                        THEN 1
                    ELSE 0
                END,

                OverallPerformanceScore DESC,
                DispatchedShipments DESC,
                ShippingCarrierId

        ) AS ReportRowNumber

    FROM FinalScores
)

--------------------------------------------------
-- FINAL REPORT
--------------------------------------------------

SELECT

    ReportRowNumber,
    OverallPerformanceRank,

    --------------------------------------------------
    -- CARRIER INFORMATION
    --------------------------------------------------

    ShippingCarrierId,
    CarrierCode,
    CarrierName,
    CurrencyCode,
    IsCarrierActive,

    --------------------------------------------------
    -- SHIPMENT VOLUME
    --------------------------------------------------

    TotalShipments,
    DispatchedShipments,
    DeliveredShipments,
    HistoricallyDeliveredShipments,
    ReturnedShipments,
    CancelledShipments,

    ShipmentVolumeRank,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    DeliverySuccessRate,
    DeliverySuccessRank,

    OnTimeDeliveries,
    LateDeliveries,
    OverdueShipments,

    OnTimeDeliveryRate,
    OnTimeDeliveryRank,

    DeliveryFailureRate,
    ShipmentReturnRate,
    ReturnPerformanceRank,

    CancellationRate,

    --------------------------------------------------
    -- DELIVERY SPEED
    --------------------------------------------------

    AverageDeliveryHours,
    AverageDeliveryDays,
    DeliverySpeedRank,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    TotalShippingCharges,
    TotalActualShippingCost,
    AverageShippingCost,
    ShippingCostRank,
    KnownCostShippingGrossProfit,

    --------------------------------------------------
    -- TRACKING PERFORMANCE
    --------------------------------------------------

    TrackingCoverageRate,

    --------------------------------------------------
    -- WEIGHTED PERFORMANCE SCORES
    --------------------------------------------------

    DeliverySuccessScore,
    OnTimeDeliveryScore,
    ReturnPerformanceScore,
    DeliveryReliabilityScore,
    TrackingScore,

    OverallPerformanceScore,

    --------------------------------------------------
    -- DATA RELIABILITY
    --------------------------------------------------

    MeasurableDeliveries,

    CASE

        WHEN MeasurableDeliveries < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN MeasurableDeliveries < 30
            THEN 'LIMITED_SAMPLE'

        WHEN MeasurableDeliveries < 100
            THEN 'MODERATE_SAMPLE'

        ELSE 'LARGE_SAMPLE'

    END AS DataReliabilityStatus,

    --------------------------------------------------
    -- PERFORMANCE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN OverallPerformanceScore IS NULL
            THEN 'INSUFFICIENT_PERFORMANCE_DATA'

        WHEN MeasurableDeliveries < 10
            THEN 'PRELIMINARY_RESULT'

        WHEN OverallPerformanceScore >= 95
            THEN 'EXCELLENT'

        WHEN OverallPerformanceScore >= 85
            THEN 'GOOD'

        WHEN OverallPerformanceScore >= 70
            THEN 'AVERAGE'

        ELSE 'NEEDS_IMPROVEMENT'

    END AS OverallPerformanceStatus,

    --------------------------------------------------
    -- BUSINESS RECOMMENDATION
    --------------------------------------------------

    CASE

        WHEN IsCarrierActive = 0
            THEN 'CARRIER_INACTIVE'

        WHEN OverallPerformanceScore IS NULL
            THEN 'COLLECT_MORE_DATA'

        WHEN MeasurableDeliveries < 10
            THEN 'CONTINUE_MONITORING'

        WHEN OverallPerformanceScore >= 95
            THEN 'PREFERRED_CARRIER_CANDIDATE'

        WHEN OverallPerformanceScore >= 85
            THEN 'MAINTAIN_PARTNERSHIP'

        WHEN OverallPerformanceScore >= 70
            THEN 'MONITOR_PERFORMANCE'

        ELSE 'REVIEW_CARRIER_PARTNERSHIP'

    END AS BusinessRecommendation

FROM FinalRankings

ORDER BY
    CurrencyCode,
    ReportRowNumber;
GO