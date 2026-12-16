USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Inventory Activity Metrics
--------------------------------------------------

DROP TABLE IF EXISTS #InventoryActivityMetrics;

DECLARE @AnalysisDate DATETIME2 = SYSUTCDATETIME();

;WITH MovementMetrics AS
(
    SELECT

        InventoryId,

        MIN(CreatedAt)
            AS FirstMovementDate,

        MAX(CreatedAt)
            AS LastMovementDate,

        MAX
        (
            CASE
                WHEN MovementType <> 'OPENING'
                    THEN CreatedAt
            END
        ) AS LastOperationalMovementDate,

        MAX
        (
            CASE
                WHEN MovementType = 'SALE'
                    THEN CreatedAt
            END
        ) AS LastSaleDate,

        MAX
        (
            CASE
                WHEN MovementType = 'PURCHASE'
                    THEN CreatedAt
            END
        ) AS LastPurchaseDate,

        COUNT_BIG(*) AS TotalMovements,

        COUNT_BIG
        (
            CASE
                WHEN MovementType = 'SALE'
                    THEN 1
            END
        ) AS TotalSalesMovements,

        SUM
        (
            CASE
                WHEN MovementType = 'SALE'
                    THEN CAST(Quantity AS BIGINT)
                ELSE 0
            END
        ) AS TotalSoldQuantity,

        SUM
        (
            CASE
                WHEN MovementType = 'SALE'

                 AND CreatedAt >=
                     DATEADD(DAY, -30, @AnalysisDate)

                    THEN CAST(Quantity AS BIGINT)

                ELSE 0
            END
        ) AS SoldQuantityLast30Days,

        SUM
        (
            CASE
                WHEN MovementType = 'SALE'

                 AND CreatedAt >=
                     DATEADD(DAY, -90, @AnalysisDate)

                    THEN CAST(Quantity AS BIGINT)

                ELSE 0
            END
        ) AS SoldQuantityLast90Days

    FROM dbo.InventoryMovements

    WHERE CreatedAt <= @AnalysisDate

    GROUP BY InventoryId
)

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

    P.CostPrice,

    COALESCE(P.DiscountPrice, P.SalePrice)
        AS EffectiveSalePrice,

    I.CreatedAt AS InventoryCreatedAt,

    MM.FirstMovementDate,
    MM.LastMovementDate,
    MM.LastOperationalMovementDate,
    MM.LastSaleDate,
    MM.LastPurchaseDate,

    COALESCE(MM.TotalMovements, 0)
        AS TotalMovements,

    COALESCE(MM.TotalSalesMovements, 0)
        AS TotalSalesMovements,

    COALESCE(MM.TotalSoldQuantity, 0)
        AS TotalSoldQuantity,

    COALESCE(MM.SoldQuantityLast30Days, 0)
        AS SoldQuantityLast30Days,

    COALESCE(MM.SoldQuantityLast90Days, 0)
        AS SoldQuantityLast90Days,

    DATEDIFF
    (
        DAY,
        I.CreatedAt,
        @AnalysisDate
    ) AS InventoryRecordAgeDays,

    DATEDIFF
    (
        DAY,
        COALESCE(MM.LastMovementDate, I.CreatedAt),
        @AnalysisDate
    ) AS DaysSinceLastMovement,

    DATEDIFF
    (
        DAY,
        COALESCE
        (
            MM.LastOperationalMovementDate,
            I.CreatedAt
        ),
        @AnalysisDate
    ) AS DaysSinceLastOperationalMovement,

    DATEDIFF
    (
        DAY,
        MM.LastSaleDate,
        @AnalysisDate
    ) AS DaysSinceLastSale,

    CAST
    (
        I.StockQuantity * P.CostPrice
        AS DECIMAL(28, 2)
    ) AS InventoryCapital,

    CAST
    (
        I.AvailableQuantity * P.CostPrice
        AS DECIMAL(28, 2)
    ) AS AvailableInventoryCapital

INTO #InventoryActivityMetrics

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

LEFT JOIN MovementMetrics AS MM
    ON I.InventoryId = MM.InventoryId

WHERE P.IsActive = 1

  AND W.IsActive = 1;

GO

SELECT *

FROM #InventoryActivityMetrics

ORDER BY

    DaysSinceLastMovement DESC,
    InventoryId;

GO

--------------------------------------------------
-- ANALYSIS 2: Slow-Moving Inventory Classification
--------------------------------------------------

DROP TABLE IF EXISTS #SlowMovingInventory;

