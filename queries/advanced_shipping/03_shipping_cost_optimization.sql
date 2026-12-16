USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Shipping Cost Optimization
-- MODULE: Shipping Management
--------------------------------------------------

WITH ShippingCostData AS
(
    SELECT

        ShipmentId,
        ShipmentNumber,
        OrderId,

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

        PackageCount,
        PackageWeightKg,

        TotalShippedQuantity,

        ShippingCharge,
        ActualShippingCost,
        ShippingGrossProfit,

        ShippedAt,
        DeliveredAt,

        --------------------------------------------------
        -- WEIGHT CLASSIFICATION
        --------------------------------------------------

        CASE

            WHEN PackageWeightKg IS NULL
                 OR PackageWeightKg <= 0
                THEN 'UNKNOWN_WEIGHT'

            WHEN PackageWeightKg <= 1
                THEN 'LIGHT'

            WHEN PackageWeightKg <= 5
                THEN 'MEDIUM'

            WHEN PackageWeightKg <= 20
                THEN 'HEAVY'

            ELSE 'EXTRA_HEAVY'

        END AS WeightCategory,

        --------------------------------------------------
        -- FREE SHIPPING FLAG
        --------------------------------------------------

        CASE
            WHEN ShippingCharge = 0
                THEN 1
            ELSE 0
        END AS IsFreeShipping

    FROM dbo.vw_ShipmentOverview

    WHERE ShippedAt IS NOT NULL
      AND ShipmentStatus <> 'CANCELLED'
      AND ActualShippingCost IS NOT NULL
),

--------------------------------------------------
-- SHIPPING COST METRICS
--------------------------------------------------

CostMetrics AS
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

        WarehouseId,
        WarehouseName,

        CurrencyCode,
        WeightCategory,

        --------------------------------------------------
        -- SHIPMENT VOLUME
        --------------------------------------------------

        COUNT_BIG(*) AS TotalShipments,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        SUM(CAST(PackageCount AS BIGINT))
            AS TotalPackages,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM
        (
            CASE
                WHEN PackageWeightKg > 0
                    THEN PackageWeightKg
                ELSE 0
            END
        ) AS TotalWeightKg,

        --------------------------------------------------
        -- SHIPPING FINANCIAL METRICS
        --------------------------------------------------

        SUM(ShippingCharge)
            AS TotalShippingCharges,

        SUM(ActualShippingCost)
            AS TotalShippingCost,

        SUM(ShippingGrossProfit)
            AS TotalShippingGrossProfit,

        AVG(ActualShippingCost)
            AS AverageShippingCost,

        MIN(ActualShippingCost)
            AS MinimumShippingCost,

        MAX(ActualShippingCost)
            AS MaximumShippingCost,

        --------------------------------------------------
        -- KNOWN WEIGHT COST
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN PackageWeightKg > 0
                    THEN ActualShippingCost
                ELSE 0
            END
        ) AS KnownWeightShippingCost,

        --------------------------------------------------
        -- FREE SHIPPING METRICS
        --------------------------------------------------

        SUM(CAST(IsFreeShipping AS BIGINT))
            AS FreeShippingShipments,

        SUM
        (
            CASE
                WHEN IsFreeShipping = 1
                    THEN ActualShippingCost
                ELSE 0
            END
        ) AS FreeShippingCost,

        --------------------------------------------------
        -- PROFITABILITY DISTRIBUTION
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShippingGrossProfit > 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ProfitableShipments,

        SUM
        (
            CASE
                WHEN ShippingGrossProfit < 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS LossMakingShipments,

        SUM
        (
            CASE
                WHEN ShippingGrossProfit = 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS BreakEvenShipments,

        --------------------------------------------------
        -- RETURNED SHIPMENT COST
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN ShipmentStatus = 'RETURNED'
                    THEN ActualShippingCost
                ELSE 0
            END
        ) AS ReturnedShipmentCost

    FROM ShippingCostData

    GROUP BY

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
        WeightCategory
),

--------------------------------------------------
-- UNIT COST CALCULATIONS
--------------------------------------------------

