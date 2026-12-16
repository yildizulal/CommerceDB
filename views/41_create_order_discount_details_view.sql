USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Order Discount Details
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_OrderDiscountDetails
AS

WITH AllocationSummary AS
(
    SELECT

        OrderDiscountId,

        COUNT_BIG(*) AS AllocatedItemCount,

        SUM(CAST(EligibleQuantity AS BIGINT))
            AS TotalEligibleQuantity,

        SUM(EligibleAmount)
            AS TotalAllocatedEligibleAmount,

        SUM(AllocatedDiscountAmount)
            AS TotalAllocatedDiscountAmount,

        SUM(NetEligibleAmount)
            AS TotalNetEligibleAmount

    FROM dbo.OrderDiscountItems

    GROUP BY OrderDiscountId
)

SELECT

    --------------------------------------------------
    -- 01. ORDER DISCOUNT INFORMATION
    --------------------------------------------------

    OD.OrderDiscountId,
    OD.OrderId,
    OD.DiscountId,
    OD.CouponId,

    OD.DiscountStatus,
    OD.ApplicationOrder,

    --------------------------------------------------
    -- 02. ORDER INFORMATION
    --------------------------------------------------

    O.OrderNumber,
    O.CustomerId,
    O.OrderStatus,
    O.OrderDate,

    O.ConfirmedAt AS OrderConfirmedAt,
    O.CompletedAt AS OrderCompletedAt,
    O.CancelledAt AS OrderCancelledAt,
    O.ReturnedAt AS OrderReturnedAt,

    --------------------------------------------------
    -- 03. HISTORICAL CAMPAIGN INFORMATION
    --------------------------------------------------

    OD.DiscountCode,
    OD.DiscountName,

    OD.DiscountType,
    OD.DiscountScope,
    OD.ApplicationType,

    OD.DiscountValue,
    OD.CurrencyCode,

    --------------------------------------------------
    -- 04. CURRENT CAMPAIGN INFORMATION
    --------------------------------------------------

    D.IsActive AS CampaignIsActive,

    D.StartDate AS CampaignStartDate,

    D.EndDate AS CampaignEndDate,

    --------------------------------------------------
    -- 05. COUPON INFORMATION
    --------------------------------------------------

    OD.CouponCode,

    CU.CouponUsageId,

    CU.UsageStatus AS CouponUsageStatus,

    CU.ReservedAt AS CouponReservedAt,

    CU.UsedAt AS CouponUsedAt,

    CU.ReleasedAt AS CouponReleasedAt,

    --------------------------------------------------
    -- 06. DISCOUNT FINANCIAL INFORMATION
    --------------------------------------------------

    OD.EligibleAmount,

    OD.ProductDiscountAmount,

    OD.ShippingDiscountAmount,

    OD.TotalDiscountAmount,

    CAST
    (
        OD.EligibleAmount
        - OD.TotalDiscountAmount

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
    -- 07. ITEM ALLOCATION SUMMARY
    --------------------------------------------------

    ISNULL(A.AllocatedItemCount, 0)
        AS AllocatedItemCount,

    ISNULL(A.TotalEligibleQuantity, 0)
        AS TotalEligibleQuantity,

    ISNULL(A.TotalAllocatedEligibleAmount, 0)
        AS TotalAllocatedEligibleAmount,

    ISNULL(A.TotalAllocatedDiscountAmount, 0)
        AS TotalAllocatedDiscountAmount,

    ISNULL(A.TotalNetEligibleAmount, 0)
        AS TotalNetEligibleAmount,

    --------------------------------------------------
    -- 08. ALLOCATION CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN OD.DiscountScope = 'SHIPPING'

             AND ISNULL(A.AllocatedItemCount, 0) = 0

             AND OD.ProductDiscountAmount = 0

                THEN 1

            WHEN OD.DiscountScope <> 'SHIPPING'

             AND ISNULL(A.AllocatedItemCount, 0) > 0

             AND ISNULL
                 (
                     A.TotalAllocatedDiscountAmount,
                     0
                 ) = OD.ProductDiscountAmount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsAllocationConsistent,

    --------------------------------------------------
    -- 09. ACTIVE DISCOUNT AMOUNT
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus IN
        (
            'APPLIED',
            'CONFIRMED'
        )

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ActiveDiscountAmount,

    --------------------------------------------------
    -- 10. CONFIRMED DISCOUNT AMOUNT
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus = 'CONFIRMED'

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ConfirmedDiscountAmount,

    --------------------------------------------------
    -- 11. HISTORICAL RELEASE AMOUNTS
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus = 'RELEASED'

         AND OD.ReleaseSource = 'MANUAL_REMOVAL'

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ManuallyRemovedDiscountAmount,

    CASE

        WHEN OD.DiscountStatus = 'RELEASED'

         AND OD.ReleaseSource = 'ORDER_CANCELLATION'

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS CancellationReleasedDiscountAmount,

    --------------------------------------------------
    -- 12. FINANCIAL HISTORY CONTRIBUTION
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus IN
        (
            'APPLIED',
            'CONFIRMED'
        )

        OR
        (
            OD.DiscountStatus = 'RELEASED'

            AND OD.ReleaseSource = 'ORDER_CANCELLATION'
        )

        THEN OD.TotalDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS OrderFinancialDiscountAmount,

    --------------------------------------------------
    -- 13. DISCOUNT LIFECYCLE
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus = 'APPLIED'
            THEN 'AWAITING_CONFIRMATION'

        WHEN OD.DiscountStatus = 'CONFIRMED'
            THEN 'CONFIRMED_DISCOUNT'

        WHEN OD.DiscountStatus = 'RELEASED'

         AND OD.ReleaseSource = 'MANUAL_REMOVAL'

            THEN 'MANUALLY_REMOVED'

        WHEN OD.DiscountStatus = 'RELEASED'

         AND OD.ReleaseSource = 'ORDER_CANCELLATION'

            THEN 'ORDER_CANCELLED'

        ELSE 'UNKNOWN'

    END AS DiscountLifecycleStatus,

    --------------------------------------------------
    -- 14. DISCOUNT FLAGS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN OD.DiscountStatus IN
            (
                'APPLIED',
                'CONFIRMED'
            )

            THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsActiveDiscount,

    CAST
    (
        CASE

            WHEN OD.ConfirmedAt IS NOT NULL
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS WasEverConfirmed,

    CAST
    (
        CASE

            WHEN OD.DiscountStatus IN
            (
                'APPLIED',
                'CONFIRMED'
            )

            OR
            (
                OD.DiscountStatus = 'RELEASED'

                AND OD.ReleaseSource = 'ORDER_CANCELLATION'
            )

            THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsIncludedInOrderFinancials,

    --------------------------------------------------
    -- 15. ORDER FINANCIAL INFORMATION
    --------------------------------------------------

    O.Subtotal AS OrderSubtotal,

    O.BaseProductDiscountAmount
        AS OrderBaseProductDiscountAmount,

    O.CampaignDiscountAmount
        AS OrderCampaignDiscountAmount,

    O.DiscountAmount
        AS OrderTotalProductDiscountAmount,

    O.TaxAmount
        AS OrderTaxAmount,

    O.BaseShippingAmount
        AS OrderBaseShippingAmount,

    O.ShippingDiscountAmount
        AS OrderShippingDiscountAmount,

    O.ShippingAmount
        AS OrderShippingAmount,

    O.TotalCampaignSavings
        AS OrderTotalCampaignSavings,

    O.TotalAmount
        AS OrderTotalAmount,

    --------------------------------------------------
    -- 16. RELEASE INFORMATION
    --------------------------------------------------

    OD.ReleaseSource,

    OD.ReleaseReason,

    OD.ReleasedByUserId,

    --------------------------------------------------
    -- 17. AUDIT INFORMATION
    --------------------------------------------------

    OD.AppliedByUserId,

    OD.AppliedAt,

    OD.ConfirmedAt,

    OD.ReleasedAt,

    OD.UpdatedAt

FROM dbo.OrderDiscounts AS OD

INNER JOIN dbo.Orders AS O

    ON OD.OrderId = O.OrderId

INNER JOIN dbo.Discounts AS D

    ON OD.DiscountId = D.DiscountId

LEFT JOIN dbo.CouponUsages AS CU

    ON OD.OrderDiscountId = CU.OrderDiscountId

LEFT JOIN AllocationSummary AS A

    ON OD.OrderDiscountId = A.OrderDiscountId;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    OrderDiscountId,

    OrderNumber,
    OrderStatus,

    DiscountCode,
    CouponCode,

    DiscountScope,
    ApplicationType,

    DiscountStatus,
    CouponUsageStatus,

    DiscountLifecycleStatus,

    ProductDiscountAmount,
    ShippingDiscountAmount,
    TotalDiscountAmount,

    AllocatedItemCount,
    TotalAllocatedDiscountAmount,
    IsAllocationConsistent,

    ActiveDiscountAmount,
    OrderFinancialDiscountAmount,

    ReleaseSource,

    IsActiveDiscount,
    WasEverConfirmed,
    IsIncludedInOrderFinancials

FROM dbo.vw_OrderDiscountDetails

ORDER BY OrderDiscountId;
GO