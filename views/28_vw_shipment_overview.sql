USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_ShipmentOverview
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_ShipmentOverview
AS

SELECT

    --------------------------------------------------
    -- SHIPMENT INFORMATION
    --------------------------------------------------

    S.ShipmentId,
    S.ShipmentNumber,
    S.ShipmentStatus,
    S.TrackingNumber,
    S.ShippingScope,

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CustomerId,
    O.OrderDate,

    --------------------------------------------------
    -- WAREHOUSE INFORMATION
    --------------------------------------------------

    W.WarehouseId,
    W.WarehouseName,

    --------------------------------------------------
    -- CARRIER AND METHOD INFORMATION
    --------------------------------------------------

    SC.ShippingCarrierId,
    SC.CarrierCode,
    SC.CarrierName,

    SM.ShippingMethodId,
    SM.MethodCode,
    SM.MethodName,
    SM.ServiceType,

    --------------------------------------------------
    -- PACKAGE INFORMATION
    --------------------------------------------------

    S.PackageCount,
    S.PackageWeightKg,

    --------------------------------------------------
    -- SHIPMENT ITEM QUANTITIES
    --------------------------------------------------

    COALESCE(I.TotalShipmentItems, 0)
        AS TotalShipmentItems,

    COALESCE(I.TotalQuantity, 0)
        AS TotalQuantity,

    COALESCE(I.ShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(I.DeliveredQuantity, 0)
        AS TotalDeliveredQuantity,

    COALESCE(I.ReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(I.ShippedQuantity, 0)
        - COALESCE(I.ReturnedQuantity, 0)
        AS NetShippedQuantity,

    CASE
        WHEN S.ShipmentStatus = 'CANCELLED'
            THEN 0
        ELSE
            COALESCE(I.TotalQuantity, 0)
            - COALESCE(I.ShippedQuantity, 0)
    END AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    S.CurrencyCode,
    S.ShippingCharge,
    S.ActualShippingCost,
    S.ShippingGrossProfit,

    S.IsCashOnDelivery,
    S.CashOnDeliveryAmount,

    --------------------------------------------------
    -- DELIVERY INFORMATION
    --------------------------------------------------

    S.RequiresSignature,
    S.DeliveredTo,

    S.EstimatedDeliveryStartDate,
    S.EstimatedDeliveryEndDate,

    CASE

        WHEN S.DeliveredAt IS NOT NULL

        THEN DATEDIFF
        (
            DAY,
            CAST(S.DeliveredAt AS DATE),
            S.EstimatedDeliveryEndDate
        )

        ELSE NULL

    END AS DeliveryScheduleDifferenceDays,

    CASE

        WHEN S.ShipmentStatus IN
        (
            'CANCELLED',
            'RETURNING',
            'RETURNED'
        )
            THEN 'NOT_APPLICABLE'

        WHEN S.DeliveredAt IS NOT NULL
             AND S.EstimatedDeliveryEndDate IS NULL
            THEN 'NO_ESTIMATE'

        WHEN S.DeliveredAt IS NOT NULL
             AND CAST(S.DeliveredAt AS DATE)
                 <= S.EstimatedDeliveryEndDate
            THEN 'ON_TIME'

        WHEN S.DeliveredAt IS NOT NULL
             AND CAST(S.DeliveredAt AS DATE)
                 > S.EstimatedDeliveryEndDate
            THEN 'LATE_DELIVERY'

        WHEN S.EstimatedDeliveryEndDate IS NULL
            THEN 'NO_ESTIMATE'

        WHEN CAST(SYSUTCDATETIME() AS DATE)
             > S.EstimatedDeliveryEndDate
            THEN 'OVERDUE'

        ELSE 'WITHIN_SCHEDULE'

    END AS DeliveryPerformanceStatus,

    --------------------------------------------------
    -- SHIPMENT DURATION
    --------------------------------------------------

    CASE

        WHEN S.ShippedAt IS NOT NULL
             AND S.DeliveredAt IS NOT NULL

        THEN DATEDIFF_BIG
        (
            SECOND,
            S.ShippedAt,
            S.DeliveredAt
        )

        ELSE NULL

    END AS DeliveryDurationSeconds,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN S.ShipmentStatus NOT IN
            (
                'DELIVERED',
                'RETURNED',
                'CANCELLED'
            )
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsActiveShipment,

    CAST
    (
        CASE
            WHEN S.ShipmentStatus IN
            (
                'SHIPPED',
                'IN_TRANSIT',
                'OUT_FOR_DELIVERY'
            )
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsInTransit,

    CAST
    (
        CASE
            WHEN S.ShipmentStatus = 'DELIVERY_FAILED'
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsDeliveryFailed,

    CAST
    (
        CASE
            WHEN S.ShipmentStatus = 'RETURNING'
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsReturning,

    CAST
    (
        CASE
            WHEN S.ShipmentStatus = 'RETURNED'
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsReturned,

    CAST
    (
        CASE
            WHEN S.ShipmentStatus = 'CANCELLED'
            THEN 1
            ELSE 0
        END AS BIT
    ) AS IsCancelled,

    --------------------------------------------------
    -- EXCEPTION INFORMATION
    --------------------------------------------------

    S.DeliveryFailureReason,
    S.CancellationReason,
    S.ReturnReason,
    S.Notes,

    --------------------------------------------------
    -- SHIPMENT LIFECYCLE DATES
    --------------------------------------------------

    S.CreatedAt,
    S.PreparingAt,
    S.ReadyToShipAt,
    S.ShippedAt,
    S.InTransitAt,
    S.OutForDeliveryAt,
    S.DeliveredAt,
    S.DeliveryFailedAt,
    S.ReturningAt,
    S.ReturnedAt,
    S.CancelledAt,
    S.UpdatedAt

FROM dbo.Shipments AS S

INNER JOIN dbo.Orders AS O
    ON S.OrderId = O.OrderId

INNER JOIN dbo.Warehouses AS W
    ON S.WarehouseId = W.WarehouseId

INNER JOIN dbo.ShippingMethods AS SM
    ON S.ShippingMethodId = SM.ShippingMethodId

INNER JOIN dbo.ShippingCarriers AS SC
    ON SM.ShippingCarrierId = SC.ShippingCarrierId

OUTER APPLY
(
    SELECT

        COUNT(*) AS TotalShipmentItems,

        SUM(CAST(SI.Quantity AS BIGINT))
            AS TotalQuantity,

        SUM(CAST(SI.ShippedQuantity AS BIGINT))
            AS ShippedQuantity,

        SUM(CAST(SI.DeliveredQuantity AS BIGINT))
            AS DeliveredQuantity,

        SUM(CAST(SI.ReturnedQuantity AS BIGINT))
            AS ReturnedQuantity

    FROM dbo.ShipmentItems AS SI

    WHERE SI.ShipmentId = S.ShipmentId

) AS I;
GO

PRINT 'vw_ShipmentOverview created successfully.';
GO