SELECT

    IAM.*,

    -- Sales-based classification

    CASE

        WHEN StockQuantity = 0
            THEN 'NO_STOCK'

        WHEN LastSaleDate IS NULL
            THEN 'NO_SALES_HISTORY'

        WHEN DaysSinceLastSale >= 90
            THEN 'DEAD_STOCK_RISK'

        WHEN DaysSinceLastSale >= 60
            THEN 'VERY_SLOW_MOVING'

        WHEN DaysSinceLastSale >= 30
            THEN 'SLOW_MOVING'

        ELSE 'ACTIVE'

    END AS SalesActivityStatus,

    -- Operational activity classification

    CASE

        WHEN StockQuantity = 0
            THEN 'NO_STOCK'

        WHEN DaysSinceLastOperationalMovement >= 90
            THEN 'LONG_TERM_INACTIVE'

        WHEN DaysSinceLastOperationalMovement >= 60
            THEN 'HIGH_INACTIVITY'

        WHEN DaysSinceLastOperationalMovement >= 30
            THEN 'MODERATE_INACTIVITY'

        WHEN LastOperationalMovementDate IS NULL
            THEN 'NO_OPERATIONAL_HISTORY'

        ELSE 'RECENT_ACTIVITY'

    END AS OperationalActivityStatus,

    -- Sales-based capital at risk

    CASE

        WHEN StockQuantity > 0

         AND DaysSinceLastSale >= 30

            THEN InventoryCapital

        ELSE 0

    END AS PotentialAtRiskCapital,

    -- Capital without sales history

    CASE

        WHEN StockQuantity > 0

         AND LastSaleDate IS NULL

            THEN InventoryCapital

        ELSE 0

    END AS UnassessedInventoryCapital

INTO #SlowMovingInventory

FROM #InventoryActivityMetrics AS IAM;

GO

SELECT

    WarehouseName,
    ProductName,
    SKU,

    StockQuantity,

    DaysSinceLastMovement,
    DaysSinceLastSale,

    SalesActivityStatus,
    OperationalActivityStatus,

    InventoryCapital,
    PotentialAtRiskCapital,
    UnassessedInventoryCapital

FROM #SlowMovingInventory

ORDER BY

    PotentialAtRiskCapital DESC,
    InventoryCapital DESC,
    InventoryId;

GO

--------------------------------------------------
-- ANALYSIS 3: Sales Velocity & Days of Supply
--------------------------------------------------

;WITH SalesVelocity AS
(
    SELECT

        SMI.*,

        CASE

            WHEN InventoryRecordAgeDays >= 30

                THEN CAST
                (
                    SoldQuantityLast30Days / 30.0
                    AS DECIMAL(19, 4)
                )

            ELSE NULL

        END AS AverageDailySales30Days,

        CASE

            WHEN InventoryRecordAgeDays >= 90

                THEN CAST
                (
                    SoldQuantityLast90Days / 90.0
                    AS DECIMAL(19, 4)
                )

            ELSE NULL

        END AS AverageDailySales90Days

    FROM #SlowMovingInventory AS SMI
)

SELECT

    WarehouseName,
    ProductName,

    StockQuantity,
    AvailableQuantity,

    InventoryRecordAgeDays,

    SoldQuantityLast30Days,
    SoldQuantityLast90Days,

    AverageDailySales30Days,
    AverageDailySales90Days,

    CAST
    (
        AvailableQuantity

        / NULLIF(AverageDailySales30Days, 0)

        AS DECIMAL(19, 2)

    ) AS EstimatedDaysOfSupply30,

    CAST
    (
        AvailableQuantity

        / NULLIF(AverageDailySales90Days, 0)

        AS DECIMAL(19, 2)

    ) AS EstimatedDaysOfSupply90,

    CASE

        WHEN StockQuantity = 0
            THEN 'NO_STOCK'

        WHEN InventoryRecordAgeDays < 30
            THEN 'INSUFFICIENT_HISTORY'

        WHEN LastSaleDate IS NULL
            THEN 'NO_SALES_HISTORY'

        WHEN AverageDailySales30Days = 0
            THEN 'NO_RECENT_DEMAND'

        WHEN AvailableQuantity /
             NULLIF(AverageDailySales30Days, 0) > 90

            THEN 'HIGH_STOCK_COVERAGE'

        WHEN AvailableQuantity /
             NULLIF(AverageDailySales30Days, 0) < 15

            THEN 'LOW_STOCK_COVERAGE'

        ELSE 'NORMAL_STOCK_COVERAGE'

    END AS StockCoverageStatus

FROM SalesVelocity

ORDER BY

    InventoryCapital DESC,
    InventoryId;

GO

--------------------------------------------------
-- ANALYSIS 4: Inventory Capital Exposure
--------------------------------------------------

WITH CapitalSummary AS
(
    SELECT

        SalesActivityStatus,

        COUNT(*) AS TotalInventoryRecords,

        COUNT(DISTINCT ProductId)
            AS UniqueProducts,

        SUM(CAST(StockQuantity AS BIGINT))
            AS TotalStock,

        SUM(InventoryCapital)
            AS TotalInventoryCapital,

        SUM(PotentialAtRiskCapital)
            AS PotentialAtRiskCapital,

        SUM(UnassessedInventoryCapital)
            AS UnassessedInventoryCapital

    FROM #SlowMovingInventory

    GROUP BY SalesActivityStatus
)

SELECT

    SalesActivityStatus,

    TotalInventoryRecords,
    UniqueProducts,
    TotalStock,

    TotalInventoryCapital,
    PotentialAtRiskCapital,
    UnassessedInventoryCapital,

    CAST
    (
        TotalInventoryCapital * 100.0

        / NULLIF
        (
            SUM(TotalInventoryCapital) OVER (), 0
        )

        AS DECIMAL(19, 2)

    ) AS CompanyCapitalPercentage

