USE CommerceDB;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

-- VIEW: vw_OrderStatusSummary -- MODULE: Order Reporting -- GRANULARITY: One row per status and currency

CREATE OR ALTER VIEW dbo.vw_OrderStatusSummary AS

-- 01. ORDER STATUS DEFINITIONS

WITH StatusDefinitions AS (
    SELECT
    StatusCode,
    StatusCategory,
    StatusSortOrder,
    OperationalPriority,
    IsActiveStatus
    FROM
    (
        VALUES
        ('PENDING',
            'ACTIVE', 1, 'HIGH', 1),
        ('CONFIRMED',
            'ACTIVE', 2, 'HIGH', 1),
        ('PROCESSING',
            'ACTIVE', 3, 'HIGH', 1),
        ('SHIPPED',
            'ACTIVE', 4, 'MEDIUM', 1),
        ('DELIVERED',
            'ACTIVE', 5, 'MEDIUM', 1),
        ('COMPLETED',
            'SUCCESSFUL', 6, 'NONE', 0),
        ('CANCELLED',
            'CLOSED_UNSUCCESSFUL', 7, 'NONE', 0),
        ('RETURNED',
            'CLOSED_UNSUCCESSFUL', 8, 'NONE', 0),
        ('PARTIALLY_RETURNED', 'PARTIALLY_RETURNED', 9, 'MEDIUM', 0),
        ('DELIVERY_FAILED', 'CLOSED_UNSUCCESSFUL', 10, 'NONE', 0)
    ) AS S
    (
        StatusCode,
        StatusCategory,
        StatusSortOrder,
        OperationalPriority,
        IsActiveStatus
    ) ),

-- 02. AVAILABLE CURRENCIES

AvailableCurrencies AS (
    SELECT DISTINCT
    CurrencyCode
    FROM dbo.Orders
    UNION ALL
    SELECT CAST('TRY' AS CHAR(3))
    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Orders
    ) ),

-- 03. ORDER STATUS AGGREGATION