UnitCostMetrics AS
(
    SELECT

        *,

        --------------------------------------------------
        -- COST PER PACKAGE
        --------------------------------------------------

        CAST
        (
            CAST(TotalShippingCost AS DECIMAL(28, 2))

            / NULLIF(TotalPackages, 0)

            AS DECIMAL(19, 2)

        ) AS ShippingCostPerPackage,

        --------------------------------------------------
        -- COST PER PRODUCT
        --------------------------------------------------

        CAST
        (
            CAST(TotalShippingCost AS DECIMAL(28, 2))

            / NULLIF(TotalShippedQuantity, 0)

            AS DECIMAL(19, 2)

        ) AS ShippingCostPerProduct,

        --------------------------------------------------
        -- COST PER KG
        --------------------------------------------------

        CAST
        (
            CAST
            (
                KnownWeightShippingCost
                AS DECIMAL(28, 2)
            )

            / NULLIF
            (
                CAST(TotalWeightKg AS DECIMAL(28, 3)),
                0
            )

            AS DECIMAL(19, 2)

        ) AS ShippingCostPerKg,

        --------------------------------------------------
        -- SHIPPING COST RECOVERY RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                TotalShippingCharges
                AS DECIMAL(28, 2)
            ) * 100.0

            / NULLIF
            (
                CAST(TotalShippingCost AS DECIMAL(28, 2)),
                0
            )

            AS DECIMAL(19, 2)

        ) AS ShippingCostRecoveryRate,

        --------------------------------------------------
        -- SHIPPING GROSS MARGIN
        --------------------------------------------------

        CAST
        (
            CAST
            (
                TotalShippingGrossProfit
                AS DECIMAL(28, 2)
            ) * 100.0

            / NULLIF
            (
                CAST(TotalShippingCharges AS DECIMAL(28, 2)),
                0
            )

            AS DECIMAL(19, 2)

        ) AS ShippingGrossMarginPercentage,

        --------------------------------------------------
        -- FREE SHIPPING RATE
        --------------------------------------------------

        CAST
        (
            FreeShippingShipments * 100.0

            / NULLIF(TotalShipments, 0)

            AS DECIMAL(9, 2)

        ) AS FreeShippingRate

    FROM CostMetrics
),

--------------------------------------------------
-- COST BENCHMARKING
--------------------------------------------------

CostBenchmarks AS
(
    SELECT

        *,

        --------------------------------------------------
        -- LOWEST AVERAGE SHIPPING COST
        --------------------------------------------------

        MIN(AverageShippingCost) OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

        ) AS BenchmarkShippingCost,

        --------------------------------------------------
        -- COMPARABLE SHIPPING METHODS
        --------------------------------------------------

        COUNT_BIG(*) OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

        ) AS ComparableShippingMethods,

        --------------------------------------------------
        -- LOWEST COST CARRIER
        --------------------------------------------------

        FIRST_VALUE(CarrierName) OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

            ORDER BY

                AverageShippingCost ASC,
                ShippingCarrierId,
                ShippingMethodId

        ) AS BenchmarkCarrierName,

        --------------------------------------------------
        -- LOWEST COST SHIPPING METHOD
        --------------------------------------------------

        FIRST_VALUE(MethodName) OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

            ORDER BY

                AverageShippingCost ASC,
                ShippingCarrierId,
                ShippingMethodId

        ) AS BenchmarkMethodName,

        --------------------------------------------------
        -- BENCHMARK SAMPLE SIZE
        --------------------------------------------------

        FIRST_VALUE(TotalShipments) OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

            ORDER BY

                AverageShippingCost ASC,
                ShippingCarrierId,
                ShippingMethodId

        ) AS BenchmarkSampleSize,

        --------------------------------------------------
        -- SHIPPING COST RANK
        --------------------------------------------------

        DENSE_RANK() OVER
        (
            PARTITION BY

                CurrencyCode,
                ShippingScope,
                ServiceType,
                WarehouseId,
                WeightCategory

            ORDER BY AverageShippingCost ASC

        ) AS ShippingCostRank

    FROM UnitCostMetrics
),

--------------------------------------------------
-- SAVINGS OPPORTUNITIES
--------------------------------------------------

SavingsAnalysis AS
(
    SELECT

        *,

        --------------------------------------------------
        -- COST DIFFERENCE
        --------------------------------------------------

        CAST
        (
            CAST(AverageShippingCost AS DECIMAL(28, 6))

            -

            CAST(BenchmarkShippingCost AS DECIMAL(28, 6))

            AS DECIMAL(19, 2)

        ) AS AverageCostDifference,

        --------------------------------------------------
        -- POTENTIAL TOTAL SAVINGS
        --------------------------------------------------

        CASE

            WHEN ComparableShippingMethods < 2
                 OR WeightCategory = 'UNKNOWN_WEIGHT'

                THEN NULL

            ELSE

                CAST
                (
                    (
                        CAST
                        (
                            AverageShippingCost
                            AS DECIMAL(28, 6)
                        )

                        -

                        CAST
                        (
                            BenchmarkShippingCost
                            AS DECIMAL(28, 6)
                        )
                    )

                    * TotalShipments

                    AS DECIMAL(28, 2)
                )

        END AS PotentialTotalSavings,

        --------------------------------------------------
        -- POTENTIAL SAVINGS RATE
        --------------------------------------------------

        CASE

            WHEN ComparableShippingMethods < 2
                 OR WeightCategory = 'UNKNOWN_WEIGHT'

                THEN NULL

            ELSE

                CAST
                (
                    (
                        CAST
                        (
                            AverageShippingCost
                            AS DECIMAL(28, 6)
                        )

                        -

                        CAST
                        (
                            BenchmarkShippingCost
                            AS DECIMAL(28, 6)
                        )
                    ) * 100.0

                    / NULLIF
                    (
                        CAST
                        (
                            AverageShippingCost
                            AS DECIMAL(28, 6)
                        ),
                        0
                    )

                    AS DECIMAL(9, 2)
                )

        END AS PotentialSavingsRate

    FROM CostBenchmarks
)

