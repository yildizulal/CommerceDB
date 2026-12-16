USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Discount Company Summary
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_DiscountCompanySummary
AS

WITH CampaignSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN CampaignStatus = 'ACTIVE'
                THEN 1
            END
        ) AS ActiveCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN CampaignStatus = 'INACTIVE'
                THEN 1
            END
        ) AS InactiveCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN CampaignStatus = 'SCHEDULED'
                THEN 1
            END
        ) AS ScheduledCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN CampaignStatus = 'EXPIRED'
                THEN 1
            END
        ) AS ExpiredCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN ApplicationType = 'AUTOMATIC'
                THEN 1
            END
        ) AS AutomaticCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN ApplicationType = 'COUPON'
                THEN 1
            END
        ) AS CouponCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN IsUsageLimitReached = 1
                THEN 1
            END
        ) AS UsageLimitReachedCampaignCount

    FROM dbo.vw_DiscountOverview

    GROUP BY CurrencyCode
),

CouponSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN CouponAvailabilityStatus = 'AVAILABLE'
                THEN 1
            END
        ) AS AvailableCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN CouponStatus = 'INACTIVE'
                THEN 1
            END
        ) AS InactiveCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN CouponStatus = 'EXPIRED'
                THEN 1
            END
        ) AS ExpiredCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN CouponStatus = 'SCHEDULED'
                THEN 1
            END
        ) AS ScheduledCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN IsCustomerRestricted = 1
                THEN 1
            END
        ) AS RestrictedCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN IsFirstOrderOnly = 1
                THEN 1
            END
        ) AS FirstOrderCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN IsUsageLimitReached = 1
                THEN 1
            END
        ) AS UsageLimitReachedCouponCount

    FROM dbo.vw_CouponOverview

    GROUP BY CurrencyCode
),

DiscountUsageSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalDiscountApplicationCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'APPLIED'
                THEN 1
            END
        ) AS AppliedDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedDiscountCount,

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

        COUNT(DISTINCT CustomerId)
            AS HistoricalDiscountCustomerCount,

        COUNT
        (
            DISTINCT CASE

                WHEN IsActiveDiscount = 1

                THEN CustomerId

            END
        ) AS ActiveDiscountCustomerCount,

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

        MIN(AppliedAt)
            AS FirstDiscountApplicationAt,

        MAX(AppliedAt)
            AS LastDiscountApplicationAt

    FROM dbo.vw_OrderDiscountDetails

    GROUP BY CurrencyCode
),

CouponUsageSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalCouponUsageCount,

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
        ) AS ReleasedCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN WasEverUsed = 1
                THEN 1
            END
        ) AS EverUsedCouponCount,

        COUNT(DISTINCT CustomerId)
            AS HistoricalCouponCustomerCount,

        SUM(ActiveDiscountAmount)
            AS ActiveCouponSavings,

        SUM(ConfirmedDiscountAmount)
            AS ConfirmedCouponSavings

    FROM dbo.vw_CouponUsageDetails

    GROUP BY CurrencyCode
),

OrderFinancialSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN TotalDiscountCount > 0
                THEN 1
            END
        ) AS HistoricalDiscountedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN ActiveDiscountCount > 0
                THEN 1
            END
        ) AS ActiveDiscountedOrderCount,

        COUNT_BIG
        (
            CASE

                WHEN OrderStatus = 'CANCELLED'

                 AND FinancialDiscountCount > 0

                THEN 1

            END
        ) AS CancelledDiscountedOrderCount,

        COUNT_BIG
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'

                 AND ConfirmedDiscountCount > 0

                THEN 1

            END
        ) AS CompletedDiscountedOrderCount,

        --------------------------------------------------
        -- ORDER FINANCIAL SNAPSHOTS
        --------------------------------------------------

        SUM(Subtotal)
            AS HistoricalOrderSubtotal,

        SUM(BaseProductDiscountAmount)
            AS HistoricalBaseProductDiscountAmount,

        SUM(CampaignDiscountAmount)
            AS HistoricalCampaignProductDiscountAmount,

        SUM(ShippingDiscountAmount)
            AS HistoricalCampaignShippingDiscountAmount,

        SUM(TotalCampaignSavings)
            AS HistoricalOrderCampaignSavings,

        SUM(TotalOrderSavings)
            AS HistoricalTotalOrderSavings,

        SUM(TotalAmount)
            AS HistoricalOrderTotalAmount,

        --------------------------------------------------
        -- NON-CANCELLED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OrderStatus <> 'CANCELLED'

                THEN TotalCampaignSavings

                ELSE 0

            END
        ) AS NonCancelledCampaignSavings,

        --------------------------------------------------
        -- COMPLETED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'

                THEN TotalAmount

                ELSE 0

            END
        ) AS CompletedOrderTotalAmount,

        SUM
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'

                THEN TotalCampaignSavings

                ELSE 0

            END
        ) AS CompletedOrderCampaignSavings,

        SUM
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'

                THEN ItemGrossProfitAmount

                ELSE 0

            END
        ) AS CompletedOrderProductGrossProfit,

        --------------------------------------------------
        -- CANCELLED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OrderStatus = 'CANCELLED'

                THEN TotalCampaignSavings

                ELSE 0

            END
        ) AS CancelledOrderCampaignSavings,

        --------------------------------------------------
        -- FINANCIAL CONSISTENCY
        --------------------------------------------------

        COUNT_BIG
        (
            CASE

                WHEN IsProductDiscountConsistent = 0

                  OR IsShippingDiscountConsistent = 0

                  OR IsCampaignSavingsConsistent = 0

                  OR IsOrderFinancialConsistent = 0

                  OR IsAllocationConsistent = 0

                THEN 1

            END
        ) AS InconsistentOrderCount

    FROM dbo.vw_DiscountFinancialSummary

    GROUP BY CurrencyCode
),

CurrencyList AS
(
    SELECT
        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode
    FROM CampaignSummary

    UNION

    SELECT
        CurrencyCode COLLATE Latin1_General_100_BIN2
    FROM CouponSummary

    UNION

    SELECT
        CurrencyCode COLLATE Latin1_General_100_BIN2
    FROM DiscountUsageSummary

    UNION

    SELECT
        CurrencyCode COLLATE Latin1_General_100_BIN2
    FROM CouponUsageSummary

    UNION

    SELECT
        CurrencyCode COLLATE Latin1_General_100_BIN2
    FROM OrderFinancialSummary
)

