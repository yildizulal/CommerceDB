USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_ShipmentTrackingHistory
-- MODULE: Shipping Management
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_ShipmentTrackingHistory
AS

WITH TrackingEvents AS
(
    SELECT

        H.*,

        --------------------------------------------------
        -- EVENT SEQUENCE
        --------------------------------------------------

        ROW_NUMBER() OVER
        (
            PARTITION BY H.ShipmentId

            ORDER BY
                H.EventAt,
                H.ShipmentTrackingHistoryId

        ) AS EventSequence,

        --------------------------------------------------
        -- PREVIOUS EVENT DATE
        --------------------------------------------------

        LAG(H.EventAt) OVER
        (
            PARTITION BY H.ShipmentId

            ORDER BY
                H.EventAt,
                H.ShipmentTrackingHistoryId

        ) AS PreviousEventAt,

        --------------------------------------------------
        -- NEXT EVENT DATE
        --------------------------------------------------

        LEAD(H.EventAt) OVER
        (
            PARTITION BY H.ShipmentId

            ORDER BY
                H.EventAt,
                H.ShipmentTrackingHistoryId

        ) AS NextEventAt,

        --------------------------------------------------
        -- TOTAL EVENT COUNT
        --------------------------------------------------

        COUNT_BIG(*) OVER
        (
            PARTITION BY H.ShipmentId

        ) AS TotalShipmentEvents

    FROM dbo.ShipmentTrackingHistory AS H
)

SELECT

    --------------------------------------------------
    -- TRACKING EVENT INFORMATION
    --------------------------------------------------

    T.ShipmentTrackingHistoryId,

    T.EventSequence,
    T.TotalShipmentEvents,

    --------------------------------------------------
    -- SHIPMENT INFORMATION
    --------------------------------------------------

    S.ShipmentId,
    S.ShipmentNumber,
    S.TrackingNumber,
    S.ShipmentStatus AS CurrentShipmentStatus,
    S.ShippingScope,

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CustomerId,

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
    -- STATUS TRANSITION
    --------------------------------------------------

    T.PreviousStatus,
    T.NewStatus,

    CASE

        WHEN T.PreviousStatus IS NULL

            THEN CONCAT
            (
                'INITIAL',
                ' -> ',
                T.NewStatus
            )

        ELSE CONCAT
        (
            T.PreviousStatus,
            ' -> ',
            T.NewStatus
        )

    END AS StatusTransition,

    --------------------------------------------------
    -- EVENT DETAILS
    --------------------------------------------------

    T.EventType,
    T.EventSource,
    T.EventDescription,
    T.Reason,

    --------------------------------------------------
    -- LOCATION INFORMATION
    --------------------------------------------------

    T.Country,
    T.City,
    T.District,
    T.LocationName,

    NULLIF
    (
        CONCAT_WS
        (
            ', ',
            T.LocationName,
            T.District,
            T.City,
            T.Country
        ),
        ''
    ) AS FullEventLocation,

    --------------------------------------------------
    -- EXTERNAL CARRIER INFORMATION
    --------------------------------------------------

    T.CarrierEventCode,
    T.ExternalEventId,

    --------------------------------------------------
    -- USER INFORMATION
    --------------------------------------------------

    T.ChangedByUserId,
    T.IsCustomerVisible,

    --------------------------------------------------
    -- EVENT TIMING
    --------------------------------------------------

    T.PreviousEventAt,
    T.EventAt,
    T.NextEventAt,

    DATEDIFF_BIG
    (
        SECOND,
        T.PreviousEventAt,
        T.EventAt

    ) AS SecondsSincePreviousEvent,

    DATEDIFF_BIG
    (
        SECOND,
        T.EventAt,
        T.NextEventAt

    ) AS SecondsUntilNextEvent,

    DATEDIFF_BIG
    (
        SECOND,
        S.CreatedAt,
        T.EventAt

    ) AS SecondsSinceShipmentCreation,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN T.EventSequence = 1
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsFirstEvent,

    CAST
    (
        CASE
            WHEN T.EventSequence = T.TotalShipmentEvents
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsLatestEvent,

    CAST
    (
        CASE
            WHEN T.PreviousStatus IS NULL
                 OR T.PreviousStatus <> T.NewStatus
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsStatusChange,

    CAST
    (
        CASE
            WHEN T.EventType = 'DELIVERY_ATTEMPT'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsDeliveryAttempt,

    CAST
    (
        CASE
            WHEN T.NewStatus = 'DELIVERY_FAILED'

                 AND
                 (
                     T.PreviousStatus IS NULL
                     OR T.PreviousStatus <> T.NewStatus
                 )

                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsFailureEvent,

    CAST
    (
        CASE
            WHEN T.NewStatus IN
            (
                'RETURNING',
                'RETURNED'
            )

            AND
            (
                T.PreviousStatus IS NULL
                OR T.PreviousStatus <> T.NewStatus
            )

                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsReturnEvent,

    CAST
    (
        CASE
            WHEN T.NewStatus IN
            (
                'DELIVERED',
                'RETURNED',
                'CANCELLED'
            )

            AND
            (
                T.PreviousStatus IS NULL
                OR T.PreviousStatus <> T.NewStatus
            )

                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsClosingStatusEvent,

    --------------------------------------------------
    -- RECORD INFORMATION
    --------------------------------------------------

    T.CreatedAt

FROM TrackingEvents AS T

INNER JOIN dbo.Shipments AS S
    ON T.ShipmentId = S.ShipmentId

INNER JOIN dbo.Orders AS O
    ON S.OrderId = O.OrderId

INNER JOIN dbo.Warehouses AS W
    ON S.WarehouseId = W.WarehouseId

INNER JOIN dbo.ShippingMethods AS SM
    ON S.ShippingMethodId = SM.ShippingMethodId

INNER JOIN dbo.ShippingCarriers AS SC
    ON SM.ShippingCarrierId = SC.ShippingCarrierId;
GO

PRINT 'vw_ShipmentTrackingHistory created successfully.';
GO