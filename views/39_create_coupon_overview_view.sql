USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Coupon Overview
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_CouponOverview
AS

WITH CouponUsageSummary AS
(
    SELECT

        CU.CouponId,

        COUNT_BIG(*) AS TotalUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN CU.UsageStatus = 'RESERVED'
                THEN 1
            END
        ) AS ReservedCount,

        COUNT_BIG
        (
            CASE
                WHEN CU.UsageStatus = 'USED'
                THEN 1
            END
        ) AS UsedCount,

        COUNT_BIG
        (
            CASE
                WHEN CU.UsageStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedCount,

        COUNT_BIG
        (
            CASE
                WHEN CU.UsageStatus = 'RELEASED'
                 AND OD.ReleaseSource = 'MANUAL_REMOVAL'
                THEN 1
            END
        ) AS ManualRemovalCount,

        COUNT_BIG
        (
            CASE
                WHEN CU.UsageStatus = 'RELEASED'
                 AND OD.ReleaseSource = 'ORDER_CANCELLATION'
                THEN 1
            END
        ) AS CancellationReleaseCount,

        COUNT(DISTINCT CU.CustomerId)
            AS TotalCustomerCount,

        MIN(CU.ReservedAt)
            AS FirstReservationAt,

        MAX(CU.ReservedAt)
            AS LastReservationAt,

        MAX(CU.UsedAt)
            AS LastUsageAt,

        MAX(CU.ReleasedAt)
            AS LastReleaseAt

    FROM dbo.CouponUsages AS CU

    INNER JOIN dbo.OrderDiscounts AS OD

        ON CU.OrderDiscountId = OD.OrderDiscountId

    GROUP BY CU.CouponId
),

CouponCustomerSummary AS
(
    SELECT

        CouponId,

        COUNT_BIG(*) AS AssignedCustomerCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                THEN 1
            END
        ) AS ActiveAssignedCustomerCount

    FROM dbo.CouponCustomers

    GROUP BY CouponId
)

