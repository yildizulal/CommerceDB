USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Discount Financial Summary
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_DiscountFinancialSummary
AS

WITH DiscountSummary AS
(
    SELECT

        OD.OrderId,

        --------------------------------------------------
        -- 01. DISCOUNT COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.IsActiveDiscount = 1
                THEN 1
            END
        ) AS ActiveDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.DiscountStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedDiscountCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.IsIncludedInOrderFinancials = 1
                THEN 1
            END
        ) AS FinancialDiscountCount,

        --------------------------------------------------
        -- 02. HISTORICAL DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM(OD.TotalDiscountAmount)
            AS HistoricalDiscountAmount,

        SUM(OD.ActiveDiscountAmount)
            AS ActiveDiscountAmount,

        SUM(OD.ConfirmedDiscountAmount)
            AS ConfirmedDiscountAmount,

        SUM(OD.ManuallyRemovedDiscountAmount)
            AS ManuallyRemovedDiscountAmount,

        SUM(OD.CancellationReleasedDiscountAmount)
            AS CancellationReleasedDiscountAmount,

        --------------------------------------------------
        -- 03. FINANCIAL DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.IsIncludedInOrderFinancials = 1

                THEN OD.ProductDiscountAmount

                ELSE 0

            END
        ) AS FinancialProductDiscountAmount,

        SUM
        (
            CASE

                WHEN OD.IsIncludedInOrderFinancials = 1

                THEN OD.ShippingDiscountAmount

                ELSE 0

            END
        ) AS FinancialShippingDiscountAmount,

        SUM(OD.OrderFinancialDiscountAmount)
            AS FinancialCampaignSavings,

        --------------------------------------------------
        -- 04. APPLICATION TYPE SUMMARY
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.ApplicationType = 'AUTOMATIC'

                 AND OD.IsIncludedInOrderFinancials = 1

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS AutomaticDiscountAmount,

        SUM
        (
            CASE

                WHEN OD.ApplicationType = 'COUPON'

                 AND OD.IsIncludedInOrderFinancials = 1

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS CouponDiscountAmount,

        --------------------------------------------------
        -- 05. ALLOCATION VALIDATION
        --------------------------------------------------

        COUNT_BIG
        (
            CASE

                WHEN OD.IsAllocationConsistent = 0

                THEN 1

            END
        ) AS InconsistentAllocationCount

    FROM dbo.vw_OrderDiscountDetails AS OD

    GROUP BY OD.OrderId
),

ItemFinancialSummary AS
(
    SELECT

        OI.OrderId,

        --------------------------------------------------
        -- 06. ORDER ITEM SUMMARY
        --------------------------------------------------

        COUNT_BIG(*) AS OrderItemCount,

        SUM(CAST(OI.Quantity AS BIGINT))
            AS TotalOrderedQuantity,

        SUM(OI.LineSubtotal)
            AS ItemSubtotal,

        SUM(OI.DiscountAmount)
            AS ItemBaseDiscountAmount,

        SUM(OI.CampaignDiscountAmount)
            AS ItemCampaignDiscountAmount,

        SUM(OI.TotalLineDiscountAmount)
            AS ItemTotalDiscountAmount,

        SUM(OI.NetLineAmountAfterCampaign)
            AS ItemNetAmount,

        SUM(OI.TaxAmount)
            AS ItemTaxAmount,

        SUM(OI.LineTotalAfterCampaign)
            AS ItemTotalAmount,

        SUM(OI.LineCost)
            AS ItemCostAmount,

        SUM(OI.LineGrossProfitAfterCampaign)
            AS ItemGrossProfitAmount

    FROM dbo.OrderItems AS OI

    GROUP BY OI.OrderId
),

AllocationSummary AS
(
    SELECT

        ODI.OrderId,

        SUM(ODI.FinancialAllocatedDiscountAmount)
            AS FinancialAllocatedDiscountAmount,

        SUM(ODI.ActiveAllocatedDiscountAmount)
            AS ActiveAllocatedDiscountAmount,

        COUNT_BIG
        (
            CASE

                WHEN ODI.IsAllocationValid = 0

                THEN 1

            END
        ) AS InvalidAllocationCount

    FROM dbo.vw_OrderDiscountItemDetails AS ODI

    GROUP BY ODI.OrderId
),

LineAllocationSummary AS
(
    SELECT

        ODI.OrderId,
        ODI.OrderItemId,

        SUM(ODI.FinancialAllocatedDiscountAmount)
            AS FinancialAllocatedDiscountAmount

    FROM dbo.vw_OrderDiscountItemDetails AS ODI

    GROUP BY

        ODI.OrderId,
        ODI.OrderItemId
),

LineConsistencySummary AS
(
    SELECT

        OI.OrderId,

        COUNT_BIG
        (
            CASE

                WHEN OI.CampaignDiscountAmount
                     <> ISNULL
                     (
                         LA.FinancialAllocatedDiscountAmount,
                         0
                     )

                THEN 1

            END
        ) AS InconsistentOrderItemCount

    FROM dbo.OrderItems AS OI

    LEFT JOIN LineAllocationSummary AS LA

        ON OI.OrderId = LA.OrderId

       AND OI.OrderItemId = LA.OrderItemId

    GROUP BY OI.OrderId
)