StatusAggregation AS (
    SELECT
    OrderStatus,
    CurrencyCode,
    COUNT_BIG(*) AS TotalOrders,
    COUNT(DISTINCT CustomerId)
    AS DistinctCustomers,

    -- PRODUCT QUANTITIES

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
    SUM(RemainingShipmentQuantity)
    AS RemainingShipmentQuantity,

    -- FINANCIAL AGGREGATION

    SUM(Subtotal)
    AS TotalSubtotal,
    SUM(DiscountAmount)
    AS TotalDiscountAmount,
    SUM(NetProductRevenue)
    AS TotalNetProductRevenue,
    SUM(TaxAmount)
    AS TotalTaxAmount,
    SUM(ShippingAmount)
    AS TotalShippingAmount,
    SUM(TotalAmount)
    AS TotalOrderValue,
    SUM(TotalProductCost)
    AS TotalProductCost,
    SUM(PotentialGrossProfit)
    AS PotentialGrossProfit,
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
    MIN(TotalAmount)
    AS MinimumOrderValue,
    MAX(TotalAmount)
    AS MaximumOrderValue,

    -- ORDER DATE INFORMATION

    MIN(OrderDate)
    AS OldestOrderDate,
    MAX(OrderDate)
    AS NewestOrderDate,
    MIN(LastStatusChangeAt)
    AS OldestStatusChangeAt,
    MAX(LastStatusChangeAt)
    AS LatestStatusChangeAt,

    -- ACTIVE ORDER AGE

    AVG
    (
        CAST
        (
            ActiveOrderAgeSeconds
            AS DECIMAL(19,2)
        )
    ) AS AverageActiveOrderAgeSeconds,
    MAX(ActiveOrderAgeSeconds)
    AS MaximumActiveOrderAgeSeconds,

    -- TIME IN CURRENT STATUS

    AVG
    (
        CASE
        WHEN IsActiveOrder = 1
        THEN CAST
        (
            DATEDIFF_BIG
            (
                SECOND,
                LastStatusChangeAt,
                SYSUTCDATETIME()
            )
            AS DECIMAL(19,2)
        )
        END
    ) AS AverageCurrentStatusAgeSeconds,

    -- OPERATIONAL COUNTS

    SUM(CAST(IsMultiWarehouseOrder AS BIGINT))
    AS MultiWarehouseOrders,
    SUM(CAST(IsFullyShipped AS BIGINT))
    AS FullyShippedOrders,
    SUM(CAST(HasActiveReservation AS BIGINT))
    AS OrdersWithActiveReservations,

    -- DATA CONSISTENCY COUNTS

    SUM
    (
        CASE
        WHEN IsFinanciallyConsistent = 0
        THEN CAST(1 AS BIGINT)
        ELSE 0
        END
    ) AS FinanciallyInconsistentOrders,
    SUM
    (
        CASE
        WHEN IsStatusHistoryConsistent = 0
        THEN CAST(1 AS BIGINT)
        ELSE 0
        END
    ) AS StatusHistoryInconsistentOrders,
    SUM
    (
        CASE
        WHEN OrderStatus NOT IN
        (
            'PENDING',
            'CANCELLED'
        )
        AND HasRequiredAddresses = 0
        THEN CAST(1 AS BIGINT)
        ELSE 0
        END
    ) AS OrdersWithMissingRequiredAddresses,

    -- CAMPAIGN FINANCIAL AGGREGATION
    SUM(BaseProductDiscountAmount) AS TotalBaseProductDiscountAmount,
    SUM(CampaignDiscountAmount) AS TotalCampaignDiscountAmount,
    SUM(BaseShippingAmount) AS TotalBaseShippingAmount,
    SUM(ShippingDiscountAmount) AS TotalShippingDiscountAmount,
    SUM(TotalCampaignSavings) AS TotalCampaignSavings,
    SUM(TotalOrderSavings) AS TotalOrderSavings,
    SUM(NetProductRevenueBeforeCampaign) AS TotalNetProductRevenueBeforeCampaign,
    SUM(PotentialGrossProfitBeforeCampaign) AS PotentialGrossProfitBeforeCampaign,
    SUM(CampaignGrossProfitReduction) AS TotalCampaignGrossProfitReduction,
    SUM(EstimatedReturnedProductAmount) AS TotalEstimatedReturnedProductAmount,
    SUM(CAST(HasCampaignSavings AS BIGINT)) AS CampaignDiscountedOrders,
    SUM(CAST(HasShippingDiscount AS BIGINT)) AS ShippingDiscountedOrders,
    SUM(CAST(HasCampaignInducedLoss AS BIGINT)) AS CampaignInducedLossOrders,
    SUM(CompletedCampaignSavings) AS CompletedCampaignSavings,
    SUM(CancelledCampaignSavings) AS CancelledCampaignSavings
    FROM dbo.vw_OrderOverview
    GROUP BY
    OrderStatus,
    CurrencyCode ),

-- 04. CURRENCY TOTALS

CurrencyTotals AS (
    SELECT
    CurrencyCode,
    COUNT_BIG(*) AS CurrencyTotalOrders,
    SUM(TotalAmount)
    AS CurrencyTotalOrderValue,
    SUM(CAST(IsActiveOrder AS BIGINT))
    AS CurrencyActiveOrders
    FROM dbo.vw_OrderOverview
    GROUP BY CurrencyCode )

-- 05. FINAL STATUS SUMMARY

SELECT

-- STATUS INFORMATION

SD.StatusCode AS OrderStatus,
SD.StatusCategory,
SD.StatusSortOrder,
SD.OperationalPriority,
CAST(SD.IsActiveStatus AS BIT)
AS IsActiveStatus,
AC.CurrencyCode,

-- ORDER STATISTICS

