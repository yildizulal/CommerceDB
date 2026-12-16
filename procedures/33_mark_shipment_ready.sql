USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- MARK SHIPMENT READY PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_MarkShipmentReady

    @ShipmentId BIGINT,

    @PreparedByUserId INT,

    @PackageCount INT = NULL,

    @PackageWeightKg DECIMAL(10,3) = NULL,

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

            @OrderStatus VARCHAR(20),

            @ShipmentStatus VARCHAR(25),

            @LastTrackingStatus VARCHAR(25),

            @LastTrackingEventAt DATETIME2(0),

            @PreparingAt DATETIME2(0),

            @ExistingPackageCount INT,

            @ExistingPackageWeightKg DECIMAL(10,3),

            @FinalPackageCount INT,

            @FinalPackageWeightKg DECIMAL(10,3),

            @MaximumWeightKg DECIMAL(10,3),

            @TotalItemCount INT,

            @TotalQuantity BIGINT,

            @KnownItemsWeightKg DECIMAL(28,3),

            @UnknownWeightItemCount INT,

            @MethodIsAvailable BIT;


        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @PreparedByUserId IS NULL
           OR @PreparedByUserId <= 0

        BEGIN

            THROW 51001,
                'Invalid shipment readiness parameters.',
                1;

        END;


        IF
        (
            @PackageCount IS NOT NULL

            AND @PackageCount <= 0
        )

        OR
        (
            @PackageWeightKg IS NOT NULL

            AND @PackageWeightKg <= 0
        )

        BEGIN

            THROW 51002,
                'Invalid package count or weight.',
                1;

        END;


        --------------------------------------------------
        -- 02. VALIDATE USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON UR.UserId = U.UserId

            INNER JOIN dbo.Roles AS R
                ON R.RoleId = UR.RoleId

            WHERE U.UserId = @PreparedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51003,
                'User is not authorized to finalize shipment preparation.',
                1;

        END;


        --------------------------------------------------
        -- 03. IDENTIFY ORDER
        --------------------------------------------------

        SELECT

            @OrderId = S.OrderId

        FROM dbo.Shipments AS S

        WHERE S.ShipmentId = @ShipmentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 51004,
                'Shipment does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 04. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        WHERE O.OrderId = @OrderId;


        IF @OrderStatus IS NULL

           OR @OrderStatus NOT IN
           (
               'CONFIRMED',
               'PROCESSING'
           )

        BEGIN

            THROW 51005,
                'Order status does not allow shipment readiness.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = S.ShipmentStatus,

            @WarehouseId = S.WarehouseId,

            @ShippingMethodId = S.ShippingMethodId,

            @ExistingPackageCount = S.PackageCount,

            @ExistingPackageWeightKg = S.PackageWeightKg,

            @PreparingAt = S.PreparingAt

        FROM dbo.Shipments AS S
            WITH (UPDLOCK, HOLDLOCK)

        WHERE S.ShipmentId = @ShipmentId

          AND S.OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus <> 'PREPARING'

           OR @PreparingAt IS NULL

        BEGIN

            THROW 51006,
                'Only preparing shipments can be marked ready.',
                1;

        END;


        --------------------------------------------------
        -- 06. VALIDATE WAREHOUSE
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Warehouses
                WITH (HOLDLOCK)

            WHERE WarehouseId = @WarehouseId

              AND IsActive = 1
        )
        BEGIN

            THROW 51007,
                'Shipment warehouse is inactive or unavailable.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE SHIPPING METHOD AND CARRIER
        --------------------------------------------------

        SELECT

            @MethodIsAvailable = 1,

            @MaximumWeightKg = M.MaximumWeightKg

        FROM dbo.ShippingMethods AS M
            WITH (HOLDLOCK)

        INNER JOIN dbo.ShippingCarriers AS C
            WITH (HOLDLOCK)

            ON C.ShippingCarrierId =
               M.ShippingCarrierId

        WHERE M.ShippingMethodId =
              @ShippingMethodId

          AND M.IsActive = 1

          AND C.IsActive = 1;


        IF COALESCE(@MethodIsAvailable, 0) = 0
        BEGIN

            THROW 51008,
                'Shipping method or carrier is unavailable.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE SHIPPING ADDRESS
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
        -- 09. CALCULATE FINAL PACKAGE INFORMATION
        --------------------------------------------------

        SET @FinalPackageCount =

            COALESCE
            (
                @PackageCount,
                @ExistingPackageCount
            );


        SET @FinalPackageWeightKg =

            COALESCE
            (
                @PackageWeightKg,
                @ExistingPackageWeightKg
            );


        IF @FinalPackageCount IS NULL

           OR @FinalPackageCount <= 0

        BEGIN

            THROW 51010,
                'Final package count is required.',
                1;

        END;


        IF @FinalPackageWeightKg IS NULL

           OR @FinalPackageWeightKg <= 0

        BEGIN

            THROW 51011,
                'Final package weight is required.',
                1;

        END;


        --------------------------------------------------
        -- 10. CALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItemCount = COUNT(*),

            @TotalQuantity =

                COALESCE
                (
                    SUM(CAST(SI.Quantity AS BIGINT)),
                    0
                ),

            @KnownItemsWeightKg =

                COALESCE
                (
                    SUM(SI.TotalWeightKg),
                    0
                ),

            @UnknownWeightItemCount =

                COUNT
                (
                    CASE

                        WHEN SI.UnitWeightKg IS NULL
                            THEN 1

                    END
                )

        FROM dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE SI.ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 11. VALIDATE SHIPMENT ITEMS
        --------------------------------------------------

        IF @TotalItemCount = 0

           OR @TotalQuantity <= 0

        BEGIN

            THROW 51012,
                'Empty shipments cannot be marked ready.',
                1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            WHERE SI.ShipmentId = @ShipmentId

              AND
              (
                  SI.ShippedQuantity <> 0

                  OR SI.DeliveredQuantity <> 0

                  OR SI.ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 51013,
                'Shipment contains previously processed items.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE ACTIVE PRODUCTS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            INNER JOIN dbo.OrderItems AS OI
                WITH (UPDLOCK, HOLDLOCK)

                ON OI.OrderItemId =
                   SI.OrderItemId

            INNER JOIN dbo.Products AS P
                WITH (HOLDLOCK)

                ON P.ProductId =
                   OI.ProductId

            WHERE SI.ShipmentId = @ShipmentId

              AND P.IsActive = 0
        )
        BEGIN

            THROW 51014,
                'Shipment contains inactive products.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE ORDER ITEM ALLOCATIONS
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
                        SUM(CAST(A.Quantity AS BIGINT)),
                        0
                    ) AS AllocatedQuantity,

                    COALESCE
                    (
                        SUM
                        (
                            CAST(A.Quantity AS BIGINT)

                            -

                            CAST(A.ShippedQuantity AS BIGINT)
                        ),
                        0
                    ) AS AllocatedUnshippedQuantity,

                    COALESCE
                    (
                        SUM(CAST(A.ShippedQuantity AS BIGINT)),
                        0
                    ) AS AllocatedShippedQuantity

                FROM dbo.ShipmentItems AS A
                    WITH (UPDLOCK, HOLDLOCK)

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
                  Allocation.AllocatedQuantity >
                      OI.Quantity

                  OR

                  Allocation.AllocatedUnshippedQuantity >
                      OI.ReservedQuantity

                  OR

                  Allocation.AllocatedUnshippedQuantity >
                      CAST(OI.Quantity AS BIGINT)
                      - OI.ShippedQuantity

                  OR

                  Allocation.AllocatedShippedQuantity <>
                      OI.ShippedQuantity
              )
        )
        BEGIN

            THROW 51015,
                'Shipment allocation is inconsistent with order quantities.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE INVENTORY RESERVATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM
            (
                SELECT

                    OI.ProductId,

                    OI.WarehouseId,

                    SUM(CAST(SI.Quantity AS BIGINT))
                        AS RequiredQuantity

                FROM dbo.ShipmentItems AS SI

                INNER JOIN dbo.OrderItems AS OI

                    ON OI.OrderItemId =
                       SI.OrderItemId

                WHERE SI.ShipmentId = @ShipmentId

                GROUP BY

                    OI.ProductId,

                    OI.WarehouseId

            ) AS RequiredStock

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON I.ProductId =
                   RequiredStock.ProductId

               AND I.WarehouseId =
                   RequiredStock.WarehouseId

            WHERE I.InventoryId IS NULL

               OR I.ReservedQuantity <
                  RequiredStock.RequiredQuantity

               OR I.StockQuantity <
                  RequiredStock.RequiredQuantity
        )
        BEGIN

            THROW 51016,
                'Insufficient inventory reservations for shipment.',
                1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE FINAL PACKAGE WEIGHT
        --------------------------------------------------

        IF @KnownItemsWeightKg >
           @FinalPackageWeightKg

        BEGIN

            THROW 51017,
                'Final package weight is lower than known item weight.',
                1;

        END;


        IF @MaximumWeightKg IS NOT NULL

           AND @FinalPackageWeightKg >
               @MaximumWeightKg

        BEGIN

            THROW 51018,
                'Final package weight exceeds shipping method limit.',
                1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE TRACKING HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastTrackingStatus = T.NewStatus,

            @LastTrackingEventAt = T.EventAt

        FROM dbo.ShipmentTrackingHistory AS T
            WITH (UPDLOCK, HOLDLOCK)

        WHERE T.ShipmentId = @ShipmentId

          AND T.EventType = 'STATUS_CHANGE'

        ORDER BY

            T.EventAt DESC,

            T.ShipmentTrackingHistoryId DESC;


        IF @LastTrackingStatus IS NULL

           OR @LastTrackingStatus <> 'PREPARING'

        BEGIN

            THROW 51019,
                'Shipment status and tracking history are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 17. SET TRANSACTION TIMESTAMP
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        IF @LastTrackingEventAt > @Now

           OR @PreparingAt > @Now

        BEGIN

            THROW 51020,
                'Invalid shipment readiness chronology.',
                1;

        END;


        --------------------------------------------------
        -- 18. UPDATE SHIPMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'READY_TO_SHIP',

            PackageCount = @FinalPackageCount,

            PackageWeightKg = @FinalPackageWeightKg,

            ReadyToShipAt = @Now,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 19. CREATE TRACKING HISTORY EVENT
        --------------------------------------------------

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,
            PreviousStatus,
            NewStatus,
            EventType,
            EventSource,
            EventDescription,
            IsCustomerVisible,
            ChangedByUserId,
            EventAt,
            CreatedAt
        )

        VALUES
        (
            @ShipmentId,

            'PREPARING',

            'READY_TO_SHIP',

            'STATUS_CHANGE',

            'WAREHOUSE',

            N'Shipment is packed and ready for carrier pickup.',

            1,

            @PreparedByUserId,

            @Now,

            @Now
        );


        --------------------------------------------------
        -- 20. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 21. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @OrderStatus AS OrderStatus,

            'PREPARING' AS PreviousStatus,

            'READY_TO_SHIP' AS NewStatus,

            @TotalItemCount AS TotalItemCount,

            @TotalQuantity AS TotalQuantity,

            @FinalPackageCount AS PackageCount,

            @FinalPackageWeightKg AS PackageWeightKg,

            @KnownItemsWeightKg AS KnownItemsWeightKg,

            @UnknownWeightItemCount
                AS UnknownWeightItemCount,

            @MaximumWeightKg AS MaximumWeightKg,

            @Now AS ReadyToShipAt,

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

PRINT 'usp_MarkShipmentReady created successfully.';
GO