SELECT

    --------------------------------------------------
    -- 07. ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.CustomerId,

    O.OrderStatus,
    O.CurrencyCode,

    O.OrderDate,
    O.ConfirmedAt,
    O.CompletedAt,
    O.CancelledAt,
    O.ReturnedAt,

    --------------------------------------------------
    -- 08. ORDER ITEM SUMMARY
    --------------------------------------------------

    ISNULL(I.OrderItemCount, 0)
        AS OrderItemCount,

    ISNULL(I.TotalOrderedQuantity, 0)
        AS TotalOrderedQuantity,

    --------------------------------------------------
    -- 09. ORDER PRODUCT FINANCIALS
    --------------------------------------------------

    O.Subtotal,

    O.BaseProductDiscountAmount,

    O.CampaignDiscountAmount,

    O.DiscountAmount
        AS TotalProductDiscountAmount,

    CAST
    (
        O.Subtotal - O.DiscountAmount

        AS DECIMAL(19,2)

    ) AS NetProductAmount,

    O.TaxAmount,

    --------------------------------------------------
    -- 10. SHIPPING FINANCIALS
    --------------------------------------------------

    O.BaseShippingAmount,

    O.ShippingDiscountAmount,

    O.ShippingAmount,

    --------------------------------------------------
    -- 11. ORDER TOTALS
    --------------------------------------------------

    O.TotalCampaignSavings,

    O.TotalAmount,

    CAST
    (
        CAST(O.DiscountAmount AS DECIMAL(28,2))

        + CAST(O.ShippingDiscountAmount AS DECIMAL(28,2))

        AS DECIMAL(29,2)

    ) AS TotalOrderSavings,

    --------------------------------------------------
    -- 12. DISCOUNT COUNTS
    --------------------------------------------------

    ISNULL(D.TotalDiscountCount, 0)
        AS TotalDiscountCount,

    ISNULL(D.ActiveDiscountCount, 0)
        AS ActiveDiscountCount,

    ISNULL(D.ConfirmedDiscountCount, 0)
        AS ConfirmedDiscountCount,

    ISNULL(D.ReleasedDiscountCount, 0)
        AS ReleasedDiscountCount,

    ISNULL(D.FinancialDiscountCount, 0)
        AS FinancialDiscountCount,

    --------------------------------------------------
    -- 13. HISTORICAL CAMPAIGN FINANCIALS
    --------------------------------------------------

    ISNULL(D.HistoricalDiscountAmount, 0)
        AS HistoricalDiscountAmount,

    ISNULL(D.ActiveDiscountAmount, 0)
        AS ActiveDiscountAmount,

    ISNULL(D.ConfirmedDiscountAmount, 0)
        AS ConfirmedDiscountAmount,

    ISNULL(D.ManuallyRemovedDiscountAmount, 0)
        AS ManuallyRemovedDiscountAmount,

    ISNULL(D.CancellationReleasedDiscountAmount, 0)
        AS CancellationReleasedDiscountAmount,

    --------------------------------------------------
    -- 14. CAMPAIGN FINANCIAL SUMMARY
    --------------------------------------------------

    ISNULL(D.FinancialProductDiscountAmount, 0)
        AS FinancialProductDiscountAmount,

    ISNULL(D.FinancialShippingDiscountAmount, 0)
        AS FinancialShippingDiscountAmount,

    ISNULL(D.FinancialCampaignSavings, 0)
        AS FinancialCampaignSavings,

    ISNULL(D.AutomaticDiscountAmount, 0)
        AS AutomaticDiscountAmount,

    ISNULL(D.CouponDiscountAmount, 0)
        AS CouponDiscountAmount,

    --------------------------------------------------
    -- 15. ITEM FINANCIAL SUMMARY
    --------------------------------------------------

    ISNULL(I.ItemSubtotal, 0)
        AS ItemSubtotal,

    ISNULL(I.ItemBaseDiscountAmount, 0)
        AS ItemBaseDiscountAmount,

    ISNULL(I.ItemCampaignDiscountAmount, 0)
        AS ItemCampaignDiscountAmount,

    ISNULL(I.ItemTotalDiscountAmount, 0)
        AS ItemTotalDiscountAmount,

    ISNULL(I.ItemNetAmount, 0)
        AS ItemNetAmount,

    ISNULL(I.ItemTaxAmount, 0)
        AS ItemTaxAmount,

    ISNULL(I.ItemTotalAmount, 0)
        AS ItemTotalAmount,

    ISNULL(I.ItemCostAmount, 0)
        AS ItemCostAmount,

    ISNULL(I.ItemGrossProfitAmount, 0)
        AS ItemGrossProfitAmount,

    --------------------------------------------------
    -- 16. ALLOCATION SUMMARY
    --------------------------------------------------

    ISNULL(A.FinancialAllocatedDiscountAmount, 0)
        AS FinancialAllocatedDiscountAmount,

    ISNULL(A.ActiveAllocatedDiscountAmount, 0)
        AS ActiveAllocatedDiscountAmount,

    ISNULL(A.InvalidAllocationCount, 0)
        AS InvalidAllocationCount,

    ISNULL(D.InconsistentAllocationCount, 0)
        AS InconsistentAllocationCount,

    ISNULL(L.InconsistentOrderItemCount, 0)
        AS InconsistentOrderItemCount,

    --------------------------------------------------
    -- 17. EFFECTIVE DISCOUNT RATES
    --------------------------------------------------

    CAST
    (
        CAST(O.DiscountAmount AS DECIMAL(28,6))

        / NULLIF(O.Subtotal, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS EffectiveProductDiscountPercentage,

    CAST
    (
        CAST(O.CampaignDiscountAmount AS DECIMAL(28,6))

        / NULLIF
        (
            O.Subtotal - O.BaseProductDiscountAmount,
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS EffectiveCampaignDiscountPercentage,

    CAST
    (
        CAST(O.ShippingDiscountAmount AS DECIMAL(28,6))

        / NULLIF(O.BaseShippingAmount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS EffectiveShippingDiscountPercentage,

    --------------------------------------------------
    -- 18. PRODUCT DISCOUNT CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.CampaignDiscountAmount
                 = ISNULL(D.FinancialProductDiscountAmount, 0)

             AND O.CampaignDiscountAmount
                 = ISNULL(I.ItemCampaignDiscountAmount, 0)

             AND O.CampaignDiscountAmount
                 = ISNULL(A.FinancialAllocatedDiscountAmount, 0)

             AND ISNULL(L.InconsistentOrderItemCount, 0) = 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsProductDiscountConsistent,

    --------------------------------------------------
    -- 19. SHIPPING DISCOUNT CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.ShippingDiscountAmount
                 = ISNULL(D.FinancialShippingDiscountAmount, 0)

             AND O.ShippingAmount
                 = O.BaseShippingAmount
                   - O.ShippingDiscountAmount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsShippingDiscountConsistent,

    --------------------------------------------------
    -- 20. CAMPAIGN SAVINGS CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.TotalCampaignSavings
                 = ISNULL(D.FinancialCampaignSavings, 0)

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsCampaignSavingsConsistent,

    --------------------------------------------------
    -- 21. ORDER FINANCIAL CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.Subtotal
                 = ISNULL(I.ItemSubtotal, 0)

             AND O.BaseProductDiscountAmount
                 = ISNULL(I.ItemBaseDiscountAmount, 0)

             AND O.DiscountAmount
                 = ISNULL(I.ItemTotalDiscountAmount, 0)

             AND O.TaxAmount
                 = ISNULL(I.ItemTaxAmount, 0)

             AND O.TotalAmount
                 = CAST
                   (
                       ISNULL(I.ItemTotalAmount, 0)
                       AS DECIMAL(28,2)
                   )
                   + O.ShippingAmount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsOrderFinancialConsistent,

    --------------------------------------------------
    -- 22. ALLOCATION CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN ISNULL(A.InvalidAllocationCount, 0) = 0

             AND ISNULL(D.InconsistentAllocationCount, 0) = 0

             AND ISNULL(L.InconsistentOrderItemCount, 0) = 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsAllocationConsistent,

    --------------------------------------------------
    -- 23. ORDER DISCOUNT CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN ISNULL(D.TotalDiscountCount, 0) = 0

            THEN 'NO_CAMPAIGN_HISTORY'

        WHEN O.OrderStatus = 'CANCELLED'

         AND ISNULL(D.FinancialDiscountCount, 0) > 0

            THEN 'CANCELLED_WITH_DISCOUNTS'

        WHEN ISNULL(D.ActiveDiscountCount, 0) > 0

            THEN 'ACTIVE_CAMPAIGN_DISCOUNTS'

        ELSE 'RELEASED_DISCOUNTS_ONLY'

    END AS OrderDiscountClassification,

    --------------------------------------------------
    -- 24. AUDIT INFORMATION
    --------------------------------------------------

    O.CreatedAt,
    O.UpdatedAt

FROM dbo.Orders AS O

LEFT JOIN DiscountSummary AS D

    ON O.OrderId = D.OrderId

LEFT JOIN ItemFinancialSummary AS I

    ON O.OrderId = I.OrderId

LEFT JOIN AllocationSummary AS A

    ON O.OrderId = A.OrderId

LEFT JOIN LineConsistencySummary AS L

    ON O.OrderId = L.OrderId;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    OrderId,
    OrderNumber,
    OrderStatus,
    CurrencyCode,

    OrderDiscountClassification,

    Subtotal,

    BaseProductDiscountAmount,
    CampaignDiscountAmount,

    BaseShippingAmount,
    ShippingDiscountAmount,

    TotalCampaignSavings,

    AutomaticDiscountAmount,
    CouponDiscountAmount,

    FinancialAllocatedDiscountAmount,

    TotalAmount,

    IsProductDiscountConsistent,
    IsShippingDiscountConsistent,
    IsCampaignSavingsConsistent,
    IsOrderFinancialConsistent,
    IsAllocationConsistent

FROM dbo.vw_DiscountFinancialSummary

ORDER BY OrderId;
GO