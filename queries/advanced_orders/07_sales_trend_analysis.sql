USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 07
-- SALES TREND ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. ANALYSIS PARAMETERS
--------------------------------------------------

DECLARE @CurrencyCode CHAR(3) = 'TRY';

DECLARE @EndDate DATE =
    CAST(SYSUTCDATETIME() AS DATE);

DECLARE @StartDate DATE =
    DATEFROMPARTS
    (
        YEAR(@EndDate) - 1,
        1,
        1
    );

DECLARE @EndDateExclusive DATE =
    DATEADD(DAY, 1, @EndDate);

DECLARE @TopPeriodCount INT = 5;


--------------------------------------------------
-- 02. PARAMETER VALIDATION
--------------------------------------------------

IF @StartDate > @EndDate
    THROW 52101,
          'Invalid reporting date range.',
          1;

IF @TopPeriodCount <= 0
    THROW 52102,
          'Top period count must be positive.',
          1;


--------------------------------------------------
-- 03. TEMPORARY TABLE CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #SalesBase;
DROP TABLE IF EXISTS #DailySales;
DROP TABLE IF EXISTS #MonthlySales;


--------------------------------------------------
-- 04. COMPLETED SALES BASE DATA
--------------------------------------------------

SELECT

    OrderId,
    OrderNumber,
    CustomerId,
    CurrencyCode,

    CAST(CompletedAt AS DATE)
        AS SalesDate,

    CompletedAt,

    NetShippedQuantity
        AS SoldQuantity,

    CompletedOrderAmount
        AS SalesValue,

    CompletedNetProductRevenue
        AS NetRevenue,

    CompletedProductCost
        AS ProductCost,

    CompletedGrossProfit
        AS GrossProfit

INTO #SalesBase

FROM dbo.vw_OrderOverview

WHERE OrderStatus = 'COMPLETED'

  AND CurrencyCode = @CurrencyCode

  AND CompletedAt >= @StartDate

  AND CompletedAt < @EndDateExclusive;


--------------------------------------------------
-- 05. DAILY DATE SPINE
--------------------------------------------------

;WITH DateSpine AS
(
    SELECT @StartDate AS SalesDate

    UNION ALL

    SELECT DATEADD(DAY, 1, SalesDate)

    FROM DateSpine

    WHERE SalesDate < @EndDate
),

