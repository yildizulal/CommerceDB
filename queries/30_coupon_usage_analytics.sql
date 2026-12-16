USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Coupon Usage Analytics
--------------------------------------------------

SET NOCOUNT ON;

--------------------------------------------------
-- 01. COUPON FINANCIAL SUMMARY
--------------------------------------------------

;WITH CouponFinancialSummary AS
(
    SELECT

        CouponId,
        CurrencyCode,

        SUM(TotalDiscountAmount)
            AS HistoricalDiscountAmount,

        SUM(ActiveDiscountAmount)
            AS ActiveDiscountAmount,

        SUM(ConfirmedDiscountAmount)
            AS ConfirmedDiscountAmount,

        SUM(ReleasedDiscountAmount)
            AS ReleasedDiscountAmount,

        AVG
        (
            CASE
                WHEN UsageStatus = 'USED'
                THEN TotalDiscountAmount
            END
        ) AS AverageConfirmedDiscountAmount,

        AVG
        (
            CAST
            (
                SecondsToConfirmation
                AS DECIMAL(19,2)
            )
        ) AS AverageConfirmationSeconds,

        MAX(CurrentReservationAgeSeconds)
            AS OldestReservationAgeSeconds,

        COUNT_BIG
        (
            CASE

                WHEN UsageStatus = 'RESERVED'

                 AND CurrentReservationAgeSeconds >= 86400

                THEN 1

            END
        ) AS LongPendingReservationCount

    FROM dbo.vw_CouponUsageDetails

    GROUP BY

        CouponId,
        CurrencyCode
),

--------------------------------------------------
-- 02. COUPON ANALYTICS BASE
--------------------------------------------------

