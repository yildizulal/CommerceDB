USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Monthly Discount Trends
--------------------------------------------------

SET NOCOUNT ON;

DECLARE @CurrentMonth DATE =
    DATEFROMPARTS
    (
        YEAR(SYSUTCDATETIME()),
        MONTH(SYSUTCDATETIME()),
        1
    );

--------------------------------------------------
-- 01. REPORTING PERIOD
--------------------------------------------------

;WITH ReportingPeriod AS
(
    SELECT

        MIN
        (
            DATEFROMPARTS
            (
                YEAR(AppliedAt),
                MONTH(AppliedAt),
                1
            )
        ) AS FirstMonth

    FROM dbo.vw_OrderDiscountDetails
),

--------------------------------------------------
-- 02. MONTHLY CALENDAR
--------------------------------------------------

MonthlyCalendar AS
(
    SELECT

        FirstMonth AS MonthStart

    FROM ReportingPeriod

    WHERE FirstMonth IS NOT NULL

      AND FirstMonth <= @CurrentMonth

    UNION ALL

    SELECT

        DATEADD(MONTH, 1, MonthStart)

    FROM MonthlyCalendar

    WHERE MonthStart < @CurrentMonth
),

--------------------------------------------------
-- 03. REPORTING CURRENCIES
--------------------------------------------------

CurrencyList AS
(
    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode

    FROM dbo.vw_OrderDiscountDetails

    UNION

    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2

    FROM dbo.vw_DiscountOverview
),

--------------------------------------------------
-- 04. MONTHLY REPORTING GRID
--------------------------------------------------

MonthlyReportingGrid AS
(
    SELECT

        MC.MonthStart,

        CL.CurrencyCode

    FROM MonthlyCalendar AS MC

    CROSS JOIN CurrencyList AS CL
),

--------------------------------------------------
-- 05. MONTHLY DISCOUNT SUMMARY
--------------------------------------------------

MonthlyDiscountSummary AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(AppliedAt),
            MONTH(AppliedAt),
            1

        ) AS MonthStart,

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        --------------------------------------------------
        -- APPLICATION COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalApplicationCount,

        COUNT(DISTINCT DiscountId)
            AS DistinctCampaignCount,

        COUNT(DISTINCT OrderId)
            AS DiscountedOrderCount,

        COUNT(DISTINCT CustomerId)
            AS DiscountCustomerCount,

        COUNT_BIG
        (
            CASE
                WHEN ApplicationType = 'AUTOMATIC'
                THEN 1
            END
        ) AS AutomaticApplicationCount,

        COUNT_BIG
        (
            CASE
                WHEN ApplicationType = 'COUPON'
                THEN 1
            END
        ) AS CouponApplicationCount,

        --------------------------------------------------
        -- STATUS COUNTS
        --------------------------------------------------

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'APPLIED'
                THEN 1
            END
        ) AS AppliedCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedCount,

        COUNT_BIG
        (
            CASE
                WHEN ReleaseSource = 'MANUAL_REMOVAL'
                THEN 1
            END
        ) AS ManualRemovalCount,

        COUNT_BIG
        (
            CASE
                WHEN ReleaseSource = 'ORDER_CANCELLATION'
                THEN 1
            END
        ) AS CancellationReleaseCount,

        --------------------------------------------------
        -- FINANCIAL SUMMARY
        --------------------------------------------------

        SUM(TotalDiscountAmount)
            AS HistoricalDiscountAmount,

        SUM(ActiveDiscountAmount)
            AS ActiveDiscountAmount,

        SUM(ConfirmedDiscountAmount)
            AS ConfirmedDiscountAmount,

        SUM(ManuallyRemovedDiscountAmount)
            AS ManuallyRemovedDiscountAmount,

        SUM(CancellationReleasedDiscountAmount)
            AS CancellationReleasedDiscountAmount,

        SUM(OrderFinancialDiscountAmount)
            AS FinancialDiscountAmount,

        --------------------------------------------------
        -- PRODUCT AND SHIPPING SAVINGS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN IsActiveDiscount = 1

                THEN ProductDiscountAmount

                ELSE 0

            END
        ) AS ActiveProductSavings,

        SUM
        (
            CASE

                WHEN IsActiveDiscount = 1

                THEN ShippingDiscountAmount

                ELSE 0

            END
        ) AS ActiveShippingSavings,

        --------------------------------------------------
        -- AUTOMATIC AND COUPON SAVINGS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN ApplicationType = 'AUTOMATIC'

                 AND IsActiveDiscount = 1

                THEN TotalDiscountAmount

                ELSE 0

            END
        ) AS ActiveAutomaticSavings,

        SUM
        (
            CASE

                WHEN ApplicationType = 'COUPON'

                 AND IsActiveDiscount = 1

                THEN TotalDiscountAmount

                ELSE 0

            END
        ) AS ActiveCouponSavings,

        --------------------------------------------------
        -- AVERAGE CONFIRMED DISCOUNT
        --------------------------------------------------

        AVG
        (
            CASE

                WHEN DiscountStatus = 'CONFIRMED'

                THEN TotalDiscountAmount

            END
        ) AS AverageConfirmedDiscountAmount

    FROM dbo.vw_OrderDiscountDetails

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(AppliedAt),
            MONTH(AppliedAt),
            1
        ),

        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 06. MONTHLY COUPON SUMMARY
