USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Customer Discount Behavior
--------------------------------------------------

SET NOCOUNT ON;

--------------------------------------------------
-- 01. CUSTOMER ORDER SUMMARY
--------------------------------------------------

;WITH CustomerOrderSummary AS
(
    SELECT

        CustomerId,

        CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT_BIG(*) AS TotalOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderStatus <> 'CANCELLED'
                THEN 1
            END
        ) AS NonCancelledOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                THEN 1
            END
        ) AS CompletedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderStatus = 'CANCELLED'
                THEN 1
            END
        ) AS CancelledOrderCount,

        COUNT_BIG
        (
            CASE

                WHEN ActiveDiscountCount > 0

                 AND OrderStatus <> 'CANCELLED'

                THEN 1

            END
        ) AS ActiveDiscountedOrderCount,

        COUNT_BIG
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'

                 AND ConfirmedDiscountCount > 0

                THEN 1

            END
        ) AS CompletedDiscountedOrderCount,

        SUM
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                THEN TotalAmount
                ELSE 0
            END
        ) AS CompletedOrderAmount,

        SUM
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                THEN TotalCampaignSavings
                ELSE 0
            END
        ) AS CompletedOrderCampaignSavings,

        MAX(OrderDate) AS LastOrderAt

    FROM dbo.vw_DiscountFinancialSummary

    GROUP BY

        CustomerId,

        CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 02. CUSTOMER BEHAVIOR BASE
--------------------------------------------------

CustomerBehavior AS
(
    SELECT

        C.CustomerId,
        C.UserId,
        C.CurrencyCode,
        C.LoyaltyPoints,

        --------------------------------------------------
        -- ORDER BEHAVIOR
        --------------------------------------------------

        ISNULL(O.TotalOrderCount, 0)
            AS TotalOrderCount,

        ISNULL(O.NonCancelledOrderCount, 0)
            AS NonCancelledOrderCount,

        ISNULL(O.CompletedOrderCount, 0)
            AS CompletedOrderCount,

        ISNULL(O.CancelledOrderCount, 0)
            AS CancelledOrderCount,

        ISNULL(O.ActiveDiscountedOrderCount, 0)
            AS ActiveDiscountedOrderCount,

        ISNULL(O.CompletedDiscountedOrderCount, 0)
            AS CompletedDiscountedOrderCount,

        --------------------------------------------------
        -- DISCOUNT BEHAVIOR
        --------------------------------------------------

        C.TotalDiscountApplicationCount,

        C.DistinctDiscountCount,

        C.AutomaticDiscountCount,
        C.CouponDiscountCount,

        C.AppliedDiscountCount,
        C.ConfirmedDiscountCount,
        C.ReleasedDiscountCount,

        C.ManualRemovalCount,
        C.CancellationReleaseCount,

        --------------------------------------------------
        -- COUPON BEHAVIOR
        --------------------------------------------------

        C.TotalCouponUsageCount,
        C.DistinctCouponCount,

        C.ReservedCouponCount,
        C.UsedCouponCount,
        C.ReleasedCouponCount,

        C.ActiveCouponUsageCount,

        C.AssignedCouponCount,
        C.ActiveAssignedCouponCount,

        --------------------------------------------------
        -- FINANCIAL BEHAVIOR
        --------------------------------------------------

        C.TotalHistoricalDiscountAmount,
        C.TotalActiveDiscountAmount,
        C.TotalConfirmedDiscountAmount,

        C.TotalManuallyRemovedDiscountAmount,
        C.TotalCancellationReleasedDiscountAmount,

        C.ActiveProductSavings,
        C.ActiveShippingSavings,

        C.ActiveAutomaticDiscountAmount,
        C.ActiveCouponDiscountAmount,

        C.AverageConfirmedDiscountAmount,
        C.MaximumConfirmedDiscountAmount,

        ISNULL(O.CompletedOrderAmount, 0)
            AS CompletedOrderAmount,

        ISNULL(O.CompletedOrderCampaignSavings, 0)
            AS CompletedOrderCampaignSavings,

        --------------------------------------------------
        -- EXISTING PERFORMANCE METRICS
        --------------------------------------------------

        C.DiscountConfirmationRate,
        C.CouponUsageConfirmationRate,

        --------------------------------------------------
        -- CUSTOMER ACTIVITY HISTORY
        --------------------------------------------------

        O.LastOrderAt,

        C.FirstDiscountApplicationAt,
        C.LastDiscountApplicationAt,
        C.LastDiscountConfirmationAt,
        C.LastCouponUsageAt

    FROM dbo.vw_CustomerDiscountSummary AS C

    LEFT JOIN CustomerOrderSummary AS O

        ON C.CustomerId = O.CustomerId

       AND C.CurrencyCode COLLATE Latin1_General_100_BIN2
           = O.CurrencyCode
),

