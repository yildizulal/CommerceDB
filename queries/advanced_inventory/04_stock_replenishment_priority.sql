USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Stock Replenishment Requirements
--------------------------------------------------

DROP TABLE IF EXISTS #ReplenishmentRequirements;

SELECT

    I.InventoryId,

    P.ProductId,
    P.ProductName,
    P.SKU,

    W.WarehouseId,
    W.WarehouseName,
    W.Country,

    I.StockQuantity,
    I.ReservedQuantity,
    I.AvailableQuantity,

    I.MinimumStockLevel,
    I.MaximumStockLevel,
    I.ReorderLevel,

    P.CostPrice,
    P.SalePrice,
    P.DiscountPrice,

    -- Effective selling price

    COALESCE(P.DiscountPrice, P.SalePrice)
        AS EffectiveSalePrice,

    -- Minimum stock deficit

    CASE

        WHEN I.AvailableQuantity < I.MinimumStockLevel

            THEN I.MinimumStockLevel -
                 I.AvailableQuantity

        ELSE 0

    END AS MinimumStockDeficit,

    -- Reorder level deficit

    CASE

        WHEN I.AvailableQuantity < I.ReorderLevel

            THEN I.ReorderLevel -
                 I.AvailableQuantity

        ELSE 0

    END AS ReorderLevelDeficit,

    -- Suggested purchase quantity

    I.MaximumStockLevel - I.AvailableQuantity
        AS SuggestedOrderQuantity,

    -- Replenishment cost

    CAST
    (
        (I.MaximumStockLevel - I.AvailableQuantity)
        * P.CostPrice

        AS DECIMAL(28, 2)

    ) AS ReplenishmentCost,

    -- Urgency classification

    CASE

        WHEN I.StockQuantity = 0
            THEN 'OUT_OF_STOCK'

        WHEN I.AvailableQuantity = 0
            THEN 'FULLY_RESERVED'

        WHEN I.AvailableQuantity < I.MinimumStockLevel
            THEN 'CRITICAL'

        ELSE 'REORDER_REQUIRED'

    END AS ReplenishmentStatus,

    CASE

        WHEN I.StockQuantity = 0 THEN 1

        WHEN I.AvailableQuantity = 0 THEN 2

        WHEN I.AvailableQuantity < I.MinimumStockLevel
            THEN 3

        ELSE 4

    END AS UrgencyLevel

INTO #ReplenishmentRequirements

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

WHERE P.IsActive = 1

  AND W.IsActive = 1

  AND
  (
      I.AvailableQuantity = 0

      OR I.AvailableQuantity <= I.ReorderLevel

      OR I.AvailableQuantity < I.MinimumStockLevel
  )

  AND I.MaximumStockLevel > I.AvailableQuantity;

GO

SELECT *

FROM #ReplenishmentRequirements

ORDER BY

    UrgencyLevel,
    AvailableQuantity,
    ProductId,
    WarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 2: Weighted Replenishment Priority
--------------------------------------------------

DROP TABLE IF EXISTS #ReplenishmentPriority;

;WITH NormalizedScores AS
(
    SELECT

        RR.*,

        -- Urgency score

        CAST
        (
            CASE

                WHEN UrgencyLevel = 1 THEN 100

                WHEN UrgencyLevel = 2 THEN 95

                WHEN UrgencyLevel = 3 THEN 80

                ELSE 60

            END

            AS DECIMAL(19, 4)

        ) AS StockUrgencyScore,

        -- Stock deficit score

        CAST
        (
            SuggestedOrderQuantity * 100.0
            / NULLIF(MaximumStockLevel, 0)

            AS DECIMAL(19, 4)

        ) AS StockDeficitScore,

        -- Financial importance score

        COALESCE
        (
            CAST
            (
                ReplenishmentCost * 100.0

                / NULLIF
                (
                    MAX(ReplenishmentCost) OVER (), 0
                )

                AS DECIMAL(19, 4)
            ), 0

        ) AS FinancialImportanceScore

    FROM #ReplenishmentRequirements AS RR
),

WeightedScores AS
(
    SELECT

        NS.*,

        CAST
        (
            StockUrgencyScore * 0.50

            + StockDeficitScore * 0.30

            + FinancialImportanceScore * 0.20

            AS DECIMAL(19, 2)

        ) AS ReplenishmentPriorityScore

    FROM NormalizedScores AS NS
)

SELECT

    WS.*,

    CASE

        WHEN ReplenishmentPriorityScore >= 90
            THEN 'URGENT'

        WHEN ReplenishmentPriorityScore >= 75
            THEN 'HIGH'

        WHEN ReplenishmentPriorityScore >= 60
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS PriorityCategory

