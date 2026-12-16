USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_OrderFinancialSummary
-- MODULE: Order Reporting
-- GRANULARITY: One row per currency
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_OrderFinancialSummary
AS

--------------------------------------------------
-- 01. FINANCIAL AGGREGATION
--------------------------------------------------

WITH FinancialAggregation AS
(
    SELECT

        CurrencyCode,

        --------------------------------------------------
        -- ORDER COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalOrders,

        SUM(CAST(IsActiveOrder AS BIGINT))
            AS ActiveOrders,

        SUM(CAST(IsCompletedOrder AS BIGINT))
            AS CompletedOrders,

        SUM(CAST(IsCancelledOrder AS BIGINT))
            AS CancelledOrders,

        SUM(CAST(IsReturnedOrder AS BIGINT))
            AS ReturnedOrders,

        COUNT(DISTINCT CustomerId)
            AS DistinctCustomers,

        COUNT
        (
            DISTINCT CASE
                WHEN IsCompletedOrder = 1
                    THEN CustomerId
            END
        ) AS PurchasingCustomers,

        --------------------------------------------------
        -- PLACED ORDER FINANCIALS
        --------------------------------------------------

        SUM(Subtotal)
            AS TotalPlacedSubtotal,

        SUM(DiscountAmount)
            AS TotalPlacedDiscountAmount,

        SUM(NetProductRevenue)
            AS TotalPlacedNetProductRevenue,

        SUM(TaxAmount)
            AS TotalPlacedTaxAmount,

        SUM(ShippingAmount)
            AS TotalPlacedShippingAmount,

        SUM(TotalAmount)
            AS TotalPlacedOrderValue,

        SUM(TotalProductCost)
            AS TotalPlacedProductCost,

        SUM(PotentialGrossProfit)
            AS TotalPotentialGrossProfit,

        --------------------------------------------------
        -- ACTIVE ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE WHEN IsActiveOrder = 1
                THEN TotalAmount
                ELSE 0
            END
        ) AS ActiveOrderValue,

        SUM
        (
            CASE WHEN IsActiveOrder = 1
                THEN NetProductRevenue
                ELSE 0
            END
        ) AS ActiveNetProductRevenue,

        SUM
        (
            CASE WHEN IsActiveOrder = 1
                THEN TotalProductCost
                ELSE 0
            END
        ) AS ActiveProductCost,

        SUM
        (
            CASE WHEN IsActiveOrder = 1
                THEN PotentialGrossProfit
                ELSE 0
            END
        ) AS ActivePotentialGrossProfit,

        --------------------------------------------------
        -- COMPLETED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE WHEN IsCompletedOrder = 1
                THEN Subtotal
                ELSE 0
            END
        ) AS CompletedSubtotal,

        SUM
        (
            CASE WHEN IsCompletedOrder = 1
                THEN DiscountAmount
                ELSE 0
            END
        ) AS CompletedDiscountAmount,

        SUM(CompletedNetProductRevenue)
            AS CompletedNetProductRevenue,

        SUM
        (
            CASE WHEN IsCompletedOrder = 1
                THEN TaxAmount
                ELSE 0
            END
        ) AS CompletedTaxAmount,

        SUM
        (
            CASE WHEN IsCompletedOrder = 1
                THEN ShippingAmount
                ELSE 0
            END
        ) AS CompletedShippingAmount,

        SUM(CompletedOrderAmount)
            AS CompletedOrderValue,

        SUM(CompletedProductCost)
            AS CompletedProductCost,

        SUM(CompletedGrossProfit)
            AS CompletedGrossProfit,

        --------------------------------------------------
        -- CANCELLED ORDER FINANCIALS
        --------------------------------------------------

        SUM(CancelledOrderAmount)
            AS CancelledOrderValue,

        SUM
        (
            CASE WHEN IsCancelledOrder = 1
                THEN NetProductRevenue
                ELSE 0
            END
        ) AS CancelledNetProductRevenue,

        SUM
        (
            CASE WHEN IsCancelledOrder = 1
                THEN PotentialGrossProfit
                ELSE 0
            END
        ) AS CancelledPotentialGrossProfit,

        --------------------------------------------------
        -- RETURNED ORDER FINANCIALS
        --------------------------------------------------

        SUM(ReturnedOrderAmount)
            AS ReturnedOrderValue,

        SUM
        (
            CASE WHEN IsReturnedOrder = 1
                THEN NetProductRevenue
                ELSE 0
            END
        ) AS ReturnedNetProductRevenue,

        SUM
        (
            CASE WHEN IsReturnedOrder = 1
                THEN TotalProductCost
                ELSE 0
            END
        ) AS ReturnedProductCost,

        SUM
        (
            CASE WHEN IsReturnedOrder = 1
                THEN PotentialGrossProfit
                ELSE 0
            END
        ) AS ReturnedOriginalGrossProfit,

        --------------------------------------------------
        -- FULFILLED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN OrderStatus IN
                (
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED'
                )
                THEN TotalAmount
                ELSE 0
            END
        ) AS FulfilledOrderValue,

        SUM
        (
            CASE
                WHEN OrderStatus IN
                (
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED'
                )
                THEN NetProductRevenue
                ELSE 0
            END
        ) AS FulfilledNetProductRevenue,

        SUM
        (
            CASE
                WHEN OrderStatus IN
                (
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED'
                )
                THEN TotalProductCost
                ELSE 0
            END
        ) AS FulfilledProductCost,

        SUM
        (
            CASE
                WHEN OrderStatus IN
                (
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED'
                )
                THEN PotentialGrossProfit
                ELSE 0
            END
        ) AS FulfilledGrossProfit,

        --------------------------------------------------
        -- QUANTITY STATISTICS
        --------------------------------------------------

        SUM(TotalOrderedQuantity)
            AS TotalOrderedQuantity,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM(TotalReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(NetShippedQuantity)
            AS NetShippedQuantity,

        SUM
        (
            CASE WHEN IsCompletedOrder = 1
                THEN NetShippedQuantity
                ELSE 0
            END
        ) AS CompletedSalesQuantity,

        --------------------------------------------------
        -- DISCOUNT STATISTICS
        --------------------------------------------------

        SUM
        (
            CASE WHEN DiscountAmount > 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DiscountedOrders,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                 AND DiscountAmount > 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CompletedDiscountedOrders,

        --------------------------------------------------
        -- PROFITABILITY STATISTICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                 AND PotentialGrossProfit > 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ProfitableCompletedOrders,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                 AND PotentialGrossProfit < 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS UnprofitableCompletedOrders,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                 AND PotentialGrossProfit = 0
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS BreakEvenCompletedOrders,

        --------------------------------------------------
        -- MINIMUM AND MAXIMUM VALUES
        --------------------------------------------------

        MIN(TotalAmount)
            AS MinimumPlacedOrderValue,

        MAX(TotalAmount)
            AS MaximumPlacedOrderValue,

        MIN
        (
            CASE WHEN IsCompletedOrder = 1
                THEN TotalAmount
            END
        ) AS MinimumCompletedOrderValue,

        MAX
        (
            CASE WHEN IsCompletedOrder = 1
                THEN TotalAmount
            END
        ) AS MaximumCompletedOrderValue,

        --------------------------------------------------
        -- REPORTING DATES
        --------------------------------------------------

        MIN(OrderDate)
            AS FirstOrderDate,

        MAX(OrderDate)
            AS LastOrderDate,

        MIN
        (
            CASE WHEN IsCompletedOrder = 1
                THEN CompletedAt
            END
        ) AS FirstCompletedOrderDate,

        MAX
        (
            CASE WHEN IsCompletedOrder = 1
                THEN CompletedAt
            END
        ) AS LastCompletedOrderDate,

        --------------------------------------------------
        -- DATA CONSISTENCY
        --------------------------------------------------

        SUM
        (
            CASE WHEN IsFinanciallyConsistent = 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS FinanciallyInconsistentOrders

                ,

        --------------------------------------------------
        -- CAMPAIGN FINANCIAL AGGREGATION
        --------------------------------------------------

        SUM(BaseProductDiscountAmount)
            AS TotalPlacedBaseProductDiscountAmount,

        SUM(CampaignDiscountAmount)
            AS TotalPlacedCampaignDiscountAmount,

        SUM(BaseShippingAmount)
            AS TotalPlacedBaseShippingAmount,

        SUM(ShippingDiscountAmount)
            AS TotalPlacedShippingDiscountAmount,

        SUM(TotalCampaignSavings)
            AS TotalPlacedCampaignSavings,

        SUM(TotalOrderSavings)
            AS TotalPlacedOrderSavings,

        SUM(NetProductRevenueBeforeCampaign)
            AS TotalPlacedNetRevenueBeforeCampaign,

        SUM(PotentialGrossProfitBeforeCampaign)
            AS TotalPotentialGrossProfitBeforeCampaign,

        SUM(CampaignGrossProfitReduction)
            AS TotalCampaignGrossProfitReduction,

        --------------------------------------------------
        -- CAMPAIGN ORDER COUNTS
        --------------------------------------------------

        SUM(CAST(HasCampaignSavings AS BIGINT))
            AS CampaignDiscountedOrders,

        SUM(CAST(HasShippingDiscount AS BIGINT))
            AS ShippingDiscountedOrders,

        SUM(CAST(HasCampaignInducedLoss AS BIGINT))
            AS CampaignInducedLossOrders,

        --------------------------------------------------
        -- COMPLETED CAMPAIGN FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN BaseProductDiscountAmount
                ELSE 0
            END
        ) AS CompletedBaseProductDiscountAmount,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN CampaignDiscountAmount
                ELSE 0
            END
        ) AS CompletedCampaignDiscountAmount,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN BaseShippingAmount
                ELSE 0
            END
        ) AS CompletedBaseShippingAmount,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN ShippingDiscountAmount
                ELSE 0
            END
        ) AS CompletedShippingDiscountAmount,

        SUM(CompletedCampaignSavings)
            AS CompletedCampaignSavings,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN TotalOrderSavings
                ELSE 0
            END
        ) AS CompletedTotalOrderSavings,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN PotentialGrossProfitBeforeCampaign
                ELSE 0
            END
        ) AS CompletedGrossProfitBeforeCampaign,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                THEN CampaignGrossProfitReduction
                ELSE 0
            END
        ) AS CompletedCampaignGrossProfitReduction,

        SUM
        (
            CASE
                WHEN IsCompletedOrder = 1
                 AND HasCampaignSavings = 1
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CompletedCampaignDiscountedOrders,

        --------------------------------------------------
        -- CANCELLED CAMPAIGN FINANCIALS
        --------------------------------------------------

        SUM(CancelledCampaignSavings)
            AS CancelledCampaignSavings,

        --------------------------------------------------
        -- NON-CANCELLED CAMPAIGN FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsCancelledOrder = 0
                THEN TotalCampaignSavings
                ELSE 0
            END
        ) AS NonCancelledCampaignSavings,

        --------------------------------------------------
        -- EXTENDED ORDER STATUS COUNTS
        --------------------------------------------------

        SUM(CAST(IsPartiallyReturnedOrder AS BIGINT))
            AS PartiallyReturnedOrders,

        SUM(CAST(IsDeliveryFailedOrder AS BIGINT))
            AS DeliveryFailedOrders,

        --------------------------------------------------
        -- EXTENDED ORDER STATUS FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsPartiallyReturnedOrder = 1
                THEN TotalAmount
                ELSE 0
            END
        ) AS PartiallyReturnedOrderValue,

        SUM
        (
            CASE
                WHEN IsDeliveryFailedOrder = 1
                THEN TotalAmount
                ELSE 0
            END
        ) AS DeliveryFailedOrderValue,

        --------------------------------------------------
        -- RETURN ESTIMATES
        --------------------------------------------------

        SUM(EstimatedReturnedProductAmount)
            AS TotalEstimatedReturnedProductAmount

    FROM dbo.vw_OrderOverview

    GROUP BY CurrencyCode
)

