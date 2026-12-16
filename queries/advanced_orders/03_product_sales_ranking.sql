USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 03
-- PRODUCT SALES RANKING
--------------------------------------------------

--------------------------------------------------
-- 01. ANALYSIS PARAMETERS
--------------------------------------------------

DECLARE @CurrencyCode CHAR(3) = 'TRY';

DECLARE @HighMarginTarget DECIMAL(5,2) = 30.00;

DECLARE @HealthyMarginTarget DECIMAL(5,2) = 20.00;

DECLARE @HighReturnRate DECIMAL(5,2) = 10.00;

DECLARE @TopProductCount INT = 10;


DROP TABLE IF EXISTS #ProductSalesRanking;


--------------------------------------------------
-- 02. PRODUCT SALES AGGREGATION
--------------------------------------------------

;WITH ProductSales AS
(
    SELECT
        ProductId,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        COUNT
        (
            DISTINCT CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN OrderId
            END
        ) AS CompletedOrders,

        COUNT
        (
            DISTINCT CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN CustomerId
            END
        ) AS PurchasingCustomers,

        SUM(CAST(OrderedQuantity AS BIGINT))
            AS TotalOrderedQuantity,

        SUM(CAST(ReservedQuantity AS BIGINT))
            AS TotalReservedQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS TotalShippedQuantity,

        SUM(CAST(ReturnedQuantity AS BIGINT))
            AS TotalReturnedQuantity,

        SUM(CAST(CompletedSalesQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(CAST(CancelledQuantity AS BIGINT))
            AS CancelledQuantity,

        SUM(CompletedNetRevenue)
            AS NetRevenue,

        SUM(CompletedProductCost)
            AS ProductCost,

        SUM(CompletedGrossProfit)
            AS GrossProfit,

        SUM(CompletedLineAmount)
            AS CompletedSalesValue,

        SUM
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN DiscountAmount
                ELSE 0
            END
        ) AS CompletedDiscountAmount,

        SUM(ReturnedNetRevenue)
            AS ReturnedNetRevenue,

        MIN
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN CompletedAt
            END
        ) AS FirstSaleDate,

        MAX
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN CompletedAt
            END
        ) AS LastSaleDate

    FROM dbo.vw_OrderItemDetails

    WHERE CurrencyCode = @CurrencyCode

    GROUP BY ProductId
),

--------------------------------------------------
-- 03. CURRENT INVENTORY AGGREGATION
--------------------------------------------------

ProductInventory AS
(
    SELECT
        I.ProductId,

        SUM(CAST(I.StockQuantity AS BIGINT))
            AS CurrentStockQuantity,

        SUM(CAST(I.ReservedQuantity AS BIGINT))
            AS CurrentReservedQuantity,

        SUM(CAST(I.AvailableQuantity AS BIGINT))
            AS CurrentAvailableQuantity,

        COUNT(DISTINCT I.WarehouseId)
            AS ActiveWarehouseCount

    FROM dbo.Inventory AS I

    INNER JOIN dbo.Warehouses AS W
        ON I.WarehouseId = W.WarehouseId

    WHERE W.IsActive = 1

    GROUP BY I.ProductId
),

--------------------------------------------------
-- 04. PRODUCT PERFORMANCE BASE
--------------------------------------------------

