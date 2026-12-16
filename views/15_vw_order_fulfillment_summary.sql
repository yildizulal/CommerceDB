USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_OrderFulfillmentSummary
-- MODULE: Order Reporting
-- GRANULARITY: One row per warehouse
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_OrderFulfillmentSummary
AS

--------------------------------------------------
-- 01. OPERATIONAL TARGETS
--------------------------------------------------

WITH OperationalTargets AS
(
    SELECT
        24 AS ConfirmationTargetHours,
        48 AS PreparationTargetHours,
        72 AS DeliveryTargetHours
),

--------------------------------------------------
-- 02. WAREHOUSE ORDER AGGREGATION
-- One row per warehouse and order
--------------------------------------------------

WarehouseOrders AS
(
    SELECT

        WarehouseId,

        OrderId,

        COUNT_BIG(*) AS TotalOrderItems,

        SUM(CAST(OrderedQuantity AS BIGINT))
            AS OrderedQuantity,

        SUM(CAST(ReservedQuantity AS BIGINT))
            AS ReservedQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS ShippedQuantity,

        SUM(CAST(ReturnedQuantity AS BIGINT))
            AS ReturnedQuantity,

        SUM(CAST(NetShippedQuantity AS BIGINT))
            AS NetShippedQuantity,

        SUM(CAST(RemainingShipmentQuantity AS BIGINT))
            AS RemainingShipmentQuantity,

        SUM(CAST(CompletedSalesQuantity AS BIGINT))
            AS CompletedSalesQuantity,

        SUM(CAST(CancelledQuantity AS BIGINT))
            AS CancelledQuantity

    FROM dbo.vw_OrderItemDetails

    GROUP BY
        WarehouseId,
        OrderId
),

--------------------------------------------------
-- 03. ORDER FULFILLMENT DATA
--------------------------------------------------

FulfillmentData AS
(
    SELECT

        WO.*,

        O.OrderNumber,

        O.OrderStatus,

        O.CustomerId,

        O.OrderDate,

        O.ConfirmedAt,

        O.ProcessingAt,

        O.ShippedAt,

        O.DeliveredAt,

        O.CompletedAt,

        O.CancelledAt,

        O.ReturnedAt,

        O.IsActiveOrder,

        O.IsMultiWarehouseOrder,

        O.ConfirmationDurationSeconds,

        O.PreparationDurationSeconds,

        O.DeliveryDurationSeconds,

        O.OrderLifecycleSeconds,

        --------------------------------------------------
        -- CONFIRMATION SLA
        --------------------------------------------------

        CASE

            WHEN O.ConfirmedAt IS NOT NULL

            THEN O.ConfirmationDurationSeconds

            WHEN O.OrderStatus = 'PENDING'

            THEN DATEDIFF_BIG
            (
                SECOND,
                O.OrderDate,
                SYSUTCDATETIME()
            )

            ELSE NULL

        END AS ConfirmationElapsedSeconds,

        --------------------------------------------------
        -- PREPARATION SLA
        --------------------------------------------------

        CASE

            WHEN O.ShippedAt IS NOT NULL

            THEN O.PreparationDurationSeconds

            WHEN O.OrderStatus = 'PROCESSING'

            THEN DATEDIFF_BIG
            (
                SECOND,
                O.ProcessingAt,
                SYSUTCDATETIME()
            )

            ELSE NULL

        END AS PreparationElapsedSeconds,

        --------------------------------------------------
        -- DELIVERY SLA
        --------------------------------------------------

        CASE

            WHEN O.DeliveredAt IS NOT NULL

            THEN O.DeliveryDurationSeconds

            WHEN O.OrderStatus = 'SHIPPED'

            THEN DATEDIFF_BIG
            (
                SECOND,
                O.ShippedAt,
                SYSUTCDATETIME()
            )

            ELSE NULL

        END AS DeliveryElapsedSeconds

    FROM WarehouseOrders AS WO

    INNER JOIN dbo.vw_OrderOverview AS O
        ON WO.OrderId = O.OrderId
),

--------------------------------------------------
-- 04. WAREHOUSE FULFILLMENT SUMMARY
--------------------------------------------------

