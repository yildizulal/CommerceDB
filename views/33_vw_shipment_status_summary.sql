USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_ShipmentStatusSummary
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_ShipmentStatusSummary
AS

WITH ShipmentStatuses AS
(
    SELECT
        StatusCode,
        StatusName,
        StatusCategory,
        DisplayOrder,
        IsTerminalStatus

    FROM
    (
        VALUES

        ('PENDING',
         'Pending',
         'PREPARATION', 1, 0),

        ('PREPARING',
         'Preparing',
         'PREPARATION', 2, 0),

        ('READY_TO_SHIP',
         'Ready to Ship',
         'PREPARATION', 3, 0),

        ('SHIPPED',
         'Shipped',
         'TRANSPORTATION', 4, 0),

        ('IN_TRANSIT',
         'In Transit',
         'TRANSPORTATION', 5, 0),

        ('OUT_FOR_DELIVERY',
         'Out for Delivery',
         'TRANSPORTATION', 6, 0),

        ('DELIVERED',
         'Delivered',
         'SUCCESS', 7, 0),

        ('DELIVERY_FAILED',
         'Delivery Failed',
         'EXCEPTION', 8, 0),

        ('RETURNING',
         'Returning',
         'RETURN', 9, 0),

        ('RETURNED',
         'Returned',
         'RETURN', 10, 1),

        ('CANCELLED',
         'Cancelled',
         'CANCELLATION', 11, 1)

    ) AS S
    (
        StatusCode,
        StatusName,
        StatusCategory,
        DisplayOrder,
        IsTerminalStatus
    )
),

--------------------------------------------------
-- SUPPORTED CURRENCIES
--------------------------------------------------

Currencies AS
(
    SELECT CurrencyCode

    FROM
    (
        VALUES
            ('TRY'),
            ('USD'),
            ('EUR')

    ) AS C(CurrencyCode)
),

--------------------------------------------------
-- SHIPMENT STATUS METRICS
--------------------------------------------------