SELECT

    --------------------------------------------------
    -- 01. COUPON INFORMATION
    --------------------------------------------------

    C.CouponId,
    C.CouponCode,
    C.CouponName,
    C.Description,

    --------------------------------------------------
    -- 02. CAMPAIGN INFORMATION
    --------------------------------------------------

    D.DiscountId,
    D.DiscountCode,
    D.DiscountName,

    D.DiscountType,
    D.DiscountScope,
    D.ApplicationType,
    D.CurrencyCode,

    D.DiscountValue,
    D.MinimumOrderAmount,
    D.MaximumDiscountAmount,

    D.Priority,
    D.IsStackable,

    --------------------------------------------------
    -- 03. COUPON CONFIGURATION
    --------------------------------------------------

    C.IsCustomerRestricted,
    C.IsFirstOrderOnly,

    C.MaximumUsageCount,
    C.MaximumUsagePerCustomer,

    D.MaximumUsageCount
        AS CampaignMaximumUsageCount,

    D.MaximumUsagePerCustomer
        AS CampaignMaximumUsagePerCustomer,

    --------------------------------------------------
    -- 04. COUPON VALIDITY
    --------------------------------------------------

    C.StartDate,
    C.EndDate,
    C.IsActive,

    CASE

        WHEN C.IsActive = 0
            THEN 'INACTIVE'

        WHEN C.EndDate IS NOT NULL
         AND C.EndDate < SYSUTCDATETIME()
            THEN 'EXPIRED'

        WHEN C.StartDate > SYSUTCDATETIME()
            THEN 'SCHEDULED'

        ELSE 'ACTIVE'

    END AS CouponStatus,

    --------------------------------------------------
    -- 05. CAMPAIGN VALIDITY
    --------------------------------------------------

    D.StartDate AS CampaignStartDate,

    D.EndDate AS CampaignEndDate,

    D.IsActive AS CampaignIsActive,

    D.CampaignStatus,

    --------------------------------------------------
    -- 06. CUSTOMER ASSIGNMENTS
    --------------------------------------------------

    ISNULL(CCS.AssignedCustomerCount, 0)
        AS AssignedCustomerCount,

    ISNULL(CCS.ActiveAssignedCustomerCount, 0)
        AS ActiveAssignedCustomerCount,

    --------------------------------------------------
    -- 07. COUPON USAGE SUMMARY
    --------------------------------------------------

    ISNULL(CUS.TotalUsageCount, 0)
        AS TotalUsageCount,

    ISNULL(CUS.ReservedCount, 0)
        AS ReservedCount,

    ISNULL(CUS.UsedCount, 0)
        AS UsedCount,

    ISNULL(CUS.ReleasedCount, 0)
        AS ReleasedCount,

    ISNULL(CUS.ManualRemovalCount, 0)
        AS ManualRemovalCount,

    ISNULL(CUS.CancellationReleaseCount, 0)
        AS CancellationReleaseCount,

    ISNULL(CUS.TotalCustomerCount, 0)
        AS TotalCustomerCount,

    --------------------------------------------------
    -- 08. COUPON USAGE CAPACITY
    --------------------------------------------------

    ISNULL(CUS.ReservedCount, 0)
        + ISNULL(CUS.UsedCount, 0)
        AS ActiveUsageCount,

    CASE

        WHEN C.MaximumUsageCount IS NULL
            THEN NULL

        WHEN C.MaximumUsageCount
             <= ISNULL(CUS.ReservedCount, 0)
                + ISNULL(CUS.UsedCount, 0)
            THEN 0

        ELSE

            C.MaximumUsageCount
            - ISNULL(CUS.ReservedCount, 0)
            - ISNULL(CUS.UsedCount, 0)

    END AS RemainingUsageCount,

    CASE

        WHEN C.MaximumUsageCount IS NOT NULL

         AND ISNULL(CUS.ReservedCount, 0)
             + ISNULL(CUS.UsedCount, 0)
             >= C.MaximumUsageCount

            THEN CAST(1 AS BIT)

        ELSE CAST(0 AS BIT)

    END AS IsUsageLimitReached,

    --------------------------------------------------
    -- 09. CAMPAIGN USAGE CAPACITY
    --------------------------------------------------

    D.ActiveUsageCount
        AS CampaignActiveUsageCount,

    D.RemainingUsageCount
        AS CampaignRemainingUsageCount,

    D.IsUsageLimitReached
        AS IsCampaignUsageLimitReached,

    --------------------------------------------------
    -- 10. EFFECTIVE COUPON AVAILABILITY
    --------------------------------------------------

    CASE

        WHEN C.IsActive = 0
            THEN 'COUPON_INACTIVE'

        WHEN D.ApplicationType <> 'COUPON'
            THEN 'INVALID_CAMPAIGN_TYPE'

        WHEN D.CampaignStatus = 'INACTIVE'
            THEN 'CAMPAIGN_INACTIVE'

        WHEN C.EndDate IS NOT NULL
         AND C.EndDate < SYSUTCDATETIME()
            THEN 'COUPON_EXPIRED'

        WHEN D.CampaignStatus = 'EXPIRED'
            THEN 'CAMPAIGN_EXPIRED'

        WHEN C.StartDate > SYSUTCDATETIME()
            THEN 'COUPON_SCHEDULED'

        WHEN D.CampaignStatus = 'SCHEDULED'
            THEN 'CAMPAIGN_SCHEDULED'

        WHEN D.IsUsageLimitReached = 1
            THEN 'CAMPAIGN_LIMIT_REACHED'

        WHEN C.MaximumUsageCount IS NOT NULL

         AND ISNULL(CUS.ReservedCount, 0)
             + ISNULL(CUS.UsedCount, 0)
             >= C.MaximumUsageCount

            THEN 'COUPON_LIMIT_REACHED'

        WHEN C.IsCustomerRestricted = 1

         AND ISNULL(CCS.ActiveAssignedCustomerCount, 0) = 0

            THEN 'NO_ASSIGNED_CUSTOMERS'

        ELSE 'AVAILABLE'

    END AS CouponAvailabilityStatus,

    --------------------------------------------------
    -- 11. USAGE HISTORY
    --------------------------------------------------

    CUS.FirstReservationAt,
    CUS.LastReservationAt,
    CUS.LastUsageAt,
    CUS.LastReleaseAt,

    --------------------------------------------------
    -- 12. AUDIT INFORMATION
    --------------------------------------------------

    C.CreatedByUserId,
    C.CreatedAt,
    C.UpdatedAt

FROM dbo.Coupons AS C

INNER JOIN dbo.vw_DiscountOverview AS D

    ON C.DiscountId = D.DiscountId

LEFT JOIN CouponUsageSummary AS CUS

    ON C.CouponId = CUS.CouponId

LEFT JOIN CouponCustomerSummary AS CCS

    ON C.CouponId = CCS.CouponId;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    CouponId,
    CouponCode,
    DiscountCode,

    CouponStatus,
    CampaignStatus,
    CouponAvailabilityStatus,

    IsCustomerRestricted,
    IsFirstOrderOnly,

    AssignedCustomerCount,
    ActiveAssignedCustomerCount,

    TotalUsageCount,

    ReservedCount,
    UsedCount,
    ReleasedCount,

    ManualRemovalCount,
    CancellationReleaseCount,

    ActiveUsageCount,
    RemainingUsageCount,

    CampaignRemainingUsageCount,

    IsUsageLimitReached,
    IsCampaignUsageLimitReached

FROM dbo.vw_CouponOverview

ORDER BY CouponId;
GO