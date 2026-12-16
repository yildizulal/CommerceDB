USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Discount Overview
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_DiscountOverview
AS

WITH DiscountUsage AS
(
    SELECT
        DiscountId,

        COUNT_BIG(*) AS TotalApplicationCount,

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
        ) AS CancellationReleaseCount

    FROM dbo.OrderDiscounts

    GROUP BY DiscountId
),

CouponSummary AS
(
    SELECT
        DiscountId,

        COUNT_BIG(*) AS TotalCouponCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                THEN 1
            END
        ) AS EnabledCouponCount

    FROM dbo.Coupons

    GROUP BY DiscountId
)

SELECT

    --------------------------------------------------
    -- 01. DISCOUNT INFORMATION
    --------------------------------------------------

    D.DiscountId,
    D.DiscountCode,
    D.DiscountName,
    D.Description,

    D.DiscountType,
    D.DiscountScope,
    D.ApplicationType,
    D.CurrencyCode,

    --------------------------------------------------
    -- 02. FINANCIAL CONFIGURATION
    --------------------------------------------------

    D.DiscountValue,
    D.MinimumOrderAmount,
    D.MaximumDiscountAmount,

    --------------------------------------------------
    -- 03. USAGE CONFIGURATION
    --------------------------------------------------

    D.MaximumUsageCount,
    D.MaximumUsagePerCustomer,

    D.Priority,
    D.IsStackable,

    --------------------------------------------------
    -- 04. CAMPAIGN VALIDITY
    --------------------------------------------------

    D.StartDate,
    D.EndDate,
    D.IsActive,

    CASE

        WHEN D.IsActive = 0
            THEN 'INACTIVE'

        WHEN D.EndDate IS NOT NULL
         AND D.EndDate < SYSUTCDATETIME()
            THEN 'EXPIRED'

        WHEN D.StartDate > SYSUTCDATETIME()
            THEN 'SCHEDULED'

        ELSE 'ACTIVE'

    END AS CampaignStatus,

    --------------------------------------------------
    -- 05. SCOPE MAPPINGS
    --------------------------------------------------

    (
        SELECT COUNT_BIG(*)

        FROM dbo.DiscountProducts AS DP

        WHERE DP.DiscountId = D.DiscountId

    ) AS MappedProductCount,

    (
        SELECT COUNT_BIG(*)

        FROM dbo.DiscountCategories AS DC

        WHERE DC.DiscountId = D.DiscountId

    ) AS MappedCategoryCount,

    (
        SELECT COUNT_BIG(*)

        FROM dbo.DiscountBrands AS DB

        WHERE DB.DiscountId = D.DiscountId

    ) AS MappedBrandCount,

    --------------------------------------------------
    -- 06. COUPON SUMMARY
    --------------------------------------------------

    ISNULL(CS.TotalCouponCount, 0)
        AS TotalCouponCount,

    ISNULL(CS.EnabledCouponCount, 0)
        AS EnabledCouponCount,

    --------------------------------------------------
    -- 07. DISCOUNT USAGE SUMMARY
    --------------------------------------------------

    ISNULL(DU.TotalApplicationCount, 0)
        AS TotalApplicationCount,

    ISNULL(DU.AppliedCount, 0)
        AS AppliedCount,

    ISNULL(DU.ConfirmedCount, 0)
        AS ConfirmedCount,

    ISNULL(DU.ReleasedCount, 0)
        AS ReleasedCount,

    ISNULL(DU.ManualRemovalCount, 0)
        AS ManualRemovalCount,

    ISNULL(DU.CancellationReleaseCount, 0)
        AS CancellationReleaseCount,

    --------------------------------------------------
    -- 08. ACTIVE USAGE CAPACITY
    --------------------------------------------------

    ISNULL(DU.AppliedCount, 0)
        + ISNULL(DU.ConfirmedCount, 0)
        AS ActiveUsageCount,

    CASE

        WHEN D.MaximumUsageCount IS NULL
            THEN NULL

        WHEN D.MaximumUsageCount
             <= ISNULL(DU.AppliedCount, 0)
                + ISNULL(DU.ConfirmedCount, 0)
            THEN 0

        ELSE

            D.MaximumUsageCount
            - ISNULL(DU.AppliedCount, 0)
            - ISNULL(DU.ConfirmedCount, 0)

    END AS RemainingUsageCount,

    CASE

        WHEN D.MaximumUsageCount IS NULL
            THEN CAST(0 AS BIT)

        WHEN ISNULL(DU.AppliedCount, 0)
             + ISNULL(DU.ConfirmedCount, 0)
             >= D.MaximumUsageCount
            THEN CAST(1 AS BIT)

        ELSE CAST(0 AS BIT)

    END AS IsUsageLimitReached,

    --------------------------------------------------
    -- 09. AUDIT INFORMATION
    --------------------------------------------------

    D.CreatedByUserId,
    D.CreatedAt,
    D.UpdatedAt

FROM dbo.Discounts AS D

LEFT JOIN DiscountUsage AS DU

    ON D.DiscountId = DU.DiscountId

LEFT JOIN CouponSummary AS CS

    ON D.DiscountId = CS.DiscountId;
GO