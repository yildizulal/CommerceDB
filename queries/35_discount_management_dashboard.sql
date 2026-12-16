USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Discount Management Dashboard
--------------------------------------------------

SET NOCOUNT ON;

DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

DECLARE @ReservationWarningHours INT = 24;
DECLARE @ExpirationWarningDays INT = 7;

--------------------------------------------------
-- 01. CAMPAIGN MONITORING
--------------------------------------------------

;WITH CampaignMonitoring AS
(
    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN CampaignStatus = 'ACTIVE'

                 AND EndDate > @Now

                 AND EndDate <= DATEADD
                 (
                     DAY,
                     @ExpirationWarningDays,
                     @Now
                 )

                THEN 1
            END
        ) AS ExpiringCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN MaximumUsageCount IS NOT NULL

                 AND ActiveUsageCount > MaximumUsageCount

                THEN 1
            END
        ) AS CampaignLimitViolationCount

    FROM dbo.vw_DiscountOverview

    GROUP BY
        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 02. COUPON MONITORING
--------------------------------------------------

CouponMonitoring AS
(
    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN CouponAvailabilityStatus = 'AVAILABLE'

                 AND EndDate > @Now

                 AND EndDate <= DATEADD
                 (
                     DAY,
                     @ExpirationWarningDays,
                     @Now
                 )

                THEN 1
            END
        ) AS ExpiringCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN MaximumUsageCount IS NOT NULL

                 AND ActiveUsageCount > MaximumUsageCount

                THEN 1
            END
        ) AS CouponLimitViolationCount

    FROM dbo.vw_CouponOverview

    GROUP BY
        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 03. DISCOUNT RESERVATION MONITORING
--------------------------------------------------

DiscountReservationMonitoring AS
(
    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'APPLIED'

                 AND AppliedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN 1
            END
        ) AS LongPendingDiscountCount,

        SUM
        (
            CASE
                WHEN DiscountStatus = 'APPLIED'

                 AND AppliedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN TotalDiscountAmount

                ELSE 0
            END
        ) AS LongPendingDiscountAmount

    FROM dbo.vw_OrderDiscountDetails

    GROUP BY
        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 04. COUPON RESERVATION MONITORING
--------------------------------------------------

CouponReservationMonitoring AS
(
    SELECT

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'RESERVED'

                 AND ReservedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN 1
            END
        ) AS LongPendingCouponCount,

        SUM
        (
            CASE
                WHEN UsageStatus = 'RESERVED'

                 AND ReservedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN TotalDiscountAmount

                ELSE 0
            END
        ) AS LongPendingCouponAmount

    FROM dbo.vw_CouponUsageDetails

    GROUP BY
        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 05. PRODUCT PROFITABILITY MONITORING
--------------------------------------------------

ProductProfitability AS
(
    SELECT

        O.CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN OI.LineGrossProfitAfterCampaign < 0

                THEN 1
            END
        ) AS NegativeProfitItemCount,

        COUNT_BIG
        (
            CASE
                WHEN OI.LineGrossProfit >= 0

                 AND OI.LineGrossProfitAfterCampaign < 0

                THEN 1
            END
        ) AS CampaignInducedLossItemCount,

        SUM
        (
            CASE
                WHEN O.OrderStatus = 'COMPLETED'

                THEN OI.LineGrossProfit

                ELSE 0
            END
        ) AS CompletedGrossProfitBeforeCampaign,

        SUM
        (
            CASE
                WHEN O.OrderStatus = 'COMPLETED'

                THEN OI.NetLineAmountAfterCampaign

                ELSE 0
            END
        ) AS CompletedNetProductAmount

    FROM dbo.OrderItems AS OI

    INNER JOIN dbo.Orders AS O

        ON OI.OrderId = O.OrderId

    WHERE O.OrderStatus <> 'CANCELLED'

    GROUP BY
        O.CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 06. DASHBOARD BASE
--------------------------------------------------