--------------------------------------------------
-- 02. FINAL FINANCIAL SUMMARY
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- BASE FINANCIAL METRICS
    --------------------------------------------------

    FA.*,

    --------------------------------------------------
    -- AVERAGE ORDER VALUES
    --------------------------------------------------

    CAST
    (
        FA.TotalPlacedOrderValue
        / NULLIF(FA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS AveragePlacedOrderValue,

    CAST
    (
        FA.CompletedOrderValue
        / NULLIF(FA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageCompletedOrderValue,

    --------------------------------------------------
    -- REVENUE PER CUSTOMER
    --------------------------------------------------

    CAST
    (
        FA.CompletedNetProductRevenue
        / NULLIF(FA.PurchasingCustomers, 0)

        AS DECIMAL(19,2)

    ) AS AverageNetRevenuePerPurchasingCustomer,

    --------------------------------------------------
    -- REVENUE PER UNIT
    --------------------------------------------------

    CAST
    (
        FA.CompletedNetProductRevenue
        / NULLIF(FA.CompletedSalesQuantity, 0)

        AS DECIMAL(19,2)

    ) AS AverageCompletedRevenuePerUnit,

    --------------------------------------------------
    -- DISCOUNT RATIOS
    --------------------------------------------------

    CAST
    (
        FA.TotalPlacedDiscountAmount * 100.0

        / NULLIF(FA.TotalPlacedSubtotal, 0)

        AS DECIMAL(19,2)

    ) AS OverallDiscountRate,

    CAST
    (
        FA.CompletedDiscountAmount * 100.0

        / NULLIF(FA.CompletedSubtotal, 0)

        AS DECIMAL(19,2)

    ) AS CompletedDiscountRate,

    CAST
    (
        FA.DiscountedOrders * 100.0

        / NULLIF(FA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS DiscountedOrderRate,

    --------------------------------------------------
    -- GROSS PROFIT MARGINS
    --------------------------------------------------

    CAST
    (
        FA.TotalPotentialGrossProfit * 100.0

        / NULLIF(FA.TotalPlacedNetProductRevenue, 0)

        AS DECIMAL(19,2)

    ) AS PotentialGrossProfitMargin,

    CAST
    (
        FA.CompletedGrossProfit * 100.0

        / NULLIF(FA.CompletedNetProductRevenue, 0)

        AS DECIMAL(19,2)

    ) AS CompletedGrossProfitMargin,

    CAST
    (
        FA.FulfilledGrossProfit * 100.0

        / NULLIF(FA.FulfilledNetProductRevenue, 0)

        AS DECIMAL(19,2)

    ) AS FulfilledGrossProfitMargin,

    --------------------------------------------------
    -- COST RATIOS
    --------------------------------------------------

    CAST
    (
        FA.CompletedProductCost * 100.0

        / NULLIF(FA.CompletedNetProductRevenue, 0)

        AS DECIMAL(19,2)

    ) AS CompletedCostOfGoodsRatio,

    --------------------------------------------------
    -- MARKUP PERCENTAGE
    --------------------------------------------------

    CAST
    (
        FA.CompletedGrossProfit * 100.0

        / NULLIF(FA.CompletedProductCost, 0)

        AS DECIMAL(19,2)

    ) AS CompletedMarkupPercentage,

    --------------------------------------------------
    -- AVERAGE PROFITABILITY
    --------------------------------------------------

    CAST
    (
        FA.CompletedGrossProfit
        / NULLIF(FA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageGrossProfitPerCompletedOrder,

    CAST
    (
        FA.CompletedGrossProfit
        / NULLIF(FA.CompletedSalesQuantity, 0)

        AS DECIMAL(19,2)

    ) AS AverageGrossProfitPerSoldUnit,

    --------------------------------------------------
    -- ORDER VALUE DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        FA.ActiveOrderValue * 100.0

        / NULLIF(FA.TotalPlacedOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS ActiveOrderValuePercentage,

    CAST
    (
        FA.CompletedOrderValue * 100.0

        / NULLIF(FA.TotalPlacedOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS CompletedOrderValuePercentage,

    CAST
    (
        FA.CancelledOrderValue * 100.0

        / NULLIF(FA.TotalPlacedOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS CancelledOrderValuePercentage,

    CAST
    (
        FA.ReturnedOrderValue * 100.0

        / NULLIF(FA.TotalPlacedOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS ReturnedOrderValuePercentage,

    --------------------------------------------------
    -- CANCELLED AND RETURNED VALUE
    --------------------------------------------------

    CAST(FA.CancelledOrderValue AS DECIMAL(28,2))
    + CAST(FA.ReturnedOrderValue AS DECIMAL(28,2))
        AS CancelledAndReturnedOrderValue,

    --------------------------------------------------
    -- PROFITABILITY SUCCESS RATE
    --------------------------------------------------

    CAST
    (
        FA.ProfitableCompletedOrders * 100.0

        / NULLIF(FA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS ProfitableCompletedOrderRate,

    --------------------------------------------------
    -- FINANCIAL CONSISTENCY FLAG
    --------------------------------------------------

        CAST
    (
        CASE

            WHEN FA.FinanciallyInconsistentOrders = 0

             --------------------------------------------------
             -- ORDER STATUS FINANCIAL RECONCILIATION
             --------------------------------------------------

             AND FA.TotalPlacedOrderValue =

                 CAST(FA.ActiveOrderValue AS DECIMAL(28,2))

                 + CAST(FA.CompletedOrderValue AS DECIMAL(28,2))

                 + CAST(FA.CancelledOrderValue AS DECIMAL(28,2))

                 + CAST(FA.ReturnedOrderValue AS DECIMAL(28,2))

                 + CAST(FA.PartiallyReturnedOrderValue AS DECIMAL(28,2))

                 + CAST(FA.DeliveryFailedOrderValue AS DECIMAL(28,2))

             --------------------------------------------------
             -- ORDER COUNT RECONCILIATION
             --------------------------------------------------

             AND FA.TotalOrders =

                 FA.ActiveOrders
                 + FA.CompletedOrders
                 + FA.CancelledOrders
                 + FA.ReturnedOrders
                 + FA.PartiallyReturnedOrders
                 + FA.DeliveryFailedOrders

             --------------------------------------------------
             -- PRODUCT DISCOUNT RECONCILIATION
             --------------------------------------------------

             AND FA.TotalPlacedDiscountAmount =

                 CAST
                 (
                     FA.TotalPlacedBaseProductDiscountAmount
                     AS DECIMAL(28,2)
                 )

                 + CAST
                 (
                     FA.TotalPlacedCampaignDiscountAmount
                     AS DECIMAL(28,2)
                 )

             --------------------------------------------------
             -- SHIPPING DISCOUNT RECONCILIATION
             --------------------------------------------------

             AND FA.TotalPlacedShippingAmount =

                 CAST
                 (
                     FA.TotalPlacedBaseShippingAmount
                     AS DECIMAL(28,2)
                 )

                 - CAST
                 (
                     FA.TotalPlacedShippingDiscountAmount
                     AS DECIMAL(28,2)
                 )

             --------------------------------------------------
             -- CAMPAIGN SAVINGS RECONCILIATION
             --------------------------------------------------

             AND FA.TotalPlacedCampaignSavings =

                 CAST
                 (
                     FA.TotalPlacedCampaignDiscountAmount
                     AS DECIMAL(28,2)
                 )

                 + CAST
                 (
                     FA.TotalPlacedShippingDiscountAmount
                     AS DECIMAL(28,2)
                 )

             --------------------------------------------------
             -- COMPLETED GROSS PROFIT RECONCILIATION
             --------------------------------------------------

             AND FA.CompletedGrossProfit =

                 CAST
                 (
                     FA.CompletedNetProductRevenue
                     AS DECIMAL(28,2)
                 )

                 - CAST
                 (
                     FA.CompletedProductCost
                     AS DECIMAL(28,2)
                 )

             --------------------------------------------------
             -- CAMPAIGN PROFIT IMPACT RECONCILIATION
             --------------------------------------------------

             AND FA.TotalCampaignGrossProfitReduction =

                 FA.TotalPlacedCampaignDiscountAmount

             AND FA.CompletedCampaignGrossProfitReduction =

                 FA.CompletedCampaignDiscountAmount

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsFinanciallyConsistent

        ,

    --------------------------------------------------
    -- CAMPAIGN PERFORMANCE RATIOS
    --------------------------------------------------

    CAST
    (
        CAST
        (
            FA.CampaignDiscountedOrders
            AS DECIMAL(28,6)
        )

        / NULLIF(FA.TotalOrders, 0)

        * 100

        AS DECIMAL(19,2)

    ) AS CampaignDiscountedOrderRate,

    CAST
    (
        CAST
        (
            FA.CompletedCampaignDiscountedOrders
            AS DECIMAL(28,6)
        )

        / NULLIF(FA.CompletedOrders, 0)

        * 100

        AS DECIMAL(19,2)

    ) AS CompletedCampaignDiscountedOrderRate,

    --------------------------------------------------
    -- EFFECTIVE CAMPAIGN DISCOUNT RATE
    --------------------------------------------------

    CAST
    (
        CAST
        (
            FA.TotalPlacedCampaignDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                FA.TotalPlacedNetRevenueBeforeCampaign
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS EffectiveCampaignDiscountRate,

    --------------------------------------------------
    -- SHIPPING DISCOUNT RATE
    --------------------------------------------------

    CAST
    (
        CAST
        (
            FA.TotalPlacedShippingDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                FA.TotalPlacedBaseShippingAmount
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS OverallShippingDiscountRate,

    --------------------------------------------------
    -- CAMPAIGN PROFIT REDUCTION RATE
    --------------------------------------------------

    CASE

        WHEN FA.CompletedGrossProfitBeforeCampaign > 0

        THEN CAST
        (
            CAST
            (
                FA.CompletedCampaignGrossProfitReduction
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST
                (
                    FA.CompletedGrossProfitBeforeCampaign
                    AS DECIMAL(28,2)
                ),
                0
            )

            * 100

            AS DECIMAL(19,2)
        )

        ELSE NULL

    END AS CompletedCampaignProfitReductionRate,

    --------------------------------------------------
    -- EXTENDED ORDER VALUE DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        CAST
        (
            FA.PartiallyReturnedOrderValue
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST(FA.TotalPlacedOrderValue AS DECIMAL(28,2)),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS PartiallyReturnedOrderValuePercentage,

    CAST
    (
        CAST
        (
            FA.DeliveryFailedOrderValue
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST(FA.TotalPlacedOrderValue AS DECIMAL(28,2)),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS DeliveryFailedOrderValuePercentage

FROM FinancialAggregation AS FA;

GO

--------------------------------------------------
-- FINANCIAL INTEGRATION VERIFICATION
--------------------------------------------------

SELECT

    CurrencyCode,

    TotalOrders,

    ActiveOrders,
    CompletedOrders,
    CancelledOrders,
    ReturnedOrders,
    PartiallyReturnedOrders,
    DeliveryFailedOrders,

    TotalPlacedSubtotal,

    TotalPlacedBaseProductDiscountAmount,
    TotalPlacedCampaignDiscountAmount,
    TotalPlacedDiscountAmount,

    TotalPlacedBaseShippingAmount,
    TotalPlacedShippingDiscountAmount,
    TotalPlacedShippingAmount,

    TotalPlacedCampaignSavings,
    TotalPlacedOrderSavings,

    TotalPlacedNetProductRevenue,

    TotalPotentialGrossProfitBeforeCampaign,
    TotalPotentialGrossProfit,
    TotalCampaignGrossProfitReduction,

    CompletedGrossProfitBeforeCampaign,
    CompletedGrossProfit,
    CompletedCampaignGrossProfitReduction,

    CampaignDiscountedOrders,
    CampaignDiscountedOrderRate,

    FinanciallyInconsistentOrders,

    IsFinanciallyConsistent,

    CASE
        WHEN IsFinanciallyConsistent = 1
            THEN 'PASSED'
        ELSE 'FAILED'
    END AS FinancialIntegrationStatus

FROM dbo.vw_OrderFinancialSummary

ORDER BY CurrencyCode;

GO