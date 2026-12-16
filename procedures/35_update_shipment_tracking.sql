USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- UPDATE SHIPMENT TRACKING PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_UpdateShipmentTracking

    @ShipmentId BIGINT,

    @UpdatedByUserId INT,

    @EventType VARCHAR(30),

    @EventDescription NVARCHAR(500),

    @TrackingNumber NVARCHAR(150) = NULL,

    @Country NVARCHAR(100) = NULL,

    @City NVARCHAR(100) = NULL,

    @District NVARCHAR(100) = NULL,

    @LocationName NVARCHAR(200) = NULL,

    @Reason NVARCHAR(500) = NULL,

    @IsCustomerVisible BIT = 1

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

            @LockedOrderId BIGINT,

            @ShipmentStatus VARCHAR(25),

            @ShippingMethodId INT,

            @ShippingCarrierId INT,

            @SupportsTracking BIT,

            @ExistingTrackingNumber NVARCHAR(150),

            @FinalTrackingNumber NVARCHAR(150),

            @LastTrackingStatus VARCHAR(25),

            @LastTrackingEventAt DATETIME2(0),

            @ShipmentCreatedAt DATETIME2(0),

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @EventType =

            UPPER
            (
                TRIM(@EventType)
                COLLATE Latin1_General_100_CI_AS
            );


        SET @EventDescription =
            NULLIF(TRIM(@EventDescription), N'');

        SET @TrackingNumber =
            NULLIF(TRIM(@TrackingNumber), N'');

        SET @Country =
            NULLIF(TRIM(@Country), N'');

        SET @City =
            NULLIF(TRIM(@City), N'');

        SET @District =
            NULLIF(TRIM(@District), N'');

        SET @LocationName =
            NULLIF(TRIM(@LocationName), N'');

        SET @Reason =
            NULLIF(TRIM(@Reason), N'');


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @UpdatedByUserId IS NULL
           OR @UpdatedByUserId <= 0

           OR @EventDescription IS NULL

           OR @IsCustomerVisible IS NULL
        BEGIN

            THROW 51001,
                'Invalid shipment tracking parameters.',
                1;

        END;


        --------------------------------------------------
        -- 03. VALIDATE EVENT TYPE
        --------------------------------------------------

        IF @EventType IS NULL

           OR @EventType COLLATE Latin1_General_100_BIN2
              NOT IN
              (
                  'TRACKING_UPDATE',
                  'LOCATION_UPDATE',
                  'DELIVERY_ATTEMPT',
                  'CUSTOMER_NOTIFICATION',
                  'INTERNAL_NOTE'
              )
        BEGIN

            THROW 51002,
                'Invalid shipment tracking event type.',
                1;

        END;


        --------------------------------------------------
        -- 04. VALIDATE LOCATION INFORMATION
        --------------------------------------------------

        IF @EventType = 'LOCATION_UPDATE'

           AND @Country IS NULL

           AND @City IS NULL

           AND @LocationName IS NULL
        BEGIN

            THROW 51003,
                'Location update requires location information.',
                1;

        END;


        --------------------------------------------------
        -- 05. VALIDATE EVENT VISIBILITY
        --------------------------------------------------

        IF @EventType = 'INTERNAL_NOTE'
        BEGIN

            SET @IsCustomerVisible = 0;

        END;


        IF @EventType = 'CUSTOMER_NOTIFICATION'

           AND @IsCustomerVisible = 0
        BEGIN

            THROW 51004,
                'Customer notification must be customer visible.',
                1;

        END;


        --------------------------------------------------
        -- 06. VALIDATE TRACKING NUMBER EVENT
        --------------------------------------------------

        IF @TrackingNumber IS NOT NULL

           AND @EventType <> 'TRACKING_UPDATE'
        BEGIN

            THROW 51005,
                'Tracking number can only be changed through a tracking update.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE USER AUTHORIZATION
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

            THROW 51006,
                'User is not authorized to update shipment tracking.',
                1;

        END;


        --------------------------------------------------
        -- 08. IDENTIFY ORDER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Shipments

        WHERE ShipmentId = @ShipmentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 51007,
                'Shipment does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 09. LOCK ORDER
        --------------------------------------------------

        SELECT

            @LockedOrderId = OrderId

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @LockedOrderId IS NULL
        BEGIN

            THROW 51008,
                'Associated order does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 10. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @ShippingMethodId = ShippingMethodId,

            @ExistingTrackingNumber = TrackingNumber,

            @ShipmentCreatedAt = CreatedAt

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus IN
           (
               'CANCELLED',
               'RETURNED'
           )
        BEGIN

            THROW 51009,
                'Shipment status does not allow tracking updates.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE EVENT AGAINST SHIPMENT STATUS
        --------------------------------------------------

        IF @EventType = 'LOCATION_UPDATE'

           AND @ShipmentStatus NOT IN
           (
               'SHIPPED',
               'IN_TRANSIT',
               'OUT_FOR_DELIVERY',
               'DELIVERY_FAILED',
               'RETURNING'
           )
        BEGIN

            THROW 51010,
                'Shipment status does not allow location updates.',
                1;

        END;


        IF @EventType = 'DELIVERY_ATTEMPT'

           AND @ShipmentStatus NOT IN
           (
               'OUT_FOR_DELIVERY',
               'DELIVERY_FAILED'
           )
        BEGIN

            THROW 51011,
                'Shipment status does not allow delivery attempts.',
                1;

        END;


        --------------------------------------------------
        -- 12. GET SHIPPING CARRIER INFORMATION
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

            THROW 51012,
                'Shipping method or carrier does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE TRACKING SUPPORT
        --------------------------------------------------

        IF @TrackingNumber IS NOT NULL

           AND @SupportsTracking = 0
        BEGIN

            THROW 51013,
                'Shipping method does not support tracking numbers.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE TRACKING NUMBER UNIQUENESS
        --------------------------------------------------

        IF @TrackingNumber IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.Shipments AS S
                   WITH (UPDLOCK, HOLDLOCK)

               INNER JOIN dbo.ShippingMethods AS M

                   ON M.ShippingMethodId =
                      S.ShippingMethodId

               WHERE M.ShippingCarrierId =
                     @ShippingCarrierId

                 AND S.TrackingNumber =
                     @TrackingNumber

                 AND S.ShipmentId <>
                     @ShipmentId
           )
        BEGIN

            THROW 51014,
                'Tracking number already exists for this carrier.',
                1;

        END;


        SET @FinalTrackingNumber =

            COALESCE
            (
                @TrackingNumber,
                @ExistingTrackingNumber
            );


        --------------------------------------------------
        -- 15. VALIDATE STATUS HISTORY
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

            THROW 51015,
                'Shipment status and tracking history are inconsistent.',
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


        IF @LastTrackingEventAt > @Now

           OR @ShipmentCreatedAt > @Now
        BEGIN

            THROW 51016,
                'Invalid shipment tracking chronology.',
                1;

        END;


        --------------------------------------------------
        -- 17. UPDATE SHIPMENT TRACKING INFORMATION
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            TrackingNumber =
                @FinalTrackingNumber,

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 18. CREATE TRACKING HISTORY EVENT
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

            @ShipmentStatus,

            @EventType,

            'WAREHOUSE',

            @Country,

            @City,

            @District,

            @LocationName,

            @EventDescription,

            @Reason,

            @IsCustomerVisible,

            @UpdatedByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 19. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 20. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentTrackingHistoryId
                AS ShipmentTrackingHistoryId,

            @ShipmentId AS ShipmentId,

            @OrderId AS OrderId,

            @ShippingCarrierId AS ShippingCarrierId,

            @ShipmentStatus AS ShipmentStatus,

            @EventType AS EventType,

            @ExistingTrackingNumber
                AS PreviousTrackingNumber,

            @FinalTrackingNumber
                AS TrackingNumber,

            @Country AS Country,

            @City AS City,

            @District AS District,

            @LocationName AS LocationName,

            @EventDescription AS EventDescription,

            @IsCustomerVisible AS IsCustomerVisible,

            @Now AS EventAt,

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

PRINT 'usp_UpdateShipmentTracking created successfully.';
GO