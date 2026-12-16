USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- INITIATE SHIPMENT RETURN PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_InitiateShipmentReturn

    @ShipmentId BIGINT,

    @RequestedByUserId INT,

    @ReturnReason NVARCHAR(500),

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

            @ShipmentStatus VARCHAR(25),

            @LastTrackingStatus VARCHAR(25),

            @LastTrackingEventAt DATETIME2(0),

            @ShippedAt DATETIME2(0),

            @InTransitAt DATETIME2(0),

            @OutForDeliveryAt DATETIME2(0),

            @DeliveredAt DATETIME2(0),

            @DeliveryFailedAt DATETIME2(0),

            @ReturningAt DATETIME2(0),

            @ReturnedAt DATETIME2(0),

            @TrackingNumber NVARCHAR(150),

            @IsCashOnDelivery BIT,

            @CashOnDeliveryAmount DECIMAL(19,2),

            @TotalItemCount INT,

            @TotalShippedQuantity BIGINT,

            @TotalDeliveredQuantity BIGINT,

            @TotalReturnQuantity BIGINT,

            @ReturnType VARCHAR(30),

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @ReturnReason =
            NULLIF(TRIM(@ReturnReason), N'');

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
            NULLIF(TRIM(@EventDescription), N'');


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @RequestedByUserId IS NULL
           OR @RequestedByUserId <= 0
        BEGIN

            THROW 51001,
                'Invalid shipment return parameters.',
                1;

        END;


        IF @ReturnReason IS NULL
        BEGIN

            THROW 51002,
                'Shipment return reason is required.',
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

            WHERE U.UserId = @RequestedByUserId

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
                'User is not authorized to initiate shipment returns.',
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
               'PROCESSING',
               'SHIPPED',
               'DELIVERED',
               'COMPLETED',
               'PARTIALLY_RETURNED'
           )
        BEGIN

            THROW 51005,
                'Order status does not allow shipment return.',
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

            @ShippedAt = ShippedAt,

            @InTransitAt = InTransitAt,

            @OutForDeliveryAt = OutForDeliveryAt,

            @DeliveredAt = DeliveredAt,

            @DeliveryFailedAt = DeliveryFailedAt,

            @ReturningAt = ReturningAt,

            @ReturnedAt = ReturnedAt,

            @IsCashOnDelivery = IsCashOnDelivery,

            @CashOnDeliveryAmount = CashOnDeliveryAmount

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus NOT IN
           (
               'SHIPPED',
               'IN_TRANSIT',
               'OUT_FOR_DELIVERY',
               'DELIVERY_FAILED',
               'DELIVERED'
           )

           OR @ShippedAt IS NULL

           OR @ReturningAt IS NOT NULL

           OR @ReturnedAt IS NOT NULL
        BEGIN

            THROW 51006,
                'Shipment status does not allow return initiation.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE ORDER AND SHIPMENT STATUS
        --------------------------------------------------

        IF @OrderStatus IN
           (
               'DELIVERED',
               'COMPLETED'
           )

           AND @ShipmentStatus <> 'DELIVERED'
        BEGIN

            THROW 51007,
                'Order and shipment delivery statuses are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 08. DETERMINE RETURN TYPE
        --------------------------------------------------

        SET @ReturnType =

            CASE

                WHEN @ShipmentStatus = 'DELIVERED'

                    THEN 'CUSTOMER_RETURN'

                WHEN @ShipmentStatus = 'DELIVERY_FAILED'

                    THEN 'FAILED_DELIVERY_RETURN'

                ELSE 'RETURN_TO_SENDER'

            END;


        SET @EventDescription =

            COALESCE
            (
                @EventDescription,

                CASE

                    WHEN @ReturnType = 'CUSTOMER_RETURN'

                    THEN N'Customer shipment return has been initiated.'

                    WHEN @ReturnType = 'FAILED_DELIVERY_RETURN'

                    THEN N'Shipment is returning after failed delivery.'

                    ELSE N'Shipment is returning to the sender.'

                END
            );


        --------------------------------------------------
        -- 09. GET SHIPPING CARRIER
        --------------------------------------------------

        SELECT

            @ShippingCarrierId =
                C.ShippingCarrierId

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

            THROW 51008,
                'Shipping method or carrier does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 10. CALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItemCount = COUNT(*),

            @TotalShippedQuantity =

                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                ),

            @TotalDeliveredQuantity =

                COALESCE
                (
                    SUM(CAST(DeliveredQuantity AS BIGINT)),
                    0
                ),

            @TotalReturnQuantity =

                COALESCE
                (
                    SUM
                    (
                        CAST(ShippedQuantity AS BIGINT)
                        - ReturnedQuantity
                    ),
                    0
                )

        FROM dbo.ShipmentItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        IF @TotalItemCount = 0

           OR @TotalShippedQuantity <= 0

           OR @TotalReturnQuantity <= 0
        BEGIN

            THROW 51009,
                'Shipment does not contain returnable items.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE SHIPMENT ITEM QUANTITIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            WHERE SI.ShipmentId = @ShipmentId

              AND
              (
                  SI.ShippedQuantity <> SI.Quantity

                  OR SI.ReturnedQuantity <> 0

                  OR
                  (
                      @ShipmentStatus = 'DELIVERED'

                      AND SI.DeliveredQuantity <>
                          SI.ShippedQuantity
                  )

                  OR
                  (
                      @ShipmentStatus <> 'DELIVERED'

                      AND SI.DeliveredQuantity <> 0
                  )
              )
        )
        BEGIN

            THROW 51010,
                'Shipment item quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE ORDER ITEM CONSISTENCY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            INNER JOIN dbo.OrderItems AS OI
                WITH (UPDLOCK, HOLDLOCK)

                ON OI.OrderItemId =
                   SI.OrderItemId

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(CAST(A.ShippedQuantity AS BIGINT)),
                        0
                    ) AS TotalShippedQuantity,

                    COALESCE
                    (
                        SUM(CAST(A.ReturnedQuantity AS BIGINT)),
                        0
                    ) AS TotalReturnedQuantity

                FROM dbo.ShipmentItems AS A
                    WITH (HOLDLOCK)

                INNER JOIN dbo.Shipments AS S

                    ON S.ShipmentId =
                       A.ShipmentId

                WHERE A.OrderItemId =
                      OI.OrderItemId

                  AND S.ShipmentStatus <>
                      'CANCELLED'

            ) AS Allocation

            WHERE SI.ShipmentId = @ShipmentId

              AND
              (
                  Allocation.TotalShippedQuantity <>
                     OI.ShippedQuantity

                  OR Allocation.TotalReturnedQuantity <>
                     OI.ReturnedQuantity

                  OR CAST(OI.ShippedQuantity AS BIGINT)
                     - OI.ReturnedQuantity
                     < SI.ShippedQuantity
              )
        )
        BEGIN

            THROW 51011,
                'Shipment return quantities do not match order items.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE TRACKING STATUS HISTORY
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

            THROW 51012,
                'Shipment status and tracking history are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ShippedAt > @Now

           OR @InTransitAt > @Now

           OR @OutForDeliveryAt > @Now

           OR @DeliveredAt > @Now

           OR @DeliveryFailedAt > @Now

           OR @LastTrackingEventAt > @Now
        BEGIN

            THROW 51013,
                'Invalid shipment return chronology.',
                1;

        END;


        --------------------------------------------------
        -- 15. INITIATE SHIPMENT RETURN
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'RETURNING',

            ReturningAt = @Now,

            ReturnReason = @ReturnReason,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 16. CREATE TRACKING HISTORY EVENT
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

            'RETURNING',

            'STATUS_CHANGE',

            'ADMIN',

            @Country,

            @City,

            @District,

            @LocationName,

            @EventDescription,

            @ReturnReason,

            1,

            @RequestedByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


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

            @ShippingCarrierId AS ShippingCarrierId,

            @OrderStatus AS OrderStatus,

            @ShipmentStatus AS PreviousShipmentStatus,

            'RETURNING' AS NewShipmentStatus,

            @ReturnType AS ReturnType,

            @ReturnReason AS ReturnReason,

            @TrackingNumber AS TrackingNumber,

            @TotalItemCount AS TotalItemCount,

            @TotalShippedQuantity AS TotalShippedQuantity,

            @TotalDeliveredQuantity AS TotalDeliveredQuantity,

            @TotalReturnQuantity AS PendingReturnQuantity,

            @IsCashOnDelivery AS IsCashOnDelivery,

            @CashOnDeliveryAmount AS CashOnDeliveryAmount,

            CAST(0 AS BIT) AS InventoryRestored,

            CAST(0 AS BIT) AS PaymentRefunded,

            CAST(1 AS BIT) AS RequiresWarehouseReceipt,

            @Now AS ReturningAt,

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

PRINT 'usp_InitiateShipmentReturn created successfully.';
GO