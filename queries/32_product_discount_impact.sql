USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Product Discount Impact
--------------------------------------------------

SET NOCOUNT ON;

--------------------------------------------------
-- 01. PRODUCT DISCOUNT ALLOCATIONS
--------------------------------------------------

;WITH ProductAllocationSummary AS
(
    SELECT

        ProductId,
        CurrencyCode,

        COUNT_BIG(*) AS TotalAllocationCount,

        COUNT(DISTINCT DiscountId)
            AS DistinctCampaignCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveDiscount = 1
                THEN 1
            END
        ) AS ActiveAllocationCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedAllocationCount,

        SUM(AllocatedDiscountAmount)
            AS HistoricalAllocatedDiscountAmount,

        SUM(ActiveAllocatedDiscountAmount)
            AS ActiveAllocatedDiscountAmount,

        SUM(ConfirmedAllocatedDiscountAmount)
            AS ConfirmedAllocatedDiscountAmount,

        SUM(ManuallyRemovedAllocationAmount)
            AS ManuallyRemovedDiscountAmount,

        SUM(CancellationReleasedAllocationAmount)
            AS CancellationReleasedDiscountAmount,

        SUM(FinancialAllocatedDiscountAmount)
            AS FinancialAllocatedDiscountAmount,

        SUM
        (
            CASE

                WHEN ApplicationType = 'AUTOMATIC'

                 AND IsActiveDiscount = 1

                THEN AllocatedDiscountAmount

                ELSE 0

            END
        ) AS ActiveAutomaticDiscountAmount,

        SUM
        (
            CASE

                WHEN ApplicationType = 'COUPON'

                 AND IsActiveDiscount = 1

                THEN AllocatedDiscountAmount

                ELSE 0

            END
        ) AS ActiveCouponDiscountAmount

    FROM dbo.vw_OrderDiscountItemDetails

    GROUP BY

        ProductId,
        CurrencyCode
),

--------------------------------------------------
-- 02. PRODUCT ORDER FINANCIALS
--------------------------------------------------

ProductOrderSummary AS
(
    SELECT

        OI.ProductId,

        O.CurrencyCode COLLATE Latin1_General_100_BIN2
            AS CurrencyCode,

        COUNT(DISTINCT O.OrderId)
            AS HistoricalOrderCount,

        COUNT_BIG(*) AS HistoricalOrderItemCount,

        COUNT
        (
            DISTINCT CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN O.OrderId

            END
        ) AS NonCancelledOrderCount,

        COUNT
        (
            DISTINCT CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                 AND OI.CampaignDiscountAmount > 0

                THEN O.OrderId

            END
        ) AS CampaignDiscountedOrderCount,

        --------------------------------------------------
        -- PRODUCT QUANTITIES
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN CAST(OI.Quantity AS BIGINT)

                ELSE 0

            END
        ) AS NonCancelledOrderedQuantity,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                 AND OI.CampaignDiscountAmount > 0

                THEN CAST(OI.Quantity AS BIGINT)

                ELSE 0

            END
        ) AS CampaignDiscountedQuantity,

        --------------------------------------------------
        -- NON-CANCELLED PRODUCT FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.LineSubtotal

                ELSE 0

            END
        ) AS ProductSubtotal,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.DiscountAmount

                ELSE 0

            END
        ) AS BaseProductDiscountAmount,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.CampaignDiscountAmount

                ELSE 0

            END
        ) AS CampaignDiscountAmount,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.LineSubtotal - OI.DiscountAmount

                ELSE 0

            END
        ) AS NetAmountBeforeCampaign,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.NetLineAmountAfterCampaign

                ELSE 0

            END
        ) AS NetAmountAfterCampaign,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.LineCost

                ELSE 0

            END
        ) AS ProductCostAmount,

        --------------------------------------------------
        -- GROSS PROFIT COMPARISON
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.LineGrossProfit

                ELSE 0

            END
        ) AS GrossProfitBeforeCampaign,

        SUM
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                THEN OI.LineGrossProfitAfterCampaign

                ELSE 0

            END
        ) AS GrossProfitAfterCampaign,

        --------------------------------------------------
        -- COMPLETED ORDER FINANCIALS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'

                THEN CAST(OI.Quantity AS BIGINT)

                ELSE 0

            END
        ) AS CompletedOrderQuantity,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'

                THEN OI.NetLineAmountAfterCampaign

                ELSE 0

            END
        ) AS CompletedOrderNetAmount,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'

                THEN OI.CampaignDiscountAmount

                ELSE 0

            END
        ) AS CompletedOrderCampaignDiscountAmount,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'

                THEN OI.LineGrossProfitAfterCampaign

                ELSE 0

            END
        ) AS CompletedOrderGrossProfit,

        --------------------------------------------------
        -- NEGATIVE MARGIN MONITORING
        --------------------------------------------------

        COUNT_BIG
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                 AND OI.LineGrossProfitAfterCampaign < 0

                THEN 1

            END
        ) AS NegativeProfitItemCount,

        COUNT_BIG
        (
            CASE

                WHEN O.OrderStatus <> 'CANCELLED'

                 AND OI.LineGrossProfit >= 0

                 AND OI.LineGrossProfitAfterCampaign < 0

                THEN 1

            END
        ) AS CampaignInducedLossItemCount

    FROM dbo.OrderItems AS OI

    INNER JOIN dbo.Orders AS O

        ON OI.OrderId = O.OrderId

    GROUP BY

        OI.ProductId,

        O.CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 03. PRODUCT DISCOUNT IMPACT BASE