COALESCE(SA.TotalOrders, 0)
AS TotalOrders,
COALESCE(SA.DistinctCustomers, 0)
AS DistinctCustomers,
COALESCE(CT.CurrencyTotalOrders, 0)
AS CurrencyTotalOrders,

-- STATUS DISTRIBUTION

CAST
(
    COALESCE(SA.TotalOrders, 0) * 100.0
    / NULLIF(CT.CurrencyTotalOrders, 0)
    AS DECIMAL(19,2)
) AS OrderStatusPercentage,
CASE
WHEN SD.IsActiveStatus = 1
THEN CAST
(
    COALESCE(SA.TotalOrders, 0) * 100.0
    / NULLIF(CT.CurrencyActiveOrders, 0)
    AS DECIMAL(19,2)
)
ELSE NULL
END AS ActiveOrderDistributionPercentage,

-- PRODUCT STATISTICS

COALESCE(SA.TotalOrderItems, 0)
AS TotalOrderItems,
COALESCE(SA.TotalOrderedQuantity, 0)
AS TotalOrderedQuantity,
COALESCE(SA.TotalReservedQuantity, 0)
AS TotalReservedQuantity,
COALESCE(SA.TotalShippedQuantity, 0)
AS TotalShippedQuantity,
COALESCE(SA.TotalReturnedQuantity, 0)
AS TotalReturnedQuantity,
COALESCE(SA.NetShippedQuantity, 0)
AS NetShippedQuantity,
COALESCE(SA.RemainingShipmentQuantity, 0)
AS RemainingShipmentQuantity,

-- AVERAGE QUANTITIES

CAST
(
    CAST
    (
        SA.TotalOrderedQuantity
        AS DECIMAL(19,2)
    )
    / NULLIF(SA.TotalOrders, 0)
    AS DECIMAL(19,2)
) AS AverageQuantityPerOrder,

-- FINANCIAL SUMMARY

COALESCE(SA.TotalSubtotal, 0)
AS TotalSubtotal,
COALESCE(SA.TotalDiscountAmount, 0)
AS TotalDiscountAmount,
COALESCE(SA.TotalNetProductRevenue, 0)
AS TotalNetProductRevenue,
COALESCE(SA.TotalTaxAmount, 0)
AS TotalTaxAmount,
COALESCE(SA.TotalShippingAmount, 0)
AS TotalShippingAmount,
COALESCE(SA.TotalOrderValue, 0)
AS TotalOrderValue,
COALESCE(SA.TotalProductCost, 0)
AS TotalProductCost,
COALESCE(SA.PotentialGrossProfit, 0)
AS PotentialGrossProfit,
COALESCE(SA.CompletedOrderValue, 0)
AS CompletedOrderValue,
COALESCE(SA.CompletedNetProductRevenue, 0)
AS CompletedNetProductRevenue,
COALESCE(SA.CompletedProductCost, 0)
AS CompletedProductCost,
COALESCE(SA.CompletedGrossProfit, 0)
AS CompletedGrossProfit,
COALESCE(SA.CancelledOrderValue, 0)
AS CancelledOrderValue,
COALESCE(SA.ReturnedOrderValue, 0)
AS ReturnedOrderValue,

-- FINANCIAL RATIOS

CAST
(
    SA.TotalOrderValue
    / NULLIF(SA.TotalOrders, 0)
    AS DECIMAL(19,2)
) AS AverageOrderValue,
SA.MinimumOrderValue,
SA.MaximumOrderValue,
CAST
(
    COALESCE(SA.TotalOrderValue, 0) * 100.0
    / NULLIF(CT.CurrencyTotalOrderValue, 0)
    AS DECIMAL(19,2)
) AS OrderValuePercentage,
CAST
(
    SA.PotentialGrossProfit * 100.0
    / NULLIF(SA.TotalNetProductRevenue, 0)
    AS DECIMAL(19,2)
) AS PotentialGrossProfitMargin,

-- ORDER DATES

SA.OldestOrderDate,
SA.NewestOrderDate,
SA.OldestStatusChangeAt,
SA.LatestStatusChangeAt,

