USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- CANCEL SHIPMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CancelShipment

    @ShipmentId BIGINT,

    @CancelledByUserId INT,

    @CancellationReason NVARCHAR(500),

    @Notes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- DECLARE VARIABLES
        --------------------------------------------------

        DECLARE

            @Now DATETIME2(0),

            @OrderId BIGINT,

            @WarehouseId INT,

            @OrderStatus VARCHAR(20),

            @ShipmentStatus VARCHAR(25),

            @LastTrackingStatus VARCHAR(25),

            @LastTrackingEventAt DATETIME2(0),

            @ShipmentCreatedAt DATETIME2(0),

            @PreparingAt DATETIME2(0),

            @ReadyToShipAt DATETIME2(0),

            @ShippedAt DATETIME2(0),

            @TrackingNumber NVARCHAR(150),

            @ShippingCharge DECIMAL(19,2),

            @ActualShippingCost DECIMAL(19,2),

            @IsCashOnDelivery BIT,

            @CashOnDeliveryAmount DECIMAL(19,2),

            @TotalItemCount INT,

            @CancelledAllocationQuantity BIGINT,

            @RemainingOrderShipmentQuantity BIGINT,

            @RemainingActiveAllocationQuantity BIGINT,

            @AvailableForReallocationQuantity BIGINT,

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @CancellationReason =
            NULLIF(TRIM(@CancellationReason), N'');

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @CancelledByUserId IS NULL
           OR @CancelledByUserId <= 0
        BEGIN

            THROW 51001,
                'Invalid shipment cancellation parameters.',
                1;

        END;


        IF @CancellationReason IS NULL
        BEGIN

            THROW 51002,
                'Shipment cancellation reason is required.',
                1;

        END;


        --------------------------------------------------
        -- 03. VALIDATE USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON UR.UserId = U.UserId

            INNER JOIN dbo.Roles AS R
                ON R.RoleId = UR.RoleId

            WHERE U.UserId = @CancelledByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 51003,
                'User is not authorized to cancel shipments.',
                1;

        END;


        --------------------------------------------------
        -- 04. IDENTIFY ORDER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Shipments

        WHERE ShipmentId = @ShipmentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 51004,
                'Shipment does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL

           OR @OrderStatus NOT IN
           (
               'CONFIRMED',
               'PROCESSING'
           )
        BEGIN

            THROW 51005,
                'Order status does not allow shipment cancellation.',
                1;

        END;


        --------------------------------------------------
        -- 06. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @WarehouseId = WarehouseId,

            @ShipmentCreatedAt = CreatedAt,

            @PreparingAt = PreparingAt,

            @ReadyToShipAt = ReadyToShipAt,

            @ShippedAt = ShippedAt,

            @TrackingNumber = TrackingNumber,

            @ShippingCharge = ShippingCharge,

            @ActualShippingCost = ActualShippingCost,

            @IsCashOnDelivery = IsCashOnDelivery,

            @CashOnDeliveryAmount = CashOnDeliveryAmount

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus NOT IN
           (
               'PENDING',
               'PREPARING',
               'READY_TO_SHIP'
           )

           OR @ShippedAt IS NOT NULL
        BEGIN

            THROW 51006,
                'Only undispatched shipments can be cancelled.',
                1;

        END;


        --------------------------------------------------
        -- 07. CALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItemCount = COUNT(*),

            @CancelledAllocationQuantity =

                COALESCE
                (
                    SUM(CAST(Quantity AS BIGINT)),
                    0
                )

        FROM dbo.ShipmentItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 08. VALIDATE SHIPMENT ITEM QUANTITIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems

            WHERE ShipmentId = @ShipmentId

              AND
              (
                  ShippedQuantity <> 0

                  OR DeliveredQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 51007,
                'Shipment contains previously processed items.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE ORDER ITEM CONSISTENCY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI
                WITH (UPDLOCK, HOLDLOCK)

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(CAST(SI.Quantity AS BIGINT)),
                        0
                    ) AS AllocatedQuantity,

                    COALESCE
                    (
                        SUM(CAST(SI.ShippedQuantity AS BIGINT)),
                        0
                    ) AS ShippedQuantity,

                    COALESCE
                    (
                        SUM
                        (
                            CAST(SI.Quantity AS BIGINT)
                            - SI.ShippedQuantity
                        ),
                        0
                    ) AS UnshippedQuantity,

                    COALESCE
                    (
                        SUM(CAST(SI.ReturnedQuantity AS BIGINT)),
                        0
                    ) AS ReturnedQuantity

                FROM dbo.ShipmentItems AS SI
                    WITH (HOLDLOCK)

                INNER JOIN dbo.Shipments AS S

                    ON S.ShipmentId =
                       SI.ShipmentId

                WHERE SI.OrderItemId =
                      OI.OrderItemId

                  AND S.ShipmentStatus <>
                      'CANCELLED'

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND
              (
                  A.AllocatedQuantity >
                      OI.Quantity

                  OR A.ShippedQuantity <>
                     OI.ShippedQuantity

                  OR A.UnshippedQuantity >
                     OI.ReservedQuantity

                  OR A.ReturnedQuantity <>
                     OI.ReturnedQuantity

                  OR CAST(OI.ReservedQuantity AS BIGINT)
                     + OI.ShippedQuantity <> OI.Quantity
              )
        )
        BEGIN

            THROW 51008,
                'Order and shipment allocation quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE TRACKING STATUS HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastTrackingStatus = NewStatus

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND EventType = 'STATUS_CHANGE'

        ORDER BY

            EventAt DESC,

            ShipmentTrackingHistoryId DESC;


        IF @LastTrackingStatus IS NULL

           OR @LastTrackingStatus <>
              @ShipmentStatus
        BEGIN

            THROW 51009,
                'Shipment status and tracking history are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ShipmentCreatedAt > @Now

           OR @PreparingAt > @Now

           OR @ReadyToShipAt > @Now

           OR @LastTrackingEventAt > @Now
        BEGIN

            THROW 51010,
                'Invalid shipment cancellation chronology.',
                1;

        END;


        --------------------------------------------------
        -- 12. CANCEL SHIPMENT
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'CANCELLED',

            CancelledAt = @Now,

            CancellationReason = @CancellationReason,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 13. CREATE TRACKING HISTORY EVENT
        --------------------------------------------------

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,

            PreviousStatus,

            NewStatus,

            EventType,

            EventSource,

            EventDescription,

            Reason,

            IsCustomerVisible,

            ChangedByUserId,

            EventAt,

            CreatedAt
        )

        VALUES
        (
            @ShipmentId,

            @ShipmentStatus,

            'CANCELLED',

            'STATUS_CHANGE',

            'ADMIN',

            N'Shipment has been cancelled before dispatch.',

            @CancellationReason,

            1,

            @CancelledByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 14. CALCULATE REMAINING ORDER QUANTITY
        --------------------------------------------------

        SELECT

            @RemainingOrderShipmentQuantity =

                COALESCE
                (
                    SUM
                    (
                        CAST(Quantity AS BIGINT)
                        - ShippedQuantity
                    ),
                    0
                )

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;


        --------------------------------------------------
        -- 15. CALCULATE REMAINING ACTIVE ALLOCATIONS
        --------------------------------------------------

        SELECT

            @RemainingActiveAllocationQuantity =

                COALESCE
                (
                    SUM
                    (
                        CAST(SI.Quantity AS BIGINT)
                        - SI.ShippedQuantity
                    ),
                    0
                )

        FROM dbo.ShipmentItems AS SI

        INNER JOIN dbo.Shipments AS S

            ON S.ShipmentId =
               SI.ShipmentId

        WHERE S.OrderId = @OrderId

          AND S.ShipmentStatus <> 'CANCELLED';


        --------------------------------------------------
        -- 16. CALCULATE AVAILABLE REALLOCATION
        --------------------------------------------------

        SET @AvailableForReallocationQuantity =

            @RemainingOrderShipmentQuantity
            - @RemainingActiveAllocationQuantity;


        IF @AvailableForReallocationQuantity < 0
        BEGIN

            THROW 51011,
                'Remaining shipment allocations are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 17. UPDATE ORDER TIMESTAMP
        --------------------------------------------------

        UPDATE dbo.Orders

        SET UpdatedAt = @Now

        WHERE OrderId = @OrderId;


        --------------------------------------------------
        -- 18. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 19. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @ShipmentTrackingHistoryId
                AS ShipmentTrackingHistoryId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @ShipmentStatus AS PreviousShipmentStatus,

            'CANCELLED' AS NewShipmentStatus,

            @OrderStatus AS OrderStatus,

            @TrackingNumber AS TrackingNumber,

            @CancellationReason AS CancellationReason,

            @TotalItemCount AS TotalItemCount,

            @CancelledAllocationQuantity
                AS CancelledAllocationQuantity,

            @RemainingOrderShipmentQuantity
                AS RemainingOrderShipmentQuantity,

            @RemainingActiveAllocationQuantity
                AS RemainingActiveAllocationQuantity,

            @AvailableForReallocationQuantity
                AS AvailableForReallocationQuantity,

            @ShippingCharge AS OriginalShippingCharge,

            @ActualShippingCost AS ActualShippingCost,

            @IsCashOnDelivery AS IsCashOnDelivery,

            @CashOnDeliveryAmount AS OriginalCODAmount,

            CAST(1 AS BIT) AS InventoryReservationPreserved,

            CAST(0 AS BIT) AS OrderCancelled,

            CAST(0 AS BIT) AS PaymentRefunded,

            @Now AS CancelledAt,

            'SUCCESS' AS Result;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;

        THROW;

    END CATCH;

END;
GO

PRINT 'usp_CancelShipment created successfully.';
GO