SELECT

    --------------------------------------------------
    -- 01. CURRENCY INFORMATION
    --------------------------------------------------

    CL.CurrencyCode,

    --------------------------------------------------
    -- 02. CAMPAIGN SUMMARY
    --------------------------------------------------

    ISNULL(CS.TotalCampaignCount, 0)
        AS TotalCampaignCount,

    ISNULL(CS.ActiveCampaignCount, 0)
        AS ActiveCampaignCount,

    ISNULL(CS.InactiveCampaignCount, 0)
        AS InactiveCampaignCount,

    ISNULL(CS.ScheduledCampaignCount, 0)
        AS ScheduledCampaignCount,

    ISNULL(CS.ExpiredCampaignCount, 0)
        AS ExpiredCampaignCount,

    ISNULL(CS.AutomaticCampaignCount, 0)
        AS AutomaticCampaignCount,

    ISNULL(CS.CouponCampaignCount, 0)
        AS CouponCampaignCount,

    ISNULL(CS.UsageLimitReachedCampaignCount, 0)
        AS UsageLimitReachedCampaignCount,

    --------------------------------------------------
    -- 03. COUPON SUMMARY
    --------------------------------------------------

    ISNULL(CO.TotalCouponCount, 0)
        AS TotalCouponCount,

    ISNULL(CO.AvailableCouponCount, 0)
        AS AvailableCouponCount,

    ISNULL(CO.InactiveCouponCount, 0)
        AS InactiveCouponCount,

    ISNULL(CO.ExpiredCouponCount, 0)
        AS ExpiredCouponCount,

    ISNULL(CO.ScheduledCouponCount, 0)
        AS ScheduledCouponCount,

    ISNULL(CO.RestrictedCouponCount, 0)
        AS RestrictedCouponCount,

    ISNULL(CO.FirstOrderCouponCount, 0)
        AS FirstOrderCouponCount,

    ISNULL(CO.UsageLimitReachedCouponCount, 0)
        AS UsageLimitReachedCouponCount,

    --------------------------------------------------
    -- 04. DISCOUNT USAGE SUMMARY
    --------------------------------------------------

    ISNULL(DU.TotalDiscountApplicationCount, 0)
        AS TotalDiscountApplicationCount,

    ISNULL(DU.AppliedDiscountCount, 0)
        AS AppliedDiscountCount,

    ISNULL(DU.ConfirmedDiscountCount, 0)
        AS ConfirmedDiscountCount,

    ISNULL(DU.ReleasedDiscountCount, 0)
        AS ReleasedDiscountCount,

    ISNULL(DU.ManualRemovalCount, 0)
        AS ManualRemovalCount,

    ISNULL(DU.CancellationReleaseCount, 0)
        AS CancellationReleaseCount,

    --------------------------------------------------
    -- 05. COUPON USAGE SUMMARY
    --------------------------------------------------

    ISNULL(CU.TotalCouponUsageCount, 0)
        AS TotalCouponUsageCount,

    ISNULL(CU.ReservedCouponCount, 0)
        AS ReservedCouponCount,

    ISNULL(CU.UsedCouponCount, 0)
        AS UsedCouponCount,

    ISNULL(CU.ReleasedCouponCount, 0)
        AS ReleasedCouponCount,

    ISNULL(CU.EverUsedCouponCount, 0)
        AS EverUsedCouponCount,

    --------------------------------------------------
    -- 06. CUSTOMER SUMMARY
    --------------------------------------------------

    ISNULL(DU.HistoricalDiscountCustomerCount, 0)
        AS HistoricalDiscountCustomerCount,

    ISNULL(DU.ActiveDiscountCustomerCount, 0)
        AS ActiveDiscountCustomerCount,

    ISNULL(CU.HistoricalCouponCustomerCount, 0)
        AS HistoricalCouponCustomerCount,

    --------------------------------------------------
    -- 07. ORDER SUMMARY
    --------------------------------------------------

    ISNULL(OFN.TotalOrderCount, 0)
        AS TotalOrderCount,

    ISNULL(OFN.HistoricalDiscountedOrderCount, 0)
        AS HistoricalDiscountedOrderCount,

    ISNULL(OFN.ActiveDiscountedOrderCount, 0)
        AS ActiveDiscountedOrderCount,

    ISNULL(OFN.CancelledDiscountedOrderCount, 0)
        AS CancelledDiscountedOrderCount,

    ISNULL(OFN.CompletedDiscountedOrderCount, 0)
        AS CompletedDiscountedOrderCount,

    --------------------------------------------------
    -- 08. DISCOUNT FINANCIAL SUMMARY
    --------------------------------------------------

    ISNULL(DU.HistoricalDiscountAmount, 0)
        AS HistoricalDiscountAmount,

    ISNULL(DU.ActiveDiscountAmount, 0)
        AS ActiveDiscountAmount,

    ISNULL(DU.ConfirmedDiscountAmount, 0)
        AS ConfirmedDiscountAmount,

    ISNULL(DU.ManuallyRemovedDiscountAmount, 0)
        AS ManuallyRemovedDiscountAmount,

    ISNULL(DU.CancellationReleasedDiscountAmount, 0)
        AS CancellationReleasedDiscountAmount,

    ISNULL(DU.FinancialDiscountAmount, 0)
        AS FinancialDiscountAmount,

    --------------------------------------------------
    -- 09. COUPON FINANCIAL SUMMARY
    --------------------------------------------------

    ISNULL(CU.ActiveCouponSavings, 0)
        AS ActiveCouponSavings,

    ISNULL(CU.ConfirmedCouponSavings, 0)
        AS ConfirmedCouponSavings,

    --------------------------------------------------
    -- 10. ORDER FINANCIAL SUMMARY
    --------------------------------------------------

    ISNULL(OFN.HistoricalOrderSubtotal, 0)
        AS HistoricalOrderSubtotal,

    ISNULL(OFN.HistoricalBaseProductDiscountAmount, 0)
        AS HistoricalBaseProductDiscountAmount,

    ISNULL(OFN.HistoricalCampaignProductDiscountAmount, 0)
        AS HistoricalCampaignProductDiscountAmount,

    ISNULL(OFN.HistoricalCampaignShippingDiscountAmount, 0)
        AS HistoricalCampaignShippingDiscountAmount,

    ISNULL(OFN.HistoricalOrderCampaignSavings, 0)
        AS HistoricalOrderCampaignSavings,

    ISNULL(OFN.HistoricalTotalOrderSavings, 0)
        AS HistoricalTotalOrderSavings,

    ISNULL(OFN.HistoricalOrderTotalAmount, 0)
        AS HistoricalOrderTotalAmount,

    ISNULL(OFN.NonCancelledCampaignSavings, 0)
        AS NonCancelledCampaignSavings,

    --------------------------------------------------
    -- 11. COMPLETED ORDER FINANCIALS
    --------------------------------------------------

    ISNULL(OFN.CompletedOrderTotalAmount, 0)
        AS CompletedOrderTotalAmount,

    ISNULL(OFN.CompletedOrderCampaignSavings, 0)
        AS CompletedOrderCampaignSavings,

    ISNULL(OFN.CompletedOrderProductGrossProfit, 0)
        AS CompletedOrderProductGrossProfit,

    --------------------------------------------------
    -- 12. CANCELLED ORDER FINANCIALS
    --------------------------------------------------

    ISNULL(OFN.CancelledOrderCampaignSavings, 0)
        AS CancelledOrderCampaignSavings,

    --------------------------------------------------
    -- 13. PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        CAST
        (
            ISNULL(OFN.HistoricalDiscountedOrderCount, 0)
            AS DECIMAL(28,6)
        )

        / NULLIF(OFN.TotalOrderCount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS HistoricalDiscountedOrderRate,

    CAST
    (
        CAST
        (
            ISNULL(DU.ConfirmedDiscountCount, 0)
            AS DECIMAL(28,6)
        )

        / NULLIF(DU.TotalDiscountApplicationCount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS DiscountConfirmationRate,

    CAST
    (
        CAST
        (
            ISNULL(CU.UsedCouponCount, 0)
            AS DECIMAL(28,6)
        )

        / NULLIF(CU.TotalCouponUsageCount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS CouponConfirmationRate,

    --------------------------------------------------
    -- 14. FINANCIAL CONSISTENCY
    --------------------------------------------------

    ISNULL(OFN.InconsistentOrderCount, 0)
        AS InconsistentOrderCount,

    CAST
    (
        CASE

            WHEN ISNULL(OFN.InconsistentOrderCount, 0) = 0

             AND ISNULL(DU.FinancialDiscountAmount, 0)
                 = ISNULL(OFN.HistoricalOrderCampaignSavings, 0)

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsCompanyDiscountFinancialConsistent,

    --------------------------------------------------
    -- 15. APPLICATION HISTORY
    --------------------------------------------------

    DU.FirstDiscountApplicationAt,
    DU.LastDiscountApplicationAt,

    SYSUTCDATETIME() AS ReportGeneratedAt

FROM CurrencyList AS CL

LEFT JOIN CampaignSummary AS CS

    ON CL.CurrencyCode =
       CS.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN CouponSummary AS CO

    ON CL.CurrencyCode =
       CO.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN DiscountUsageSummary AS DU

    ON CL.CurrencyCode =
       DU.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN CouponUsageSummary AS CU

    ON CL.CurrencyCode =
       CU.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN OrderFinancialSummary AS OFN

    ON CL.CurrencyCode =
       OFN.CurrencyCode COLLATE Latin1_General_100_BIN2;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    CurrencyCode,

    TotalCampaignCount,
    ActiveCampaignCount,

    TotalCouponCount,
    AvailableCouponCount,

    TotalDiscountApplicationCount,

    AppliedDiscountCount,
    ConfirmedDiscountCount,
    ReleasedDiscountCount,

    TotalCouponUsageCount,

    ReservedCouponCount,
    UsedCouponCount,
    ReleasedCouponCount,

    TotalOrderCount,

    HistoricalDiscountedOrderCount,
    ActiveDiscountedOrderCount,
    CancelledDiscountedOrderCount,

    HistoricalDiscountAmount,
    ActiveDiscountAmount,
    ConfirmedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    FinancialDiscountAmount,
    HistoricalOrderCampaignSavings,

    HistoricalDiscountedOrderRate,
    DiscountConfirmationRate,
    CouponConfirmationRate,

    InconsistentOrderCount,
    IsCompanyDiscountFinancialConsistent

FROM dbo.vw_DiscountCompanySummary

ORDER BY CurrencyCode;
GO