-- ACTIVE ORDER AGE

SA.AverageActiveOrderAgeSeconds,
SA.MaximumActiveOrderAgeSeconds,
CAST
(
    SA.AverageActiveOrderAgeSeconds / 3600.0
    AS DECIMAL(19,2)
) AS AverageActiveOrderAgeHours,
CAST
(
    SA.MaximumActiveOrderAgeSeconds / 3600.0
    AS DECIMAL(19,2)
) AS MaximumActiveOrderAgeHours,
CAST
(
    SA.AverageCurrentStatusAgeSeconds / 3600.0
    AS DECIMAL(19,2)
) AS AverageCurrentStatusAgeHours,

-- OPERATIONAL COUNTS

COALESCE(SA.MultiWarehouseOrders, 0)
AS MultiWarehouseOrders,
COALESCE(SA.FullyShippedOrders, 0)
AS FullyShippedOrders,
COALESCE(SA.OrdersWithActiveReservations, 0)
AS OrdersWithActiveReservations,

-- DATA CONSISTENCY

COALESCE(SA.FinanciallyInconsistentOrders, 0)
AS FinanciallyInconsistentOrders,
COALESCE(SA.StatusHistoryInconsistentOrders, 0)
AS StatusHistoryInconsistentOrders,
COALESCE(SA.OrdersWithMissingRequiredAddresses, 0)
AS OrdersWithMissingRequiredAddresses,

-- OPERATIONAL FLAGS

CAST
(
    CASE
    WHEN COALESCE(SA.TotalOrders, 0) > 0
    THEN 1
    ELSE 0
    END AS BIT
) AS HasOrders,
CAST
(
    CASE
    WHEN SD.IsActiveStatus = 1
    AND COALESCE(SA.TotalOrders, 0) > 0
    THEN 1
    ELSE 0
    END AS BIT
) AS RequiresOperationalAttention,
CAST
(
    CASE
    WHEN COALESCE
    (
        SA.FinanciallyInconsistentOrders, 0
    ) = 0
    AND COALESCE
    (
        SA.StatusHistoryInconsistentOrders, 0
    ) = 0
    AND COALESCE
    (
        SA.OrdersWithMissingRequiredAddresses, 0
    ) = 0
    THEN 1
    ELSE 0
    END AS BIT
) AS IsDataConsistent,

