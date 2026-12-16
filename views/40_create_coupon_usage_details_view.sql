USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Coupon Usage Details
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_CouponUsageDetails
AS

SELECT

    --------------------------------------------------
    -- 01. COUPON USAGE INFORMATION
    --------------------------------------------------

    CU.CouponUsageId,
    CU.CouponId,
    CU.DiscountId,
    CU.OrderDiscountId,

    CU.UsageStatus,

    --------------------------------------------------
    -- 02. COUPON INFORMATION
    --------------------------------------------------

    OD.CouponCode,

    C.CouponName,

    C.IsCustomerRestricted,
    C.IsFirstOrderOnly,

    C.IsActive AS CouponIsActive,

    --------------------------------------------------
    -- 03. CAMPAIGN SNAPSHOT
    --------------------------------------------------

    OD.DiscountCode,
    OD.DiscountName,

    OD.DiscountType,
    OD.DiscountScope,
    OD.ApplicationType,

    OD.DiscountValue,
    OD.DiscountStatus,
    OD.ApplicationOrder,

    --------------------------------------------------
    -- 04. CUSTOMER INFORMATION
    --------------------------------------------------

    CU.CustomerId,

    CT.UserId AS CustomerUserId,

    --------------------------------------------------
    -- 05. ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.OrderDate,

    O.ConfirmedAt AS OrderConfirmedAt,
    O.CompletedAt AS OrderCompletedAt,
    O.CancelledAt AS OrderCancelledAt,

    --------------------------------------------------
    -- 06. FINANCIAL INFORMATION
    --------------------------------------------------

    OD.CurrencyCode,

    OD.EligibleAmount,

    OD.ProductDiscountAmount,
    OD.ShippingDiscountAmount,
    OD.TotalDiscountAmount,

    CAST
    (
        OD.EligibleAmount - OD.TotalDiscountAmount
        AS DECIMAL(19,2)
    ) AS NetEligibleAmount,

    CAST
    (
        CAST(OD.TotalDiscountAmount AS DECIMAL(28,6))

        / NULLIF(OD.EligibleAmount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS EffectiveDiscountPercentage,

    --------------------------------------------------
    -- 07. ACTIVE DISCOUNT AMOUNT
    --------------------------------------------------

    CASE

        WHEN CU.UsageStatus IN
        (
            'RESERVED',
            'USED'
        )

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ActiveDiscountAmount,

    --------------------------------------------------
    -- 08. CONFIRMED DISCOUNT AMOUNT
    --------------------------------------------------

    CASE

        WHEN CU.UsageStatus = 'USED'

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ConfirmedDiscountAmount,

    --------------------------------------------------
    -- 09. RELEASE INFORMATION
    --------------------------------------------------

    OD.ReleaseSource,

    CU.ReleaseReason,

    OD.ReleasedByUserId,

    CASE

        WHEN CU.UsageStatus = 'RELEASED'

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ReleasedDiscountAmount,

    --------------------------------------------------
    -- 10. USAGE LIFECYCLE
    --------------------------------------------------

    CASE

        WHEN CU.UsageStatus = 'RESERVED'
            THEN 'AWAITING_CONFIRMATION'

        WHEN CU.UsageStatus = 'USED'
            THEN 'CONFIRMED_USAGE'

        WHEN CU.UsageStatus = 'RELEASED'

         AND OD.ReleaseSource = 'MANUAL_REMOVAL'

            THEN 'MANUALLY_REMOVED'

        WHEN CU.UsageStatus = 'RELEASED'

         AND OD.ReleaseSource = 'ORDER_CANCELLATION'

            THEN 'ORDER_CANCELLED'

        ELSE 'UNKNOWN'

    END AS UsageLifecycleStatus,

    --------------------------------------------------
    -- 11. USAGE FLAGS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN CU.UsageStatus IN
            (
                'RESERVED',
                'USED'
            )

            THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsActiveUsage,

    CAST
    (
        CASE

            WHEN CU.UsedAt IS NOT NULL
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS WasEverUsed,

    --------------------------------------------------
    -- 12. USAGE DURATION
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,

        CU.ReservedAt,

        CU.UsedAt

    ) AS SecondsToConfirmation,

    DATEDIFF_BIG
    (
        SECOND,

        CU.ReservedAt,

        CU.ReleasedAt

    ) AS SecondsToRelease,

    CASE

        WHEN CU.UsageStatus = 'RESERVED'

        THEN DATEDIFF_BIG
        (
            SECOND,

            CU.ReservedAt,

            SYSUTCDATETIME()
        )

        ELSE NULL

    END AS CurrentReservationAgeSeconds,

    --------------------------------------------------
    -- 13. ORDER FINANCIAL SNAPSHOT
    --------------------------------------------------

    O.Subtotal AS OrderSubtotal,

    O.BaseProductDiscountAmount
        AS OrderBaseProductDiscountAmount,

    O.CampaignDiscountAmount
        AS OrderCampaignDiscountAmount,

    O.DiscountAmount
        AS OrderTotalProductDiscountAmount,

    O.TaxAmount AS OrderTaxAmount,

    O.BaseShippingAmount
        AS OrderBaseShippingAmount,

    O.ShippingDiscountAmount
        AS OrderShippingDiscountAmount,

    O.ShippingAmount
        AS OrderShippingAmount,

    O.TotalCampaignSavings
        AS OrderTotalCampaignSavings,

    O.TotalAmount AS OrderTotalAmount,

    --------------------------------------------------
    -- 14. AUDIT INFORMATION
    --------------------------------------------------

    OD.AppliedByUserId,

    OD.AppliedAt,

    CU.ReservedAt,
    CU.UsedAt,
    CU.ReleasedAt,

    CU.CreatedAt,
    CU.UpdatedAt

FROM dbo.CouponUsages AS CU

INNER JOIN dbo.Coupons AS C

    ON CU.CouponId = C.CouponId

INNER JOIN dbo.OrderDiscounts AS OD

    ON CU.OrderDiscountId = OD.OrderDiscountId

INNER JOIN dbo.Orders AS O

    ON CU.OrderId = O.OrderId

INNER JOIN dbo.Customers AS CT

    ON CU.CustomerId = CT.CustomerId;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    CouponUsageId,

    CouponCode,
    DiscountCode,

    CustomerId,

    OrderNumber,
    OrderStatus,

    UsageStatus,
    DiscountStatus,
    UsageLifecycleStatus,

    EligibleAmount,

    ProductDiscountAmount,
    ShippingDiscountAmount,
    TotalDiscountAmount,

    EffectiveDiscountPercentage,

    ActiveDiscountAmount,
    ConfirmedDiscountAmount,
    ReleasedDiscountAmount,

    ReleaseSource,

    IsActiveUsage,
    WasEverUsed,

    ReservedAt,
    UsedAt,
    ReleasedAt

FROM dbo.vw_CouponUsageDetails

ORDER BY CouponUsageId;
GO