--------------------------------------------------

MonthlyCouponSummary AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(ReservedAt),
            MONTH(ReservedAt),
            1

        ) AS MonthStart,

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG(*) AS TotalCouponUsageCount,

        COUNT(DISTINCT CouponId)
            AS DistinctCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'RESERVED'
                THEN 1
            END
        ) AS ReservedCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'USED'
                THEN 1
            END
        ) AS UsedCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedCouponCount

    FROM dbo.vw_CouponUsageDetails

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(ReservedAt),
            MONTH(ReservedAt),
            1
        ),

        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 07. MONTHLY ANALYTICS BASE
--------------------------------------------------

MonthlyAnalytics AS
(
    SELECT

        G.MonthStart,
        G.CurrencyCode,

        ISNULL(D.TotalApplicationCount, 0)
            AS TotalApplicationCount,

        ISNULL(D.DistinctCampaignCount, 0)
            AS DistinctCampaignCount,

        ISNULL(D.DiscountedOrderCount, 0)
            AS DiscountedOrderCount,

        ISNULL(D.DiscountCustomerCount, 0)
            AS DiscountCustomerCount,

        ISNULL(D.AutomaticApplicationCount, 0)
            AS AutomaticApplicationCount,

        ISNULL(D.CouponApplicationCount, 0)
            AS CouponApplicationCount,

        ISNULL(D.AppliedCount, 0)
            AS AppliedCount,

        ISNULL(D.ConfirmedCount, 0)
            AS ConfirmedCount,

        ISNULL(D.ReleasedCount, 0)
            AS ReleasedCount,

        ISNULL(D.ManualRemovalCount, 0)
            AS ManualRemovalCount,

        ISNULL(D.CancellationReleaseCount, 0)
            AS CancellationReleaseCount,

        --------------------------------------------------
        -- COUPON ANALYTICS
        --------------------------------------------------

        ISNULL(C.TotalCouponUsageCount, 0)
            AS TotalCouponUsageCount,

        ISNULL(C.DistinctCouponCount, 0)
            AS DistinctCouponCount,

        ISNULL(C.ReservedCouponCount, 0)
            AS ReservedCouponCount,

        ISNULL(C.UsedCouponCount, 0)
            AS UsedCouponCount,

        ISNULL(C.ReleasedCouponCount, 0)
            AS ReleasedCouponCount,

        --------------------------------------------------
        -- FINANCIAL ANALYTICS
        --------------------------------------------------

        ISNULL(D.HistoricalDiscountAmount, 0)
            AS HistoricalDiscountAmount,

        ISNULL(D.ActiveDiscountAmount, 0)
            AS ActiveDiscountAmount,

        ISNULL(D.ConfirmedDiscountAmount, 0)
            AS ConfirmedDiscountAmount,

        ISNULL(D.ManuallyRemovedDiscountAmount, 0)
            AS ManuallyRemovedDiscountAmount,

        ISNULL(D.CancellationReleasedDiscountAmount, 0)
            AS CancellationReleasedDiscountAmount,

        ISNULL(D.FinancialDiscountAmount, 0)
            AS FinancialDiscountAmount,

        ISNULL(D.ActiveProductSavings, 0)
            AS ActiveProductSavings,

        ISNULL(D.ActiveShippingSavings, 0)
            AS ActiveShippingSavings,

        ISNULL(D.ActiveAutomaticSavings, 0)
            AS ActiveAutomaticSavings,

        ISNULL(D.ActiveCouponSavings, 0)
            AS ActiveCouponSavings,

        CAST
        (
            D.AverageConfirmedDiscountAmount

            AS DECIMAL(19,2)

        ) AS AverageConfirmedDiscountAmount

    FROM MonthlyReportingGrid AS G

    LEFT JOIN MonthlyDiscountSummary AS D

        ON G.MonthStart = D.MonthStart

       AND G.CurrencyCode = D.CurrencyCode

    LEFT JOIN MonthlyCouponSummary AS C

        ON G.MonthStart = C.MonthStart

       AND G.CurrencyCode = C.CurrencyCode
),

