USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_CustomerOrderSummary
-- MODULE: Order Reporting
-- GRANULARITY: One row per customer and currency
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_CustomerOrderSummary
AS

--------------------------------------------------
-- 01. CUSTOMER ORDER AGGREGATION
--------------------------------------------------

WITH CustomerOrderAggregation AS
(
    SELECT

        CustomerId,

        CurrencyCode,

        COUNT_BIG(*) AS TotalOrders,

        --------------------------------------------------
        -- ORDER STATUS COUNTS
        --------------------------------------------------

        SUM(CAST(IsActiveOrder AS BIGINT))
            AS ActiveOrders,

        SUM(CAST(IsCompletedOrder AS BIGINT))
            AS CompletedOrders,

        SUM(CAST(IsCancelledOrder AS BIGINT))
            AS CancelledOrders,

        SUM(CAST(IsReturnedOrder AS BIGINT))
            AS ReturnedOrders,

        SUM
        (
            CASE WHEN OrderStatus = 'PENDING'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PendingOrders,

        SUM
        (
            CASE WHEN OrderStatus = 'CONFIRMED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ConfirmedOrders,

        SUM
        (
            CASE WHEN OrderStatus = 'PROCESSING'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ProcessingOrders,

        SUM
        (
            CASE WHEN OrderStatus = 'SHIPPED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShippedOrders,

        SUM
        (
            CASE WHEN OrderStatus = 'DELIVERED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DeliveredOrders,

        SUM
        (
            CASE WHEN DeliveredAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyDeliveredOrders,

        --------------------------------------------------
        -- PRODUCT QUANTITIES
        --------------------------------------------------

        SUM(TotalOrderItems)
            AS TotalOrderItems,

        SUM(TotalOrderedQuantity)
            AS TotalOrderedQuantity,

        SUM(TotalReservedQuantity)
            AS TotalReservedQuantity,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM(TotalReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(NetShippedQuantity)
            AS NetShippedQuantity,

        SUM
        (
            CASE WHEN OrderStatus = 'COMPLETED'
                THEN NetShippedQuantity
                ELSE 0
            END
        ) AS CompletedPurchaseQuantity,

        --------------------------------------------------
        -- FINANCIAL AGGREGATION
        --------------------------------------------------

        SUM(Subtotal)
            AS TotalPlacedSubtotal,

        SUM(DiscountAmount)
            AS TotalPlacedDiscountAmount,

        SUM(TaxAmount)
            AS TotalPlacedTaxAmount,

        SUM(ShippingAmount)
            AS TotalPlacedShippingAmount,

        SUM(TotalAmount)
            AS TotalPlacedOrderValue,

        SUM
        (
            CASE WHEN IsActiveOrder = 1
                THEN TotalAmount
                ELSE 0
            END
        ) AS ActiveOrderValue,

        SUM(CompletedOrderAmount)
            AS CompletedOrderValue,

        SUM(CompletedNetProductRevenue)
            AS CompletedNetProductRevenue,

        SUM(CompletedProductCost)
            AS CompletedProductCost,

        SUM(CompletedGrossProfit)
            AS CompletedGrossProfit,

        SUM(CancelledOrderAmount)
            AS CancelledOrderValue,

        SUM(ReturnedOrderAmount)
            AS ReturnedOrderValue,

        --------------------------------------------------
        -- ORDER VALUE ANALYSIS
        --------------------------------------------------

        MIN
        (
            CASE WHEN OrderStatus = 'COMPLETED'
                THEN TotalAmount
            END
        ) AS MinimumCompletedOrderValue,

        MAX
        (
            CASE WHEN OrderStatus = 'COMPLETED'
                THEN TotalAmount
            END
        ) AS MaximumCompletedOrderValue,

        --------------------------------------------------
        -- CUSTOMER PURCHASE HISTORY
        --------------------------------------------------

        MIN(OrderDate)
            AS FirstOrderDate,

        MAX(OrderDate)
            AS LastOrderDate,

        MIN
        (
            CASE WHEN OrderStatus = 'COMPLETED'
                THEN CompletedAt
            END
        ) AS FirstCompletedOrderDate,

        MAX
        (
            CASE WHEN OrderStatus = 'COMPLETED'
                THEN CompletedAt
            END
        ) AS LastCompletedOrderDate,

        MAX(CancelledAt)
            AS LastCancellationDate,

        MAX(ReturnedAt)
            AS LastReturnDate

                ,

        --------------------------------------------------
        -- EXTENDED ORDER STATUS STATISTICS
        --------------------------------------------------

        SUM(CAST(IsPartiallyReturnedOrder AS BIGINT))
            AS PartiallyReturnedOrders,

        SUM(CAST(IsDeliveryFailedOrder AS BIGINT))
            AS DeliveryFailedOrders,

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

        SUM(NetProductRevenue)
            AS TotalPlacedNetProductRevenue,

        --------------------------------------------------
        -- CUSTOMER CAMPAIGN PROFITABILITY
        --------------------------------------------------

        SUM(PotentialGrossProfitBeforeCampaign)
            AS TotalPotentialGrossProfitBeforeCampaign,

        SUM(PotentialGrossProfit)
            AS TotalPotentialGrossProfit,

        SUM(CampaignGrossProfitReduction)
            AS TotalCampaignGrossProfitReduction,

        --------------------------------------------------
        -- CAMPAIGN ORDER STATISTICS
        --------------------------------------------------

        SUM(CAST(HasCampaignSavings AS BIGINT))
            AS CampaignDiscountedOrders,

        SUM(CAST(HasShippingDiscount AS BIGINT))
            AS ShippingDiscountedOrders,

        SUM(CAST(HasCampaignInducedLoss AS BIGINT))
            AS CampaignInducedLossOrders,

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

        --------------------------------------------------
        -- CAMPAIGN LIFECYCLE FINANCIALS
        --------------------------------------------------

        SUM(CancelledCampaignSavings)
            AS CancelledCampaignSavings,

        SUM
        (
            CASE
                WHEN IsCancelledOrder = 0
                THEN TotalCampaignSavings
                ELSE 0
            END
        ) AS NonCancelledCampaignSavings,

        --------------------------------------------------
        -- RETURN FINANCIAL ESTIMATES
        --------------------------------------------------

        SUM(EstimatedReturnedProductAmount)
            AS TotalEstimatedReturnedProductAmount,

        --------------------------------------------------
        -- FINANCIAL CONSISTENCY
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsFinanciallyConsistent = 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS FinanciallyInconsistentOrders

    FROM dbo.vw_OrderOverview

    GROUP BY
        CustomerId,
        CurrencyCode
),

--------------------------------------------------
-- 02. CUSTOMER PRODUCT SUMMARY
--------------------------------------------------

CustomerProductSummary AS
(
    SELECT

        CustomerId,

        CurrencyCode,

        COUNT(DISTINCT ProductId)
            AS DistinctOrderedProducts,

        COUNT
        (
            DISTINCT CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN ProductId
            END
        ) AS DistinctPurchasedProducts,

        COUNT(DISTINCT WarehouseId)
            AS UsedWarehouseCount

    FROM dbo.vw_OrderItemDetails

    GROUP BY
        CustomerId,
        CurrencyCode
)

--------------------------------------------------
-- 03. CUSTOMER ORDER SUMMARY
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    U.UserId,

    U.Email AS CustomerEmail,

    C.Phone AS CustomerPhone,

    C.LoyaltyPoints,

    U.IsActive AS IsCustomerActive,

    C.CreatedAt AS CustomerCreatedAt,

    COA.CurrencyCode,

    --------------------------------------------------
    -- ORDER STATISTICS
    --------------------------------------------------

    COALESCE(COA.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(COA.ActiveOrders, 0)
        AS ActiveOrders,

    COALESCE(COA.CompletedOrders, 0)
        AS CompletedOrders,

    COALESCE(COA.CancelledOrders, 0)
        AS CancelledOrders,

    COALESCE(COA.ReturnedOrders, 0)
        AS ReturnedOrders,

    COALESCE(COA.PendingOrders, 0)
        AS PendingOrders,

    COALESCE(COA.ConfirmedOrders, 0)
        AS ConfirmedOrders,

    COALESCE(COA.ProcessingOrders, 0)
        AS ProcessingOrders,

    COALESCE(COA.ShippedOrders, 0)
        AS ShippedOrders,

    COALESCE(COA.DeliveredOrders, 0)
        AS DeliveredOrders,

    COALESCE(COA.HistoricallyDeliveredOrders, 0)
        AS HistoricallyDeliveredOrders,

    --------------------------------------------------
    -- PRODUCT STATISTICS
    --------------------------------------------------

    COALESCE(COA.TotalOrderItems, 0)
        AS TotalOrderItems,

    COALESCE(COA.TotalOrderedQuantity, 0)
        AS TotalOrderedQuantity,

    COALESCE(COA.TotalReservedQuantity, 0)
        AS TotalReservedQuantity,

    COALESCE(COA.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(COA.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(COA.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(COA.CompletedPurchaseQuantity, 0)
        AS CompletedPurchaseQuantity,

    COALESCE(CPS.DistinctOrderedProducts, 0)
        AS DistinctOrderedProducts,

    COALESCE(CPS.DistinctPurchasedProducts, 0)
        AS DistinctPurchasedProducts,

    COALESCE(CPS.UsedWarehouseCount, 0)
        AS UsedWarehouseCount,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    COALESCE(COA.TotalPlacedSubtotal, 0)
        AS TotalPlacedSubtotal,

    COALESCE(COA.TotalPlacedDiscountAmount, 0)
        AS TotalPlacedDiscountAmount,

    COALESCE(COA.TotalPlacedTaxAmount, 0)
        AS TotalPlacedTaxAmount,

    COALESCE(COA.TotalPlacedShippingAmount, 0)
        AS TotalPlacedShippingAmount,

    COALESCE(COA.TotalPlacedOrderValue, 0)
        AS TotalPlacedOrderValue,

    COALESCE(COA.ActiveOrderValue, 0)
        AS ActiveOrderValue,

    COALESCE(COA.CompletedOrderValue, 0)
        AS CompletedOrderValue,

    COALESCE(COA.CompletedNetProductRevenue, 0)
        AS CompletedNetProductRevenue,

    COALESCE(COA.CompletedProductCost, 0)
        AS CompletedProductCost,

    COALESCE(COA.CompletedGrossProfit, 0)
        AS CompletedGrossProfit,

    COALESCE(COA.CancelledOrderValue, 0)
        AS CancelledOrderValue,

    COALESCE(COA.ReturnedOrderValue, 0)
        AS ReturnedOrderValue,

    --------------------------------------------------
    -- HISTORICAL CUSTOMER LIFETIME VALUE
    --------------------------------------------------

    COALESCE(COA.CompletedOrderValue, 0)
        AS HistoricalCustomerLifetimeValue,

    --------------------------------------------------
    -- AVERAGE ORDER VALUE
    --------------------------------------------------

    CAST
    (
        COA.TotalPlacedOrderValue
        / NULLIF(COA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS AveragePlacedOrderValue,

    CAST
    (
        COA.CompletedOrderValue
        / NULLIF(COA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageCompletedOrderValue,

    COA.MinimumCompletedOrderValue,

    COA.MaximumCompletedOrderValue,

    --------------------------------------------------
    -- CUSTOMER PROFITABILITY
    --------------------------------------------------

    CAST
    (
        COA.CompletedGrossProfit * 100.0

        / NULLIF(COA.CompletedNetProductRevenue, 0)

        AS DECIMAL(19,2)

    ) AS CompletedGrossProfitMargin,

    CAST
    (
        COA.CompletedGrossProfit
        / NULLIF(COA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageGrossProfitPerCompletedOrder,

    --------------------------------------------------
    -- ORDER SUCCESS RATE
    --------------------------------------------------

    CAST
    (
        COA.CompletedOrders * 100.0

        / NULLIF(COA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS OrderCompletionRate,

    --------------------------------------------------
    -- CANCELLATION RATE
    --------------------------------------------------

    CAST
    (
        COA.CancelledOrders * 100.0

        / NULLIF(COA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CancellationRate,

    --------------------------------------------------
    -- RETURN RATE
    --------------------------------------------------

    CAST
    (
        COA.ReturnedOrders * 100.0

        / NULLIF(COA.HistoricallyDeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS OrderReturnRate,

    CAST
    (
        COA.TotalReturnedQuantity * 100.0

        / NULLIF(COA.TotalShippedQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ProductReturnRate,

    --------------------------------------------------
    -- CUSTOMER PURCHASE HISTORY
    --------------------------------------------------

    COA.FirstOrderDate,

    COA.LastOrderDate,

    COA.FirstCompletedOrderDate,

    COA.LastCompletedOrderDate,

    COA.LastCancellationDate,

    COA.LastReturnDate,

    --------------------------------------------------
    -- RECENCY ANALYSIS
    --------------------------------------------------

    DATEDIFF
    (
        DAY,
        C.CreatedAt,
        SYSUTCDATETIME()

    ) AS CustomerAgeDays,

    DATEDIFF
    (
        DAY,
        COA.LastOrderDate,
        SYSUTCDATETIME()

    ) AS DaysSinceLastOrder,

    DATEDIFF
    (
        DAY,
        COA.LastCompletedOrderDate,
        SYSUTCDATETIME()

    ) AS DaysSinceLastCompletedOrder,

    DATEDIFF
    (
        DAY,
        COA.FirstOrderDate,
        COA.LastOrderDate

    ) AS CustomerOrderHistoryDays,

    --------------------------------------------------
    -- CUSTOMER FREQUENCY SEGMENTATION
    --------------------------------------------------

    CASE

        WHEN COALESCE(COA.TotalOrders, 0) = 0
            THEN 'NO_ORDERS'

        WHEN COALESCE(COA.CompletedOrders, 0) = 0
            THEN 'NO_COMPLETED_PURCHASE'

        WHEN COA.CompletedOrders = 1
            THEN 'FIRST_TIME_BUYER'

        WHEN COA.CompletedOrders BETWEEN 2 AND 4
            THEN 'REPEAT_CUSTOMER'

        WHEN COA.CompletedOrders BETWEEN 5 AND 9
            THEN 'FREQUENT_CUSTOMER'

        WHEN COA.CompletedOrders >= 10
            THEN 'LOYAL_CUSTOMER'

        ELSE 'UNKNOWN'

    END AS CustomerFrequencySegment,

    --------------------------------------------------
    -- CUSTOMER RECENCY SEGMENTATION
    --------------------------------------------------

    CASE

        WHEN U.IsActive = 0
            THEN 'INACTIVE_ACCOUNT'

        WHEN COA.LastOrderDate IS NULL
            THEN 'NEVER_ORDERED'

        WHEN DATEDIFF
        (
            DAY,
            COA.LastOrderDate,
            SYSUTCDATETIME()
        ) <= 30
            THEN 'RECENTLY_ACTIVE'

        WHEN DATEDIFF
        (
            DAY,
            COA.LastOrderDate,
            SYSUTCDATETIME()
        ) <= 90
            THEN 'WARM'

        WHEN DATEDIFF
        (
            DAY,
            COA.LastOrderDate,
            SYSUTCDATETIME()
        ) <= 180
            THEN 'AT_RISK'

        ELSE 'DORMANT'

    END AS CustomerRecencySegment,

    --------------------------------------------------
    -- CUSTOMER FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN COALESCE(COA.TotalOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasOrders,

    CAST
    (
        CASE
            WHEN COALESCE(COA.CompletedOrders, 0) >= 2
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsRepeatCustomer,

    CAST
    (
        CASE
            WHEN COALESCE(COA.ActiveOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasActiveOrders,

    CAST
    (
        CASE
            WHEN COALESCE(COA.CancelledOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCancellationHistory,

        CAST
    (
        CASE

            WHEN COALESCE(COA.ReturnedOrders, 0) > 0

              OR COALESCE(COA.PartiallyReturnedOrders, 0) > 0

              OR COALESCE(COA.TotalReturnedQuantity, 0) > 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasReturnHistory,

    CAST
    (
        CASE
            WHEN COALESCE(COA.CompletedGrossProfit, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsProfitableCustomer

    ,

    --------------------------------------------------
    -- 04. EXTENDED ORDER STATUS INFORMATION
    --------------------------------------------------

    COALESCE(COA.PartiallyReturnedOrders, 0)
        AS PartiallyReturnedOrders,

    COALESCE(COA.DeliveryFailedOrders, 0)
        AS DeliveryFailedOrders,

    COALESCE(COA.PartiallyReturnedOrderValue, 0)
        AS PartiallyReturnedOrderValue,

    COALESCE(COA.DeliveryFailedOrderValue, 0)
        AS DeliveryFailedOrderValue,

    --------------------------------------------------
    -- 05. CUSTOMER CAMPAIGN FINANCIALS
    --------------------------------------------------

    COALESCE(COA.TotalPlacedBaseProductDiscountAmount, 0)
        AS TotalPlacedBaseProductDiscountAmount,

    COALESCE(COA.TotalPlacedCampaignDiscountAmount, 0)
        AS TotalPlacedCampaignDiscountAmount,

    COALESCE(COA.TotalPlacedBaseShippingAmount, 0)
        AS TotalPlacedBaseShippingAmount,

    COALESCE(COA.TotalPlacedShippingDiscountAmount, 0)
        AS TotalPlacedShippingDiscountAmount,

    COALESCE(COA.TotalPlacedCampaignSavings, 0)
        AS TotalPlacedCampaignSavings,

    COALESCE(COA.TotalPlacedOrderSavings, 0)
        AS TotalPlacedOrderSavings,

    COALESCE(COA.TotalPlacedNetRevenueBeforeCampaign, 0)
        AS TotalPlacedNetRevenueBeforeCampaign,

    COALESCE(COA.TotalPlacedNetProductRevenue, 0)
        AS TotalPlacedNetProductRevenue,

    --------------------------------------------------
    -- 06. CUSTOMER CAMPAIGN PROFITABILITY
    --------------------------------------------------

    COALESCE(COA.TotalPotentialGrossProfitBeforeCampaign, 0)
        AS TotalPotentialGrossProfitBeforeCampaign,

    COALESCE(COA.TotalPotentialGrossProfit, 0)
        AS TotalPotentialGrossProfit,

    COALESCE(COA.TotalCampaignGrossProfitReduction, 0)
        AS TotalCampaignGrossProfitReduction,

    COALESCE(COA.CampaignInducedLossOrders, 0)
        AS CampaignInducedLossOrders,

    --------------------------------------------------
    -- 07. CAMPAIGN ORDER STATISTICS
    --------------------------------------------------

    COALESCE(COA.CampaignDiscountedOrders, 0)
        AS CampaignDiscountedOrders,

    COALESCE(COA.ShippingDiscountedOrders, 0)
        AS ShippingDiscountedOrders,

    COALESCE(COA.CompletedCampaignDiscountedOrders, 0)
        AS CompletedCampaignDiscountedOrders,

    --------------------------------------------------
    -- 08. COMPLETED CAMPAIGN FINANCIALS
    --------------------------------------------------

    COALESCE(COA.CompletedBaseProductDiscountAmount, 0)
        AS CompletedBaseProductDiscountAmount,

    COALESCE(COA.CompletedCampaignDiscountAmount, 0)
        AS CompletedCampaignDiscountAmount,

    COALESCE(COA.CompletedShippingDiscountAmount, 0)
        AS CompletedShippingDiscountAmount,

    COALESCE(COA.CompletedCampaignSavings, 0)
        AS CompletedCampaignSavings,

    COALESCE(COA.CompletedTotalOrderSavings, 0)
        AS CompletedTotalOrderSavings,

    COALESCE(COA.CompletedGrossProfitBeforeCampaign, 0)
        AS CompletedGrossProfitBeforeCampaign,

    COALESCE(COA.CompletedCampaignGrossProfitReduction, 0)
        AS CompletedCampaignGrossProfitReduction,

    --------------------------------------------------
    -- 09. CAMPAIGN LIFECYCLE FINANCIALS
    --------------------------------------------------

    COALESCE(COA.CancelledCampaignSavings, 0)
        AS CancelledCampaignSavings,

    COALESCE(COA.NonCancelledCampaignSavings, 0)
        AS NonCancelledCampaignSavings,

    COALESCE(COA.TotalEstimatedReturnedProductAmount, 0)
        AS TotalEstimatedReturnedProductAmount,

    --------------------------------------------------
    -- 10. CUSTOMER CAMPAIGN PERFORMANCE RATIOS
    --------------------------------------------------

    CAST
    (
        COA.CampaignDiscountedOrders * 100.0

        / NULLIF(COA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CampaignDiscountedOrderRate,

    CAST
    (
        COA.CompletedCampaignDiscountedOrders * 100.0

        / NULLIF(COA.CompletedOrders, 0)

        AS DECIMAL(19,2)

    ) AS CompletedCampaignDiscountedOrderRate,

    CAST
    (
        CAST
        (
            COA.TotalPlacedCampaignDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                COA.TotalPlacedNetRevenueBeforeCampaign
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS EffectiveCampaignDiscountRate,

    CAST
    (
        CAST
        (
            COA.TotalPlacedShippingDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                COA.TotalPlacedBaseShippingAmount
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS OverallShippingDiscountRate,

    --------------------------------------------------
    -- 11. AVERAGE CAMPAIGN SAVINGS
    --------------------------------------------------

    CAST
    (
        COA.TotalPlacedCampaignSavings

        / NULLIF(COA.CampaignDiscountedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageCampaignSavingsPerDiscountedOrder,

    CAST
    (
        COA.CompletedCampaignSavings

        / NULLIF(COA.CompletedCampaignDiscountedOrders, 0)

        AS DECIMAL(19,2)

    ) AS AverageCompletedCampaignSavings,

    --------------------------------------------------
    -- 12. CAMPAIGN PROFIT REDUCTION
    --------------------------------------------------

    CASE

        WHEN COA.CompletedGrossProfitBeforeCampaign > 0

        THEN CAST
        (
            CAST
            (
                COA.CompletedCampaignGrossProfitReduction
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST
                (
                    COA.CompletedGrossProfitBeforeCampaign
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
    -- 13. EXTENDED CUSTOMER FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN COALESCE(COA.CampaignDiscountedOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignHistory,

    CAST
    (
        CASE
            WHEN COALESCE(COA.ShippingDiscountedOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasShippingDiscountHistory,

    CAST
    (
        CASE
            WHEN COALESCE(COA.PartiallyReturnedOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasPartialReturnHistory,

    CAST
    (
        CASE
            WHEN COALESCE(COA.DeliveryFailedOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasDeliveryFailureHistory,

    CAST
    (
        CASE
            WHEN COALESCE(COA.CampaignInducedLossOrders, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignInducedLoss,

    --------------------------------------------------
    -- 14. CUSTOMER FINANCIAL CONSISTENCY
    --------------------------------------------------

    COALESCE(COA.FinanciallyInconsistentOrders, 0)
        AS FinanciallyInconsistentOrders,

    CAST
    (
        CASE

            WHEN COALESCE(COA.TotalOrders, 0) = 0

                THEN 1

            WHEN COA.FinanciallyInconsistentOrders = 0

             AND COA.TotalOrders =

                 COA.ActiveOrders
                 + COA.CompletedOrders
                 + COA.CancelledOrders
                 + COA.ReturnedOrders
                 + COA.PartiallyReturnedOrders
                 + COA.DeliveryFailedOrders

             AND COA.TotalPlacedOrderValue =

                 CAST(COA.ActiveOrderValue AS DECIMAL(28,2))
                 + CAST(COA.CompletedOrderValue AS DECIMAL(28,2))
                 + CAST(COA.CancelledOrderValue AS DECIMAL(28,2))
                 + CAST(COA.ReturnedOrderValue AS DECIMAL(28,2))
                 + CAST(COA.PartiallyReturnedOrderValue AS DECIMAL(28,2))
                 + CAST(COA.DeliveryFailedOrderValue AS DECIMAL(28,2))

             AND COA.TotalPlacedDiscountAmount =

                 CAST
                 (
                     COA.TotalPlacedBaseProductDiscountAmount
                     AS DECIMAL(28,2)
                 )

                 + CAST
                 (
                     COA.TotalPlacedCampaignDiscountAmount
                     AS DECIMAL(28,2)
                 )

             AND COA.TotalPlacedShippingAmount =

                 CAST
                 (
                     COA.TotalPlacedBaseShippingAmount
                     AS DECIMAL(28,2)
                 )

                 - CAST
                 (
                     COA.TotalPlacedShippingDiscountAmount
                     AS DECIMAL(28,2)
                 )

             AND COA.TotalPlacedCampaignSavings =

                 CAST
                 (
                     COA.TotalPlacedCampaignDiscountAmount
                     AS DECIMAL(28,2)
                 )

                 + CAST
                 (
                     COA.TotalPlacedShippingDiscountAmount
                     AS DECIMAL(28,2)
                 )

             AND COA.CompletedGrossProfit =

                 CAST
                 (
                     COA.CompletedNetProductRevenue
                     AS DECIMAL(28,2)
                 )

                 - CAST
                 (
                     COA.CompletedProductCost
                     AS DECIMAL(28,2)
                 )

             AND COA.TotalCampaignGrossProfitReduction =

                 COA.TotalPlacedCampaignDiscountAmount

             AND COA.CompletedCampaignGrossProfitReduction =

                 COA.CompletedCampaignDiscountAmount

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsFinanciallyConsistent

FROM dbo.Customers AS C

INNER JOIN dbo.Users AS U
    ON C.UserId = U.UserId

LEFT JOIN CustomerOrderAggregation AS COA
    ON C.CustomerId = COA.CustomerId

LEFT JOIN CustomerProductSummary AS CPS
    ON C.CustomerId = CPS.CustomerId
   AND COA.CurrencyCode = CPS.CurrencyCode;

GO

GO

--------------------------------------------------
-- CUSTOMER FINANCIAL INTEGRATION VERIFICATION
--------------------------------------------------

SELECT

    CustomerId,
    CustomerEmail,
    CurrencyCode,

    TotalOrders,
    CompletedOrders,
    CancelledOrders,
    ReturnedOrders,
    PartiallyReturnedOrders,
    DeliveryFailedOrders,

    TotalPlacedOrderValue,

    TotalPlacedBaseProductDiscountAmount,
    TotalPlacedCampaignDiscountAmount,
    TotalPlacedShippingDiscountAmount,

    TotalPlacedCampaignSavings,
    TotalPlacedOrderSavings,

    CampaignDiscountedOrders,
    CampaignDiscountedOrderRate,

    CompletedCampaignSavings,

    CompletedGrossProfitBeforeCampaign,
    CompletedGrossProfit,
    CompletedCampaignGrossProfitReduction,

    HasCampaignHistory,
    HasReturnHistory,

    FinanciallyInconsistentOrders,
    IsFinanciallyConsistent,

    CASE
        WHEN IsFinanciallyConsistent = 1
            THEN 'PASSED'
        ELSE 'FAILED'
    END AS FinancialIntegrationStatus

FROM dbo.vw_CustomerOrderSummary

ORDER BY
    CustomerId,
    CurrencyCode;

GO

--------------------------------------------------
-- CUSTOMER FINANCIAL INTEGRATION SUMMARY
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS CustomerCurrencyRecords,

    COUNT(DISTINCT CustomerId)
        AS TotalCustomers,

    SUM(TotalOrders)
        AS TotalOrders,

    SUM(CampaignDiscountedOrders)
        AS CampaignDiscountedOrders,

    SUM(FinanciallyInconsistentOrders)
        AS FinanciallyInconsistentOrders,

    COUNT_BIG
    (
        CASE
            WHEN IsFinanciallyConsistent = 0
                THEN 1
        END
    ) AS InconsistentCustomerRecords,

    CASE

        WHEN COUNT_BIG
        (
            CASE
                WHEN IsFinanciallyConsistent = 0
                    THEN 1
            END
        ) = 0

            THEN 'PASSED'

        ELSE 'FAILED'

    END AS FinancialIntegrationStatus

FROM dbo.vw_CustomerOrderSummary;

GO