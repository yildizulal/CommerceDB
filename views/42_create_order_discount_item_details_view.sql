USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Order Discount Item Details
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_OrderDiscountItemDetails
AS

SELECT

    --------------------------------------------------
    -- 01. ALLOCATION INFORMATION
    --------------------------------------------------

    ODI.OrderDiscountItemId,
    ODI.OrderDiscountId,
    ODI.OrderId,
    ODI.OrderItemId,

    --------------------------------------------------
    -- 02. ORDER INFORMATION
    --------------------------------------------------

    OD.OrderNumber,
    OD.CustomerId,
    OD.OrderStatus,
    OD.OrderDate,

    --------------------------------------------------
    -- 03. CAMPAIGN INFORMATION
    --------------------------------------------------

    OD.DiscountId,
    OD.DiscountCode,
    OD.DiscountName,

    OD.DiscountType,
    OD.DiscountScope,
    OD.ApplicationType,

    OD.DiscountValue,
    OD.DiscountStatus,
    OD.ApplicationOrder,

    OD.CurrencyCode,

    --------------------------------------------------
    -- 04. COUPON INFORMATION
    --------------------------------------------------

    OD.CouponId,
    OD.CouponCode,
    OD.CouponUsageStatus,

    --------------------------------------------------
    -- 05. PRODUCT INFORMATION
    --------------------------------------------------

    OI.ProductId,
    OI.ProductName,
    OI.SKU,

    P.CategoryId,
    C.CategoryName,

    P.BrandId,
    B.BrandName,

    --------------------------------------------------
    -- 06. WAREHOUSE INFORMATION
    --------------------------------------------------

    OI.WarehouseId,
    W.WarehouseName,

    --------------------------------------------------
    -- 07. ORDER ITEM QUANTITIES
    --------------------------------------------------

    OI.Quantity AS OrderedQuantity,

    OI.ReservedQuantity,
    OI.ShippedQuantity,
    OI.ReturnedQuantity,

    ODI.EligibleQuantity,

    --------------------------------------------------
    -- 08. HISTORICAL DISCOUNT ALLOCATION
    --------------------------------------------------

    ODI.EligibleAmount,

    ODI.AllocatedDiscountAmount,

    ODI.NetEligibleAmount,

    CAST
    (
        CAST
        (
            ODI.AllocatedDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF(ODI.EligibleAmount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS EffectiveDiscountPercentage,

    --------------------------------------------------
    -- 09. AVERAGE UNIT DISCOUNT
    --------------------------------------------------

    CAST
    (
        ODI.AllocatedDiscountAmount

        / NULLIF(ODI.EligibleQuantity, 0)

        AS DECIMAL(19,4)

    ) AS AverageDiscountPerEligibleUnit,

    --------------------------------------------------
    -- 10. ALLOCATION CONTRIBUTION
    --------------------------------------------------

    CAST
    (
        CAST
        (
            ODI.AllocatedDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF(OD.ProductDiscountAmount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS AllocationSharePercentage,

    --------------------------------------------------
    -- 11. ACTIVE ALLOCATION AMOUNT
    --------------------------------------------------

    CASE

        WHEN OD.IsActiveDiscount = 1

        THEN ODI.AllocatedDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ActiveAllocatedDiscountAmount,

    --------------------------------------------------
    -- 12. CONFIRMED ALLOCATION AMOUNT
    --------------------------------------------------

    CASE

        WHEN OD.DiscountStatus = 'CONFIRMED'

        THEN ODI.AllocatedDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ConfirmedAllocatedDiscountAmount,

    --------------------------------------------------
    -- 13. MANUALLY REMOVED ALLOCATION
    --------------------------------------------------

    CASE

        WHEN OD.ReleaseSource = 'MANUAL_REMOVAL'

        THEN ODI.AllocatedDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS ManuallyRemovedAllocationAmount,

    --------------------------------------------------
    -- 14. CANCELLATION RELEASED ALLOCATION
    --------------------------------------------------

    CASE

        WHEN OD.ReleaseSource = 'ORDER_CANCELLATION'

        THEN ODI.AllocatedDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS CancellationReleasedAllocationAmount,

    --------------------------------------------------
    -- 15. FINANCIAL HISTORY CONTRIBUTION
    --------------------------------------------------

    CASE

        WHEN OD.IsIncludedInOrderFinancials = 1

        THEN ODI.AllocatedDiscountAmount

        ELSE CAST(0 AS DECIMAL(19,2))

    END AS FinancialAllocatedDiscountAmount,

    --------------------------------------------------
    -- 16. ORDER ITEM FINANCIAL INFORMATION
    --------------------------------------------------

    OI.UnitCost,
    OI.UnitPrice,

    OI.LineSubtotal,

    OI.DiscountAmount
        AS ItemBaseDiscountAmount,

    OI.CampaignDiscountAmount
        AS ItemCampaignDiscountAmount,

    OI.TotalLineDiscountAmount,

    OI.NetLineAmountAfterCampaign,

    OI.TaxAmount,

    OI.LineTotalAfterCampaign,

    OI.LineCost,

    OI.LineGrossProfitAfterCampaign,

    --------------------------------------------------
    -- 17. ALLOCATION VALIDATION
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN ODI.EligibleQuantity > 0

             AND ODI.EligibleQuantity <= OI.Quantity

             AND ODI.EligibleAmount > 0

             AND ODI.AllocatedDiscountAmount > 0

             AND ODI.AllocatedDiscountAmount
                 <= ODI.EligibleAmount

             AND OD.DiscountScope <> 'SHIPPING'

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsAllocationValid,

    OD.IsAllocationConsistent
        AS IsParentAllocationConsistent,

    --------------------------------------------------
    -- 18. DISCOUNT LIFECYCLE
    --------------------------------------------------

    OD.DiscountLifecycleStatus,

    OD.IsActiveDiscount,

    OD.WasEverConfirmed,

    OD.IsIncludedInOrderFinancials,

    --------------------------------------------------
    -- 19. RELEASE INFORMATION
    --------------------------------------------------

    OD.ReleaseSource,
    OD.ReleaseReason,
    OD.ReleasedByUserId,

    --------------------------------------------------
    -- 20. AUDIT INFORMATION
    --------------------------------------------------

    OD.AppliedByUserId,

    OD.AppliedAt,
    OD.ConfirmedAt,
    OD.ReleasedAt,

    ODI.CreatedAt AS AllocationCreatedAt

FROM dbo.OrderDiscountItems AS ODI

INNER JOIN dbo.vw_OrderDiscountDetails AS OD

    ON ODI.OrderDiscountId = OD.OrderDiscountId

   AND ODI.OrderId = OD.OrderId

INNER JOIN dbo.OrderItems AS OI

    ON ODI.OrderItemId = OI.OrderItemId

   AND ODI.OrderId = OI.OrderId

INNER JOIN dbo.Products AS P

    ON OI.ProductId = P.ProductId

LEFT JOIN dbo.Categories AS C

    ON P.CategoryId = C.CategoryId

LEFT JOIN dbo.Brands AS B

    ON P.BrandId = B.BrandId

INNER JOIN dbo.Warehouses AS W

    ON OI.WarehouseId = W.WarehouseId;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    OrderDiscountItemId,

    OrderNumber,
    OrderStatus,

    ProductName,
    SKU,

    DiscountCode,
    CouponCode,

    DiscountStatus,
    ReleaseSource,

    EligibleQuantity,
    EligibleAmount,

    AllocatedDiscountAmount,
    NetEligibleAmount,

    EffectiveDiscountPercentage,

    AverageDiscountPerEligibleUnit,

    AllocationSharePercentage,

    ActiveAllocatedDiscountAmount,

    FinancialAllocatedDiscountAmount,

    ItemCampaignDiscountAmount,

    LineTotalAfterCampaign,

    LineGrossProfitAfterCampaign,

    IsAllocationValid,

    IsParentAllocationConsistent

FROM dbo.vw_OrderDiscountItemDetails

ORDER BY OrderDiscountItemId;
GO