DashboardBase AS
(
    SELECT

        S.*,

        ISNULL(CM.ExpiringCampaignCount, 0)
            AS ExpiringCampaignCount,

        ISNULL(CM.CampaignLimitViolationCount, 0)
            AS CampaignLimitViolationCount,

        ISNULL(CO.ExpiringCouponCount, 0)
            AS ExpiringCouponCount,

        ISNULL(CO.CouponLimitViolationCount, 0)
            AS CouponLimitViolationCount,

        ISNULL(DR.LongPendingDiscountCount, 0)
            AS LongPendingDiscountCount,

        ISNULL(DR.LongPendingDiscountAmount, 0)
            AS LongPendingDiscountAmount,

        ISNULL(CR.LongPendingCouponCount, 0)
            AS LongPendingCouponCount,

        ISNULL(CR.LongPendingCouponAmount, 0)
            AS LongPendingCouponAmount,

        ISNULL(PP.NegativeProfitItemCount, 0)
            AS NegativeProfitItemCount,

        ISNULL(PP.CampaignInducedLossItemCount, 0)
            AS CampaignInducedLossItemCount,

        ISNULL(PP.CompletedGrossProfitBeforeCampaign, 0)
            AS CompletedGrossProfitBeforeCampaign,

        ISNULL(PP.CompletedNetProductAmount, 0)
            AS CompletedNetProductAmount

    FROM dbo.vw_DiscountCompanySummary AS S

    LEFT JOIN CampaignMonitoring AS CM

        ON S.CurrencyCode COLLATE Latin1_General_100_BIN2
           = CM.CurrencyCode

    LEFT JOIN CouponMonitoring AS CO

        ON S.CurrencyCode COLLATE Latin1_General_100_BIN2
           = CO.CurrencyCode

    LEFT JOIN DiscountReservationMonitoring AS DR

        ON S.CurrencyCode COLLATE Latin1_General_100_BIN2
           = DR.CurrencyCode

    LEFT JOIN CouponReservationMonitoring AS CR

        ON S.CurrencyCode COLLATE Latin1_General_100_BIN2
           = CR.CurrencyCode

    LEFT JOIN ProductProfitability AS PP

        ON S.CurrencyCode COLLATE Latin1_General_100_BIN2
           = PP.CurrencyCode
),

--------------------------------------------------
-- 07. DASHBOARD KPI CALCULATIONS
--------------------------------------------------