WarehouseAggregation AS
(
    SELECT

        FD.WarehouseId,

        COUNT_BIG(*) AS TotalOrders,

        COUNT(DISTINCT FD.CustomerId)
            AS DistinctCustomers,

        SUM(FD.TotalOrderItems)
            AS TotalOrderItems,

        --------------------------------------------------
        -- ORDER STATUS COUNTS
        --------------------------------------------------

        SUM(CAST(FD.IsActiveOrder AS BIGINT))
            AS ActiveOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'PENDING'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PendingOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'CONFIRMED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ConfirmedOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'PROCESSING'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ProcessingOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'SHIPPED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShippedOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'DELIVERED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DeliveredOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'COMPLETED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CompletedOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'CANCELLED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CancelledOrders,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'RETURNED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ReturnedOrders,

        --------------------------------------------------
        -- HISTORICAL FULFILLMENT COUNTS
        --------------------------------------------------

        SUM
        (
            CASE WHEN FD.ConfirmedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyConfirmedOrders,

        SUM
        (
            CASE WHEN FD.ShippedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyShippedOrders,

        SUM
        (
            CASE WHEN FD.DeliveredAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyDeliveredOrders,

        SUM(CAST(FD.IsMultiWarehouseOrder AS BIGINT))
            AS MultiWarehouseOrders,

        --------------------------------------------------
        -- QUANTITY STATISTICS
        --------------------------------------------------

        SUM(FD.OrderedQuantity)
            AS TotalOrderedQuantity,

        SUM(FD.ReservedQuantity)
            AS TotalReservedQuantity,

        SUM(FD.ShippedQuantity)
            AS TotalShippedQuantity,

        SUM(FD.ReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(FD.NetShippedQuantity)
            AS NetShippedQuantity,

        SUM(FD.RemainingShipmentQuantity)
            AS RemainingShipmentQuantity,

        SUM(FD.CompletedSalesQuantity)
            AS CompletedSalesQuantity,

        SUM(FD.CancelledQuantity)
            AS CancelledQuantity,

        SUM
        (
            CASE
                WHEN FD.OrderStatus IN
                (
                    'CONFIRMED',
                    'PROCESSING'
                )
                THEN FD.OrderedQuantity
                ELSE 0
            END
        ) AS RequiredReservationQuantity,

        SUM
        (
            CASE WHEN FD.OrderStatus = 'PENDING'
                THEN FD.OrderedQuantity
                ELSE 0
            END
        ) AS PendingReservationQuantity,

        --------------------------------------------------
        -- AVERAGE FULFILLMENT DURATIONS
        --------------------------------------------------

        AVG
        (
            CAST
            (
                FD.ConfirmationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageConfirmationSeconds,

        AVG
        (
            CAST
            (
                FD.PreparationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AveragePreparationSeconds,

        AVG
        (
            CAST
            (
                FD.DeliveryDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageDeliverySeconds,

        AVG
        (
            CAST
            (
                FD.OrderLifecycleSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageCompletionSeconds,

        --------------------------------------------------
        -- MAXIMUM FULFILLMENT DURATIONS
        --------------------------------------------------

        MAX(FD.ConfirmationDurationSeconds)
            AS MaximumConfirmationSeconds,

        MAX(FD.PreparationDurationSeconds)
            AS MaximumPreparationSeconds,

        MAX(FD.DeliveryDurationSeconds)
            AS MaximumDeliverySeconds,

        --------------------------------------------------
        -- SLA BREACH COUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN FD.ConfirmationElapsedSeconds >
                     OT.ConfirmationTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS ConfirmationSLABreaches,

        SUM
        (
            CASE

                WHEN FD.PreparationElapsedSeconds >
                     OT.PreparationTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS PreparationSLABreaches,

        SUM
        (
            CASE

                WHEN FD.DeliveryElapsedSeconds >
                     OT.DeliveryTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS DeliverySLABreaches,

        --------------------------------------------------
        -- COMPLETED DELIVERY SLA PERFORMANCE
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN FD.DeliveredAt IS NOT NULL

                 AND FD.DeliveryDurationSeconds <=
                     OT.DeliveryTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OnTimeDeliveredOrders,

        SUM
        (
            CASE

                WHEN FD.DeliveredAt IS NOT NULL

                 AND FD.DeliveryDurationSeconds >
                     OT.DeliveryTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS LateDeliveredOrders,

        --------------------------------------------------
        -- CURRENTLY OVERDUE ORDERS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN FD.OrderStatus = 'PENDING'

                 AND FD.ConfirmationElapsedSeconds >
                     OT.ConfirmationTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverduePendingOrders,

        SUM
        (
            CASE

                WHEN FD.OrderStatus = 'PROCESSING'

                 AND FD.PreparationElapsedSeconds >
                     OT.PreparationTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverdueProcessingOrders,

        SUM
        (
            CASE

                WHEN FD.OrderStatus = 'SHIPPED'

                 AND FD.DeliveryElapsedSeconds >
                     OT.DeliveryTargetHours * 3600

                THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS OverdueShippedOrders,

        --------------------------------------------------
        -- OPERATIONAL DATES
        --------------------------------------------------

        MIN(FD.OrderDate)
            AS FirstOrderDate,

        MAX(FD.OrderDate)
            AS LastOrderDate,

        MAX(FD.ShippedAt)
            AS LastShipmentDate,

        MAX(FD.DeliveredAt)
            AS LastDeliveryDate,

        MIN
        (
            CASE WHEN FD.IsActiveOrder = 1
                THEN FD.OrderDate
            END
        ) AS OldestActiveOrderDate

    FROM FulfillmentData AS FD

    CROSS JOIN OperationalTargets AS OT

    GROUP BY FD.WarehouseId
)

--------------------------------------------------
-- 05. FINAL WAREHOUSE FULFILLMENT SUMMARY
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- WAREHOUSE INFORMATION
    --------------------------------------------------

    W.WarehouseId,

    W.WarehouseCode,

    W.WarehouseName,

    W.Country,

    W.City,

    W.IsActive AS IsWarehouseActive,

    --------------------------------------------------
    -- ORDER STATISTICS
    --------------------------------------------------

    COALESCE(WA.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(WA.DistinctCustomers, 0)
        AS DistinctCustomers,

    COALESCE(WA.TotalOrderItems, 0)
        AS TotalOrderItems,

    COALESCE(WA.ActiveOrders, 0)
        AS ActiveOrders,

    COALESCE(WA.PendingOrders, 0)
        AS PendingOrders,

    COALESCE(WA.ConfirmedOrders, 0)
        AS ConfirmedOrders,

    COALESCE(WA.ProcessingOrders, 0)
        AS ProcessingOrders,

    COALESCE(WA.ShippedOrders, 0)
        AS ShippedOrders,

    COALESCE(WA.DeliveredOrders, 0)
        AS DeliveredOrders,

    COALESCE(WA.CompletedOrders, 0)
        AS CompletedOrders,

    COALESCE(WA.CancelledOrders, 0)
        AS CancelledOrders,

    COALESCE(WA.ReturnedOrders, 0)
        AS ReturnedOrders,

    COALESCE(WA.HistoricallyConfirmedOrders, 0)
        AS HistoricallyConfirmedOrders,

    COALESCE(WA.HistoricallyShippedOrders, 0)
        AS HistoricallyShippedOrders,

    COALESCE(WA.HistoricallyDeliveredOrders, 0)
        AS HistoricallyDeliveredOrders,

    COALESCE(WA.MultiWarehouseOrders, 0)
        AS MultiWarehouseOrders,

    --------------------------------------------------
    -- QUANTITY STATISTICS
    --------------------------------------------------

    COALESCE(WA.TotalOrderedQuantity, 0)
        AS TotalOrderedQuantity,

    COALESCE(WA.TotalReservedQuantity, 0)
        AS TotalReservedQuantity,

    COALESCE(WA.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(WA.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(WA.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(WA.RemainingShipmentQuantity, 0)
        AS RemainingShipmentQuantity,

    COALESCE(WA.CompletedSalesQuantity, 0)
        AS CompletedSalesQuantity,

    COALESCE(WA.CancelledQuantity, 0)
        AS CancelledQuantity,

    COALESCE(WA.RequiredReservationQuantity, 0)
        AS RequiredReservationQuantity,

    COALESCE(WA.PendingReservationQuantity, 0)
        AS PendingReservationQuantity,

    --------------------------------------------------
    -- RESERVATION PERFORMANCE
    --------------------------------------------------

    CAST
    (
        WA.TotalReservedQuantity * 100.0

        / NULLIF(WA.RequiredReservationQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ReservationFulfillmentRate,

    --------------------------------------------------
    -- SHIPMENT PERFORMANCE
    --------------------------------------------------

    CAST
    (
        WA.TotalShippedQuantity * 100.0

        / NULLIF
        (
            WA.TotalOrderedQuantity
            - WA.CancelledQuantity,
            0
        )

        AS DECIMAL(19,2)

    ) AS ShipmentFulfillmentRate,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    CAST
    (
        WA.HistoricallyDeliveredOrders * 100.0

        / NULLIF(WA.HistoricallyShippedOrders, 0)

        AS DECIMAL(19,2)

    ) AS DeliveryCompletionRate,

    --------------------------------------------------
    -- ORDER COMPLETION PERFORMANCE
    --------------------------------------------------

    CAST
    (
        WA.CompletedOrders * 100.0

        / NULLIF(WA.TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS OrderCompletionRate,

    --------------------------------------------------
    -- RETURN PERFORMANCE
    --------------------------------------------------

    CAST
    (
        WA.TotalReturnedQuantity * 100.0

        / NULLIF(WA.TotalShippedQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ProductReturnRate,

    --------------------------------------------------
    -- AVERAGE DURATIONS
    --------------------------------------------------

    CAST
    (
        WA.AverageConfirmationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS AverageConfirmationHours,

    CAST
    (
        WA.AveragePreparationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS AveragePreparationHours,

    CAST
    (
        WA.AverageDeliverySeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS AverageDeliveryHours,

    CAST
    (
        WA.AverageCompletionSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS AverageCompletionHours,

    --------------------------------------------------
    -- MAXIMUM DURATIONS
    --------------------------------------------------

    CAST
    (
        WA.MaximumConfirmationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS MaximumConfirmationHours,

    CAST
    (
        WA.MaximumPreparationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS MaximumPreparationHours,

    CAST
    (
        WA.MaximumDeliverySeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS MaximumDeliveryHours,

    --------------------------------------------------
    -- SLA TARGETS
    --------------------------------------------------

    OT.ConfirmationTargetHours,

    OT.PreparationTargetHours,

    OT.DeliveryTargetHours,

    --------------------------------------------------
    -- SLA STATISTICS
    --------------------------------------------------

    COALESCE(WA.ConfirmationSLABreaches, 0)
        AS ConfirmationSLABreaches,

    COALESCE(WA.PreparationSLABreaches, 0)
        AS PreparationSLABreaches,

    COALESCE(WA.DeliverySLABreaches, 0)
        AS DeliverySLABreaches,

    COALESCE(WA.OnTimeDeliveredOrders, 0)
        AS OnTimeDeliveredOrders,

    COALESCE(WA.LateDeliveredOrders, 0)
        AS LateDeliveredOrders,

    CAST
    (
        WA.OnTimeDeliveredOrders * 100.0

        / NULLIF(WA.HistoricallyDeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS OnTimeDeliveryRate,

    --------------------------------------------------
    -- CURRENT OPERATIONAL DELAYS
    --------------------------------------------------

    COALESCE(WA.OverduePendingOrders, 0)
        AS OverduePendingOrders,

    COALESCE(WA.OverdueProcessingOrders, 0)
        AS OverdueProcessingOrders,

    COALESCE(WA.OverdueShippedOrders, 0)
        AS OverdueShippedOrders,

    COALESCE(WA.OverduePendingOrders, 0)

    + COALESCE(WA.OverdueProcessingOrders, 0)

    + COALESCE(WA.OverdueShippedOrders, 0)

        AS TotalOverdueOrders,

    --------------------------------------------------
    -- OPERATIONAL DATES
    --------------------------------------------------

    WA.FirstOrderDate,

    WA.LastOrderDate,

    WA.LastShipmentDate,

    WA.LastDeliveryDate,

    WA.OldestActiveOrderDate,

    --------------------------------------------------
    -- OPERATIONAL HEALTH
    --------------------------------------------------

    CASE

        WHEN W.IsActive = 0

         AND COALESCE(WA.ActiveOrders, 0) > 0

            THEN 'INACTIVE_WITH_ACTIVE_ORDERS'

        WHEN W.IsActive = 0
            THEN 'INACTIVE_WAREHOUSE'

        WHEN COALESCE(WA.TotalOrders, 0) = 0
            THEN 'NO_ORDER_ACTIVITY'

        WHEN COALESCE(WA.TotalReservedQuantity, 0)
             <> COALESCE(WA.RequiredReservationQuantity, 0)

            THEN 'RESERVATION_MISMATCH'

        WHEN COALESCE(WA.OverduePendingOrders, 0)

             + COALESCE(WA.OverdueProcessingOrders, 0)

             + COALESCE(WA.OverdueShippedOrders, 0) > 0

            THEN 'REQUIRES_ATTENTION'

        WHEN COALESCE(WA.ActiveOrders, 0) > 0
            THEN 'ACTIVE_OPERATIONS'

        ELSE 'NO_ACTIVE_ORDERS'

    END AS OperationalHealthStatus,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN COALESCE(WA.ActiveOrders, 0) > 0
                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasActiveOrders,

    CAST
    (
        CASE

            WHEN COALESCE(WA.OverduePendingOrders, 0)

                 + COALESCE(WA.OverdueProcessingOrders, 0)

                 + COALESCE(WA.OverdueShippedOrders, 0) > 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasOverdueOrders,

    CAST
    (
        CASE

            WHEN COALESCE(WA.TotalReservedQuantity, 0)

                 = COALESCE(WA.RequiredReservationQuantity, 0)

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsReservationConsistent

FROM dbo.Warehouses AS W

CROSS JOIN OperationalTargets AS OT

LEFT JOIN WarehouseAggregation AS WA
    ON W.WarehouseId = WA.WarehouseId;

GO