INTO #ReplenishmentPriority

FROM WeightedScores AS WS;

GO

SELECT

    WarehouseName,
    ProductName,

    AvailableQuantity,
    SuggestedOrderQuantity,

    StockUrgencyScore,
    StockDeficitScore,
    FinancialImportanceScore,

    ReplenishmentPriorityScore,
    PriorityCategory,

    ReplenishmentCost

FROM #ReplenishmentPriority

ORDER BY

    UrgencyLevel,
    ReplenishmentPriorityScore DESC,
    InventoryId;

GO

--------------------------------------------------
-- ANALYSIS 3: Global & Warehouse Priority Ranking
--------------------------------------------------

SELECT

    ROW_NUMBER() OVER
    (
        ORDER BY

            UrgencyLevel,
            ReplenishmentPriorityScore DESC,
            InventoryId

    ) AS GlobalPriorityRank,

    ROW_NUMBER() OVER
    (
        PARTITION BY WarehouseId

        ORDER BY

            UrgencyLevel,
            ReplenishmentPriorityScore DESC,
            InventoryId

    ) AS WarehousePriorityRank,

    DENSE_RANK() OVER
    (
        ORDER BY ReplenishmentPriorityScore DESC

    ) AS PriorityScoreRank,

    WarehouseName,
    ProductName,
    SKU,

    AvailableQuantity,
    MinimumStockLevel,
    ReorderLevel,

    MinimumStockDeficit,
    SuggestedOrderQuantity,

    ReplenishmentStatus,
    ReplenishmentPriorityScore,
    PriorityCategory,

    ReplenishmentCost

FROM #ReplenishmentPriority

ORDER BY GlobalPriorityRank;

GO

--------------------------------------------------
-- ANALYSIS 4: Warehouse Replenishment Budget
--------------------------------------------------

WITH WarehouseBudget AS
(
    SELECT

        WarehouseId,
        WarehouseName,
        Country,

        COUNT(*) AS ProductsRequiringReplenishment,

        COUNT
        (
            CASE

                WHEN ReplenishmentStatus = 'OUT_OF_STOCK'
                    THEN 1

            END

        ) AS OutOfStockProducts,

        COUNT
        (
            CASE

                WHEN ReplenishmentStatus = 'CRITICAL'
                    THEN 1

            END

        ) AS CriticalProducts,

        SUM(CAST(MinimumStockDeficit AS BIGINT))
            AS TotalMinimumStockDeficit,

        SUM(CAST(SuggestedOrderQuantity AS BIGINT))
            AS TotalSuggestedOrderQuantity,

        SUM(ReplenishmentCost)
            AS TotalReplenishmentBudget,

        SUM
        (
            CAST
            (
                MinimumStockDeficit * CostPrice

                AS DECIMAL(28, 2)
            )

        ) AS MinimumRecoveryBudget,

        AVG(ReplenishmentPriorityScore)
            AS AveragePriorityScore

    FROM #ReplenishmentPriority

    GROUP BY

        WarehouseId,
        WarehouseName,
        Country
)

SELECT

    DENSE_RANK() OVER
    (
        ORDER BY TotalReplenishmentBudget DESC

    ) AS BudgetRequirementRank,

    WarehouseName,
    Country,

    ProductsRequiringReplenishment,
    OutOfStockProducts,
    CriticalProducts,

    TotalMinimumStockDeficit,
    TotalSuggestedOrderQuantity,

    MinimumRecoveryBudget,
    TotalReplenishmentBudget,

    CAST
    (
        TotalReplenishmentBudget * 100.0

        / NULLIF
        (
            SUM(TotalReplenishmentBudget) OVER (), 0
        )

        AS DECIMAL(19, 2)

    ) AS CompanyBudgetShare,

    CAST(AveragePriorityScore AS DECIMAL(19, 2))
        AS AveragePriorityScore

FROM WarehouseBudget

ORDER BY BudgetRequirementRank;

GO

--------------------------------------------------
-- ANALYSIS 5: Budget-Constrained Procurement
--------------------------------------------------

DECLARE @AvailableBudget DECIMAL(28, 2) = 20000000.00;

DROP TABLE IF EXISTS #BudgetProcurementPlan;

