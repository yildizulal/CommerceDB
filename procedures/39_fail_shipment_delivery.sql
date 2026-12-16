USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- FAIL SHIPMENT DELIVERY PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_FailShipmentDelivery

    @ShipmentId BIGINT,

    @UpdatedByUserId INT,

    @FailureReason NVARCHAR(500),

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

            @PreviousDeliveryFailedAt DATETIME2(0),

            @TrackingNumber NVARCHAR(150),

            @SupportsTracking BIT,

            @IsCashOnDelivery BIT,

            @CashOnDeliveryAmount DECIMAL(19,2),

            @TotalItemCount INT,

            @TotalShippedQuantity BIGINT,

            @DeliveryFailureCount BIGINT,

            @DeliveryDispatchCount BIGINT,

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @FailureReason =
            NULLIF(TRIM(@FailureReason), N'');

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

                N'Shipment delivery could not be completed.'
            );


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @UpdatedByUserId IS NULL
           OR @UpdatedByUserId <= 0

        BEGIN

            THROW 51001,
                'Invalid shipment delivery failure parameters.',
                1;

        END;


        IF @FailureReason IS NULL
        BEGIN

            THROW 51002,
                'Delivery failure reason is required.',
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

            WHERE U.UserId = @UpdatedByUserId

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
                'User is not authorized to record delivery failures.',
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
               'SHIPPED'
           )

        BEGIN

            THROW 51005,
                'Order status does not allow delivery failure registration.',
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

            @PreviousDeliveryFailedAt = DeliveryFailedAt,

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
               'OUT_FOR_DELIVERY'
           )

           OR @ShippedAt IS NULL

        BEGIN

            THROW 51006,
                'Shipment status does not allow delivery failure.',
                1;

        END;


        --------------------------------------------------
        -- 07. GET SHIPPING METHOD AND CARRIER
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
        -- 08. VALIDATE TRACKING NUMBER
        --------------------------------------------------

        IF @SupportsTracking = 1

           AND NULLIF(TRIM(@TrackingNumber), N'') IS NULL

        BEGIN

            THROW 51008,
                'Tracking number is required.',
                1;

        END;


        --------------------------------------------------
        -- 09. CALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItemCount = COUNT(*),

            @TotalShippedQuantity =

                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.ShipmentItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        IF @TotalItemCount = 0

           OR @TotalShippedQuantity <= 0

        BEGIN

            THROW 51009,
                'Shipment does not contain dispatched items.',
                1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE SHIPMENT ITEM QUANTITIES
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

            THROW 51010,
                'Shipment item quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE ORDER ITEM CONSISTENCY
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
                  OI.ShippedQuantity <
                     SI.ShippedQuantity

                  OR Allocation.TotalShippedQuantity <>
                     OI.ShippedQuantity

                  OR Allocation.TotalReturnedQuantity <>
                     OI.ReturnedQuantity
              )
        )
        BEGIN

            THROW 51011,
                'Shipment quantities do not match order fulfillment records.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE TRACKING STATUS HISTORY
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
        -- 13. CALCULATE DELIVERY FAILURE COUNT
        --------------------------------------------------

        SELECT

            @DeliveryFailureCount =
                COUNT_BIG(*) + 1

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND EventType = 'STATUS_CHANGE'

          AND NewStatus = 'DELIVERY_FAILED';


        --------------------------------------------------
        -- 14. CALCULATE DELIVERY DISPATCH COUNT
        --------------------------------------------------

        SELECT

            @DeliveryDispatchCount =
                COUNT_BIG(*)

        FROM dbo.ShipmentTrackingHistory

        WHERE ShipmentId = @ShipmentId

          AND EventType = 'STATUS_CHANGE'

          AND NewStatus = 'OUT_FOR_DELIVERY';


        --------------------------------------------------
        -- 15. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ShippedAt > @Now

           OR @LastTrackingEventAt > @Now

           OR @InTransitAt > @Now

           OR @OutForDeliveryAt > @Now

           OR @PreviousDeliveryFailedAt > @Now

        BEGIN

            THROW 51013,
                'Invalid delivery failure chronology.',
                1;

        END;


        --------------------------------------------------
        -- 16. UPDATE SHIPMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'DELIVERY_FAILED',

            DeliveryFailedAt = @Now,

            DeliveryFailureReason = @FailureReason,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 17. CREATE TRACKING HISTORY EVENT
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

            'DELIVERY_FAILED',

            'STATUS_CHANGE',

            'ADMIN',

            @Country,

            @City,

            @District,

            @LocationName,

            @EventDescription,

            @FailureReason,

            1,

            @UpdatedByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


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

            'DELIVERY_FAILED' AS NewShipmentStatus,

            @TrackingNumber AS TrackingNumber,

            @FailureReason AS DeliveryFailureReason,

            @TotalItemCount AS TotalItemCount,

            @TotalShippedQuantity AS TotalShippedQuantity,

            @DeliveryFailureCount AS DeliveryFailureCount,

            @DeliveryDispatchCount AS DeliveryDispatchCount,

            @IsCashOnDelivery AS IsCashOnDelivery,

            @CashOnDeliveryAmount AS CashOnDeliveryAmount,

            CAST(1 AS BIT) AS CanRetryDelivery,

            CAST(1 AS BIT) AS CanInitiateReturn,

            @Now AS DeliveryFailedAt,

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

PRINT 'usp_FailShipmentDelivery created successfully.';
GO