USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Warehouse Performance Metrics
--------------------------------------------------

SELECT

    W.WarehouseId,
    W.WarehouseName,
    W.Country,
    W.City,

    COUNT(I.InventoryId)
        AS TotalProductCount,

    COUNT
    (
        CASE
            WHEN I.AvailableQuantity > 0
                THEN 1
        END
    ) AS AvailableProductCount,

    COUNT
    (
        CASE
            WHEN I.StockQuantity = 0
                THEN 1
        END
    ) AS OutOfStockProductCount,

    COUNT
    (
        CASE
            WHEN I.AvailableQuantity < I.MinimumStockLevel
                THEN 1
        END
    ) AS BelowMinimumProductCount,

    COUNT
    (
        CASE
            WHEN I.AvailableQuantity <= I.ReorderLevel
                THEN 1
        END
    ) AS ReorderRequiredProductCount,

    COALESCE
    (
        SUM(CAST(I.StockQuantity AS BIGINT)), 0
    ) AS TotalStock,

    COALESCE
    (
        SUM(CAST(I.ReservedQuantity AS BIGINT)), 0
    ) AS TotalReservedStock,

    COALESCE
    (
        SUM(CAST(I.AvailableQuantity AS BIGINT)), 0
    ) AS TotalAvailableStock,

    COALESCE
    (
        SUM(CAST(I.MaximumStockLevel AS BIGINT)), 0
    ) AS TotalMaximumCapacity

FROM dbo.Warehouses AS W

LEFT JOIN dbo.Inventory AS I
    ON W.WarehouseId = I.WarehouseId

WHERE W.IsActive = 1

GROUP BY

    W.WarehouseId,
    W.WarehouseName,
    W.Country,
    W.City

ORDER BY TotalStock DESC;

GO

--------------------------------------------------
-- ANALYSIS 2: Weighted Performance Scoring
--------------------------------------------------

DROP TABLE IF EXISTS #WarehousePerformance;

;WITH WarehouseMetrics AS
(
    SELECT

        W.WarehouseId,
        W.WarehouseName,
        W.Country,
        W.City,

        COUNT(I.InventoryId)
            AS TotalProductCount,

        COUNT
        (
            CASE
                WHEN I.AvailableQuantity > 0
                    THEN 1
            END
        ) AS AvailableProductCount,

        COUNT
        (
            CASE
                WHEN I.StockQuantity = 0
                    THEN 1
            END
        ) AS OutOfStockProductCount,

        COUNT
        (
            CASE
                WHEN I.AvailableQuantity < I.MinimumStockLevel
                    THEN 1
            END
        ) AS BelowMinimumProductCount,

        COUNT
        (
            CASE
                WHEN I.AvailableQuantity <= I.ReorderLevel
                    THEN 1
            END
        ) AS ReorderRequiredProductCount,

        COALESCE
        (
            SUM(CAST(I.StockQuantity AS BIGINT)), 0
        ) AS TotalStock,

        COALESCE
        (
            SUM(CAST(I.ReservedQuantity AS BIGINT)), 0
        ) AS TotalReservedStock,

        COALESCE
        (
            SUM(CAST(I.AvailableQuantity AS BIGINT)), 0
        ) AS TotalAvailableStock,

        COALESCE
        (
            SUM(CAST(I.MaximumStockLevel AS BIGINT)), 0
        ) AS TotalMaximumCapacity

    FROM dbo.Warehouses AS W

    LEFT JOIN dbo.Inventory AS I
        ON W.WarehouseId = I.WarehouseId

    WHERE W.IsActive = 1

    GROUP BY

        W.WarehouseId,
        W.WarehouseName,
        W.Country,
        W.City
),