-- CAMPAIGN FINANCIAL METRICS
COALESCE(SA.TotalBaseProductDiscountAmount, 0) AS TotalBaseProductDiscountAmount,
COALESCE(SA.TotalCampaignDiscountAmount, 0) AS TotalCampaignDiscountAmount,
COALESCE(SA.TotalBaseShippingAmount, 0) AS TotalBaseShippingAmount,
COALESCE(SA.TotalShippingDiscountAmount, 0) AS TotalShippingDiscountAmount,
COALESCE(SA.TotalCampaignSavings, 0) AS TotalCampaignSavings,
COALESCE(SA.TotalOrderSavings, 0) AS TotalOrderSavings,
COALESCE(SA.TotalNetProductRevenueBeforeCampaign, 0) AS TotalNetProductRevenueBeforeCampaign,
COALESCE(SA.PotentialGrossProfitBeforeCampaign, 0) AS PotentialGrossProfitBeforeCampaign,
COALESCE(SA.TotalCampaignGrossProfitReduction, 0) AS TotalCampaignGrossProfitReduction,
COALESCE(SA.TotalEstimatedReturnedProductAmount, 0) AS TotalEstimatedReturnedProductAmount,
COALESCE(SA.CampaignDiscountedOrders, 0) AS CampaignDiscountedOrders,
COALESCE(SA.ShippingDiscountedOrders, 0) AS ShippingDiscountedOrders,
COALESCE(SA.CampaignInducedLossOrders, 0) AS CampaignInducedLossOrders,
COALESCE(SA.CompletedCampaignSavings, 0) AS CompletedCampaignSavings,
COALESCE(SA.CancelledCampaignSavings, 0) AS CancelledCampaignSavings,
CAST(SA.CampaignDiscountedOrders * 100.0 / NULLIF(SA.TotalOrders, 0) AS DECIMAL(19,2)) AS CampaignDiscountedOrderRate,
CAST(CAST(SA.TotalCampaignDiscountAmount AS DECIMAL(28,6)) / NULLIF(CAST(SA.TotalNetProductRevenueBeforeCampaign AS DECIMAL(28,2)), 0) * 100 AS DECIMAL(19,2)) AS EffectiveCampaignDiscountRate,
CAST(CAST(SA.TotalShippingDiscountAmount AS DECIMAL(28,6)) / NULLIF(CAST(SA.TotalBaseShippingAmount AS DECIMAL(28,2)), 0) * 100 AS DECIMAL(19,2)) AS ShippingDiscountRate,
CAST(CASE WHEN COALESCE(SA.FinanciallyInconsistentOrders, 0) = 0
    AND COALESCE(SA.TotalDiscountAmount, 0) = CAST(COALESCE(SA.TotalBaseProductDiscountAmount, 0) AS DECIMAL(28,2)) + CAST(COALESCE(SA.TotalCampaignDiscountAmount, 0) AS DECIMAL(28,2))
    AND COALESCE(SA.TotalShippingAmount, 0) = CAST(COALESCE(SA.TotalBaseShippingAmount, 0) AS DECIMAL(28,2)) - CAST(COALESCE(SA.TotalShippingDiscountAmount, 0) AS DECIMAL(28,2))
    AND COALESCE(SA.TotalCampaignSavings, 0) = CAST(COALESCE(SA.TotalCampaignDiscountAmount, 0) AS DECIMAL(28,2)) + CAST(COALESCE(SA.TotalShippingDiscountAmount, 0) AS DECIMAL(28,2))
    AND COALESCE(SA.TotalCampaignGrossProfitReduction, 0) = COALESCE(SA.TotalCampaignDiscountAmount, 0)
    THEN 1 ELSE 0 END AS BIT) AS IsCampaignFinanciallyConsistent
FROM StatusDefinitions AS SD
CROSS JOIN AvailableCurrencies AS AC
LEFT JOIN StatusAggregation AS SA
ON SD.StatusCode = SA.OrderStatus
AND AC.CurrencyCode = SA.CurrencyCode
LEFT JOIN CurrencyTotals AS CT
ON AC.CurrencyCode = CT.CurrencyCode;

GO
-- STATUS FINANCIAL INTEGRATION VERIFICATION
SELECT CurrencyCode, OrderStatus, TotalOrders, TotalOrderValue,
       TotalCampaignDiscountAmount, TotalShippingDiscountAmount,
       TotalCampaignSavings, CampaignDiscountedOrders,
       PotentialGrossProfitBeforeCampaign, PotentialGrossProfit,
       IsCampaignFinanciallyConsistent, IsDataConsistent
FROM dbo.vw_OrderStatusSummary
ORDER BY CurrencyCode, StatusSortOrder;
GO

SELECT CurrencyCode, COUNT_BIG(*) AS StatusRecords,
       SUM(TotalOrders) AS TotalOrders,
       MAX(CurrencyTotalOrders) AS CurrencyTotalOrders,
       SUM(CampaignDiscountedOrders) AS CampaignDiscountedOrders,
       SUM(FinanciallyInconsistentOrders) AS FinanciallyInconsistentOrders,
       CASE WHEN COUNT_BIG(*) = 10
            AND SUM(TotalOrders) = MAX(CurrencyTotalOrders)
            AND MIN(CAST(IsCampaignFinanciallyConsistent AS INT)) = 1
            THEN 'PASSED' ELSE 'FAILED' END AS FinancialIntegrationStatus
FROM dbo.vw_OrderStatusSummary
GROUP BY CurrencyCode;
GO