StatusMetrics AS
(
    SELECT

        ShipmentStatus,
        CurrencyCode,

        --------------------------------------------------
        -- SHIPMENT COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalShipments,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        COUNT(DISTINCT ShippingCarrierId)
            AS TotalCarriers,

        COUNT(DISTINCT WarehouseId)
            AS TotalWarehouses,

        SUM(CAST(IsActiveShipment AS BIGINT))
            AS ActiveShipments,

        SUM(CAST(IsInTransit AS BIGINT))
            AS InTransitShipments,

        --------------------------------------------------
        -- PACKAGE METRICS
        --------------------------------------------------

        SUM(CAST(PackageCount AS BIGINT))
            AS TotalPackages,

        SUM(PackageWeightKg)
            AS TotalPackageWeightKg,

        --------------------------------------------------
        -- PRODUCT QUANTITIES
        --------------------------------------------------

        SUM(TotalShipmentItems)
            AS TotalShipmentItems,

        SUM(TotalQuantity)
            AS TotalAllocatedQuantity,

        SUM(TotalShippedQuantity)
            AS TotalShippedQuantity,

        SUM(TotalDeliveredQuantity)
            AS TotalDeliveredQuantity,

        SUM(TotalReturnedQuantity)
            AS TotalReturnedQuantity,

        SUM(NetShippedQuantity)
            AS NetShippedQuantity,

        SUM(RemainingShipmentQuantity)
            AS RemainingShipmentQuantity,

        --------------------------------------------------
        -- DELIVERY PERFORMANCE
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN DeliveryPerformanceStatus = 'OVERDUE'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS OverdueShipments,

        SUM
        (
            CASE
                WHEN DeliveredAt IS NOT NULL
                     AND EstimatedDeliveryEndDate IS NOT NULL
                     AND CAST(DeliveredAt AS DATE)
                         <= EstimatedDeliveryEndDate

                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS OnTimeDeliveries,

        SUM
        (
            CASE
                WHEN DeliveredAt IS NOT NULL
                     AND EstimatedDeliveryEndDate IS NOT NULL
                     AND CAST(DeliveredAt AS DATE)
                         > EstimatedDeliveryEndDate

                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS LateDeliveries,

        AVG
        (
            CAST
            (
                DeliveryDurationSeconds
                AS DECIMAL(19, 2)
            )

        ) AS AverageDeliverySeconds,

        --------------------------------------------------
        -- TRACKING METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN TrackingNumber IS NOT NULL
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS TrackedShipments,

        --------------------------------------------------
        -- FINANCIAL METRICS
        --------------------------------------------------

        SUM(ShippingCharge)
            AS TotalRecordedShippingCharges,

        SUM
        (
            CASE
                WHEN ShipmentStatus <> 'CANCELLED'
                    THEN ShippingCharge
                ELSE 0
            END

        ) AS TotalShippingCharges,

        SUM(COALESCE(ActualShippingCost, 0))
            AS TotalActualShippingCost,

        COUNT_BIG(ActualShippingCost)
            AS ShipmentsWithKnownCost,

        SUM
        (
            CASE
                WHEN ShipmentStatus <> 'CANCELLED'
                     AND ActualShippingCost IS NOT NULL
                    THEN ShippingGrossProfit
                ELSE 0
            END

        ) AS KnownCostShippingGrossProfit,

        --------------------------------------------------
        -- CASH ON DELIVERY
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN IsCashOnDelivery = 1
                     AND ShipmentStatus <> 'CANCELLED'
                    THEN CAST(1 AS BIGINT)
                ELSE 0
            END

        ) AS CashOnDeliveryShipments,

        SUM
        (
            CASE
                WHEN IsCashOnDelivery = 1
                     AND ShipmentStatus <> 'CANCELLED'
                    THEN CashOnDeliveryAmount
                ELSE 0
            END

        ) AS TotalCashOnDeliveryAmount,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        MIN(CreatedAt)
            AS EarliestShipmentCreatedAt,

        MAX(CreatedAt)
            AS LatestShipmentCreatedAt,

        MAX(UpdatedAt)
            AS LatestShipmentUpdatedAt

    FROM dbo.vw_ShipmentOverview

    GROUP BY
        ShipmentStatus,
        CurrencyCode
),

--------------------------------------------------
-- CURRENCY TOTALS
--------------------------------------------------

CurrencyTotals AS
(
    SELECT

        CurrencyCode,

        SUM(TotalShipments)
            AS CompanyTotalShipments,

        SUM(TotalShippedQuantity)
            AS CompanyTotalShippedQuantity,

        SUM(TotalReturnedQuantity)
            AS CompanyTotalReturnedQuantity

    FROM StatusMetrics

    GROUP BY CurrencyCode
)

SELECT

    --------------------------------------------------
    -- STATUS INFORMATION
    --------------------------------------------------

    S.StatusCode AS ShipmentStatus,
    S.StatusName,
    S.StatusCategory,
    S.DisplayOrder,

    CAST(S.IsTerminalStatus AS BIT)
        AS IsTerminalStatus,

    C.CurrencyCode,

    --------------------------------------------------
    -- SHIPMENT COUNTS
    --------------------------------------------------

    COALESCE(M.TotalShipments, 0)
        AS TotalShipments,

    COALESCE(M.TotalOrders, 0)
        AS TotalOrders,

    COALESCE(M.TotalCarriers, 0)
        AS TotalCarriers,

    COALESCE(M.TotalWarehouses, 0)
        AS TotalWarehouses,

    COALESCE(M.ActiveShipments, 0)
        AS ActiveShipments,

    COALESCE(M.InTransitShipments, 0)
        AS InTransitShipments,

    --------------------------------------------------
    -- STATUS DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        COALESCE(M.TotalShipments, 0) * 100.0
        / NULLIF(T.CompanyTotalShipments, 0)

        AS DECIMAL(9, 2)

    ) AS ShipmentStatusPercentage,

    --------------------------------------------------
    -- PACKAGE METRICS
    --------------------------------------------------

    COALESCE(M.TotalPackages, 0)
        AS TotalPackages,

    COALESCE(M.TotalPackageWeightKg, 0)
        AS TotalPackageWeightKg,

    --------------------------------------------------
    -- PRODUCT QUANTITIES
    --------------------------------------------------

    COALESCE(M.TotalShipmentItems, 0)
        AS TotalShipmentItems,

    COALESCE(M.TotalAllocatedQuantity, 0)
        AS TotalAllocatedQuantity,

    COALESCE(M.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(M.TotalDeliveredQuantity, 0)
        AS TotalDeliveredQuantity,

    COALESCE(M.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(M.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    COALESCE(M.RemainingShipmentQuantity, 0)
        AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- PRODUCT DISTRIBUTION RATES
    --------------------------------------------------

    CAST
    (
        COALESCE(M.TotalShippedQuantity, 0) * 100.0
        / NULLIF(T.CompanyTotalShippedQuantity, 0)

        AS DECIMAL(9, 2)

    ) AS ShippedQuantityPercentage,

    CAST
    (
        COALESCE(M.TotalReturnedQuantity, 0) * 100.0
        / NULLIF(T.CompanyTotalReturnedQuantity, 0)

        AS DECIMAL(9, 2)

    ) AS ReturnedQuantityPercentage,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    COALESCE(M.OverdueShipments, 0)
        AS OverdueShipments,

    COALESCE(M.OnTimeDeliveries, 0)
        AS OnTimeDeliveries,

    COALESCE(M.LateDeliveries, 0)
        AS LateDeliveries,

    CAST
    (
        M.OnTimeDeliveries * 100.0
        / NULLIF
        (
            M.OnTimeDeliveries + M.LateDeliveries,
            0
        )

        AS DECIMAL(9, 2)

    ) AS OnTimeDeliveryRate,

    CAST
    (
        M.AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    --------------------------------------------------
    -- TRACKING METRICS
    --------------------------------------------------

    COALESCE(M.TrackedShipments, 0)
        AS TrackedShipments,

    --------------------------------------------------
    -- FINANCIAL METRICS
    --------------------------------------------------

    COALESCE(M.TotalRecordedShippingCharges, 0)
        AS TotalRecordedShippingCharges,

    COALESCE(M.TotalShippingCharges, 0)
        AS TotalShippingCharges,

    COALESCE(M.TotalActualShippingCost, 0)
        AS TotalActualShippingCost,

    COALESCE(M.ShipmentsWithKnownCost, 0)
        AS ShipmentsWithKnownCost,

    COALESCE(M.KnownCostShippingGrossProfit, 0)
        AS KnownCostShippingGrossProfit,

    --------------------------------------------------
    -- CASH ON DELIVERY
    --------------------------------------------------

    COALESCE(M.CashOnDeliveryShipments, 0)
        AS CashOnDeliveryShipments,

    COALESCE(M.TotalCashOnDeliveryAmount, 0)
        AS TotalCashOnDeliveryAmount,

    --------------------------------------------------
    -- OPERATIONAL PRIORITY
    --------------------------------------------------

    CASE

        WHEN COALESCE(M.TotalShipments, 0) = 0
            THEN 'NO_ACTIVITY'

        WHEN S.StatusCode = 'DELIVERY_FAILED'
            THEN 'CRITICAL'

        WHEN COALESCE(M.OverdueShipments, 0) > 0
            THEN 'HIGH'

        WHEN S.StatusCode = 'RETURNING'
            THEN 'HIGH'

        WHEN S.StatusCode IN
        (
            'PENDING',
            'PREPARING',
            'READY_TO_SHIP'
        )
            THEN 'NORMAL'

        WHEN S.StatusCode IN
        (
            'SHIPPED',
            'IN_TRANSIT',
            'OUT_FOR_DELIVERY'
        )
            THEN 'MONITORING'

        ELSE 'NO_ACTION_REQUIRED'

    END AS OperationalPriority,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    M.EarliestShipmentCreatedAt,
    M.LatestShipmentCreatedAt,
    M.LatestShipmentUpdatedAt

FROM ShipmentStatuses AS S

CROSS JOIN Currencies AS C

LEFT JOIN StatusMetrics AS M
    ON S.StatusCode = M.ShipmentStatus
    AND C.CurrencyCode = M.CurrencyCode

LEFT JOIN CurrencyTotals AS T
    ON C.CurrencyCode = T.CurrencyCode;
GO

PRINT 'vw_ShipmentStatusSummary created successfully.';
GO