--------------------------------------------------

ProductImpact AS
(
    SELECT

        P.ProductId,
        P.ProductName,
        P.SKU,

        C.CategoryName,
        B.BrandName,

        P.IsActive AS ProductIsActive,

        OS.CurrencyCode,

        OS.HistoricalOrderCount,
        OS.HistoricalOrderItemCount,
        OS.NonCancelledOrderCount,

        OS.CampaignDiscountedOrderCount,

        OS.NonCancelledOrderedQuantity,
        OS.CampaignDiscountedQuantity,

        --------------------------------------------------
        -- ALLOCATION SUMMARY
        --------------------------------------------------

        ISNULL(A.TotalAllocationCount, 0)
            AS TotalAllocationCount,

        ISNULL(A.DistinctCampaignCount, 0)
            AS DistinctCampaignCount,

        ISNULL(A.ActiveAllocationCount, 0)
            AS ActiveAllocationCount,

        ISNULL(A.ConfirmedAllocationCount, 0)
            AS ConfirmedAllocationCount,

        ISNULL(A.HistoricalAllocatedDiscountAmount, 0)
            AS HistoricalAllocatedDiscountAmount,

        ISNULL(A.ActiveAllocatedDiscountAmount, 0)
            AS ActiveAllocatedDiscountAmount,

        ISNULL(A.ConfirmedAllocatedDiscountAmount, 0)
            AS ConfirmedAllocatedDiscountAmount,

        ISNULL(A.ManuallyRemovedDiscountAmount, 0)
            AS ManuallyRemovedDiscountAmount,

        ISNULL(A.CancellationReleasedDiscountAmount, 0)
            AS CancellationReleasedDiscountAmount,

        ISNULL(A.FinancialAllocatedDiscountAmount, 0)
            AS FinancialAllocatedDiscountAmount,

        ISNULL(A.ActiveAutomaticDiscountAmount, 0)
            AS ActiveAutomaticDiscountAmount,

        ISNULL(A.ActiveCouponDiscountAmount, 0)
            AS ActiveCouponDiscountAmount,

        --------------------------------------------------
        -- PRODUCT FINANCIALS
        --------------------------------------------------

        OS.ProductSubtotal,

        OS.BaseProductDiscountAmount,
        OS.CampaignDiscountAmount,

        OS.NetAmountBeforeCampaign,
        OS.NetAmountAfterCampaign,

        OS.ProductCostAmount,

        OS.GrossProfitBeforeCampaign,
        OS.GrossProfitAfterCampaign,

        --------------------------------------------------
        -- COMPLETED ORDER FINANCIALS
        --------------------------------------------------

        OS.CompletedOrderQuantity,

        OS.CompletedOrderNetAmount,

        OS.CompletedOrderCampaignDiscountAmount,

        OS.CompletedOrderGrossProfit,

        --------------------------------------------------
        -- PROFITABILITY MONITORING
        --------------------------------------------------

        OS.NegativeProfitItemCount,

        OS.CampaignInducedLossItemCount

    FROM ProductOrderSummary AS OS

    INNER JOIN dbo.Products AS P

        ON OS.ProductId = P.ProductId

    LEFT JOIN dbo.Categories AS C

        ON P.CategoryId = C.CategoryId

    LEFT JOIN dbo.Brands AS B

        ON P.BrandId = B.BrandId

    LEFT JOIN ProductAllocationSummary AS A

        ON OS.ProductId = A.ProductId

       AND OS.CurrencyCode =
           A.CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- 04. PRODUCT PROFITABILITY METRICS
--------------------------------------------------

ProductMetrics AS
(
    SELECT

        PI.*,

        --------------------------------------------------
        -- CAMPAIGN PENETRATION RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CampaignDiscountedOrderCount
                AS DECIMAL(28,6)
            )

            / NULLIF(NonCancelledOrderCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS CampaignPenetrationRate,

        --------------------------------------------------
        -- EFFECTIVE CAMPAIGN DISCOUNT RATE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                CampaignDiscountAmount
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST(NetAmountBeforeCampaign AS DECIMAL(28,2)),
                0
            )

            * 100

            AS DECIMAL(7,2)

        ) AS EffectiveCampaignDiscountRate,

        --------------------------------------------------
        -- GROSS PROFIT REDUCTION
        --------------------------------------------------

        CAST(GrossProfitBeforeCampaign AS DECIMAL(28,2))

        - CAST(GrossProfitAfterCampaign AS DECIMAL(28,2))

            AS GrossProfitReductionAmount,

        --------------------------------------------------
        -- GROSS MARGIN BEFORE CAMPAIGN
        --------------------------------------------------

        CAST
        (
            CAST
            (
                GrossProfitBeforeCampaign
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST(NetAmountBeforeCampaign AS DECIMAL(28,2)),
                0
            )

            * 100

            AS DECIMAL(28,2)

        ) AS GrossMarginBeforeCampaign,

        --------------------------------------------------
        -- GROSS MARGIN AFTER CAMPAIGN
        --------------------------------------------------

        CAST
        (
            CAST
            (
                GrossProfitAfterCampaign
                AS DECIMAL(28,6)
            )

            / NULLIF
            (
                CAST(NetAmountAfterCampaign AS DECIMAL(28,2)),
                0
            )

            * 100

            AS DECIMAL(28,2)

        ) AS GrossMarginAfterCampaign,

        --------------------------------------------------
        -- GROSS PROFIT REDUCTION RATE
        --------------------------------------------------

        CASE

            WHEN GrossProfitBeforeCampaign > 0

            THEN CAST
            (
                (
                    CAST
                    (
                        GrossProfitBeforeCampaign
                        AS DECIMAL(28,6)
                    )

                    - CAST
                    (
                        GrossProfitAfterCampaign
                        AS DECIMAL(28,6)
                    )
                )

                / NULLIF
                (
                    CAST
                    (
                        GrossProfitBeforeCampaign
                        AS DECIMAL(28,2)
                    ),
                    0
                )

                * 100

                AS DECIMAL(28,2)
            )

            ELSE NULL

        END AS GrossProfitReductionRate

    FROM ProductImpact AS PI
),

