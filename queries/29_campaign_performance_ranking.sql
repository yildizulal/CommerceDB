USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Campaign Performance Ranking
--------------------------------------------------

SET NOCOUNT ON;

--------------------------------------------------
-- 01. CAMPAIGN PERFORMANCE BASE
--------------------------------------------------

;WITH CampaignPerformance AS
(
    SELECT

        DiscountId,
        DiscountCode,
        DiscountName,

        DiscountType,
        DiscountScope,
        ApplicationType,

        CurrencyCode,

        TotalApplicationCount,
        TotalOrderCount,
        TotalCustomerCount,

        AppliedCount,
        ConfirmedCount,
        ReleasedCount,

        TotalHistoricalDiscountAmount,

        AppliedDiscountAmount,
        ConfirmedDiscountAmount,

        ManuallyRemovedDiscountAmount,
        CancellationReleasedDiscountAmount,

        ActiveDiscountAmount,
        CompletedOrderDiscountAmount,

        AverageConfirmedDiscountAmount,

        ConfirmationRate,
        ReleaseRate

    FROM dbo.vw_DiscountPerformance
),

--------------------------------------------------
-- 02. CAMPAIGN RANKINGS
--------------------------------------------------

CampaignRankings AS
(
    SELECT

        CP.*,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY ActiveDiscountAmount DESC

        ) AS ActiveDiscountRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY ConfirmedDiscountAmount DESC

        ) AS ConfirmedDiscountRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY TotalApplicationCount DESC

        ) AS UsageRank,

        DENSE_RANK() OVER
        (
            PARTITION BY
                CurrencyCode,
                ApplicationType

            ORDER BY ActiveDiscountAmount DESC

        ) AS ApplicationTypeRank,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                ActiveDiscountAmount DESC,
                ConfirmedDiscountAmount DESC,
                DiscountId

        ) AS CampaignPosition,

        SUM(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyActiveDiscountAmount,

        SUM(ConfirmedDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyConfirmedDiscountAmount

    FROM CampaignPerformance AS CP
),

--------------------------------------------------
-- 03. CAMPAIGN PERFORMANCE METRICS
--------------------------------------------------

CampaignMetrics AS
(
    SELECT

        CR.*,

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
                    CompanyActiveDiscountAmount
                    AS DECIMAL(28,2)
                ),
                0
            )

            * 100

            AS DECIMAL(7,2)

        ) AS ActiveDiscountSharePercentage,

        CAST
        (
            CAST
            (
                ConfirmedDiscountAmount
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST
                (
                    CompanyConfirmedDiscountAmount
                    AS DECIMAL(28,2)
                ),
                0
            )

            * 100

            AS DECIMAL(7,2)

        ) AS ConfirmedDiscountSharePercentage,

        SUM(ActiveDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY CampaignPosition

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS CumulativeActiveDiscountAmount

    FROM CampaignRankings AS CR
)

--------------------------------------------------
-- 04. FINAL CAMPAIGN PERFORMANCE REPORT
--------------------------------------------------

SELECT

    CurrencyCode,

    CampaignPosition,

    DiscountId,
    DiscountCode,
    DiscountName,

    DiscountType,
    DiscountScope,
    ApplicationType,

    --------------------------------------------------
    -- USAGE PERFORMANCE
    --------------------------------------------------

    TotalApplicationCount,
    TotalOrderCount,
    TotalCustomerCount,

    AppliedCount,
    ConfirmedCount,
    ReleasedCount,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    TotalHistoricalDiscountAmount,

    AppliedDiscountAmount,
    ConfirmedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    ActiveDiscountAmount,

    CompletedOrderDiscountAmount,

    AverageConfirmedDiscountAmount,

    --------------------------------------------------
    -- CAMPAIGN RANKINGS
    --------------------------------------------------

    ActiveDiscountRank,

    ConfirmedDiscountRank,

    UsageRank,

    ApplicationTypeRank,

    --------------------------------------------------
    -- PERFORMANCE METRICS
    --------------------------------------------------

    ConfirmationRate,
    ReleaseRate,

    ActiveDiscountSharePercentage,

    ConfirmedDiscountSharePercentage,

    CumulativeActiveDiscountAmount,

    CAST
    (
        CAST
        (
            CumulativeActiveDiscountAmount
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

    ) AS CumulativeDiscountSharePercentage,

    --------------------------------------------------
    -- CAMPAIGN USAGE CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN TotalApplicationCount = 0

            THEN 'NOT_USED'

        WHEN ActiveDiscountAmount = 0

            THEN 'NO_ACTIVE_USAGE'

        WHEN ConfirmedCount = 0

            THEN 'AWAITING_CONFIRMATION'

        WHEN ActiveDiscountRank = 1

            THEN 'TOP_ACTIVE_DISCOUNT'

        ELSE 'CONFIRMED_USAGE'

    END AS PerformanceClassification

FROM CampaignMetrics

ORDER BY

    CurrencyCode,

    CampaignPosition;
GO