ProductMetrics AS
(
    SELECT
        P.ProductId,

        P.ProductName,

        P.SKU,

        P.CategoryId,

        C.CategoryName,

        P.IsActive AS IsProductActive,

        @CurrencyCode AS CurrencyCode,

        COALESCE(PS.TotalOrders, 0)
            AS TotalOrders,

        COALESCE(PS.CompletedOrders, 0)
            AS CompletedOrders,

        COALESCE(PS.PurchasingCustomers, 0)
            AS PurchasingCustomers,

        COALESCE(PS.TotalOrderedQuantity, 0)
            AS TotalOrderedQuantity,

        COALESCE(PS.TotalReservedQuantity, 0)
            AS TotalReservedQuantity,

        COALESCE(PS.TotalShippedQuantity, 0)
            AS TotalShippedQuantity,

        COALESCE(PS.TotalReturnedQuantity, 0)
            AS TotalReturnedQuantity,

        COALESCE(PS.SoldQuantity, 0)
            AS SoldQuantity,

        COALESCE(PS.CancelledQuantity, 0)
            AS CancelledQuantity,

        COALESCE(PS.NetRevenue, 0)
            AS NetRevenue,

        COALESCE(PS.ProductCost, 0)
            AS ProductCost,

        COALESCE(PS.GrossProfit, 0)
            AS GrossProfit,

        COALESCE(PS.CompletedSalesValue, 0)
            AS CompletedSalesValue,

        COALESCE(PS.CompletedDiscountAmount, 0)
            AS CompletedDiscountAmount,

        COALESCE(PS.ReturnedNetRevenue, 0)
            AS ReturnedNetRevenue,

        COALESCE(PI.CurrentStockQuantity, 0)
            AS CurrentStockQuantity,

        COALESCE(PI.CurrentReservedQuantity, 0)
            AS CurrentReservedQuantity,

        COALESCE(PI.CurrentAvailableQuantity, 0)
            AS CurrentAvailableQuantity,

        COALESCE(PI.ActiveWarehouseCount, 0)
            AS ActiveWarehouseCount,

        PS.FirstSaleDate,

        PS.LastSaleDate,

        DATEDIFF
        (
            DAY,
            PS.LastSaleDate,
            SYSUTCDATETIME()

        ) AS DaysSinceLastSale,

        --------------------------------------------------
        -- PROFITABILITY METRICS
        --------------------------------------------------

        CAST
        (
            PS.GrossProfit * 100.0
            / NULLIF(PS.NetRevenue, 0)

            AS DECIMAL(19,2)

        ) AS GrossProfitMargin,

        CAST
        (
            PS.NetRevenue
            / NULLIF(PS.SoldQuantity, 0)

            AS DECIMAL(19,2)

        ) AS AverageNetSellingPrice,

        CAST
        (
            PS.GrossProfit
            / NULLIF(PS.SoldQuantity, 0)

            AS DECIMAL(19,2)

        ) AS AverageProfitPerUnit,

        --------------------------------------------------
        -- RETURN AND CANCELLATION METRICS
        --------------------------------------------------

        CAST
        (
            PS.TotalReturnedQuantity * 100.0
            / NULLIF(PS.TotalShippedQuantity, 0)

            AS DECIMAL(19,2)

        ) AS ProductReturnRate,

        CAST
        (
            PS.CancelledQuantity * 100.0
            / NULLIF(PS.TotalOrderedQuantity, 0)

            AS DECIMAL(19,2)

        ) AS ProductCancellationRate

    FROM dbo.Products AS P

    INNER JOIN dbo.Categories AS C
        ON P.CategoryId = C.CategoryId

    LEFT JOIN ProductSales AS PS
        ON P.ProductId = PS.ProductId

    LEFT JOIN ProductInventory AS PI
        ON P.ProductId = PI.ProductId
),

--------------------------------------------------
-- 05. PRODUCT RANKING
--------------------------------------------------