--------------------------------------------------
-- 08. MONTHLY WINDOW FUNCTIONS
--------------------------------------------------

MonthlyTrends AS
(
    SELECT

        MA.*,

        --------------------------------------------------
        -- PREVIOUS MONTH VALUES
        --------------------------------------------------

        LAG(TotalApplicationCount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

        ) AS PreviousMonthApplicationCount,

        LAG(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

        ) AS PreviousMonthActiveDiscountAmount,

        LAG(ConfirmedDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

        ) AS PreviousMonthConfirmedDiscountAmount,

        LAG(TotalCouponUsageCount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

        ) AS PreviousMonthCouponUsageCount,

        --------------------------------------------------
        -- CUMULATIVE APPLICATIONS
        --------------------------------------------------

        SUM(TotalApplicationCount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeApplicationCount,

        SUM(TotalCouponUsageCount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeCouponUsageCount,

        --------------------------------------------------
        -- CUMULATIVE FINANCIALS
        --------------------------------------------------

        SUM(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeActiveDiscountAmount,

        SUM(ConfirmedDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeConfirmedDiscountAmount,

        --------------------------------------------------
        -- THREE-MONTH MOVING AVERAGE
        --------------------------------------------------

        AVG(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN
                2 PRECEDING
                AND CURRENT ROW

        ) AS ThreeMonthAverageActiveDiscountAmount

    FROM MonthlyAnalytics AS MA
),

--------------------------------------------------
-- 09. MONTHLY PERFORMANCE METRICS
--------------------------------------------------

MonthlyMetrics AS
(
    SELECT

        MT.*,

        --------------------------------------------------
        -- MONTHLY APPLICATION CHANGE
        --------------------------------------------------

        TotalApplicationCount
            - PreviousMonthApplicationCount
            AS MonthlyApplicationChange,

        CAST
        (
            CAST
            (
                TotalApplicationCount
                    - PreviousMonthApplicationCount

                AS DECIMAL(28,6)
            )

            / NULLIF(PreviousMonthApplicationCount, 0)

            * 100

            AS DECIMAL(28,2)

        ) AS MonthlyApplicationGrowthRate,

        --------------------------------------------------
        -- MONTHLY ACTIVE DISCOUNT CHANGE
        --------------------------------------------------

        CAST(ActiveDiscountAmount AS DECIMAL(28,2))

        - CAST
          (
              PreviousMonthActiveDiscountAmount
              AS DECIMAL(28,2)
          )

            AS MonthlyActiveDiscountChange,

        CAST
        (
            (
                CAST(ActiveDiscountAmount AS DECIMAL(28,6))

                - CAST
                  (
                      PreviousMonthActiveDiscountAmount
                      AS DECIMAL(28,6)
                  )
            )

            / NULLIF
            (
                CAST
                (
                    PreviousMonthActiveDiscountAmount
                    AS DECIMAL(28,2)
                ),
                0
            )

            * 100

            AS DECIMAL(28,2)

        ) AS MonthlyActiveDiscountGrowthRate,

        --------------------------------------------------
        -- MONTHLY CONFIRMED DISCOUNT CHANGE
        --------------------------------------------------

        CAST(ConfirmedDiscountAmount AS DECIMAL(28,2))

        - CAST
          (
              PreviousMonthConfirmedDiscountAmount
              AS DECIMAL(28,2)
          )

            AS MonthlyConfirmedDiscountChange,

        --------------------------------------------------
        -- MONTHLY COUPON USAGE CHANGE
        --------------------------------------------------

        TotalCouponUsageCount
            - PreviousMonthCouponUsageCount
            AS MonthlyCouponUsageChange,

        --------------------------------------------------
        -- CONFIRMATION RATE
        --------------------------------------------------

        CAST
        (
            CAST(ConfirmedCount AS DECIMAL(28,6))

            / NULLIF(TotalApplicationCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS DiscountConfirmationRate,

        --------------------------------------------------
        -- COUPON CONFIRMATION RATE
        --------------------------------------------------

        CAST
        (
            CAST(UsedCouponCount AS DECIMAL(28,6))

            / NULLIF(TotalCouponUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS CouponConfirmationRate,

        --------------------------------------------------
        -- RELEASE RATE
        --------------------------------------------------

        CAST
        (
            CAST(ReleasedCount AS DECIMAL(28,6))

            / NULLIF(TotalApplicationCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS DiscountReleaseRate

    FROM MonthlyTrends AS MT
)

--------------------------------------------------
-- 10. FINAL MONTHLY DISCOUNT REPORT
--------------------------------------------------

SELECT

    CurrencyCode,

    YEAR(MonthStart) AS ReportYear,

    MONTH(MonthStart) AS ReportMonth,

    CONVERT(CHAR(7), MonthStart, 120)
        AS ReportPeriod,

    MonthStart,

    EOMONTH(MonthStart) AS MonthEnd,

    CAST
    (
        CASE
            WHEN MonthStart = @CurrentMonth
            THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsCurrentPartialMonth,

    --------------------------------------------------
    -- MONTHLY APPLICATION ANALYTICS
    --------------------------------------------------

    TotalApplicationCount,

    DistinctCampaignCount,

    DiscountedOrderCount,
    DiscountCustomerCount,

    AutomaticApplicationCount,
    CouponApplicationCount,

    AppliedCount,
    ConfirmedCount,
    ReleasedCount,

    ManualRemovalCount,
    CancellationReleaseCount,

    --------------------------------------------------
    -- MONTHLY COUPON ANALYTICS
    --------------------------------------------------

    TotalCouponUsageCount,
    DistinctCouponCount,

    ReservedCouponCount,
    UsedCouponCount,
    ReleasedCouponCount,

    --------------------------------------------------
    -- MONTHLY FINANCIAL ANALYTICS
    --------------------------------------------------

    HistoricalDiscountAmount,
    ActiveDiscountAmount,
    ConfirmedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    FinancialDiscountAmount,

    ActiveProductSavings,
    ActiveShippingSavings,

    ActiveAutomaticSavings,
    ActiveCouponSavings,

    AverageConfirmedDiscountAmount,

    --------------------------------------------------
    -- MONTH-OVER-MONTH COMPARISON
    --------------------------------------------------

    PreviousMonthApplicationCount,

    MonthlyApplicationChange,
    MonthlyApplicationGrowthRate,

    PreviousMonthActiveDiscountAmount,

    MonthlyActiveDiscountChange,
    MonthlyActiveDiscountGrowthRate,

    PreviousMonthConfirmedDiscountAmount,

    MonthlyConfirmedDiscountChange,

    PreviousMonthCouponUsageCount,

    MonthlyCouponUsageChange,

    --------------------------------------------------
    -- CUMULATIVE PERFORMANCE
    --------------------------------------------------

    CumulativeApplicationCount,

    CumulativeCouponUsageCount,

    CumulativeActiveDiscountAmount,

    CumulativeConfirmedDiscountAmount,

    CAST
    (
        ThreeMonthAverageActiveDiscountAmount
        AS DECIMAL(28,2)

    ) AS ThreeMonthAverageActiveDiscountAmount,

    --------------------------------------------------
    -- PERFORMANCE RATES
    --------------------------------------------------

    DiscountConfirmationRate,

    CouponConfirmationRate,

    DiscountReleaseRate,

    --------------------------------------------------
    -- MONTHLY TREND CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN PreviousMonthActiveDiscountAmount IS NULL

            THEN 'FIRST_REPORTING_PERIOD'

        WHEN ActiveDiscountAmount = 0

         AND PreviousMonthActiveDiscountAmount = 0

            THEN 'NO_ACTIVE_DISCOUNT'

        WHEN PreviousMonthActiveDiscountAmount = 0

         AND ActiveDiscountAmount > 0

            THEN 'NEW_ACTIVE_DISCOUNT'

        WHEN ActiveDiscountAmount
             > PreviousMonthActiveDiscountAmount

            THEN 'INCREASING'

        WHEN ActiveDiscountAmount
             < PreviousMonthActiveDiscountAmount

            THEN 'DECREASING'

        ELSE 'STABLE'

    END AS MonthlyTrendStatus

FROM MonthlyMetrics

ORDER BY

    CurrencyCode,

    MonthStart

OPTION (MAXRECURSION 0);
GO