NormalizedMetrics AS
(
    SELECT

        WM.*,

        -- Product availability

        COALESCE
        (
            CAST
            (
                AvailableProductCount * 100.0
                / NULLIF(TotalProductCount, 0)

                AS DECIMAL(19, 4)
            ), 0

        ) AS ProductAvailabilityScore,

        -- Stock health

        COALESCE
        (
            CAST
            (
                (TotalProductCount - BelowMinimumProductCount)
                * 100.0
                / NULLIF(TotalProductCount, 0)

                AS DECIMAL(19, 4)
            ), 0

        ) AS StockHealthScore,

        -- Actual capacity utilization

        COALESCE
        (
            CAST
            (
                CAST(TotalStock AS DECIMAL(28, 4))
                * 100.0
                / NULLIF(TotalMaximumCapacity, 0)

                AS DECIMAL(19, 4)
            ), 0

        ) AS CapacityUtilizationPercentage,

        -- Replenishment readiness

        COALESCE
        (
            CAST
            (
                (TotalProductCount - ReorderRequiredProductCount)
                * 100.0
                / NULLIF(TotalProductCount, 0)

                AS DECIMAL(19, 4)
            ), 0

        ) AS ReplenishmentReadinessScore,

        -- Available stock ratio

        COALESCE
        (
            CAST
            (
                CAST(TotalAvailableStock AS DECIMAL(28, 4))
                * 100.0
                / NULLIF(TotalStock, 0)

                AS DECIMAL(19, 4)
            ), 0

        ) AS StockAvailabilityScore

    FROM WarehouseMetrics AS WM
),

CapacityScoring AS
(
    SELECT

        NM.*,

        CAST
        (
            CASE

                WHEN TotalMaximumCapacity = 0
                    THEN 0

                WHEN CapacityUtilizationPercentage <= 80

                    THEN CapacityUtilizationPercentage
                         * 100.0 / 80

                WHEN CapacityUtilizationPercentage >= 100
                    THEN 0

                ELSE
                    (100 - CapacityUtilizationPercentage)
                    * 100.0 / 20

            END

            AS DECIMAL(19, 4)

        ) AS CapacityUtilizationScore

    FROM NormalizedMetrics AS NM
),

WeightedScoring AS
(
    SELECT

        CS.*,

        CAST
        (
            ProductAvailabilityScore * 0.30

            + StockHealthScore * 0.25

            + CapacityUtilizationScore * 0.20

            + ReplenishmentReadinessScore * 0.15

            + StockAvailabilityScore * 0.10

            AS DECIMAL(19, 2)

        ) AS OverallPerformanceScore

    FROM CapacityScoring AS CS
)

SELECT

    WS.*,

    CASE

        WHEN TotalProductCount = 0
            THEN 'NO_INVENTORY'

        WHEN OverallPerformanceScore >= 90
            THEN 'EXCELLENT'

        WHEN OverallPerformanceScore >= 75
            THEN 'GOOD'

        WHEN OverallPerformanceScore >= 60
            THEN 'SATISFACTORY'

        WHEN OverallPerformanceScore >= 40
            THEN 'NEEDS_IMPROVEMENT'

        ELSE 'CRITICAL'

    END AS PerformanceGrade

INTO #WarehousePerformance

FROM WeightedScoring AS WS;

GO

--------------------------------------------------
-- ANALYSIS 3: Warehouse Performance Ranking
--------------------------------------------------

SELECT

    ROW_NUMBER() OVER
    (
        ORDER BY
            OverallPerformanceScore DESC,
            WarehouseId

    ) AS WarehouseSequence,

    RANK() OVER
    (
        ORDER BY OverallPerformanceScore DESC

    ) AS PerformanceRank,

    DENSE_RANK() OVER
    (
        ORDER BY OverallPerformanceScore DESC

    ) AS DensePerformanceRank,

    WarehouseId,
    WarehouseName,
    Country,

    TotalStock,
    OutOfStockProductCount,
    ReorderRequiredProductCount,

    OverallPerformanceScore,
    PerformanceGrade,

    CAST
    (
        PERCENT_RANK() OVER
        (
            ORDER BY OverallPerformanceScore ASC
        ) * 100

        AS DECIMAL(19, 2)

    ) AS PerformancePercentile,

    NTILE(3) OVER
    (
        ORDER BY
            OverallPerformanceScore DESC,
            WarehouseId

    ) AS PerformanceGroup

FROM #WarehousePerformance

WHERE TotalProductCount > 0

ORDER BY WarehouseSequence;

GO

--------------------------------------------------
-- ANALYSIS 4: Company Benchmark Comparison
--------------------------------------------------

WITH CompanyBenchmark AS
(
    SELECT

        WP.*,

        AVG(OverallPerformanceScore) OVER ()
            AS CompanyAverageScore,

        MAX(OverallPerformanceScore) OVER ()
            AS BestWarehouseScore,

        MIN(OverallPerformanceScore) OVER ()
            AS LowestWarehouseScore

    FROM #WarehousePerformance AS WP

    WHERE TotalProductCount > 0
)