--------------------------------------------------
-- 03. CUSTOMER BEHAVIOR METRICS
--------------------------------------------------

CustomerMetrics AS
(
    SELECT

        CB.*,

        --------------------------------------------------
        -- ACTIVE DISCOUNTED ORDER RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                ActiveDiscountedOrderCount
                AS DECIMAL(28,6)
            )

            / NULLIF(NonCancelledOrderCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ActiveDiscountedOrderRate,

        --------------------------------------------------
        -- COMPLETED DISCOUNTED ORDER RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CompletedDiscountedOrderCount
                AS DECIMAL(28,6)
            )

            / NULLIF(CompletedOrderCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS CompletedDiscountedOrderRate,

        --------------------------------------------------
        -- COUPON PREFERENCE RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CouponDiscountCount
                AS DECIMAL(28,6)
            )

            / NULLIF(TotalDiscountApplicationCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS CouponPreferenceRate,

        --------------------------------------------------
        -- DISCOUNT RELEASE RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                ReleasedDiscountCount
                AS DECIMAL(28,6)
            )

            / NULLIF(TotalDiscountApplicationCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS DiscountReleaseRate,

        --------------------------------------------------
        -- AVERAGE COMPLETED ORDER AMOUNT
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CompletedOrderAmount
                AS DECIMAL(28,2)
            )

            / NULLIF(CompletedOrderCount, 0)

            AS DECIMAL(28,2)

        ) AS AverageCompletedOrderAmount,

        --------------------------------------------------
        -- AVERAGE COMPLETED ORDER SAVINGS
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CompletedOrderCampaignSavings
                AS DECIMAL(28,2)
            )

            / NULLIF(CompletedDiscountedOrderCount, 0)

            AS DECIMAL(28,2)

        ) AS AverageCompletedDiscountedOrderSavings,

        --------------------------------------------------
        -- CUSTOMER ACTIVITY RECENCY
        --------------------------------------------------

        DATEDIFF
        (
            DAY,
            LastOrderAt,
            SYSUTCDATETIME()

        ) AS DaysSinceLastOrder,

        DATEDIFF
        (
            DAY,
            LastDiscountApplicationAt,
            SYSUTCDATETIME()

        ) AS DaysSinceLastDiscountApplication,

        DATEDIFF
        (
            DAY,
            LastCouponUsageAt,
            SYSUTCDATETIME()

        ) AS DaysSinceLastCouponUsage

    FROM CustomerBehavior AS CB
),

--------------------------------------------------
-- 04. CUSTOMER RANKINGS
--------------------------------------------------

CustomerRankings AS
(
    SELECT

        CM.*,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY TotalActiveDiscountAmount DESC

        ) AS ActiveSavingsRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY TotalConfirmedDiscountAmount DESC

        ) AS ConfirmedSavingsRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY UsedCouponCount DESC

        ) AS CouponUsageRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY CompletedOrderAmount DESC

        ) AS CompletedOrderAmountRank,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY

                TotalConfirmedDiscountAmount DESC,

                UsedCouponCount DESC,

                CustomerId

        ) AS CustomerPosition,

        SUM(TotalActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyActiveDiscountAmount

    FROM CustomerMetrics AS CM
)

--------------------------------------------------
-- 05. FINAL CUSTOMER BEHAVIOR REPORT
--------------------------------------------------