FROM CapitalSummary

ORDER BY TotalInventoryCapital DESC;

GO

--------------------------------------------------
-- ANALYSIS 5: Warehouse Inactivity Ranking
--------------------------------------------------

WITH WarehouseInactivity AS
(
    SELECT

        WarehouseId,
        WarehouseName,
        Country,

        COUNT(*) AS TotalInventoryRecords,

        COUNT
        (
            CASE
                WHEN StockQuantity > 0
                    THEN 1
            END
        ) AS StockedRecords,

        COUNT
        (
            CASE

                WHEN SalesActivityStatus =
                     'NO_SALES_HISTORY'

                    THEN 1

            END
        ) AS NoSalesHistoryRecords,

        COUNT
        (
            CASE

                WHEN SalesActivityStatus IN
                (
                    'SLOW_MOVING',
                    'VERY_SLOW_MOVING',
                    'DEAD_STOCK_RISK'
                )

                    THEN 1

            END
        ) AS SlowMovingRecords,

        COUNT
        (
            CASE

                WHEN SalesActivityStatus =
                     'DEAD_STOCK_RISK'

                    THEN 1

            END
        ) AS DeadStockRiskRecords,

        SUM(InventoryCapital)
            AS TotalInventoryCapital,

        SUM(PotentialAtRiskCapital)
            AS PotentialAtRiskCapital,

        SUM(UnassessedInventoryCapital)
            AS UnassessedInventoryCapital,

        AVG
        (
            CAST
            (
                CASE
                    WHEN StockQuantity > 0
                        THEN DaysSinceLastMovement
                END

                AS DECIMAL(19, 4)
            )
        ) AS AverageInactivityDays

    FROM #SlowMovingInventory

    GROUP BY

        WarehouseId,
        WarehouseName,
        Country
)

SELECT

    WarehouseName,
    Country,

    TotalInventoryRecords,
    StockedRecords,

    NoSalesHistoryRecords,
    SlowMovingRecords,
    DeadStockRiskRecords,

    TotalInventoryCapital,
    PotentialAtRiskCapital,
    UnassessedInventoryCapital,

    CAST
    (
        PotentialAtRiskCapital * 100.0
        / NULLIF(TotalInventoryCapital, 0)

        AS DECIMAL(19, 2)

    ) AS CapitalRiskPercentage,

    CAST
    (
        UnassessedInventoryCapital * 100.0
        / NULLIF(TotalInventoryCapital, 0)

        AS DECIMAL(19, 2)

    ) AS UnassessedCapitalPercentage,

    CAST(AverageInactivityDays AS DECIMAL(19, 2))
        AS AverageInactivityDays,

    DENSE_RANK() OVER
    (
        ORDER BY PotentialAtRiskCapital DESC

    ) AS CapitalRiskRank,

    DENSE_RANK() OVER
    (
        ORDER BY UnassessedInventoryCapital DESC

    ) AS UnassessedCapitalRank

FROM WarehouseInactivity

ORDER BY

    CapitalRiskRank,
    UnassessedCapitalRank,
    WarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 6: Inventory Management Recommendations
--------------------------------------------------

SELECT

    WarehouseName,
    ProductName,
    SKU,

    StockQuantity,
    AvailableQuantity,

    DaysSinceLastMovement,
    DaysSinceLastSale,

    SalesActivityStatus,
    OperationalActivityStatus,

    InventoryCapital,
    PotentialAtRiskCapital,

    CASE

        WHEN SalesActivityStatus = 'NO_STOCK'

            THEN 'REVIEW_REPLENISHMENT_REQUIREMENTS'

        WHEN SalesActivityStatus = 'NO_SALES_HISTORY'

            THEN 'COLLECT_SALES_HISTORY'

        WHEN SalesActivityStatus = 'DEAD_STOCK_RISK'

            THEN 'REVIEW_LIQUIDATION_OPTIONS'

        WHEN SalesActivityStatus = 'VERY_SLOW_MOVING'

            THEN 'REVIEW_DISCOUNT_STRATEGY'

        WHEN SalesActivityStatus = 'SLOW_MOVING'

            THEN 'REVIEW_PURCHASE_QUANTITIES'

        ELSE 'CONTINUE_REGULAR_MONITORING'

    END AS RecommendedAction,

    CASE

        WHEN SalesActivityStatus = 'NO_STOCK'
            THEN 'REPLENISHMENT_REVIEW'

        WHEN SalesActivityStatus = 'NO_SALES_HISTORY'
            THEN 'DATA_REQUIRED'

        WHEN SalesActivityStatus = 'DEAD_STOCK_RISK'
            THEN 'URGENT'

        WHEN SalesActivityStatus = 'VERY_SLOW_MOVING'
            THEN 'HIGH'

        WHEN SalesActivityStatus = 'SLOW_MOVING'
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS ManagementPriority

FROM #SlowMovingInventory

ORDER BY

    PotentialAtRiskCapital DESC,
    InventoryCapital DESC,
    InventoryId;

GO