--------------------------------------------------
-- FINAL SHIPPING COST OPTIMIZATION REPORT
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

    WarehouseName,

    CurrencyCode,
    WeightCategory,

    --------------------------------------------------
    -- SHIPPING VOLUME
    --------------------------------------------------

    TotalShipments,
    TotalOrders,
    TotalPackages,
    TotalShippedQuantity,
    TotalWeightKg,

    --------------------------------------------------
    -- FINANCIAL METRICS
    --------------------------------------------------

    TotalShippingCharges,
    TotalShippingCost,
    TotalShippingGrossProfit,

    CAST
    (
        AverageShippingCost
        AS DECIMAL(19, 2)
    ) AS AverageShippingCost,

    MinimumShippingCost,
    MaximumShippingCost,

    ShippingCostPerPackage,
    ShippingCostPerProduct,
    ShippingCostPerKg,

    ShippingCostRecoveryRate,
    ShippingGrossMarginPercentage,

    --------------------------------------------------
    -- FREE SHIPPING METRICS
    --------------------------------------------------

    FreeShippingShipments,
    FreeShippingCost,
    FreeShippingRate,

    --------------------------------------------------
    -- PROFITABILITY METRICS
    --------------------------------------------------

    ProfitableShipments,
    LossMakingShipments,
    BreakEvenShipments,

    ReturnedShipmentCost,

    --------------------------------------------------
    -- COST BENCHMARKING
    --------------------------------------------------

    ShippingCostRank,

    ComparableShippingMethods,

    BenchmarkCarrierName,
    BenchmarkMethodName,
    BenchmarkSampleSize,

    CAST
    (
        BenchmarkShippingCost
        AS DECIMAL(19, 2)
    ) AS BenchmarkShippingCost,

    AverageCostDifference,

    --------------------------------------------------
    -- SAVINGS OPPORTUNITIES
    --------------------------------------------------

    PotentialTotalSavings,
    PotentialSavingsRate,

    --------------------------------------------------
    -- DATA RELIABILITY
    --------------------------------------------------

    CASE

        WHEN WeightCategory = 'UNKNOWN_WEIGHT'
            THEN 'MISSING_WEIGHT_DATA'

        WHEN ComparableShippingMethods < 2
            THEN 'NO_COMPARABLE_METHOD'

        WHEN TotalShipments < 10
             OR BenchmarkSampleSize < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN TotalShipments < 30
             OR BenchmarkSampleSize < 30
            THEN 'LIMITED_SAMPLE'

        ELSE 'SUFFICIENT_SAMPLE'

    END AS DataReliabilityStatus,

    --------------------------------------------------
    -- SHIPPING PROFITABILITY STATUS
    --------------------------------------------------

    CASE

        WHEN TotalShippingGrossProfit > 0
            THEN 'PROFITABLE'

        WHEN TotalShippingGrossProfit < 0
            THEN 'LOSS_MAKING'

        ELSE 'BREAK_EVEN'

    END AS ShippingProfitabilityStatus,

    --------------------------------------------------
    -- COST OPTIMIZATION RECOMMENDATION
    --------------------------------------------------

    CASE

        WHEN WeightCategory = 'UNKNOWN_WEIGHT'
            THEN 'REVIEW_WEIGHT_DATA'

        WHEN ComparableShippingMethods < 2
            THEN 'COLLECT_COMPARABLE_DATA'

        WHEN TotalShipments < 10
             OR BenchmarkSampleSize < 10
            THEN 'CONTINUE_MONITORING'

        WHEN PotentialSavingsRate >= 20
            THEN 'HIGH_SAVINGS_OPPORTUNITY'

        WHEN PotentialSavingsRate >= 10
            THEN 'MODERATE_SAVINGS_OPPORTUNITY'

        WHEN PotentialSavingsRate > 0
            THEN 'LOW_SAVINGS_OPPORTUNITY'

        WHEN TotalShippingGrossProfit < 0
            THEN 'REVIEW_SHIPPING_PRICING'

        ELSE 'MAINTAIN_CURRENT_METHOD'

    END AS CostOptimizationRecommendation

FROM SavingsAnalysis

ORDER BY

    CurrencyCode,
    ShippingScope,
    WarehouseName,
    ServiceType,
    WeightCategory,
    ShippingCostRank,
    CarrierName;
GO