SELECT

    CurrencyCode,

    CustomerPosition,

    CustomerId,
    UserId,
    LoyaltyPoints,

    --------------------------------------------------
    -- ORDER ANALYTICS
    --------------------------------------------------

    TotalOrderCount,
    NonCancelledOrderCount,
    CompletedOrderCount,
    CancelledOrderCount,

    ActiveDiscountedOrderCount,
    CompletedDiscountedOrderCount,

    ActiveDiscountedOrderRate,
    CompletedDiscountedOrderRate,

    --------------------------------------------------
    -- DISCOUNT ANALYTICS
    --------------------------------------------------

    TotalDiscountApplicationCount,
    DistinctDiscountCount,

    AutomaticDiscountCount,
    CouponDiscountCount,

    AppliedDiscountCount,
    ConfirmedDiscountCount,
    ReleasedDiscountCount,

    ManualRemovalCount,
    CancellationReleaseCount,

    DiscountConfirmationRate,
    DiscountReleaseRate,

    --------------------------------------------------
    -- COUPON ANALYTICS
    --------------------------------------------------

    TotalCouponUsageCount,
    DistinctCouponCount,

    ReservedCouponCount,
    UsedCouponCount,
    ReleasedCouponCount,

    ActiveCouponUsageCount,

    AssignedCouponCount,
    ActiveAssignedCouponCount,

    CouponPreferenceRate,
    CouponUsageConfirmationRate,

    --------------------------------------------------
    -- FINANCIAL ANALYTICS
    --------------------------------------------------

    TotalHistoricalDiscountAmount,
    TotalActiveDiscountAmount,
    TotalConfirmedDiscountAmount,

    TotalManuallyRemovedDiscountAmount,
    TotalCancellationReleasedDiscountAmount,

    ActiveProductSavings,
    ActiveShippingSavings,

    ActiveAutomaticDiscountAmount,
    ActiveCouponDiscountAmount,

    AverageConfirmedDiscountAmount,
    MaximumConfirmedDiscountAmount,

    CompletedOrderAmount,
    CompletedOrderCampaignSavings,

    AverageCompletedOrderAmount,
    AverageCompletedDiscountedOrderSavings,

    CAST
    (
        CAST
        (
            TotalActiveDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                CompanyActiveDiscountAmount
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS CompanyActiveSavingsSharePercentage,

    --------------------------------------------------
    -- CUSTOMER RANKINGS
    --------------------------------------------------

    ActiveSavingsRank,
    ConfirmedSavingsRank,
    CouponUsageRank,
    CompletedOrderAmountRank,

    --------------------------------------------------
    -- DISCOUNT PREFERENCE SEGMENT
    --------------------------------------------------

    CASE

        WHEN TotalDiscountApplicationCount = 0

            THEN 'NO_DISCOUNT_HISTORY'

        WHEN AutomaticDiscountCount = 0

            THEN 'COUPON_ONLY'

        WHEN CouponDiscountCount = 0

            THEN 'AUTOMATIC_ONLY'

        WHEN CouponPreferenceRate >= 70

            THEN 'COUPON_ORIENTED'

        WHEN CouponPreferenceRate <= 30

            THEN 'AUTOMATIC_ORIENTED'

        ELSE 'MIXED_DISCOUNT_USER'

    END AS DiscountPreferenceSegment,

    --------------------------------------------------
    -- DISCOUNT ENGAGEMENT SEGMENT
    --------------------------------------------------

    CASE

        WHEN TotalDiscountApplicationCount = 0

            THEN 'NO_ENGAGEMENT'

        WHEN ConfirmedDiscountCount >= 5

            THEN 'HIGH_ENGAGEMENT'

        WHEN ConfirmedDiscountCount >= 2

            THEN 'REGULAR_ENGAGEMENT'

        WHEN ConfirmedDiscountCount = 1

            THEN 'OCCASIONAL_ENGAGEMENT'

        WHEN AppliedDiscountCount > 0

            THEN 'AWAITING_CONFIRMATION'

        ELSE 'RELEASED_USAGE_ONLY'

    END AS DiscountEngagementSegment,

    --------------------------------------------------
    -- CUSTOMER ACTIVITY SEGMENT
    --------------------------------------------------

    CASE

        WHEN LastOrderAt IS NULL

            THEN 'NO_ORDER_HISTORY'

        WHEN DaysSinceLastOrder <= 30

            THEN 'RECENTLY_ACTIVE'

        WHEN DaysSinceLastOrder <= 90

            THEN 'MODERATELY_ACTIVE'

        ELSE 'DORMANT'

    END AS CustomerActivitySegment,

    --------------------------------------------------
    -- CUSTOMER ACTIVITY HISTORY
    --------------------------------------------------

    DaysSinceLastOrder,
    DaysSinceLastDiscountApplication,
    DaysSinceLastCouponUsage,

    LastOrderAt,

    FirstDiscountApplicationAt,
    LastDiscountApplicationAt,
    LastDiscountConfirmationAt,
    LastCouponUsageAt

FROM CustomerRankings

ORDER BY

    CurrencyCode,

    CustomerPosition;
GO