ProductRanking AS
(
    SELECT
        PM.*,

        CASE
            WHEN SoldQuantity > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY
                    CASE WHEN SoldQuantity > 0
                        THEN 1 ELSE 0
                    END

                ORDER BY SoldQuantity DESC
            )

        END AS SalesQuantityRank,

        CASE
            WHEN SoldQuantity > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY
                    CASE WHEN SoldQuantity > 0
                        THEN 1 ELSE 0
                    END

                ORDER BY NetRevenue DESC
            )

        END AS RevenueRank,

        CASE
            WHEN SoldQuantity > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY
                    CASE WHEN SoldQuantity > 0
                        THEN 1 ELSE 0
                    END

                ORDER BY GrossProfit DESC
            )

        END AS ProfitRank,

        CASE
            WHEN SoldQuantity > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY
                    CategoryId,

                    CASE WHEN SoldQuantity > 0
                        THEN 1 ELSE 0
                    END

                ORDER BY NetRevenue DESC
            )

        END AS CategoryRevenueRank,

        --------------------------------------------------
        -- TOTAL REVENUE CONTRIBUTION
        --------------------------------------------------

        CAST
        (
            NetRevenue * 100.0

            / NULLIF
            (
                SUM(NetRevenue) OVER (),
                0
            )

            AS DECIMAL(19,2)

        ) AS RevenueContributionPercentage,

        --------------------------------------------------
        -- CATEGORY REVENUE CONTRIBUTION
        --------------------------------------------------

        CAST
        (
            NetRevenue * 100.0

            / NULLIF
            (
                SUM(NetRevenue) OVER
                (
                    PARTITION BY CategoryId
                ),
                0
            )

            AS DECIMAL(19,2)

        ) AS CategoryRevenueContribution,

        --------------------------------------------------
        -- CUMULATIVE REVENUE
        --------------------------------------------------

        SUM(NetRevenue) OVER
        (
            ORDER BY
                NetRevenue DESC,
                ProductId

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW

        ) AS CumulativeRevenue,

        SUM(NetRevenue) OVER
        (
            ORDER BY
                NetRevenue DESC,
                ProductId

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND 1 PRECEDING

        ) AS PreviousCumulativeRevenue,

        SUM(NetRevenue) OVER ()
            AS TotalCompanyRevenue

    FROM ProductMetrics AS PM
),

--------------------------------------------------
-- 06. ABC SALES CLASSIFICATION
--------------------------------------------------

ABCClassification AS
(
    SELECT
        PR.*,

        CAST
        (
            CumulativeRevenue * 100.0
            / NULLIF(TotalCompanyRevenue, 0)

            AS DECIMAL(19,2)

        ) AS CumulativeRevenuePercentage,

        CASE

            WHEN SoldQuantity = 0
                THEN 'NO_SALES'

            WHEN NetRevenue <= 0
                THEN 'NO_REVENUE'

            WHEN COALESCE
                 (
                     PreviousCumulativeRevenue,
                     0
                 ) * 100.0

                 / NULLIF(TotalCompanyRevenue, 0) < 80

                THEN 'A'

            WHEN COALESCE
                 (
                     PreviousCumulativeRevenue,
                     0
                 ) * 100.0

                 / NULLIF(TotalCompanyRevenue, 0) < 95

                THEN 'B'

            ELSE 'C'

        END AS ABCSalesClass

    FROM ProductRanking AS PR
)

--------------------------------------------------
-- 07. FINAL PRODUCT PERFORMANCE DATASET
--------------------------------------------------