--------------------------------------------------
-- 05. PRODUCT PERFORMANCE RANKINGS
--------------------------------------------------

ProductRankings AS
(
    SELECT

        PM.*,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY ActiveAllocatedDiscountAmount DESC

        ) AS ActiveDiscountRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY GrossProfitReductionAmount DESC

        ) AS GrossProfitImpactRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY GrossProfitAfterCampaign DESC

        ) AS GrossProfitRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode, CategoryName

            ORDER BY ActiveAllocatedDiscountAmount DESC

        ) AS CategoryDiscountRank,

        SUM(ActiveAllocatedDiscountAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyActiveProductDiscountAmount

    FROM ProductMetrics AS PM
)

--------------------------------------------------
-- 06. FINAL PRODUCT DISCOUNT IMPACT REPORT
--------------------------------------------------

SELECT

    CurrencyCode,

    ProductId,
    ProductName,
    SKU,

    CategoryName,
    BrandName,

    ProductIsActive,

    --------------------------------------------------
    -- ORDER AND QUANTITY ANALYTICS
    --------------------------------------------------

    HistoricalOrderCount,
    NonCancelledOrderCount,

    CampaignDiscountedOrderCount,

    NonCancelledOrderedQuantity,
    CampaignDiscountedQuantity,

    CampaignPenetrationRate,

    --------------------------------------------------
    -- DISCOUNT ALLOCATION ANALYTICS
    --------------------------------------------------

    TotalAllocationCount,
    DistinctCampaignCount,

    ActiveAllocationCount,
    ConfirmedAllocationCount,

    HistoricalAllocatedDiscountAmount,

    ActiveAllocatedDiscountAmount,
    ConfirmedAllocatedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    FinancialAllocatedDiscountAmount,

    ActiveAutomaticDiscountAmount,
    ActiveCouponDiscountAmount,

    --------------------------------------------------
    -- PRODUCT FINANCIAL ANALYTICS
    --------------------------------------------------

    ProductSubtotal,

    BaseProductDiscountAmount,
    CampaignDiscountAmount,

    EffectiveCampaignDiscountRate,

    NetAmountBeforeCampaign,
    NetAmountAfterCampaign,

    ProductCostAmount,

    --------------------------------------------------
    -- PROFITABILITY ANALYTICS
    --------------------------------------------------

    GrossProfitBeforeCampaign,
    GrossProfitAfterCampaign,

    GrossProfitReductionAmount,
    GrossProfitReductionRate,

    GrossMarginBeforeCampaign,
    GrossMarginAfterCampaign,

    GrossMarginBeforeCampaign
        - GrossMarginAfterCampaign
        AS GrossMarginReductionPercentagePoints,

    --------------------------------------------------
    -- COMPLETED ORDER ANALYTICS
    --------------------------------------------------

    CompletedOrderQuantity,

    CompletedOrderNetAmount,

    CompletedOrderCampaignDiscountAmount,

    CompletedOrderGrossProfit,

    --------------------------------------------------
    -- PRODUCT DISCOUNT SHARE
    --------------------------------------------------

    CAST
    (
        CAST
        (
            ActiveAllocatedDiscountAmount
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                CompanyActiveProductDiscountAmount
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS CompanyProductDiscountSharePercentage,

    --------------------------------------------------
    -- PERFORMANCE RANKINGS
    --------------------------------------------------

    ActiveDiscountRank,

    GrossProfitImpactRank,

    GrossProfitRank,

    CategoryDiscountRank,

    --------------------------------------------------
    -- PROFITABILITY MONITORING
    --------------------------------------------------

    NegativeProfitItemCount,

    CampaignInducedLossItemCount,

    CASE

        WHEN CampaignInducedLossItemCount > 0

            THEN 'CAMPAIGN_INDUCED_LOSS'

        WHEN NegativeProfitItemCount > 0

            THEN 'NEGATIVE_PROFIT_ITEMS'

        WHEN NonCancelledOrderCount = 0

            THEN 'NO_NON_CANCELLED_ORDERS'

        WHEN CampaignDiscountAmount = 0

            THEN 'NO_ACTIVE_CAMPAIGN_IMPACT'

        WHEN GrossProfitAfterCampaign < 0

            THEN 'NEGATIVE_GROSS_PROFIT'

        WHEN GrossMarginAfterCampaign IS NULL

            THEN 'UNDEFINED_GROSS_MARGIN'

        WHEN GrossMarginAfterCampaign < 10

            THEN 'LOW_MARGIN_WARNING'

        WHEN GrossProfitReductionRate >= 50

            THEN 'HIGH_PROFIT_REDUCTION'

        ELSE 'NORMAL'

    END AS ProfitabilityStatus,

    --------------------------------------------------
    -- FINANCIAL IMPACT CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN GrossProfitReductionAmount
                 = CampaignDiscountAmount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsProfitImpactConsistent

FROM ProductRankings

ORDER BY

    CurrencyCode,

    ActiveDiscountRank,

    ProductId;
GO