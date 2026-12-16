USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- MARK SHIPMENT IN TRANSIT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_MarkShipmentInTransit

    @ShipmentId BIGINT,

    @UpdatedByUserId INT,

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

            @TrackingNumber NVARCHAR(150),

            @SupportsTracking BIT,

            @TotalItemCount INT,

            @TotalShippedQuantity BIGINT,

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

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

                N'Shipment is in transit to its destination.'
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
                'Invalid shipment transit parameters.',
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
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51002,
                'User is not authorized to update shipment transit status.',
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

            THROW 51004,
                'Order status does not allow shipment transit.',
                1;

        END;


        --------------------------------------------------
        -- 06. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @WarehouseId = WarehouseId,

            @ShippingMethodId = ShippingMethodId,

            @ShippedAt = ShippedAt,

            @TrackingNumber = TrackingNumber

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus <> 'SHIPPED'

           OR @ShippedAt IS NULL
        BEGIN

            THROW 51005,
                'Only dispatched shipments can enter transit.',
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

            THROW 51006,
                'Shipping method or carrier does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE TRACKING NUMBER
        --------------------------------------------------

        IF @SupportsTracking = 1

           AND NULLIF(TRIM(@TrackingNumber), N'') IS NULL
        BEGIN

            THROW 51007,
                'Tracking number is required for this shipment.',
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

            THROW 51008,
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

            THROW 51009,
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
                    ) AS TotalShippedQuantity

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
              )
        )
        BEGIN

            THROW 51010,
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

           OR @LastTrackingStatus <> 'SHIPPED'
        BEGIN

            THROW 51011,
                'Shipment status and tracking history are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ShippedAt > @Now

           OR @LastTrackingEventAt > @Now
        BEGIN

            THROW 51012,
                'Invalid shipment transit chronology.',
                1;

        END;


        --------------------------------------------------
        -- 14. UPDATE SHIPMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'IN_TRANSIT',

            InTransitAt = @Now,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 15. CREATE TRACKING HISTORY EVENT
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

            'SHIPPED',

            'IN_TRANSIT',

            'STATUS_CHANGE',

            'WAREHOUSE',

            @Country,

            @City,

            @District,

            @LocationName,

            @EventDescription,

            1,

            @UpdatedByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 16. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 17. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @ShipmentTrackingHistoryId
                AS ShipmentTrackingHistoryId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @ShippingCarrierId AS ShippingCarrierId,

            @OrderStatus AS OrderStatus,

            'SHIPPED' AS PreviousShipmentStatus,

            'IN_TRANSIT' AS NewShipmentStatus,

            @TrackingNumber AS TrackingNumber,

            @TotalItemCount AS TotalItemCount,

            @TotalShippedQuantity AS TotalShippedQuantity,

            @Country AS Country,

            @City AS City,

            @District AS District,

            @LocationName AS LocationName,

            @ShippedAt AS ShippedAt,

            @Now AS InTransitAt,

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

PRINT 'usp_MarkShipmentInTransit created successfully.';
GO