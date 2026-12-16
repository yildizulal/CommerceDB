USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_CompanyOrderSummary
-- MODULE: Order Reporting
-- GRANULARITY: One row per currency
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_CompanyOrderSummary
AS

--------------------------------------------------
-- 01. AVAILABLE CURRENCIES
--------------------------------------------------

WITH AvailableCurrencies AS
(
    SELECT DISTINCT CurrencyCode
    FROM dbo.Orders

    UNION ALL

    SELECT CAST('TRY' AS CHAR(3))

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Orders
    )
),

--------------------------------------------------
-- 02. COMPANY ORDER STATISTICS
--------------------------------------------------

OrderAggregation AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalOrders,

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

        --------------------------------------------------
        -- HISTORICAL ORDER STATISTICS
        --------------------------------------------------

        SUM
        (
            CASE WHEN ConfirmedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyConfirmedOrders,

        SUM
        (
            CASE WHEN ShippedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyShippedOrders,

        SUM
        (
            CASE WHEN DeliveredAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyDeliveredOrders,

        SUM
        (
            CASE WHEN CompletedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyCompletedOrders,

        --------------------------------------------------
        -- QUANTITY STATISTICS
        --------------------------------------------------

        SUM(CAST(TotalOrderItems AS BIGINT))
            AS TotalOrderItems,

        SUM(CAST(TotalOrderedQuantity AS BIGINT))
            AS TotalOrderedQuantity,

        SUM(CAST(TotalReservedQuantity AS BIGINT))
            AS TotalReservedQuantity,

        SUM(CAST(TotalShippedQuantity AS BIGINT))
            AS TotalShippedQuantity,

        SUM(CAST(TotalReturnedQuantity AS BIGINT))
            AS TotalReturnedQuantity,

        SUM(CAST(NetShippedQuantity AS BIGINT))
            AS NetShippedQuantity,

        SUM(CAST(RemainingShipmentQuantity AS BIGINT))
            AS RemainingShipmentQuantity,

        SUM(CAST(IsMultiWarehouseOrder AS BIGINT))
            AS MultiWarehouseOrders,

        SUM(CAST(HasActiveReservation AS BIGINT))
            AS OrdersWithActiveReservations,

        --------------------------------------------------
        -- FULFILLMENT DURATIONS
        --------------------------------------------------

        AVG
        (
            CAST
            (
                ConfirmationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageConfirmationSeconds,

        AVG
        (
            CAST
            (
                ProcessingWaitSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageProcessingWaitSeconds,

        AVG
        (
            CAST
            (
                PreparationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AveragePreparationSeconds,

        AVG
        (
            CAST
            (
                DeliveryDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageDeliverySeconds,

        AVG
        (
            CAST
            (
                OrderLifecycleSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageOrderLifecycleSeconds,

        AVG
        (
            CAST
            (
                ActiveOrderAgeSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageActiveOrderAgeSeconds,

        --------------------------------------------------
        -- OPERATIONAL SLA MONITORING
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OrderStatus = 'PENDING'

                 AND DATEDIFF_BIG
                 (
                     SECOND,
                     OrderDate,
                     SYSUTCDATETIME()
                 ) > 24 * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverduePendingOrders,

        SUM
        (
            CASE

                WHEN OrderStatus = 'PROCESSING'

                 AND DATEDIFF_BIG
                 (
                     SECOND,
                     ProcessingAt,
                     SYSUTCDATETIME()
                 ) > 48 * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverdueProcessingOrders,

        SUM
        (
            CASE

                WHEN OrderStatus = 'SHIPPED'

                 AND DATEDIFF_BIG
                 (
                     SECOND,
                     ShippedAt,
                     SYSUTCDATETIME()
                 ) > 72 * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverdueShippedOrders,

        SUM
        (
            CASE

                WHEN DeliveredAt IS NOT NULL

                 AND DeliveryDurationSeconds <= 72 * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OnTimeDeliveredOrders,

        --------------------------------------------------
        -- REPORTING DATES
        --------------------------------------------------

        MIN(OrderDate)
            AS FirstOrderDate,

        MAX(OrderDate)
            AS LastOrderDate,

        MAX(ShippedAt)
            AS LastShipmentDate,

        MAX(DeliveredAt)
            AS LastDeliveryDate,

        MAX(CompletedAt)
            AS LastHistoricalCompletionDate,

        MIN
        (
            CASE WHEN IsActiveOrder = 1
                THEN OrderDate
            END
        ) AS OldestActiveOrderDate,

        --------------------------------------------------
        -- DATA INTEGRITY
        --------------------------------------------------

        SUM
        (
            CASE WHEN IsFinanciallyConsistent = 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS FinanciallyInconsistentOrders,

        SUM
        (
            CASE WHEN IsStatusHistoryConsistent = 0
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
        ) AS OrdersWithMissingRequiredAddresses

    FROM dbo.vw_OrderOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 03. CUSTOMER PERFORMANCE
--------------------------------------------------

CustomerAggregation AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS OrderingCustomers,

        SUM
        (
            CASE WHEN CompletedOrders > 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PurchasingCustomers,

        SUM(CAST(IsRepeatCustomer AS BIGINT))
            AS RepeatCustomers,

        SUM(CAST(HasActiveOrders AS BIGINT))
            AS CustomersWithActiveOrders,

        SUM(CAST(HasCancellationHistory AS BIGINT))
            AS CustomersWithCancellationHistory,

        SUM(CAST(HasReturnHistory AS BIGINT))
            AS CustomersWithReturnHistory,

        SUM(CAST(IsProfitableCustomer AS BIGINT))
            AS ProfitableCustomers

    FROM dbo.vw_CustomerOrderSummary

    WHERE HasOrders = 1

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 04. COMPANY CUSTOMER BASE
--------------------------------------------------

CustomerBase AS
(
    SELECT

        COUNT_BIG(*) AS CompanyTotalCustomers,

        COALESCE
        (
            SUM
            (
                CASE WHEN U.IsActive = 1
                    THEN CAST(1 AS BIGINT)
                    ELSE 0
                END
            ),
            0
        ) AS CompanyActiveCustomers

    FROM dbo.Customers AS C

    INNER JOIN dbo.Users AS U
        ON C.UserId = U.UserId
),

--------------------------------------------------
-- 05. PRODUCT AND WAREHOUSE PERFORMANCE
--------------------------------------------------

ProductAggregation AS
(
    SELECT

        CurrencyCode,

        COUNT(DISTINCT ProductId)
            AS DistinctOrderedProducts,

        COUNT
        (
            DISTINCT CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN ProductId
            END
        ) AS DistinctSoldProducts,

        COUNT(DISTINCT WarehouseId)
            AS UsedWarehouses,

        COUNT
        (
            DISTINCT CASE

                WHEN OrderStatus IN
                (
                    'PENDING',
                    'CONFIRMED',
                    'PROCESSING',
                    'SHIPPED',
                    'DELIVERED'
                )

                    THEN WarehouseId

            END
        ) AS WarehousesWithActiveOrders,

        SUM(CAST(CompletedSalesQuantity AS BIGINT))
            AS CompletedSalesQuantity,

        SUM(CAST(CancelledQuantity AS BIGINT))
            AS CancelledQuantity,

        SUM
        (
            CASE WHEN OrderStatus = 'PENDING'
                THEN CAST(OrderedQuantity AS BIGINT)
                ELSE 0
            END
        ) AS PendingReservationQuantity,

        SUM
        (
            CASE

                WHEN OrderStatus IN
                (
                    'CONFIRMED',
                    'PROCESSING'
                )

                    THEN CAST(OrderedQuantity AS BIGINT)

                ELSE 0

            END
        ) AS RequiredReservationQuantity

    FROM dbo.vw_OrderItemDetails

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 06. CANCELLATION AND RETURN IMPACT
--------------------------------------------------

ClosureAggregation AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG
        (
            CASE

                WHEN OrderStatus IN
                (
                    'CANCELLED',
                    'RETURNED',
                    'DELIVERY_FAILED'
                )

                    THEN 1

            END

        ) AS ClosedUnsuccessfulOrders,

        SUM
        (
            CASE

                WHEN OrderStatus IN
                (
                    'CANCELLED',
                    'RETURNED',
                    'DELIVERY_FAILED'
                )

                    THEN ClosedUnsuccessfulOrderValue

                ELSE 0

            END

        ) AS ClosedUnsuccessfulOrderValue,

        SUM(UnrealizedNetProductRevenue)
            AS UnrealizedNetProductRevenue,

        SUM(UnrealizedGrossProfit)
            AS UnrealizedGrossProfit,

        SUM(ReleasedReservationQuantity)
            AS ReleasedReservationQuantity,

        SUM(RestockedQuantity)
            AS RestockedQuantity,

        SUM(RecoveredInventoryCost)
            AS RecoveredInventoryCost,

        SUM
        (
            CASE

                WHEN IsInventoryConsistent = 0

                  OR IsClosureHistoryConsistent = 0

                  OR IsClosureReasonConsistent = 0

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS InconsistentClosedOrders

    FROM dbo.vw_OrderCancellationReturnSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 07. STATUS HISTORY AUDIT
--------------------------------------------------

HistoryAggregation AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalStatusHistoryRecords,

        SUM
        (
            CASE

                WHEN IsStatusChainConsistent = 0

                  OR IsValidTransition = 0

                  OR IsTimestampConsistent = 0

                  OR IsCurrentStatusConsistent = 0

                  OR IsActorConsistent = 0

                  OR IsReasonConsistent = 0

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS InconsistentHistoryRecords

    FROM dbo.vw_OrderStatusHistory

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 08. MISSING STATUS HISTORY AUDIT
--------------------------------------------------

MissingHistoryAggregation AS
(
    SELECT

        O.CurrencyCode,

        COUNT_BIG(*) AS OrdersWithoutStatusHistory

    FROM dbo.Orders AS O

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.OrderStatusHistory AS H

        WHERE H.OrderId = O.OrderId
    )

    GROUP BY O.CurrencyCode
),

--------------------------------------------------
-- 09. COMPANY SUMMARY BASE
--------------------------------------------------

CompanySummary AS
(
    SELECT

        AC.CurrencyCode,

        --------------------------------------------------
        -- ORDER STATISTICS
        --------------------------------------------------

        COALESCE(OA.TotalOrders, 0)
            AS TotalOrders,

        COALESCE(OA.ActiveOrders, 0)
            AS ActiveOrders,

        COALESCE(OA.CompletedOrders, 0)
            AS CompletedOrders,

        COALESCE(OA.CancelledOrders, 0)
            AS CancelledOrders,

        COALESCE(OA.ReturnedOrders, 0)
            AS ReturnedOrders,

        COALESCE(OA.PendingOrders, 0)
            AS PendingOrders,

        COALESCE(OA.ConfirmedOrders, 0)
            AS ConfirmedOrders,

        COALESCE(OA.ProcessingOrders, 0)
            AS ProcessingOrders,

        COALESCE(OA.ShippedOrders, 0)
            AS ShippedOrders,

        COALESCE(OA.DeliveredOrders, 0)
            AS DeliveredOrders,

        COALESCE(OA.HistoricallyConfirmedOrders, 0)
            AS HistoricallyConfirmedOrders,

        COALESCE(OA.HistoricallyShippedOrders, 0)
            AS HistoricallyShippedOrders,

        COALESCE(OA.HistoricallyDeliveredOrders, 0)
            AS HistoricallyDeliveredOrders,

        COALESCE(OA.HistoricallyCompletedOrders, 0)
            AS HistoricallyCompletedOrders,

        --------------------------------------------------
        -- CUSTOMER STATISTICS
        --------------------------------------------------

        CB.CompanyTotalCustomers,

        CB.CompanyActiveCustomers,

        COALESCE(CA.OrderingCustomers, 0)
            AS OrderingCustomers,

        COALESCE(CA.PurchasingCustomers, 0)
            AS PurchasingCustomers,

        COALESCE(CA.RepeatCustomers, 0)
            AS RepeatCustomers,

        COALESCE(CA.CustomersWithActiveOrders, 0)
            AS CustomersWithActiveOrders,

        COALESCE(CA.CustomersWithCancellationHistory, 0)
            AS CustomersWithCancellationHistory,

        COALESCE(CA.CustomersWithReturnHistory, 0)
            AS CustomersWithReturnHistory,

        COALESCE(CA.ProfitableCustomers, 0)
            AS ProfitableCustomers,

        --------------------------------------------------
        -- PRODUCT AND QUANTITY STATISTICS
        --------------------------------------------------

        COALESCE(PA.DistinctOrderedProducts, 0)
            AS DistinctOrderedProducts,

        COALESCE(PA.DistinctSoldProducts, 0)
            AS DistinctSoldProducts,

        COALESCE(OA.TotalOrderItems, 0)
            AS TotalOrderItems,

        COALESCE(OA.TotalOrderedQuantity, 0)
            AS TotalOrderedQuantity,

        COALESCE(OA.TotalReservedQuantity, 0)
            AS TotalReservedQuantity,

        COALESCE(OA.TotalShippedQuantity, 0)
            AS TotalShippedQuantity,

        COALESCE(OA.TotalReturnedQuantity, 0)
            AS TotalReturnedQuantity,

        COALESCE(OA.NetShippedQuantity, 0)
            AS NetShippedQuantity,

        COALESCE(OA.RemainingShipmentQuantity, 0)
            AS RemainingShipmentQuantity,

        COALESCE(PA.CompletedSalesQuantity, 0)
            AS CompletedSalesQuantity,

        COALESCE(PA.CancelledQuantity, 0)
            AS CancelledQuantity,

        COALESCE(PA.PendingReservationQuantity, 0)
            AS PendingReservationQuantity,

        COALESCE(PA.RequiredReservationQuantity, 0)
            AS RequiredReservationQuantity,

        --------------------------------------------------
        -- WAREHOUSE OPERATIONS
        --------------------------------------------------

        COALESCE(PA.UsedWarehouses, 0)
            AS UsedWarehouses,

        COALESCE(PA.WarehousesWithActiveOrders, 0)
            AS WarehousesWithActiveOrders,

        COALESCE(OA.MultiWarehouseOrders, 0)
            AS MultiWarehouseOrders,

        COALESCE(OA.OrdersWithActiveReservations, 0)
            AS OrdersWithActiveReservations,

        --------------------------------------------------
        -- FINANCIAL PERFORMANCE
        --------------------------------------------------

        COALESCE(FS.TotalPlacedSubtotal, 0)
            AS TotalPlacedSubtotal,

        COALESCE(FS.TotalPlacedDiscountAmount, 0)
            AS TotalPlacedDiscountAmount,

        COALESCE(FS.TotalPlacedOrderValue, 0)
            AS TotalPlacedOrderValue,

        COALESCE(FS.ActiveOrderValue, 0)
            AS ActiveOrderValue,

        COALESCE(FS.CompletedOrderValue, 0)
            AS CompletedOrderValue,

        COALESCE(FS.CompletedNetProductRevenue, 0)
            AS CompletedNetProductRevenue,

        COALESCE(FS.CompletedProductCost, 0)
            AS CompletedProductCost,

        COALESCE(FS.CompletedGrossProfit, 0)
            AS CompletedGrossProfit,

        COALESCE(FS.CompletedDiscountAmount, 0)
            AS CompletedDiscountAmount,

        COALESCE(FS.CompletedTaxAmount, 0)
            AS CompletedTaxAmount,

        COALESCE(FS.CompletedShippingAmount, 0)
            AS CompletedShippingAmount,

        COALESCE(FS.CancelledOrderValue, 0)
            AS CancelledOrderValue,

        COALESCE(FS.ReturnedOrderValue, 0)
            AS ReturnedOrderValue,

        COALESCE(FS.FulfilledOrderValue, 0)
            AS FulfilledOrderValue,

        COALESCE(FS.FulfilledGrossProfit, 0)
            AS FulfilledGrossProfit,

        FS.AveragePlacedOrderValue,

        FS.AverageCompletedOrderValue,

        FS.CompletedGrossProfitMargin,

        FS.CompletedMarkupPercentage,

        FS.CompletedDiscountRate,

        FS.ProfitableCompletedOrderRate,

        --------------------------------------------------
        -- CANCELLATION AND RETURN IMPACT
        --------------------------------------------------

        COALESCE(CL.ClosedUnsuccessfulOrders, 0)
            AS ClosedUnsuccessfulOrders,

        COALESCE(CL.ClosedUnsuccessfulOrderValue, 0)
            AS ClosedUnsuccessfulOrderValue,

        COALESCE(CL.UnrealizedNetProductRevenue, 0)
            AS UnrealizedNetProductRevenue,

        COALESCE(CL.UnrealizedGrossProfit, 0)
            AS UnrealizedGrossProfit,

        COALESCE(CL.ReleasedReservationQuantity, 0)
            AS ReleasedReservationQuantity,

        COALESCE(CL.RestockedQuantity, 0)
            AS RestockedQuantity,

        COALESCE(CL.RecoveredInventoryCost, 0)
            AS RecoveredInventoryCost,

        --------------------------------------------------
        -- FULFILLMENT DURATIONS
        --------------------------------------------------

        CAST
        (
            OA.AverageConfirmationSeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AverageConfirmationHours,

        CAST
        (
            OA.AverageProcessingWaitSeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AverageProcessingWaitHours,

        CAST
        (
            OA.AveragePreparationSeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AveragePreparationHours,

        CAST
        (
            OA.AverageDeliverySeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AverageDeliveryHours,

        CAST
        (
            OA.AverageOrderLifecycleSeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AverageOrderLifecycleHours,

        CAST
        (
            OA.AverageActiveOrderAgeSeconds / 3600.0
            AS DECIMAL(19,2)
        ) AS AverageActiveOrderAgeHours,

        --------------------------------------------------
        -- SLA STATISTICS
        --------------------------------------------------

        COALESCE(OA.OverduePendingOrders, 0)
            AS OverduePendingOrders,

        COALESCE(OA.OverdueProcessingOrders, 0)
            AS OverdueProcessingOrders,

        COALESCE(OA.OverdueShippedOrders, 0)
            AS OverdueShippedOrders,

        COALESCE(OA.OverduePendingOrders, 0)

        + COALESCE(OA.OverdueProcessingOrders, 0)

        + COALESCE(OA.OverdueShippedOrders, 0)

            AS TotalOverdueOrders,

        COALESCE(OA.OnTimeDeliveredOrders, 0)
            AS OnTimeDeliveredOrders,

        --------------------------------------------------
        -- AUDIT STATISTICS
        --------------------------------------------------

        COALESCE(HA.TotalStatusHistoryRecords, 0)
            AS TotalStatusHistoryRecords,

        COALESCE(HA.InconsistentHistoryRecords, 0)
            AS InconsistentHistoryRecords,

        COALESCE(MH.OrdersWithoutStatusHistory, 0)
            AS OrdersWithoutStatusHistory,

        COALESCE(OA.FinanciallyInconsistentOrders, 0)
            AS FinanciallyInconsistentOrders,

        COALESCE(OA.StatusHistoryInconsistentOrders, 0)
            AS StatusHistoryInconsistentOrders,

        COALESCE(OA.OrdersWithMissingRequiredAddresses, 0)
            AS OrdersWithMissingRequiredAddresses,

        COALESCE(CL.InconsistentClosedOrders, 0)
            AS InconsistentClosedOrders,

        COALESCE
        (
            FS.IsFinanciallyConsistent,
            CAST(1 AS BIT)
        ) AS IsFinanciallyConsistent,

        --------------------------------------------------
        -- REPORTING DATES
        --------------------------------------------------

        OA.FirstOrderDate,

        OA.LastOrderDate,

        OA.LastShipmentDate,

        OA.LastDeliveryDate,

        OA.LastHistoricalCompletionDate,

        OA.OldestActiveOrderDate,

        --------------------------------------------------
        -- EXTENDED ORDER STATUS STATISTICS
        --------------------------------------------------

        COALESCE(FS.PartiallyReturnedOrders, 0)
            AS PartiallyReturnedOrders,

        COALESCE(FS.DeliveryFailedOrders, 0)
            AS DeliveryFailedOrders,

        COALESCE(FS.PartiallyReturnedOrderValue, 0)
            AS PartiallyReturnedOrderValue,

        COALESCE(FS.DeliveryFailedOrderValue, 0)
            AS DeliveryFailedOrderValue,

        --------------------------------------------------
        -- CAMPAIGN FINANCIAL PERFORMANCE
        --------------------------------------------------

        COALESCE(FS.TotalPlacedBaseProductDiscountAmount, 0)
            AS TotalPlacedBaseProductDiscountAmount,

        COALESCE(FS.TotalPlacedCampaignDiscountAmount, 0)
            AS TotalPlacedCampaignDiscountAmount,

        COALESCE(FS.TotalPlacedBaseShippingAmount, 0)
            AS TotalPlacedBaseShippingAmount,

        COALESCE(FS.TotalPlacedShippingDiscountAmount, 0)
            AS TotalPlacedShippingDiscountAmount,

        COALESCE(FS.TotalPlacedShippingAmount, 0)
            AS TotalPlacedShippingAmount,

        COALESCE(FS.TotalPlacedCampaignSavings, 0)
            AS TotalPlacedCampaignSavings,

        COALESCE(FS.TotalPlacedOrderSavings, 0)
            AS TotalPlacedOrderSavings,

        COALESCE(FS.TotalPlacedNetProductRevenue, 0)
            AS TotalPlacedNetProductRevenue,

        COALESCE(FS.TotalPlacedNetRevenueBeforeCampaign, 0)
            AS TotalPlacedNetRevenueBeforeCampaign,

        --------------------------------------------------
        -- CAMPAIGN PROFITABILITY
        --------------------------------------------------

        COALESCE(FS.TotalPotentialGrossProfitBeforeCampaign, 0)
            AS TotalPotentialGrossProfitBeforeCampaign,

        COALESCE(FS.TotalPotentialGrossProfit, 0)
            AS TotalPotentialGrossProfit,

        COALESCE(FS.TotalCampaignGrossProfitReduction, 0)
            AS TotalCampaignGrossProfitReduction,

        COALESCE(FS.CampaignInducedLossOrders, 0)
            AS CampaignInducedLossOrders,

        --------------------------------------------------
        -- CAMPAIGN ORDER STATISTICS
        --------------------------------------------------

        COALESCE(FS.CampaignDiscountedOrders, 0)
            AS CampaignDiscountedOrders,

        COALESCE(FS.ShippingDiscountedOrders, 0)
            AS ShippingDiscountedOrders,

        COALESCE(FS.CompletedCampaignDiscountedOrders, 0)
            AS CompletedCampaignDiscountedOrders,

        --------------------------------------------------
        -- COMPLETED CAMPAIGN PERFORMANCE
        --------------------------------------------------

        COALESCE(FS.CompletedBaseProductDiscountAmount, 0)
            AS CompletedBaseProductDiscountAmount,

        COALESCE(FS.CompletedCampaignDiscountAmount, 0)
            AS CompletedCampaignDiscountAmount,

        COALESCE(FS.CompletedBaseShippingAmount, 0)
            AS CompletedBaseShippingAmount,

        COALESCE(FS.CompletedShippingDiscountAmount, 0)
            AS CompletedShippingDiscountAmount,

        COALESCE(FS.CompletedCampaignSavings, 0)
            AS CompletedCampaignSavings,

        COALESCE(FS.CompletedTotalOrderSavings, 0)
            AS CompletedTotalOrderSavings,

        COALESCE(FS.CompletedGrossProfitBeforeCampaign, 0)
            AS CompletedGrossProfitBeforeCampaign,

        COALESCE(FS.CompletedCampaignGrossProfitReduction, 0)
            AS CompletedCampaignGrossProfitReduction,

        --------------------------------------------------
        -- CAMPAIGN LIFECYCLE PERFORMANCE
        --------------------------------------------------

        COALESCE(FS.CancelledCampaignSavings, 0)
            AS CancelledCampaignSavings,

        COALESCE(FS.NonCancelledCampaignSavings, 0)
            AS NonCancelledCampaignSavings,

        COALESCE(FS.TotalEstimatedReturnedProductAmount, 0)
            AS TotalEstimatedReturnedProductAmount,

        --------------------------------------------------
        -- CAMPAIGN PERFORMANCE RATIOS
        --------------------------------------------------

        FS.CampaignDiscountedOrderRate,

        FS.CompletedCampaignDiscountedOrderRate,

        FS.EffectiveCampaignDiscountRate,

        FS.OverallShippingDiscountRate,

        FS.CompletedCampaignProfitReductionRate,

        FS.PartiallyReturnedOrderValuePercentage,

        FS.DeliveryFailedOrderValuePercentage

    FROM AvailableCurrencies AS AC

    CROSS JOIN CustomerBase AS CB

    LEFT JOIN OrderAggregation AS OA
        ON AC.CurrencyCode = OA.CurrencyCode

    LEFT JOIN CustomerAggregation AS CA
        ON AC.CurrencyCode = CA.CurrencyCode

    LEFT JOIN ProductAggregation AS PA
        ON AC.CurrencyCode = PA.CurrencyCode

    LEFT JOIN dbo.vw_OrderFinancialSummary AS FS
        ON AC.CurrencyCode = FS.CurrencyCode

    LEFT JOIN ClosureAggregation AS CL
        ON AC.CurrencyCode = CL.CurrencyCode

    LEFT JOIN HistoryAggregation AS HA
        ON AC.CurrencyCode = HA.CurrencyCode

    LEFT JOIN MissingHistoryAggregation AS MH
        ON AC.CurrencyCode = MH.CurrencyCode
),

--------------------------------------------------
-- 10. COMPANY INTEGRITY ASSESSMENT
--------------------------------------------------

CompanyAssessment AS
(
    SELECT

        CS.*,

        CAST
        (
            CASE

                WHEN CS.IsFinanciallyConsistent = 0

                  OR CS.FinanciallyInconsistentOrders > 0

                  OR CS.StatusHistoryInconsistentOrders > 0

                  OR CS.InconsistentHistoryRecords > 0

                  OR CS.OrdersWithoutStatusHistory > 0

                  OR CS.OrdersWithMissingRequiredAddresses > 0

                  OR CS.InconsistentClosedOrders > 0

                  OR CS.TotalReservedQuantity
                     <> CS.RequiredReservationQuantity

                  --------------------------------------------------
                  -- EXTENDED ORDER STATUS RECONCILIATION
                  --------------------------------------------------

                  OR CS.TotalOrders <>

                     CS.ActiveOrders
                     + CS.CompletedOrders
                     + CS.CancelledOrders
                     + CS.ReturnedOrders
                     + CS.PartiallyReturnedOrders
                     + CS.DeliveryFailedOrders

                    THEN 0

                ELSE 1

            END AS BIT

        ) AS IsOrderDataConsistent

    FROM CompanySummary AS CS
)

--------------------------------------------------
-- 11. FINAL COMPANY ORDER DASHBOARD
--------------------------------------------------

SELECT

    CA.*,

    --------------------------------------------------
    -- ORDER PERFORMANCE RATIOS
    --------------------------------------------------

    CAST
    (
        CA.CompletedOrders * 100.0

        / NULLIF(CA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS OrderCompletionRate,

    CAST
    (
        CA.CancellationRateNumerator * 100.0

        / NULLIF(CA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CancellationRate,

    CAST
    (
        CA.ReturnedOrders * 100.0

        / NULLIF(CA.HistoricallyDeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS OrderReturnRate,

    --------------------------------------------------
    -- CUSTOMER PERFORMANCE RATIOS
    --------------------------------------------------

    CAST
    (
        CA.PurchasingCustomers * 100.0

        / NULLIF(CA.OrderingCustomers, 0)

        AS DECIMAL(19,2)

    ) AS CustomerPurchaseRate,

    CAST
    (
        CA.RepeatCustomers * 100.0

        / NULLIF(CA.PurchasingCustomers, 0)

        AS DECIMAL(19,2)

    ) AS RepeatCustomerRate,

    --------------------------------------------------
    -- INVENTORY AND FULFILLMENT RATIOS
    --------------------------------------------------

    CAST
    (
        CA.TotalReservedQuantity * 100.0

        / NULLIF(CA.RequiredReservationQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ReservationFulfillmentRate,

    CAST
    (
        CA.TotalShippedQuantity * 100.0

        / NULLIF
        (
            CA.TotalOrderedQuantity
            - CA.CancelledQuantity,
            0
        )

        AS DECIMAL(19,2)

    ) AS ShipmentFulfillmentRate,

    CAST
    (
        CA.TotalReturnedQuantity * 100.0

        / NULLIF(CA.TotalShippedQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ProductReturnRate,

    CAST
    (
        CA.HistoricallyDeliveredOrders * 100.0

        / NULLIF(CA.HistoricallyShippedOrders, 0)

        AS DECIMAL(19,2)

    ) AS DeliveryCompletionRate,

    CAST
    (
        CA.OnTimeDeliveredOrders * 100.0

        / NULLIF(CA.HistoricallyDeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS OnTimeDeliveryRate,

    --------------------------------------------------
    -- OPERATIONAL HEALTH
    --------------------------------------------------

    CASE

        WHEN CA.IsOrderDataConsistent = 0
            THEN 'DATA_INCONSISTENCY'

        WHEN CA.TotalOrders = 0
            THEN 'NO_ORDER_ACTIVITY'

        WHEN CA.TotalOverdueOrders > 0
            THEN 'REQUIRES_ATTENTION'

        WHEN CA.ActiveOrders > 0
            THEN 'HEALTHY_ACTIVE_OPERATIONS'

        ELSE 'HEALTHY_NO_ACTIVE_ORDERS'

    END AS CompanyOrderHealthStatus,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE WHEN CA.ActiveOrders > 0
            THEN 1
            ELSE 0
        END AS BIT

    ) AS HasActiveOrders,

    CAST
    (
        CASE WHEN CA.TotalOverdueOrders > 0
            THEN 1
            ELSE 0
        END AS BIT

    ) AS HasOverdueOrders,

    CAST
    (
        CASE WHEN CA.CompletedGrossProfit > 0
            THEN 1
            ELSE 0
        END AS BIT

    ) AS HasProfitableSales,

    --------------------------------------------------
    -- EXTENDED ORDER PERFORMANCE RATIOS
    --------------------------------------------------

    CAST
    (
        CA.PartiallyReturnedOrders * 100.0

        / NULLIF(CA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS PartiallyReturnedOrderRate,

    CAST
    (
        CA.DeliveryFailedOrders * 100.0

        / NULLIF(CA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS DeliveryFailedOrderRate,

    --------------------------------------------------
    -- CAMPAIGN FINANCIAL RATIOS
    --------------------------------------------------

    CAST
    (
        CAST
        (
            CA.CompletedCampaignSavings
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                CA.TotalPlacedCampaignSavings
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS CompletedCampaignSavingsShare,

    CAST
    (
        CAST
        (
            CA.CancelledCampaignSavings
            AS DECIMAL(28,6)
        )

        / NULLIF
        (
            CAST
            (
                CA.TotalPlacedCampaignSavings
                AS DECIMAL(28,2)
            ),
            0
        )

        * 100

        AS DECIMAL(19,2)

    ) AS CancelledCampaignSavingsShare,

    --------------------------------------------------
    -- CAMPAIGN OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN CA.CampaignDiscountedOrders > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignActivity,

    CAST
    (
        CASE
            WHEN CA.CampaignInducedLossOrders > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignInducedLoss,

    CAST
    (
        CASE
            WHEN CA.DeliveryFailedOrders > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasDeliveryFailures,

    CAST
    (
        CASE
            WHEN CA.PartiallyReturnedOrders > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasPartialReturns

FROM
(
    SELECT

        A.*,

        A.CancelledOrders AS CancellationRateNumerator

    FROM CompanyAssessment AS A

) AS CA;

GO

--------------------------------------------------
-- COMPANY FINANCIAL INTEGRATION VERIFICATION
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

    TotalPlacedOrderValue,

    TotalPlacedBaseProductDiscountAmount,
    TotalPlacedCampaignDiscountAmount,
    TotalPlacedShippingDiscountAmount,

    TotalPlacedCampaignSavings,
    TotalPlacedOrderSavings,

    CampaignDiscountedOrders,
    ShippingDiscountedOrders,
    CampaignDiscountedOrderRate,

    CompletedCampaignSavings,
    CancelledCampaignSavings,

    TotalPotentialGrossProfitBeforeCampaign,
    TotalPotentialGrossProfit,
    TotalCampaignGrossProfitReduction,

    CompletedGrossProfitBeforeCampaign,
    CompletedGrossProfit,
    CompletedCampaignGrossProfitReduction,

    FinanciallyInconsistentOrders,

    IsFinanciallyConsistent,
    IsOrderDataConsistent,

    CompanyOrderHealthStatus,

    CASE

        WHEN IsFinanciallyConsistent = 1

            THEN 'PASSED'

        ELSE 'FAILED'

    END AS FinancialIntegrationStatus

FROM dbo.vw_CompanyOrderSummary

ORDER BY CurrencyCode;

GO