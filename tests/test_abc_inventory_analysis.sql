USE CommerceDB;
GO

DROP TABLE IF EXISTS #ABCInventoryAnalysis;

WITH ProductInventoryValue AS
(
    SELECT
        ProductId,
        ProductName,
        SKU,

        COUNT(DISTINCT WarehouseId)
            AS WarehouseCount,

        SUM(CAST(StockQuantity AS BIGINT))
            AS TotalStock,

        SUM(CAST(AvailableQuantity AS BIGINT))
            AS TotalAvailableStock,

        CAST
        (
            SUM(TotalInventoryCost)
            AS DECIMAL(28, 2)
        ) AS ProductInventoryValue

    FROM dbo.vw_InventoryValuation

    GROUP BY
        ProductId,
        ProductName,
        SKU
),

InventoryRanking AS
(
    SELECT
        PIV.*,

        ROW_NUMBER() OVER
        (
            ORDER BY
                ProductInventoryValue DESC,
                ProductId
        ) AS ProductSequence,

        DENSE_RANK() OVER
        (
            ORDER BY ProductInventoryValue DESC
        ) AS InventoryValueRank,

        SUM(ProductInventoryValue) OVER ()
            AS CompanyInventoryValue,

        SUM(ProductInventoryValue) OVER
        (
            ORDER BY
                ProductInventoryValue DESC,
                ProductId

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeInventoryValue

    FROM ProductInventoryValue AS PIV
),

InventoryPercentage AS
(
    SELECT
        IR.*,

        CAST
        (
            ProductInventoryValue * 100.0
            / NULLIF(CompanyInventoryValue, 0)

            AS DECIMAL(19, 4)

        ) AS InventoryValuePercentage,

        CAST
        (
            CumulativeInventoryValue * 100.0
            / NULLIF(CompanyInventoryValue, 0)

            AS DECIMAL(19, 4)

        ) AS CumulativeValuePercentage,

        CAST
        (
            (
                CumulativeInventoryValue -
                ProductInventoryValue
            ) * 100.0
            / NULLIF(CompanyInventoryValue, 0)

            AS DECIMAL(19, 4)

        ) AS PreviousCumulativePercentage

    FROM InventoryRanking AS IR
)

SELECT

    IP.*,

    CASE

        WHEN ProductInventoryValue = 0
            THEN 'C'

        WHEN PreviousCumulativePercentage < 80
            THEN 'A'

        WHEN PreviousCumulativePercentage < 95
            THEN 'B'

        ELSE 'C'

    END AS ABCClass

INTO #ABCInventoryAnalysis

FROM InventoryPercentage AS IP;

GO

--TEST 1

SELECT

    ProductSequence,
    ProductName,
    ProductInventoryValue,

    InventoryValuePercentage,
    PreviousCumulativePercentage,
    CumulativeValuePercentage,

    ABCClass

FROM #ABCInventoryAnalysis

ORDER BY ProductSequence;

GO

--TEST 2