CouponAnalytics AS
(
    SELECT

        C.CouponId,
        C.CouponCode,
        C.CouponName,

        C.DiscountId,
        C.DiscountCode,
        C.DiscountName,

        C.DiscountType,
        C.DiscountScope,
        C.CurrencyCode,

        C.DiscountValue,

        C.CouponStatus,
        C.CampaignStatus,
        C.CouponAvailabilityStatus,

        C.IsCustomerRestricted,
        C.IsFirstOrderOnly,

        C.AssignedCustomerCount,
        C.ActiveAssignedCustomerCount,

        C.TotalCustomerCount,

        C.TotalUsageCount,

        C.ReservedCount,
        C.UsedCount,
        C.ReleasedCount,

        C.ManualRemovalCount,
        C.CancellationReleaseCount,

        C.ActiveUsageCount,

        C.MaximumUsageCount,
        C.MaximumUsagePerCustomer,

        C.RemainingUsageCount,
        C.CampaignRemainingUsageCount,

        C.IsUsageLimitReached,
        C.IsCampaignUsageLimitReached,

        --------------------------------------------------
        -- FINANCIAL PERFORMANCE
        --------------------------------------------------

        ISNULL(F.HistoricalDiscountAmount, 0)
            AS HistoricalDiscountAmount,

        ISNULL(F.ActiveDiscountAmount, 0)
            AS ActiveDiscountAmount,

        ISNULL(F.ConfirmedDiscountAmount, 0)
            AS ConfirmedDiscountAmount,

        ISNULL(F.ReleasedDiscountAmount, 0)
            AS ReleasedDiscountAmount,

        CAST
        (
            F.AverageConfirmedDiscountAmount
            AS DECIMAL(19,2)
        ) AS AverageConfirmedDiscountAmount,

        F.AverageConfirmationSeconds,

        F.OldestReservationAgeSeconds,

        ISNULL(F.LongPendingReservationCount, 0)
            AS LongPendingReservationCount,

        --------------------------------------------------
        -- USAGE HISTORY
        --------------------------------------------------

        C.FirstReservationAt,
        C.LastReservationAt,
        C.LastUsageAt,
        C.LastReleaseAt

    FROM dbo.vw_CouponOverview AS C

    LEFT JOIN CouponFinancialSummary AS F

        ON C.CouponId = F.CouponId

       AND C.CurrencyCode COLLATE Latin1_General_100_BIN2
           = F.CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 03. COUPON PERFORMANCE METRICS
--------------------------------------------------

CouponMetrics AS
(
    SELECT

        CA.*,

        --------------------------------------------------
        -- CONFIRMATION RATE
        --------------------------------------------------

        CAST
        (
            CAST(UsedCount AS DECIMAL(28,6))

            / NULLIF(TotalUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ConfirmationRate,

        --------------------------------------------------
        -- RESERVATION RATE
        --------------------------------------------------

        CAST
        (
            CAST(ReservedCount AS DECIMAL(28,6))

            / NULLIF(TotalUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ReservationRate,

        --------------------------------------------------
        -- RELEASE RATE
        --------------------------------------------------

        CAST
        (
            CAST(ReleasedCount AS DECIMAL(28,6))

            / NULLIF(TotalUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ReleaseRate,

        --------------------------------------------------
        -- USAGE CAPACITY UTILIZATION
        --------------------------------------------------

        CAST
        (
            CAST(ActiveUsageCount AS DECIMAL(28,6))

            / NULLIF(MaximumUsageCount, 0)

            * 100

            AS DECIMAL(28,2)

        ) AS CapacityUtilizationPercentage,

        --------------------------------------------------
        -- EFFECTIVE GLOBAL REMAINING CAPACITY
        --------------------------------------------------

        CASE

            WHEN RemainingUsageCount IS NULL

                THEN CampaignRemainingUsageCount

            WHEN CampaignRemainingUsageCount IS NULL

                THEN RemainingUsageCount

            WHEN RemainingUsageCount
                 <= CampaignRemainingUsageCount

                THEN RemainingUsageCount

            ELSE CampaignRemainingUsageCount

        END AS EffectiveRemainingUsageCount,

        --------------------------------------------------
        -- RESERVATION DURATION
        --------------------------------------------------

        CAST
        (
            AverageConfirmationSeconds / 60.0

            AS DECIMAL(19,2)

        ) AS AverageConfirmationMinutes,

        CAST
        (
            OldestReservationAgeSeconds / 3600.0

            AS DECIMAL(19,2)

        ) AS OldestReservationAgeHours

    FROM CouponAnalytics AS CA
),

--------------------------------------------------
-- 04. COUPON PERFORMANCE RANKINGS
--------------------------------------------------

CouponRankings AS
(
    SELECT

        CM.*,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY ActiveDiscountAmount DESC

        ) AS ActiveSavingsRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY UsedCount DESC

        ) AS ConfirmedUsageRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY TotalUsageCount DESC

        ) AS TotalUsageRank,

        SUM(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyActiveCouponSavings

    FROM CouponMetrics AS CM
)

--------------------------------------------------
-- 05. FINAL COUPON ANALYTICS REPORT
--------------------------------------------------

SELECT

    CurrencyCode,

    CouponId,
    CouponCode,
    CouponName,

    DiscountCode,
    DiscountType,
    DiscountScope,
    DiscountValue,

    --------------------------------------------------
    -- AVAILABILITY
    --------------------------------------------------

    CouponStatus,
    CampaignStatus,
    CouponAvailabilityStatus,

    IsCustomerRestricted,
    IsFirstOrderOnly,

    --------------------------------------------------
    -- CUSTOMER ANALYTICS
    --------------------------------------------------

    AssignedCustomerCount,
    ActiveAssignedCustomerCount,

    TotalCustomerCount,

    --------------------------------------------------
    -- USAGE ANALYTICS
    --------------------------------------------------

    TotalUsageCount,

    ReservedCount,
    UsedCount,
    ReleasedCount,

    ManualRemovalCount,
    CancellationReleaseCount,

    ActiveUsageCount,

    ConfirmationRate,
    ReservationRate,
    ReleaseRate,

    --------------------------------------------------
    -- CAPACITY ANALYTICS
    --------------------------------------------------

    MaximumUsageCount,
    MaximumUsagePerCustomer,

    RemainingUsageCount,
    CampaignRemainingUsageCount,

    EffectiveRemainingUsageCount,

    CapacityUtilizationPercentage,

    IsUsageLimitReached,
    IsCampaignUsageLimitReached,

    --------------------------------------------------
    -- FINANCIAL ANALYTICS
    --------------------------------------------------

    HistoricalDiscountAmount,
    ActiveDiscountAmount,
    ConfirmedDiscountAmount,
    ReleasedDiscountAmount,

    AverageConfirmedDiscountAmount,

    CAST
    (
        CAST
        (
            ActiveDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                CompanyActiveCouponSavings
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS ActiveCouponSavingsSharePercentage,

    --------------------------------------------------
    -- RESERVATION ANALYTICS
    --------------------------------------------------

    AverageConfirmationMinutes,

    OldestReservationAgeHours,

    LongPendingReservationCount,

    --------------------------------------------------
    -- PERFORMANCE RANKINGS
    --------------------------------------------------

    ActiveSavingsRank,
    ConfirmedUsageRank,
    TotalUsageRank,

    --------------------------------------------------
    -- USAGE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN TotalUsageCount = 0

            THEN 'NOT_USED'

        WHEN ActiveUsageCount = 0

            THEN 'ALL_USAGES_RELEASED'

        WHEN ReservedCount > 0
         AND UsedCount = 0

            THEN 'AWAITING_CONFIRMATION'

        WHEN UsedCount > 0
         AND ReservedCount > 0

            THEN 'MIXED_USAGE'

        ELSE 'CONFIRMED_USAGE'

    END AS UsageClassification,

    --------------------------------------------------
    -- MONITORING CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN CouponAvailabilityStatus <> 'AVAILABLE'

            THEN 'UNAVAILABLE'

        WHEN LongPendingReservationCount > 0

            THEN 'REVIEW_PENDING_RESERVATIONS'

        WHEN EffectiveRemainingUsageCount = 0

            THEN 'CAPACITY_EXHAUSTED'

        WHEN CapacityUtilizationPercentage >= 80

            THEN 'HIGH_CAPACITY_UTILIZATION'

        WHEN TotalUsageCount = 0

            THEN 'NO_USAGE_HISTORY'

        ELSE 'NORMAL'

    END AS MonitoringStatus,

    --------------------------------------------------
    -- USAGE HISTORY
    --------------------------------------------------

    FirstReservationAt,
    LastReservationAt,
    LastUsageAt,
    LastReleaseAt

FROM CouponRankings

ORDER BY

    CurrencyCode,

    ActiveSavingsRank,

    CouponId;
GO