SELECT
    AC.*,

    --------------------------------------------------
    -- PROFITABILITY SEGMENT
    --------------------------------------------------

    CASE

        WHEN SoldQuantity = 0
            THEN 'NO_SALES'

        WHEN GrossProfit < 0
            THEN 'LOSS'

        WHEN GrossProfit = 0
            THEN 'BREAK_EVEN'

        WHEN GrossProfitMargin >= @HighMarginTarget
            THEN 'HIGH_MARGIN'

        WHEN GrossProfitMargin >= @HealthyMarginTarget
            THEN 'HEALTHY_MARGIN'

        ELSE 'LOW_MARGIN'

    END AS ProfitabilitySegment,

    --------------------------------------------------
    -- PRODUCT PERFORMANCE STATUS
    --------------------------------------------------

    CASE

        WHEN IsProductActive = 0
            THEN 'INACTIVE_PRODUCT'

        WHEN ProductReturnRate >= @HighReturnRate
            THEN 'HIGH_RETURN_RISK'

        WHEN SoldQuantity = 0
         AND CurrentAvailableQuantity = 0
            THEN 'NO_SALES_NO_STOCK'

        WHEN SoldQuantity = 0
            THEN 'NO_COMPLETED_SALES'

        WHEN GrossProfit < 0
            THEN 'UNPROFITABLE_PRODUCT'

        WHEN CurrentAvailableQuantity = 0
            THEN 'OUT_OF_STOCK'

        WHEN ABCSalesClass = 'A'
         AND GrossProfitMargin >= @HealthyMarginTarget
            THEN 'TOP_PERFORMER'

        WHEN GrossProfitMargin < @HealthyMarginTarget
            THEN 'LOW_PROFITABILITY'

        ELSE 'STANDARD_PERFORMER'

    END AS ProductPerformanceStatus,

    --------------------------------------------------
    -- RECOMMENDED BUSINESS ACTION
    --------------------------------------------------

    CASE

        WHEN IsProductActive = 0
            THEN 'REVIEW_PRODUCT_STATUS'

        WHEN ProductReturnRate >= @HighReturnRate
            THEN 'INVESTIGATE_RETURNS'

        WHEN GrossProfit < 0
            THEN 'REVIEW_PRICING'

        WHEN SoldQuantity > 0
         AND CurrentAvailableQuantity = 0
            THEN 'REVIEW_REPLENISHMENT'

        WHEN SoldQuantity = 0
         AND CurrentAvailableQuantity > 0
            THEN 'REVIEW_SALES_OPPORTUNITIES'

        WHEN ABCSalesClass = 'A'
         AND GrossProfitMargin >= @HealthyMarginTarget
            THEN 'PRIORITIZE_AVAILABILITY'

        WHEN SoldQuantity > 0
         AND GrossProfitMargin < @HealthyMarginTarget
            THEN 'OPTIMIZE_PRODUCT_MARGIN'

        ELSE 'MONITOR_PERFORMANCE'

    END AS RecommendedAction

INTO #ProductSalesRanking

FROM ABCClassification AS AC;


--------------------------------------------------
-- 08. TOP SELLING PRODUCTS
--------------------------------------------------

SELECT TOP (@TopProductCount)

    ProductId,

    ProductName,

    SKU,

    CategoryName,

    SoldQuantity,

    CompletedOrders,

    PurchasingCustomers,

    NetRevenue,

    GrossProfit,

    GrossProfitMargin,

    SalesQuantityRank,

    RevenueRank,

    ProfitRank

FROM #ProductSalesRanking

WHERE SoldQuantity > 0

ORDER BY
    SoldQuantity DESC,
    NetRevenue DESC,
    ProductId;


--------------------------------------------------
-- 09. TOP REVENUE GENERATING PRODUCTS
--------------------------------------------------

SELECT TOP (@TopProductCount)

    ProductId,

    ProductName,

    CategoryName,

    SoldQuantity,

    NetRevenue,

    RevenueContributionPercentage,

    CumulativeRevenuePercentage,

    ABCSalesClass,

    RevenueRank

FROM #ProductSalesRanking

WHERE SoldQuantity > 0

ORDER BY
    NetRevenue DESC,
    ProductId;


--------------------------------------------------
-- 10. PRODUCT PROFITABILITY RANKING
--------------------------------------------------

SELECT

    ProductId,

    ProductName,

    CategoryName,

    SoldQuantity,

    NetRevenue,

    ProductCost,

    GrossProfit,

    GrossProfitMargin,

    AverageProfitPerUnit,

    ProfitabilitySegment,

    ProfitRank

FROM #ProductSalesRanking

WHERE SoldQuantity > 0

ORDER BY
    ProfitRank,
    ProductId;


--------------------------------------------------
-- 11. CATEGORY PRODUCT RANKING
--------------------------------------------------

SELECT

    CategoryId,

    CategoryName,

    ProductId,

    ProductName,

    SoldQuantity,

    NetRevenue,

    GrossProfit,

    CategoryRevenueContribution,

    CategoryRevenueRank

FROM #ProductSalesRanking

WHERE SoldQuantity > 0

ORDER BY
    CategoryName,
    CategoryRevenueRank,
    ProductId;


--------------------------------------------------
-- 12. ABC SALES CLASS SUMMARY
--------------------------------------------------