DashboardMetrics AS
(
    SELECT

        DB.*,

        --------------------------------------------------
        -- ACTIVE CAMPAIGN RATE
        --------------------------------------------------

        CAST
        (
            CAST(ActiveCampaignCount AS DECIMAL(28,6))

            / NULLIF(TotalCampaignCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ActiveCampaignRate,

        --------------------------------------------------
        -- AVAILABLE COUPON RATE
        --------------------------------------------------

        CAST
        (
            CAST(AvailableCouponCount AS DECIMAL(28,6))

            / NULLIF(TotalCouponCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS AvailableCouponRate,

        --------------------------------------------------
        -- DISCOUNT RELEASE RATE
        --------------------------------------------------

        CAST
        (
            CAST(ReleasedDiscountCount AS DECIMAL(28,6))

            / NULLIF(TotalDiscountApplicationCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS DiscountReleaseRate,

        --------------------------------------------------
        -- COUPON RELEASE RATE
        --------------------------------------------------

        CAST
        (
            CAST(ReleasedCouponCount AS DECIMAL(28,6))

            / NULLIF(TotalCouponUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS CouponReleaseRate,

        --------------------------------------------------
        -- ACTIVE COUPON SAVINGS SHARE
        --------------------------------------------------

        CAST
        (
            CAST(ActiveCouponSavings AS DECIMAL(28,6))

            / NULLIF
            (
                CAST(ActiveDiscountAmount AS DECIMAL(28,2)),
                0
            )

            * 100

            AS DECIMAL(7,2)

        ) AS ActiveCouponSavingsShare,

        --------------------------------------------------
        -- AVERAGE CONFIRMED DISCOUNT
        --------------------------------------------------

        CAST
        (
            CAST(ConfirmedDiscountAmount AS DECIMAL(28,2))

            / NULLIF(ConfirmedDiscountCount, 0)

            AS DECIMAL(28,2)

        ) AS AverageConfirmedDiscountAmount,

        --------------------------------------------------
        -- COMPLETED ORDER GROSS PROFIT REDUCTION
        --------------------------------------------------

        CAST
        (
            CompletedGrossProfitBeforeCampaign
            AS DECIMAL(28,2)
        )

        - CAST
        (
            CompletedOrderProductGrossProfit
            AS DECIMAL(28,2)
        )

        AS CompletedGrossProfitReduction,

        --------------------------------------------------
        -- COMPLETED ORDER GROSS MARGIN
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CompletedOrderProductGrossProfit
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST
                (
                    CompletedNetProductAmount
                    AS DECIMAL(28,2)
                ),
                0
            )

            * 100

            AS DECIMAL(28,2)

        ) AS CompletedProductGrossMargin

    FROM DashboardBase AS DB
)

--------------------------------------------------
-- 08. FINAL MANAGEMENT DASHBOARD
--------------------------------------------------

SELECT

    CurrencyCode,

    --------------------------------------------------
    -- CAMPAIGN KPIs
    --------------------------------------------------

    TotalCampaignCount,
    ActiveCampaignCount,
    InactiveCampaignCount,
    ScheduledCampaignCount,
    ExpiredCampaignCount,

    AutomaticCampaignCount,
    CouponCampaignCount,

    ActiveCampaignRate,

    UsageLimitReachedCampaignCount,
    ExpiringCampaignCount,
    CampaignLimitViolationCount,

    --------------------------------------------------
    -- COUPON KPIs
    --------------------------------------------------

    TotalCouponCount,
    AvailableCouponCount,
    InactiveCouponCount,
    ExpiredCouponCount,
    ScheduledCouponCount,

    RestrictedCouponCount,
    FirstOrderCouponCount,

    AvailableCouponRate,

    UsageLimitReachedCouponCount,
    ExpiringCouponCount,
    CouponLimitViolationCount,

    --------------------------------------------------
    -- DISCOUNT USAGE KPIs
    --------------------------------------------------

    TotalDiscountApplicationCount,

    AppliedDiscountCount,
    ConfirmedDiscountCount,
    ReleasedDiscountCount,

    ManualRemovalCount,
    CancellationReleaseCount,

    DiscountConfirmationRate,
    DiscountReleaseRate,

    --------------------------------------------------
    -- COUPON USAGE KPIs
    --------------------------------------------------

    TotalCouponUsageCount,

    ReservedCouponCount,
    UsedCouponCount,
    ReleasedCouponCount,

    EverUsedCouponCount,

    CouponConfirmationRate,
    CouponReleaseRate,

    --------------------------------------------------
    -- CUSTOMER KPIs
    --------------------------------------------------

    HistoricalDiscountCustomerCount,
    ActiveDiscountCustomerCount,
    HistoricalCouponCustomerCount,

    --------------------------------------------------
    -- ORDER KPIs
    --------------------------------------------------

    TotalOrderCount,

    HistoricalDiscountedOrderCount,
    ActiveDiscountedOrderCount,
    CancelledDiscountedOrderCount,
    CompletedDiscountedOrderCount,

    HistoricalDiscountedOrderRate,

    --------------------------------------------------
    -- FINANCIAL KPIs
    --------------------------------------------------

    HistoricalDiscountAmount,
    ActiveDiscountAmount,
    ConfirmedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    FinancialDiscountAmount,

    ActiveCouponSavings,
    ConfirmedCouponSavings,

    ActiveCouponSavingsShare,

    AverageConfirmedDiscountAmount,

    HistoricalOrderSubtotal,

    HistoricalBaseProductDiscountAmount,
    HistoricalCampaignProductDiscountAmount,
    HistoricalCampaignShippingDiscountAmount,

    HistoricalOrderCampaignSavings,
    HistoricalTotalOrderSavings,

    HistoricalOrderTotalAmount,

    NonCancelledCampaignSavings,

    CompletedOrderTotalAmount,
    CompletedOrderCampaignSavings,

    CancelledOrderCampaignSavings,

    --------------------------------------------------
    -- PROFITABILITY KPIs
    --------------------------------------------------

    CompletedGrossProfitBeforeCampaign,

    CompletedOrderProductGrossProfit,

    CompletedGrossProfitReduction,

    CompletedNetProductAmount,

    CompletedProductGrossMargin,

    NegativeProfitItemCount,
    CampaignInducedLossItemCount,

    --------------------------------------------------
    -- RESERVATION MONITORING
    --------------------------------------------------

    LongPendingDiscountCount,
    LongPendingDiscountAmount,

    LongPendingCouponCount,
    LongPendingCouponAmount,

    --------------------------------------------------
    -- DATA INTEGRITY KPIs
    --------------------------------------------------

    InconsistentOrderCount,

    IsCompanyDiscountFinancialConsistent,

    --------------------------------------------------
    -- FINANCIAL INTEGRITY STATUS
    --------------------------------------------------

    CASE

        WHEN InconsistentOrderCount > 0

          OR IsCompanyDiscountFinancialConsistent = 0

            THEN 'CRITICAL'

        ELSE 'HEALTHY'

    END AS FinancialIntegrityStatus,

    --------------------------------------------------
    -- OVERALL DASHBOARD STATUS
    --------------------------------------------------

    CASE

        WHEN InconsistentOrderCount > 0

          OR IsCompanyDiscountFinancialConsistent = 0

            THEN 'CRITICAL_FINANCIAL_INCONSISTENCY'

        WHEN CampaignLimitViolationCount > 0

          OR CouponLimitViolationCount > 0

            THEN 'CRITICAL_USAGE_LIMIT_VIOLATION'

        WHEN CampaignInducedLossItemCount > 0

            THEN 'WARNING_CAMPAIGN_PROFITABILITY'

        WHEN NegativeProfitItemCount > 0

            THEN 'WARNING_NEGATIVE_PROFIT'

        WHEN LongPendingDiscountCount > 0

          OR LongPendingCouponCount > 0

            THEN 'WARNING_PENDING_RESERVATIONS'

        WHEN UsageLimitReachedCampaignCount > 0

          OR UsageLimitReachedCouponCount > 0

            THEN 'WARNING_CAPACITY_REACHED'

        WHEN ExpiringCampaignCount > 0

          OR ExpiringCouponCount > 0

            THEN 'WARNING_EXPIRING_ENTITIES'

        WHEN TotalDiscountApplicationCount = 0

            THEN 'NO_DISCOUNT_ACTIVITY'

        ELSE 'HEALTHY'

    END AS DashboardStatus,

    --------------------------------------------------
    -- REPORT METADATA
    --------------------------------------------------

    FirstDiscountApplicationAt,
    LastDiscountApplicationAt,

    @Now AS DashboardGeneratedAt

FROM DashboardMetrics

ORDER BY CurrencyCode;
GO