DailyAggregation AS
(
    SELECT

        SalesDate,

        COUNT_BIG(*) AS CompletedOrders,

        COUNT(DISTINCT CustomerId)
            AS PurchasingCustomers,

        SUM(CAST(SoldQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(SalesValue)
            AS SalesValue,

        SUM(NetRevenue)
            AS NetRevenue,

        SUM(ProductCost)
            AS ProductCost,

        SUM(GrossProfit)
            AS GrossProfit

    FROM #SalesBase

    GROUP BY SalesDate
)

SELECT

    @CurrencyCode AS CurrencyCode,

    DS.SalesDate,

    COALESCE(DA.CompletedOrders, 0)
        AS CompletedOrders,

    COALESCE(DA.PurchasingCustomers, 0)
        AS PurchasingCustomers,

    COALESCE(DA.SoldQuantity, 0)
        AS SoldQuantity,

    COALESCE(DA.SalesValue, 0)
        AS SalesValue,

    COALESCE(DA.NetRevenue, 0)
        AS NetRevenue,

    COALESCE(DA.ProductCost, 0)
        AS ProductCost,

    COALESCE(DA.GrossProfit, 0)
        AS GrossProfit

INTO #DailySales

FROM DateSpine AS DS

LEFT JOIN DailyAggregation AS DA
    ON DS.SalesDate = DA.SalesDate

OPTION (MAXRECURSION 0);


--------------------------------------------------
-- 06. DAILY SALES TREND
--------------------------------------------------

SELECT

    CurrencyCode,
    SalesDate,
    CompletedOrders,
    PurchasingCustomers,
    SoldQuantity,
    SalesValue,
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
        SalesValue
        / NULLIF(CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageOrderValue,

    --------------------------------------------------
    -- 7-DAY MOVING AVERAGE
    --------------------------------------------------

    CASE

        WHEN COUNT(*) OVER
        (
            ORDER BY SalesDate

            ROWS BETWEEN 6 PRECEDING
                     AND CURRENT ROW
        ) = 7

        THEN CAST
        (
            AVG(NetRevenue) OVER
            (
                ORDER BY SalesDate

                ROWS BETWEEN 6 PRECEDING
                         AND CURRENT ROW
            )

            AS DECIMAL(19,2)
        )

    END AS MovingAverage7Days,

    --------------------------------------------------
    -- 30-DAY MOVING AVERAGE
    --------------------------------------------------

    CASE

        WHEN COUNT(*) OVER
        (
            ORDER BY SalesDate

            ROWS BETWEEN 29 PRECEDING
                     AND CURRENT ROW
        ) = 30

        THEN CAST
        (
            AVG(NetRevenue) OVER
            (
                ORDER BY SalesDate

                ROWS BETWEEN 29 PRECEDING
                         AND CURRENT ROW
            )

            AS DECIMAL(19,2)
        )

    END AS MovingAverage30Days,

    --------------------------------------------------
    -- CUMULATIVE REVENUE
    --------------------------------------------------

    SUM(NetRevenue) OVER
    (
        ORDER BY SalesDate

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS CumulativeNetRevenue,

    SUM(GrossProfit) OVER
    (
        ORDER BY SalesDate

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS CumulativeGrossProfit,

    CASE

        WHEN CompletedOrders = 0
            THEN 'NO_SALES'

        ELSE 'SALES_ACTIVITY'

    END AS DailySalesStatus

FROM #DailySales

ORDER BY SalesDate DESC;


--------------------------------------------------
-- 07. MONTHLY SALES AGGREGATION
--------------------------------------------------

;WITH MonthlyAggregation AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(SalesDate),
            MONTH(SalesDate),
            1

        ) AS SalesMonth,

        COUNT(*) AS ReportingDays,

        SUM
        (
            CASE WHEN CompletedOrders > 0
                THEN 1 ELSE 0
            END
        ) AS ActiveSalesDays,

        SUM(CompletedOrders)
            AS CompletedOrders,

        SUM(SoldQuantity)
            AS SoldQuantity,

        SUM(SalesValue)
            AS SalesValue,

        SUM(NetRevenue)
            AS NetRevenue,

        SUM(ProductCost)
            AS ProductCost,

        SUM(GrossProfit)
            AS GrossProfit

    FROM #DailySales

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(SalesDate),
            MONTH(SalesDate),
            1
        )
),

MonthlyCustomers AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(SalesDate),
            MONTH(SalesDate),
            1

        ) AS SalesMonth,

        COUNT(DISTINCT CustomerId)
            AS PurchasingCustomers

    FROM #SalesBase

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(SalesDate),
            MONTH(SalesDate),
            1
        )
)