SELECT

    ABCSalesClass,

    COUNT_BIG(*) AS TotalProducts,

    SUM(SoldQuantity)
        AS TotalSoldQuantity,

    SUM(NetRevenue)
        AS TotalNetRevenue,

    SUM(GrossProfit)
        AS TotalGrossProfit,

    SUM(CurrentAvailableQuantity)
        AS TotalAvailableStock,

    CAST
    (
        SUM(NetRevenue) * 100.0

        / NULLIF
        (
            SUM(SUM(NetRevenue)) OVER (),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage

FROM #ProductSalesRanking

GROUP BY ABCSalesClass

ORDER BY

    CASE ABCSalesClass

        WHEN 'A' THEN 1
        WHEN 'B' THEN 2
        WHEN 'C' THEN 3
        WHEN 'NO_REVENUE' THEN 4
        ELSE 5

    END;


--------------------------------------------------
-- 13. PRODUCT RETURN ANALYSIS
--------------------------------------------------

SELECT

    ProductId,

    ProductName,

    TotalShippedQuantity,

    TotalReturnedQuantity,

    ProductReturnRate,

    ReturnedNetRevenue,

    ProductPerformanceStatus,

    RecommendedAction

FROM #ProductSalesRanking

WHERE TotalReturnedQuantity > 0

ORDER BY
    ProductReturnRate DESC,
    ReturnedNetRevenue DESC,
    ProductId;


--------------------------------------------------
-- 14. PRODUCT SALES OPPORTUNITIES
--------------------------------------------------

SELECT

    ProductId,

    ProductName,

    CategoryName,

    TotalOrders,

    SoldQuantity,

    CurrentStockQuantity,

    CurrentAvailableQuantity,

    DaysSinceLastSale,

    ProductPerformanceStatus,

    RecommendedAction

FROM #ProductSalesRanking

WHERE IsProductActive = 1

  AND SoldQuantity = 0

  AND CurrentAvailableQuantity > 0

ORDER BY
    CurrentAvailableQuantity DESC,
    ProductId;


--------------------------------------------------
-- 15. COMPLETE PRODUCT PERFORMANCE REPORT
--------------------------------------------------

SELECT

    ProductId,

    ProductName,

    CategoryName,

    IsProductActive,

    TotalOrders,

    SoldQuantity,

    NetRevenue,

    GrossProfit,

    GrossProfitMargin,

    ProductReturnRate,

    CurrentAvailableQuantity,

    ABCSalesClass,

    ProfitabilitySegment,

    ProductPerformanceStatus,

    RecommendedAction

FROM #ProductSalesRanking

ORDER BY
    IsProductActive DESC,
    NetRevenue DESC,
    ProductId;


--------------------------------------------------
-- 16. VALIDATION
--------------------------------------------------

SELECT

    'Product Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #ProductSalesRanking
        )
        =
        (
            SELECT COUNT_BIG(*)
            FROM dbo.Products
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'Sales Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(SoldQuantity), 0)
            FROM #ProductSalesRanking
        )
        =
        (
            SELECT COALESCE
            (
                SUM(CAST(CompletedSalesQuantity AS BIGINT)),
                0
            )

            FROM dbo.vw_OrderItemDetails

            WHERE CurrencyCode = @CurrencyCode
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Financial Reconciliation',

    CASE

        WHEN NOT EXISTS
        (
            SELECT

                COALESCE(SUM(NetRevenue), 0),

                COALESCE(SUM(ProductCost), 0),

                COALESCE(SUM(GrossProfit), 0)

            FROM #ProductSalesRanking

            EXCEPT

            SELECT

                COALESCE(SUM(CompletedNetRevenue), 0),

                COALESCE(SUM(CompletedProductCost), 0),

                COALESCE(SUM(CompletedGrossProfit), 0)

            FROM dbo.vw_OrderItemDetails

            WHERE CurrencyCode = @CurrencyCode
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Return Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(TotalReturnedQuantity), 0)
            FROM #ProductSalesRanking
        )
        =
        (
            SELECT COALESCE
            (
                SUM(CAST(ReturnedQuantity AS BIGINT)),
                0
            )

            FROM dbo.vw_OrderItemDetails

            WHERE CurrencyCode = @CurrencyCode
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 17. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #ProductSalesRanking;

GO