SELECT

    WarehouseName,
    Country,

    OverallPerformanceScore,

    CAST
    (
        CompanyAverageScore AS DECIMAL(19, 2)

    ) AS CompanyAverageScore,

    CAST
    (
        OverallPerformanceScore - CompanyAverageScore

        AS DECIMAL(19, 2)

    ) AS DifferenceFromAverage,

    BestWarehouseScore,

    BestWarehouseScore - OverallPerformanceScore
        AS GapToBestWarehouse,

    LowestWarehouseScore,

    CASE

        WHEN OverallPerformanceScore > CompanyAverageScore
            THEN 'ABOVE_AVERAGE'

        WHEN OverallPerformanceScore < CompanyAverageScore
            THEN 'BELOW_AVERAGE'

        ELSE 'AT_AVERAGE'

    END AS BenchmarkStatus

FROM CompanyBenchmark

ORDER BY OverallPerformanceScore DESC;

GO

--------------------------------------------------
-- ANALYSIS 5: Warehouse Financial Ranking
--------------------------------------------------

WITH WarehouseFinancials AS
(
    SELECT

        WarehouseId,

        SUM(TotalInventoryCost)
            AS TotalInventoryCost,

        SUM(PotentialSalesRevenue)
            AS TotalPotentialRevenue,

        SUM(PotentialGrossProfit)
            AS TotalPotentialGrossProfit,

        SUM(ReplenishmentCost)
            AS TotalReplenishmentCost

    FROM dbo.vw_InventoryValuation

    GROUP BY WarehouseId
)

SELECT

    WP.WarehouseName,
    WP.Country,

    WP.OverallPerformanceScore,
    WP.PerformanceGrade,

    WF.TotalInventoryCost,
    WF.TotalPotentialRevenue,
    WF.TotalPotentialGrossProfit,
    WF.TotalReplenishmentCost,

    CAST
    (
        WF.TotalPotentialGrossProfit * 100.0
        / NULLIF(WF.TotalPotentialRevenue, 0)

        AS DECIMAL(19, 2)

    ) AS PotentialGrossProfitMargin,

    DENSE_RANK() OVER
    (
        ORDER BY WF.TotalInventoryCost DESC

    ) AS InventoryValueRank,

    DENSE_RANK() OVER
    (
        ORDER BY WF.TotalPotentialGrossProfit DESC

    ) AS PotentialProfitRank,

    DENSE_RANK() OVER
    (
        ORDER BY WP.OverallPerformanceScore DESC

    ) AS OperationalPerformanceRank

FROM #WarehousePerformance AS WP

INNER JOIN WarehouseFinancials AS WF
    ON WP.WarehouseId = WF.WarehouseId

ORDER BY OperationalPerformanceRank;

GO

--------------------------------------------------
-- ANALYSIS 6: Warehouse Improvement Priorities
--------------------------------------------------

SELECT

    WarehouseName,

    OverallPerformanceScore,
    PerformanceGrade,

    ProductAvailabilityScore,
    StockHealthScore,
    CapacityUtilizationScore,
    ReplenishmentReadinessScore,
    StockAvailabilityScore,

    100 - OverallPerformanceScore
        AS OverallImprovementPotential,

    CASE

        WHEN TotalProductCount = 0
            THEN 'INITIALIZE_INVENTORY'

        WHEN OutOfStockProductCount > 0
            THEN 'RESTOCK_UNAVAILABLE_PRODUCTS'

        WHEN BelowMinimumProductCount > 0
            THEN 'IMPROVE_STOCK_HEALTH'

        WHEN ReorderRequiredProductCount > 0
            THEN 'PLAN_REPLENISHMENT'

        WHEN CapacityUtilizationPercentage < 40
            THEN 'REVIEW_STOCK_ALLOCATION'

        WHEN CapacityUtilizationPercentage > 90
            THEN 'REVIEW_CAPACITY_CONSTRAINTS'

        ELSE 'MAINTAIN_CURRENT_OPERATIONS'

    END AS RecommendedAction,

    CASE

        WHEN TotalProductCount = 0
            THEN 'HIGH'

        WHEN OutOfStockProductCount > 0
            THEN 'URGENT'

        WHEN OverallPerformanceScore < 60
            THEN 'HIGH'

        WHEN OverallPerformanceScore < 75
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS ImprovementPriority

FROM #WarehousePerformance

ORDER BY OverallPerformanceScore ASC;

GO