SELECT

    @CurrencyCode AS CurrencyCode,

    MA.*,

    COALESCE(MC.PurchasingCustomers, 0)
        AS PurchasingCustomers,

    MA.ReportingDays - MA.ActiveSalesDays
        AS NoSalesDays,

    CAST
    (
        CASE

            WHEN MA.SalesMonth >= @StartDate

             AND EOMONTH(MA.SalesMonth) < @EndDate

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsCompleteMonth

INTO #MonthlySales

FROM MonthlyAggregation AS MA

LEFT JOIN MonthlyCustomers AS MC
    ON MA.SalesMonth = MC.SalesMonth;


--------------------------------------------------
-- 08. MONTHLY TREND WINDOW FUNCTIONS
--------------------------------------------------

;WITH MonthlyTrend AS
(
    SELECT

        MS.*,

        LAG(NetRevenue, 1) OVER
        (
            ORDER BY SalesMonth
        ) AS PreviousMonthRevenue,

        LAG(NetRevenue, 12) OVER
        (
            ORDER BY SalesMonth
        ) AS PreviousYearRevenue,

        LAG(IsCompleteMonth, 1) OVER
        (
            ORDER BY SalesMonth
        ) AS PreviousMonthComplete,

        LAG(IsCompleteMonth, 12) OVER
        (
            ORDER BY SalesMonth
        ) AS PreviousYearMonthComplete,

        CASE

            WHEN COUNT(*) OVER
            (
                ORDER BY SalesMonth

                ROWS BETWEEN 2 PRECEDING
                         AND CURRENT ROW
            ) = 3

            AND SUM(CAST(IsCompleteMonth AS INT)) OVER
            (
                ORDER BY SalesMonth

                ROWS BETWEEN 2 PRECEDING
                         AND CURRENT ROW
            ) = 3

            THEN CAST
            (
                AVG(NetRevenue) OVER
                (
                    ORDER BY SalesMonth

                    ROWS BETWEEN 2 PRECEDING
                             AND CURRENT ROW
                )

                AS DECIMAL(19,2)
            )

        END AS MovingAverage3Months,

        SUM(NetRevenue) OVER
        (
            PARTITION BY YEAR(SalesMonth)

            ORDER BY SalesMonth

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW

        ) AS YearToDateNetRevenue,

        SUM(GrossProfit) OVER
        (
            PARTITION BY YEAR(SalesMonth)

            ORDER BY SalesMonth

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW

        ) AS YearToDateGrossProfit

    FROM #MonthlySales AS MS
)

SELECT

    CurrencyCode,
    SalesMonth,
    ReportingDays,
    ActiveSalesDays,
    NoSalesDays,
    IsCompleteMonth,

    CompletedOrders,
    PurchasingCustomers,
    SoldQuantity,

    SalesValue,
    NetRevenue,
    ProductCost,
    GrossProfit,

    PreviousMonthRevenue,
    PreviousYearRevenue,

    --------------------------------------------------
    -- MONTH-OVER-MONTH GROWTH
    --------------------------------------------------

    CASE

        WHEN IsCompleteMonth = 1

         AND PreviousMonthComplete = 1

        THEN CAST
        (
            (
                CAST(NetRevenue AS DECIMAL(28,2))

                - CAST
                  (
                      PreviousMonthRevenue
                      AS DECIMAL(28,2)
                  )
            ) * 100.0

            / NULLIF(PreviousMonthRevenue, 0)

            AS DECIMAL(19,2)
        )

    END AS MonthOverMonthGrowth,

    --------------------------------------------------
    -- YEAR-OVER-YEAR GROWTH
    --------------------------------------------------

    CASE

        WHEN IsCompleteMonth = 1

         AND PreviousYearMonthComplete = 1

        THEN CAST
        (
            (
                CAST(NetRevenue AS DECIMAL(28,2))

                - CAST
                  (
                      PreviousYearRevenue
                      AS DECIMAL(28,2)
                  )
            ) * 100.0

            / NULLIF(PreviousYearRevenue, 0)

            AS DECIMAL(19,2)
        )

    END AS YearOverYearGrowth,

    MovingAverage3Months,

    YearToDateNetRevenue,

    YearToDateGrossProfit,

    CAST
    (
        GrossProfit * 100.0
        / NULLIF(NetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CAST
    (
        NetRevenue
        / NULLIF(ReportingDays, 0)

        AS DECIMAL(19,2)

    ) AS AverageDailyRevenue,

    --------------------------------------------------
    -- MONTHLY TREND CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN IsCompleteMonth = 0
            THEN 'PARTIAL_MONTH'

        WHEN PreviousMonthRevenue IS NULL

          OR PreviousMonthComplete = 0
            THEN 'NO_COMPARABLE_PERIOD'

        WHEN NetRevenue = 0

         AND PreviousMonthRevenue = 0
            THEN 'NO_SALES'

        WHEN PreviousMonthRevenue = 0

         AND NetRevenue > 0
            THEN 'SALES_ACTIVATED'

        WHEN NetRevenue > PreviousMonthRevenue
            THEN 'GROWTH'

        WHEN NetRevenue < PreviousMonthRevenue
            THEN 'DECLINE'

        ELSE 'STABLE'

    END AS MonthlyTrendStatus

FROM MonthlyTrend

ORDER BY SalesMonth DESC;


--------------------------------------------------
-- 09. QUARTERLY SALES PERFORMANCE
--------------------------------------------------

SELECT

    CurrencyCode,

    YEAR(SalesMonth) AS SalesYear,

    DATEPART(QUARTER, SalesMonth)
        AS SalesQuarter,

    COUNT(*) AS ReportingMonths,

    SUM(CAST(IsCompleteMonth AS INT))
        AS CompleteMonths,

    SUM(CompletedOrders)
        AS CompletedOrders,

    SUM(SoldQuantity)
        AS SoldQuantity,

    SUM(NetRevenue)
        AS NetRevenue,

    SUM(ProductCost)
        AS ProductCost,

    SUM(GrossProfit)
        AS GrossProfit,

    CAST
    (
        SUM(GrossProfit) * 100.0
        / NULLIF(SUM(NetRevenue), 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CASE

        WHEN COUNT(*) = 3

         AND SUM(CAST(IsCompleteMonth AS INT)) = 3

            THEN 'COMPLETE_QUARTER'

        ELSE 'PARTIAL_QUARTER'

    END AS QuarterStatus

FROM #MonthlySales

GROUP BY

    CurrencyCode,

    YEAR(SalesMonth),

    DATEPART(QUARTER, SalesMonth)

ORDER BY

    SalesYear DESC,

    SalesQuarter DESC;


--------------------------------------------------
-- 10. YEARLY SALES PERFORMANCE
--------------------------------------------------

SELECT

    CurrencyCode,

    YEAR(SalesMonth) AS SalesYear,

    COUNT(*) AS ReportingMonths,

    SUM(CAST(IsCompleteMonth AS INT))
        AS CompleteMonths,

    SUM(CompletedOrders)
        AS CompletedOrders,

    SUM(SoldQuantity)
        AS SoldQuantity,

    SUM(SalesValue)
        AS SalesValue,

    SUM(NetRevenue)
        AS NetRevenue,

    SUM(ProductCost)
        AS ProductCost,

    SUM(GrossProfit)
        AS GrossProfit,

    CAST
    (
        SUM(GrossProfit) * 100.0
        / NULLIF(SUM(NetRevenue), 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CAST
    (
        SUM(SalesValue)
        / NULLIF(SUM(CompletedOrders), 0)

        AS DECIMAL(19,2)

    ) AS AverageOrderValue,

    CASE

        WHEN COUNT(*) = 12

         AND SUM(CAST(IsCompleteMonth AS INT)) = 12

            THEN 'COMPLETE_YEAR'

        ELSE 'PARTIAL_YEAR'

    END AS YearStatus

FROM #MonthlySales

GROUP BY

    CurrencyCode,

    YEAR(SalesMonth)

ORDER BY SalesYear DESC;


--------------------------------------------------
-- 11. MONTHLY SEASONALITY ANALYSIS
-- Complete months only
--------------------------------------------------

;WITH Seasonality AS
(
    SELECT

        MONTH(SalesMonth) AS MonthNumber,

        COUNT(*) AS ObservedPeriods,

        SUM(CompletedOrders)
            AS CompletedOrders,

        SUM(SoldQuantity)
            AS SoldQuantity,

        SUM(NetRevenue)
            AS TotalNetRevenue,

        CAST
        (
            AVG(NetRevenue)

            AS DECIMAL(19,2)

        ) AS AverageMonthlyRevenue,

        SUM(GrossProfit)
            AS TotalGrossProfit

    FROM #MonthlySales

    WHERE IsCompleteMonth = 1

    GROUP BY MONTH(SalesMonth)
)

SELECT

    @CurrencyCode AS CurrencyCode,

    S.*,

    DENSE_RANK() OVER
    (
        ORDER BY AverageMonthlyRevenue DESC

    ) AS SeasonalRevenueRank,

    CASE

        WHEN ObservedPeriods < 3
            THEN 'LIMITED_HISTORY'

        ELSE 'MULTI_YEAR_HISTORY'

    END AS SeasonalitySampleStatus

FROM Seasonality AS S

ORDER BY MonthNumber;


--------------------------------------------------
-- 12. PEAK SALES DAYS
--------------------------------------------------

SELECT TOP (@TopPeriodCount)

    CurrencyCode,

    SalesDate,

    CompletedOrders,

    SoldQuantity,

    NetRevenue,

    GrossProfit,

    DENSE_RANK() OVER
    (
        ORDER BY NetRevenue DESC

    ) AS DailyRevenueRank

FROM #DailySales

WHERE CompletedOrders > 0

ORDER BY

    NetRevenue DESC,

    SalesDate;


--------------------------------------------------
-- 13. PEAK SALES MONTHS
--------------------------------------------------

SELECT TOP (@TopPeriodCount)

    CurrencyCode,

    SalesMonth,

    IsCompleteMonth,

    CompletedOrders,

    SoldQuantity,

    NetRevenue,

    GrossProfit,

    DENSE_RANK() OVER
    (
        ORDER BY NetRevenue DESC

    ) AS MonthlyRevenueRank

FROM #MonthlySales

WHERE CompletedOrders > 0

ORDER BY

    NetRevenue DESC,

    SalesMonth;


--------------------------------------------------
-- 14. EXECUTIVE TREND SUMMARY
--------------------------------------------------

SELECT

    @CurrencyCode AS CurrencyCode,

    @StartDate AS ReportingStartDate,

    @EndDate AS ReportingEndDate,

    COUNT(*) AS TotalReportingDays,

    SUM
    (
        CASE WHEN CompletedOrders > 0
            THEN 1 ELSE 0
        END
    ) AS ActiveSalesDays,

    SUM
    (
        CASE WHEN CompletedOrders = 0
            THEN 1 ELSE 0
        END
    ) AS NoSalesDays,

    SUM(CompletedOrders)
        AS CompletedOrders,

    SUM(SoldQuantity)
        AS SoldQuantity,

    SUM(SalesValue)
        AS TotalSalesValue,

    SUM(NetRevenue)
        AS TotalNetRevenue,

    SUM(ProductCost)
        AS TotalProductCost,

    SUM(GrossProfit)
        AS TotalGrossProfit,

    CAST
    (
        AVG(NetRevenue)

        AS DECIMAL(19,2)

    ) AS AverageDailyRevenue,

    MAX(NetRevenue)
        AS HighestDailyRevenue,

    CAST
    (
        SUM(GrossProfit) * 100.0
        / NULLIF(SUM(NetRevenue), 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin

FROM #DailySales;


--------------------------------------------------
-- 15. VALIDATION
--------------------------------------------------

SELECT

    'Daily Calendar Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #DailySales
        )
        =
        DATEDIFF_BIG(DAY, @StartDate, @EndDate) + 1

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'Monthly Calendar Coverage',

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #MonthlySales
        )
        =
        DATEDIFF_BIG(MONTH, @StartDate, @EndDate) + 1

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Completed Order Reconciliation',

    CASE

        WHEN
        (
            SELECT SUM(CompletedOrders)
            FROM #DailySales
        )
        =
        (
            SELECT COUNT_BIG(*)
            FROM #SalesBase
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Daily Financial Reconciliation',

    CASE

        WHEN NOT EXISTS
        (
            SELECT

                COALESCE(SUM(NetRevenue), 0),

                COALESCE(SUM(ProductCost), 0),

                COALESCE(SUM(GrossProfit), 0)

            FROM #DailySales

            EXCEPT

            SELECT

                COALESCE(SUM(NetRevenue), 0),

                COALESCE(SUM(ProductCost), 0),

                COALESCE(SUM(GrossProfit), 0)

            FROM #SalesBase
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Monthly Financial Reconciliation',

    CASE

        WHEN NOT EXISTS
        (
            SELECT

                SUM(NetRevenue),

                SUM(ProductCost),

                SUM(GrossProfit),

                SUM(CompletedOrders),

                SUM(SoldQuantity)

            FROM #MonthlySales

            EXCEPT

            SELECT

                SUM(NetRevenue),

                SUM(ProductCost),

                SUM(GrossProfit),

                SUM(CompletedOrders),

                SUM(SoldQuantity)

            FROM #DailySales
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 16. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #MonthlySales;
DROP TABLE IF EXISTS #DailySales;
DROP TABLE IF EXISTS #SalesBase;

GO