;WITH RankedRequirements AS
(
    SELECT

        RP.*,

        ROW_NUMBER() OVER
        (
            ORDER BY

                UrgencyLevel,
                ReplenishmentPriorityScore DESC,
                InventoryId

        ) AS ProcurementSequence,

        SUM(ReplenishmentCost) OVER
        (
            ORDER BY

                UrgencyLevel,
                ReplenishmentPriorityScore DESC,
                InventoryId

            ROWS BETWEEN

                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeReplenishmentCost

    FROM #ReplenishmentPriority AS RP
),

BudgetCalculation AS
(
    SELECT

        RR.*,

        CAST
        (
            CumulativeReplenishmentCost
            AS DECIMAL(28, 2)
        )

        - ReplenishmentCost

            AS PreviousCumulativeCost

    FROM RankedRequirements AS RR
),

PurchaseAllocation AS
(
    SELECT

        BC.*,

        CASE

            WHEN CostPrice = 0

                THEN SuggestedOrderQuantity

            WHEN CumulativeReplenishmentCost
                 <= @AvailableBudget

                THEN SuggestedOrderQuantity

            WHEN PreviousCumulativeCost
                 >= @AvailableBudget

                THEN 0

            ELSE

                CAST
                (
                    FLOOR
                    (
                        (@AvailableBudget -
                         PreviousCumulativeCost)

                        / NULLIF(CostPrice, 0)
                    )

                    AS INT
                )

        END AS ApprovedPurchaseQuantity

    FROM BudgetCalculation AS BC
)

SELECT

    PA.*,

    SuggestedOrderQuantity -
    ApprovedPurchaseQuantity

        AS DeferredPurchaseQuantity,

    CAST
    (
        ApprovedPurchaseQuantity * CostPrice

        AS DECIMAL(28, 2)

    ) AS ApprovedPurchaseCost,

    CASE

        WHEN ApprovedPurchaseQuantity =
             SuggestedOrderQuantity

            THEN 'FULLY_FUNDED'

        WHEN ApprovedPurchaseQuantity > 0

            THEN 'PARTIALLY_FUNDED'

        ELSE 'DEFERRED'

    END AS FundingStatus

INTO #BudgetProcurementPlan

FROM PurchaseAllocation AS PA;

SELECT

    ProcurementSequence,

    WarehouseName,
    ProductName,

    ReplenishmentStatus,
    ReplenishmentPriorityScore,

    CostPrice,

    SuggestedOrderQuantity,
    ApprovedPurchaseQuantity,
    DeferredPurchaseQuantity,

    ReplenishmentCost,
    ApprovedPurchaseCost,

    FundingStatus

FROM #BudgetProcurementPlan

ORDER BY ProcurementSequence;

GO

--------------------------------------------------
-- ANALYSIS 6: Procurement Budget Summary
--------------------------------------------------

DECLARE @TotalBudget DECIMAL(28, 2) = 20000000.00;

SELECT

    @TotalBudget AS AvailableBudget,

    COUNT(*) AS TotalReplenishmentRecords,

    COUNT
    (
        CASE

            WHEN FundingStatus = 'FULLY_FUNDED'
                THEN 1

        END

    ) AS FullyFundedRecords,

    COUNT
    (
        CASE

            WHEN FundingStatus = 'PARTIALLY_FUNDED'
                THEN 1

        END

    ) AS PartiallyFundedRecords,

    COUNT
    (
        CASE

            WHEN FundingStatus = 'DEFERRED'
                THEN 1

        END

    ) AS DeferredRecords,

    SUM(CAST(SuggestedOrderQuantity AS BIGINT))
        AS TotalRequiredQuantity,

    SUM(CAST(ApprovedPurchaseQuantity AS BIGINT))
        AS TotalApprovedQuantity,

    SUM(CAST(DeferredPurchaseQuantity AS BIGINT))
        AS TotalDeferredQuantity,

    SUM(ReplenishmentCost)
        AS TotalRequiredBudget,

    SUM(ApprovedPurchaseCost)
        AS TotalAllocatedBudget,

    @TotalBudget -

    CAST
    (
        COALESCE(SUM(ApprovedPurchaseCost), 0)

        AS DECIMAL(28, 2)

    ) AS RemainingBudget,

    CAST
    (
        SUM(ApprovedPurchaseCost) * 100.0
        / NULLIF(@TotalBudget, 0)

        AS DECIMAL(19, 2)

    ) AS BudgetUtilizationPercentage,

    CAST
    (
        SUM(ApprovedPurchaseCost) * 100.0
        / NULLIF(SUM(ReplenishmentCost), 0)

        AS DECIMAL(19, 2)

    ) AS FinancialCoveragePercentage,

    CAST
    (
        SUM(CAST(ApprovedPurchaseQuantity AS BIGINT))
        * 100.0

        / NULLIF
        (
            SUM(CAST(SuggestedOrderQuantity AS BIGINT)), 0
        )

        AS DECIMAL(19, 2)

    ) AS QuantityCoveragePercentage

FROM #BudgetProcurementPlan;

GO