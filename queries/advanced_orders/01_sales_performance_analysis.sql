USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 01
-- SALES PERFORMANCE ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. EXECUTIVE SALES OVERVIEW
--------------------------------------------------

SELECT

    CurrencyCode,

    TotalOrders,

    CompletedOrders,

    PurchasingCustomers,

    CompletedSalesQuantity,

    CompletedOrderValue,

    CompletedNetProductRevenue,

    CompletedProductCost,

    CompletedGrossProfit,

    CompletedGrossProfitMargin,

    AverageCompletedOrderValue,

    OrderCompletionRate,

    CustomerPurchaseRate,

    RepeatCustomerRate,

    CancellationRate,

    OrderReturnRate

FROM dbo.vw_CompanyOrderSummary

ORDER BY CurrencyCode;


--------------------------------------------------
-- 02. MONTHLY SALES PERFORMANCE
-- Based on order completion date
--------------------------------------------------

;WITH MonthlySales AS
(
    SELECT

        CurrencyCode,

        DATEFROMPARTS
        (
            YEAR(CompletedAt),
            MONTH(CompletedAt),
            1

        ) AS SalesMonth,

        COUNT_BIG(*) AS CompletedOrders,

        COUNT(DISTINCT CustomerId)
            AS PurchasingCustomers,

        SUM(CAST(NetShippedQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(CompletedOrderAmount)
            AS TotalSalesValue,

        SUM(CompletedNetProductRevenue)
            AS NetRevenue,

        SUM(CompletedProductCost)
            AS ProductCost,

        SUM(CompletedGrossProfit)
            AS GrossProfit

    FROM dbo.vw_OrderOverview

    WHERE OrderStatus = 'COMPLETED'

    GROUP BY

        CurrencyCode,

        DATEFROMPARTS
        (
            YEAR(CompletedAt),
            MONTH(CompletedAt),
            1
        )
)

SELECT

    CurrencyCode,

    SalesMonth,

    CompletedOrders,

    PurchasingCustomers,

    SoldQuantity,

    TotalSalesValue,

    NetRevenue,

    ProductCost,

    GrossProfit,

    CAST
    (
        GrossProfit * 100.0
        / NULLIF(NetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CAST
    (
        TotalSalesValue
        / NULLIF(CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageOrderValue,

    --------------------------------------------------
    -- YEAR-TO-DATE NET REVENUE
    --------------------------------------------------

    SUM(NetRevenue) OVER
    (
        PARTITION BY
            CurrencyCode,
            YEAR(SalesMonth)

        ORDER BY SalesMonth

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS YearToDateNetRevenue,

    --------------------------------------------------
    -- YEAR-TO-DATE GROSS PROFIT
    --------------------------------------------------

    SUM(GrossProfit) OVER
    (
        PARTITION BY
            CurrencyCode,
            YEAR(SalesMonth)

        ORDER BY SalesMonth

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS YearToDateGrossProfit

FROM MonthlySales

ORDER BY

    CurrencyCode,

    SalesMonth;


--------------------------------------------------
-- 03. CATEGORY SALES PERFORMANCE
--------------------------------------------------

;WITH CategorySales AS
(
    SELECT

        OI.CurrencyCode,

        P.CategoryId,

        COUNT(DISTINCT OI.OrderId)
            AS CompletedOrders,

        COUNT(DISTINCT OI.ProductId)
            AS DistinctSoldProducts,

        SUM(CAST(OI.CompletedSalesQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(OI.CompletedNetRevenue)
            AS NetRevenue,

        SUM(OI.CompletedProductCost)
            AS ProductCost,

        SUM(OI.CompletedGrossProfit)
            AS GrossProfit

    FROM dbo.vw_OrderItemDetails AS OI

    INNER JOIN dbo.Products AS P
        ON OI.ProductId = P.ProductId

    WHERE OI.OrderStatus = 'COMPLETED'

    GROUP BY

        OI.CurrencyCode,

        P.CategoryId
)

SELECT

    CS.CurrencyCode,

    CS.CategoryId,

    C.CategoryName,

    CS.CompletedOrders,

    CS.DistinctSoldProducts,

    CS.SoldQuantity,

    CS.NetRevenue,

    CS.ProductCost,

    CS.GrossProfit,

    CAST
    (
        CS.GrossProfit * 100.0
        / NULLIF(CS.NetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    --------------------------------------------------
    -- CATEGORY REVENUE CONTRIBUTION
    --------------------------------------------------

    CAST
    (
        CS.NetRevenue * 100.0

        / NULLIF
        (
            SUM(CS.NetRevenue) OVER
            (
                PARTITION BY CS.CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage,

    --------------------------------------------------
    -- CATEGORY REVENUE RANK
    --------------------------------------------------

    DENSE_RANK() OVER
    (
        PARTITION BY CS.CurrencyCode

        ORDER BY CS.NetRevenue DESC

    ) AS RevenueRank,

    --------------------------------------------------
    -- CATEGORY PROFIT RANK
    --------------------------------------------------

    DENSE_RANK() OVER
    (
        PARTITION BY CS.CurrencyCode

        ORDER BY CS.GrossProfit DESC

    ) AS ProfitRank

FROM CategorySales AS CS

INNER JOIN dbo.Categories AS C
    ON CS.CategoryId = C.CategoryId

ORDER BY

    CS.CurrencyCode,

    RevenueRank,

    CS.CategoryId;


--------------------------------------------------
-- 04. COUNTRY SALES PERFORMANCE
-- Based on customer shipping destination
--------------------------------------------------

;WITH CountrySales AS
(
    SELECT

        CurrencyCode,

        COALESCE(ShippingCountry, N'Unknown')
            AS Country,

        COUNT_BIG(*) AS CompletedOrders,

        COUNT(DISTINCT CustomerId)
            AS PurchasingCustomers,

        SUM(CAST(NetShippedQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(CompletedOrderAmount)
            AS TotalSalesValue,

        SUM(CompletedNetProductRevenue)
            AS NetRevenue,

        SUM(CompletedProductCost)
            AS ProductCost,

        SUM(CompletedGrossProfit)
            AS GrossProfit

    FROM dbo.vw_OrderOverview

    WHERE OrderStatus = 'COMPLETED'

    GROUP BY

        CurrencyCode,

        COALESCE(ShippingCountry, N'Unknown')
)

SELECT

    CurrencyCode,

    Country,

    CompletedOrders,

    PurchasingCustomers,

    SoldQuantity,

    TotalSalesValue,

    NetRevenue,

    ProductCost,

    GrossProfit,

    CAST
    (
        GrossProfit * 100.0
        / NULLIF(NetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CAST
    (
        TotalSalesValue
        / NULLIF(CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageOrderValue,

    CAST
    (
        NetRevenue * 100.0

        / NULLIF
        (
            SUM(NetRevenue) OVER
            (
                PARTITION BY CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY NetRevenue DESC

    ) AS CountrySalesRank

FROM CountrySales

ORDER BY

    CurrencyCode,

    CountrySalesRank,

    Country;


--------------------------------------------------
-- 05. INDIVIDUAL ORDER PROFITABILITY RANKING
--------------------------------------------------

SELECT

    CurrencyCode,

    OrderId,

    OrderNumber,

    CustomerEmail,

    CompletedAt,

    NetShippedQuantity AS SoldQuantity,

    CompletedOrderAmount,

    CompletedNetProductRevenue,

    CompletedProductCost,

    CompletedGrossProfit,

    PotentialGrossProfitMargin
        AS GrossProfitMargin,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY CompletedGrossProfit DESC

    ) AS ProfitRank,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY CompletedNetProductRevenue DESC

    ) AS RevenueRank,

    CAST
    (
        CompletedNetProductRevenue * 100.0

        / NULLIF
        (
            SUM(CompletedNetProductRevenue) OVER
            (
                PARTITION BY CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage,

    CASE

        WHEN CompletedGrossProfit < 0
            THEN 'LOSS'

        WHEN CompletedGrossProfit = 0
            THEN 'BREAK_EVEN'

        WHEN PotentialGrossProfitMargin >= 30
            THEN 'HIGH_MARGIN'

        WHEN PotentialGrossProfitMargin >= 20
            THEN 'HEALTHY_MARGIN'

        ELSE 'LOW_MARGIN'

    END AS ProfitabilitySegment

FROM dbo.vw_OrderOverview

WHERE OrderStatus = 'COMPLETED'

ORDER BY

    CurrencyCode,

    ProfitRank,

    OrderId;


--------------------------------------------------
-- 06. MONTHLY SALES TARGET ANALYSIS
-- Illustrative business targets
--------------------------------------------------

DECLARE @MonthlyRevenueTarget DECIMAL(19,2) = 250000;

DECLARE @GrossProfitMarginTarget DECIMAL(5,2) = 25.00;

DECLARE @CurrentMonthStart DATE =
    DATEFROMPARTS
    (
        YEAR(SYSUTCDATETIME()),
        MONTH(SYSUTCDATETIME()),
        1
    );

DECLARE @NextMonthStart DATE =
    DATEADD(MONTH, 1, @CurrentMonthStart);


;WITH MonthlyTargetPerformance AS
(
    SELECT

        COUNT_BIG(*) AS CompletedOrders,

        COALESCE
        (
            SUM(CompletedNetProductRevenue),
            0

        ) AS ActualNetRevenue,

        COALESCE
        (
            SUM(CompletedGrossProfit),
            0

        ) AS ActualGrossProfit

    FROM dbo.vw_OrderOverview

    WHERE OrderStatus = 'COMPLETED'

      AND CurrencyCode = 'TRY'

      AND CompletedAt >= @CurrentMonthStart

      AND CompletedAt < @NextMonthStart
),

TargetMetrics AS
(
    SELECT

        CAST('TRY' AS CHAR(3))
            AS CurrencyCode,

        @CurrentMonthStart
            AS ReportingMonth,

        CompletedOrders,

        @MonthlyRevenueTarget
            AS MonthlyRevenueTarget,

        ActualNetRevenue,

        ActualGrossProfit,

        CAST
        (
            ActualNetRevenue * 100.0
            / NULLIF(@MonthlyRevenueTarget, 0)

            AS DECIMAL(19,2)

        ) AS RevenueTargetAchievement,

        CAST
        (
            ActualGrossProfit * 100.0
            / NULLIF(ActualNetRevenue, 0)

            AS DECIMAL(19,2)

        ) AS ActualGrossProfitMargin

    FROM MonthlyTargetPerformance
)

SELECT

    TM.*,

    CASE

        WHEN ActualNetRevenue >= MonthlyRevenueTarget
            THEN 0

        ELSE

            CAST(MonthlyRevenueTarget AS DECIMAL(28,2))

            - CAST(ActualNetRevenue AS DECIMAL(28,2))

    END AS RemainingRevenueTarget,

    @GrossProfitMarginTarget
        AS GrossProfitMarginTarget,

    ActualGrossProfitMargin - @GrossProfitMarginTarget
        AS GrossProfitMarginDifference,

    CASE

        WHEN RevenueTargetAchievement >= 100
            THEN 'TARGET_ACHIEVED'

        WHEN RevenueTargetAchievement >= 75
            THEN 'NEAR_TARGET'

        WHEN RevenueTargetAchievement >= 50
            THEN 'MODERATE_PROGRESS'

        ELSE 'BELOW_TARGET'

    END AS RevenueTargetStatus,

    CASE

        WHEN ActualGrossProfitMargin IS NULL
            THEN 'NO_SALES'

        WHEN ActualGrossProfitMargin >=
             @GrossProfitMarginTarget

            THEN 'TARGET_ACHIEVED'

        ELSE 'BELOW_TARGET'

    END AS ProfitabilityTargetStatus

FROM TargetMetrics AS TM;

GO