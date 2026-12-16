USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- DELIVER SHIPMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_DeliverShipment

    @ShipmentId BIGINT,

    @DeliveredByUserId INT,

    @DeliveredTo NVARCHAR(150) = NULL,

    @Country NVARCHAR(100) = NULL,

    @City NVARCHAR(100) = NULL,

    @District NVARCHAR(100) = NULL,

    @LocationName NVARCHAR(200) = NULL,

    @EventDescription NVARCHAR(500) = NULL,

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

            @ShippingMethodId INT,

            @ShippingCarrierId INT,

            @OrderStatus VARCHAR(20),

            @FinalOrderStatus VARCHAR(20),

            @ShipmentStatus VARCHAR(25),

            @LastTrackingStatus VARCHAR(25),

            @LastOrderStatus VARCHAR(20),

            @LastTrackingEventAt DATETIME2(0),

            @LastOrderEventAt DATETIME2(0),

            @ShippedAt DATETIME2(0),

            @OrderShippedAt DATETIME2(0),

            @InTransitAt DATETIME2(0),

            @OutForDeliveryAt DATETIME2(0),

            @DeliveryFailedAt DATETIME2(0),

            @TrackingNumber NVARCHAR(150),

            @SupportsTracking BIT,

            @RequiresSignature BIT,

            @IsCashOnDelivery BIT,

            @CashOnDeliveryAmount DECIMAL(19,2),

            @TotalItemCount INT,

            @TotalDeliveredQuantity BIGINT,

            @TotalOrderQuantity BIGINT,

            @TotalOrderShippedQuantity BIGINT,

            @TotalOrderDeliveredQuantity BIGINT,

            @RemainingOrderDeliveryQuantity BIGINT,

            @RemainingOrderShipmentQuantity BIGINT,

            @IsOrderFullyDelivered BIT,

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @DeliveredTo =
            NULLIF(TRIM(@DeliveredTo), N'');

        SET @Country =
            NULLIF(TRIM(@Country), N'');

        SET @City =
            NULLIF(TRIM(@City), N'');

        SET @District =
            NULLIF(TRIM(@District), N'');

        SET @LocationName =
            NULLIF(TRIM(@LocationName), N'');

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');

        SET @EventDescription =

            COALESCE
            (
                NULLIF(TRIM(@EventDescription), N''),

                N'Shipment has been successfully delivered.'
            );


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @DeliveredByUserId IS NULL
           OR @DeliveredByUserId <= 0
        BEGIN

            THROW 51001,
                'Invalid shipment delivery parameters.',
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

            WHERE U.UserId = @DeliveredByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 51002,
                'User is not authorized to confirm shipment delivery.',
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

            THROW 51003,
                'Shipment does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus,

            @OrderShippedAt = ShippedAt

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL

           OR @OrderStatus NOT IN
           (
               'PROCESSING',
               'SHIPPED'
           )
        BEGIN

            THROW 51004,
                'Order status does not allow shipment delivery.',
                1;

        END;


        --------------------------------------------------
        -- 06. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @WarehouseId = WarehouseId,

            @ShippingMethodId = ShippingMethodId,

            @TrackingNumber = TrackingNumber,

            @RequiresSignature = RequiresSignature,

            @IsCashOnDelivery = IsCashOnDelivery,

            @CashOnDeliveryAmount = CashOnDeliveryAmount,

            @ShippedAt = ShippedAt,

            @InTransitAt = InTransitAt,

            @OutForDeliveryAt = OutForDeliveryAt,

            @DeliveryFailedAt = DeliveryFailedAt

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus NOT IN
           (
               'SHIPPED',
               'IN_TRANSIT',
               'OUT_FOR_DELIVERY'
           )

           OR @ShippedAt IS NULL
        BEGIN

            THROW 51005,
                'Shipment status does not allow delivery confirmation.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE DELIVERY RECIPIENT
        --------------------------------------------------

        IF @RequiresSignature = 1

           AND @DeliveredTo IS NULL
        BEGIN

            THROW 51006,
                'Delivery recipient is required for signature shipments.',
                1;

        END;


        --------------------------------------------------
        -- 08. GET SHIPPING METHOD AND CARRIER
        --------------------------------------------------

        SELECT

            @ShippingCarrierId =
                C.ShippingCarrierId,

            @SupportsTracking =

                CASE

                    WHEN M.SupportsTracking = 1

                     AND C.SupportsTracking = 1

                    THEN 1

                    ELSE 0

                END

        FROM dbo.ShippingMethods AS M
            WITH (HOLDLOCK)

        INNER JOIN dbo.ShippingCarriers AS C
            WITH (HOLDLOCK)

            ON C.ShippingCarrierId =
               M.ShippingCarrierId

        WHERE M.ShippingMethodId =
              @ShippingMethodId;


        IF @ShippingCarrierId IS NULL
        BEGIN

            THROW 51007,
                'Shipping method or carrier does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE TRACKING NUMBER
        --------------------------------------------------

        IF @SupportsTracking = 1

           AND NULLIF(TRIM(@TrackingNumber), N'') IS NULL
        BEGIN

            THROW 51008,
                'Tracking number is required.',
                1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE SHIPPING ADDRESS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses

            WHERE OrderId = @OrderId

              AND AddressType = 'SHIPPING'
        )
        BEGIN

            THROW 51009,
                'Order shipping address is missing.',
                1;

        END;


        --------------------------------------------------
        -- 11. CALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItemCount = COUNT(*),

            @TotalDeliveredQuantity =

                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.ShipmentItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        IF @TotalItemCount = 0

           OR @TotalDeliveredQuantity <= 0
        BEGIN

            THROW 51010,
                'Shipment does not contain dispatched items.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE SHIPMENT ITEM QUANTITIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            WHERE SI.ShipmentId = @ShipmentId

              AND
              (
                  SI.ShippedQuantity <> SI.Quantity

                  OR SI.DeliveredQuantity <> 0

                  OR SI.ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 51011,
                'Shipment item quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE ORDER FULFILLMENT CONSISTENCY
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
                        SUM(CAST(SI.DeliveredQuantity AS BIGINT)),
                        0
                    ) AS DeliveredQuantity,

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

                  OR A.DeliveredQuantity >
                     OI.ShippedQuantity

                  OR A.ReturnedQuantity <>
                     OI.ReturnedQuantity

                  OR CAST(OI.ReservedQuantity AS BIGINT)
                     + OI.ShippedQuantity <> OI.Quantity
              )
        )
        BEGIN

            THROW 51012,
                'Order and shipment fulfillment quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE SHIPMENT TRACKING HISTORY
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

            THROW 51013,
                'Shipment status and tracking history are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE ORDER STATUS HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastOrderStatus = NewStatus,

            @LastOrderEventAt = CreatedAt

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;


        IF @LastOrderStatus IS NULL

           OR @LastOrderStatus <> @OrderStatus
        BEGIN

            THROW 51014,
                'Order status history is inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ShippedAt > @Now

           OR @LastTrackingEventAt > @Now

           OR @LastOrderEventAt > @Now

           OR @OrderShippedAt > @Now

           OR @InTransitAt > @Now

           OR @OutForDeliveryAt > @Now

           OR @DeliveryFailedAt > @Now
        BEGIN

            THROW 51015,
                'Invalid shipment delivery chronology.',
                1;

        END;


        --------------------------------------------------
        -- 17. UPDATE SHIPMENT ITEMS
        --------------------------------------------------

        UPDATE dbo.ShipmentItems

        SET

            DeliveredQuantity = ShippedQuantity,

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 18. UPDATE SHIPMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'DELIVERED',

            DeliveredTo = @DeliveredTo,

            DeliveredAt = @Now,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 19. CREATE SHIPMENT TRACKING EVENT
        --------------------------------------------------

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,

            PreviousStatus,

            NewStatus,

            EventType,

            EventSource,

            Country,

            City,

            District,

            LocationName,

            EventDescription,

            IsCustomerVisible,

            ChangedByUserId,

            EventAt,

            CreatedAt
        )

        VALUES
        (
            @ShipmentId,

            @ShipmentStatus,

            'DELIVERED',

            'STATUS_CHANGE',

            'ADMIN',

            @Country,

            @City,

            @District,

            @LocationName,

            @EventDescription,

            1,

            @DeliveredByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 20. CALCULATE ORDER FULFILLMENT SUMMARY
        --------------------------------------------------

        SELECT

            @TotalOrderQuantity =

                COALESCE
                (
                    SUM(CAST(Quantity AS BIGINT)),
                    0
                ),

            @TotalOrderShippedQuantity =

                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;


        SELECT

            @TotalOrderDeliveredQuantity =

                COALESCE
                (
                    SUM(CAST(SI.DeliveredQuantity AS BIGINT)),
                    0
                )

        FROM dbo.ShipmentItems AS SI

        INNER JOIN dbo.Shipments AS S

            ON S.ShipmentId =
               SI.ShipmentId

        WHERE S.OrderId = @OrderId

          AND S.ShipmentStatus <> 'CANCELLED';


        SET @RemainingOrderShipmentQuantity =

            @TotalOrderQuantity
            - @TotalOrderShippedQuantity;


        SET @RemainingOrderDeliveryQuantity =

            @TotalOrderQuantity
            - @TotalOrderDeliveredQuantity;


        --------------------------------------------------
        -- 21. VALIDATE FINAL ORDER QUANTITIES
        --------------------------------------------------

        IF @TotalOrderQuantity <= 0

           OR @RemainingOrderShipmentQuantity < 0

           OR @RemainingOrderDeliveryQuantity < 0

           OR @TotalOrderDeliveredQuantity >
              @TotalOrderShippedQuantity

           OR
           (
               @OrderStatus = 'SHIPPED'

               AND @RemainingOrderShipmentQuantity <> 0
           )

           OR
           (
               @OrderStatus = 'PROCESSING'

               AND @RemainingOrderShipmentQuantity = 0
           )
        BEGIN

            THROW 51016,
                'Final order fulfillment quantities are invalid.',
                1;

        END;


        --------------------------------------------------
        -- 22. DETERMINE FULL DELIVERY STATUS
        --------------------------------------------------

        SET @IsOrderFullyDelivered = 0;

        SET @FinalOrderStatus = @OrderStatus;


        IF @RemainingOrderDeliveryQuantity = 0

           AND @RemainingOrderShipmentQuantity = 0

           AND @OrderStatus = 'SHIPPED'

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.Shipments

               WHERE OrderId = @OrderId

                 AND ShipmentStatus NOT IN
                 (
                     'DELIVERED',
                     'CANCELLED'
                 )
           )

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.OrderItems

               WHERE OrderId = @OrderId

                 AND ReturnedQuantity > 0
           )

        BEGIN

            SET @IsOrderFullyDelivered = 1;

        END;


        --------------------------------------------------
        -- 23. SYNCHRONIZE ORDER STATUS
        --------------------------------------------------

        IF @IsOrderFullyDelivered = 1
        BEGIN

            UPDATE dbo.Orders

            SET

                OrderStatus = 'DELIVERED',

                DeliveredAt = @Now,

                UpdatedAt = @Now

            WHERE OrderId = @OrderId;


            INSERT INTO dbo.OrderStatusHistory
            (
                OrderId,

                PreviousStatus,

                NewStatus,

                ChangedByUserId,

                ChangeSource,

                Reason,

                Notes,

                CreatedAt
            )

            VALUES
            (
                @OrderId,

                'SHIPPED',

                'DELIVERED',

                @DeliveredByUserId,

                'STAFF',

                N'All order items have been delivered.',

                N'Order status synchronized with shipment deliveries.',

                @Now
            );


            SET @FinalOrderStatus = 'DELIVERED';

        END;

        ELSE

        BEGIN

            UPDATE dbo.Orders

            SET UpdatedAt = @Now

            WHERE OrderId = @OrderId;

        END;


        --------------------------------------------------
        -- 24. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 25. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @ShipmentTrackingHistoryId
                AS ShipmentTrackingHistoryId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @ShippingCarrierId AS ShippingCarrierId,

            @ShipmentStatus AS PreviousShipmentStatus,

            'DELIVERED' AS NewShipmentStatus,

            @OrderStatus AS PreviousOrderStatus,

            @FinalOrderStatus AS OrderStatus,

            @TrackingNumber AS TrackingNumber,

            @DeliveredTo AS DeliveredTo,

            @RequiresSignature AS RequiresSignature,

            @TotalItemCount AS TotalItemCount,

            @TotalDeliveredQuantity AS ShipmentDeliveredQuantity,

            @TotalOrderQuantity AS TotalOrderQuantity,

            @TotalOrderShippedQuantity
                AS TotalOrderShippedQuantity,

            @TotalOrderDeliveredQuantity
                AS TotalOrderDeliveredQuantity,

            @RemainingOrderShipmentQuantity
                AS RemainingOrderShipmentQuantity,

            @RemainingOrderDeliveryQuantity
                AS RemainingOrderDeliveryQuantity,

            @IsOrderFullyDelivered AS IsOrderFullyDelivered,

            @IsCashOnDelivery AS IsCashOnDelivery,

            @CashOnDeliveryAmount AS CashOnDeliveryAmount,

            @IsCashOnDelivery AS RequiresCODReconciliation,

            @Now AS DeliveredAt,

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

PRINT 'usp_DeliverShipment created successfully.';
GO