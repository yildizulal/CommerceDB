USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIP SHIPMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ShipShipment

    @ShipmentId BIGINT,

    @ShippedByUserId INT,

    @TrackingNumber NVARCHAR(150) = NULL,

    @ActualShippingCost DECIMAL(19,2) = NULL,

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

            @LastOrderStatus VARCHAR(20),

            @LastTrackingEventAt DATETIME2(0),

            @LastOrderEventAt DATETIME2(0),

            @ReadyToShipAt DATETIME2(0),

            @PackageWeightKg DECIMAL(10,3),

            @MaximumWeightKg DECIMAL(10,3),

            @SupportsTracking BIT,

            @MinimumDeliveryDays INT,

            @MaximumDeliveryDays INT,

            @EstimatedDeliveryStartDate DATE,

            @EstimatedDeliveryEndDate DATE,

            @TotalShippedQuantity BIGINT,

            @RemainingOrderQuantity BIGINT,

            @FinalOrderStatus VARCHAR(20),

            @KnownItemsWeightKg DECIMAL(28,3);


        --------------------------------------------------
        -- STOCK CHANGE WORK TABLE
        --------------------------------------------------

        DECLARE @StockChanges TABLE
        (
            InventoryId INT PRIMARY KEY,

            Quantity INT NOT NULL,

            PreviousStock INT NOT NULL,

            NewStock INT NOT NULL,

            PreviousReserved INT NOT NULL,

            NewReserved INT NOT NULL
        );


        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        SET @TrackingNumber =
            NULLIF(TRIM(@TrackingNumber), N'');

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @ShippedByUserId IS NULL
           OR @ShippedByUserId <= 0
        BEGIN

            THROW 51001,
                'Invalid shipment dispatch parameters.',
                1;

        END;


        IF @ActualShippingCost IS NOT NULL

           AND @ActualShippingCost < 0
        BEGIN

            THROW 51002,
                'Actual shipping cost cannot be negative.',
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

            WHERE U.UserId = @ShippedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51003,
                'User is not authorized to dispatch shipments.',
                1;

        END;


        --------------------------------------------------
        -- 03. IDENTIFY ORDER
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
        -- 04. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL

           OR @OrderStatus <> 'PROCESSING'
        BEGIN

            THROW 51005,
                'Order must be processing before dispatch.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @WarehouseId = WarehouseId,

            @ShippingMethodId = ShippingMethodId,

            @ReadyToShipAt = ReadyToShipAt,

            @PackageWeightKg = PackageWeightKg,

            @TrackingNumber =
                COALESCE(@TrackingNumber, TrackingNumber),

            @ActualShippingCost =
                COALESCE(
                    @ActualShippingCost,
                    ActualShippingCost
                )

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus <> 'READY_TO_SHIP'

           OR @ReadyToShipAt IS NULL
        BEGIN

            THROW 51006,
                'Only ready shipments can be dispatched.',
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
                'Shipment warehouse is unavailable.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE SHIPPING METHOD
        --------------------------------------------------

        SELECT

            @ShippingCarrierId =
                C.ShippingCarrierId,

            @MaximumWeightKg =
                M.MaximumWeightKg,

            @MinimumDeliveryDays =
                M.MinimumDeliveryDays,

            @MaximumDeliveryDays =
                M.MaximumDeliveryDays,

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
              @ShippingMethodId

          AND M.IsActive = 1

          AND C.IsActive = 1;


        IF @ShippingCarrierId IS NULL
        BEGIN

            THROW 51008,
                'Shipping method or carrier is unavailable.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE TRACKING NUMBER
        --------------------------------------------------

        IF @SupportsTracking = 1

           AND @TrackingNumber IS NULL
        BEGIN

            THROW 51009,
                'Tracking number is required.',
                1;

        END;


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

            THROW 51010,
                'Tracking number already exists for this carrier.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE SHIPMENT ITEMS
        --------------------------------------------------

        SELECT

            @TotalShippedQuantity =

                COALESCE
                (
                    SUM(CAST(Quantity AS BIGINT)),
                    0
                ),

            @KnownItemsWeightKg =

                COALESCE
                (
                    SUM(TotalWeightKg),
                    0
                )

        FROM dbo.ShipmentItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        IF @TotalShippedQuantity <= 0
        BEGIN

            THROW 51011,
                'Empty shipments cannot be dispatched.',
                1;

        END;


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

            THROW 51012,
                'Shipment contains previously processed items.',
                1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE PACKAGE WEIGHT
        --------------------------------------------------

        IF @PackageWeightKg IS NULL

           OR @PackageWeightKg <= 0

           OR @KnownItemsWeightKg >
              @PackageWeightKg

           OR
           (
               @MaximumWeightKg IS NOT NULL

               AND @PackageWeightKg >
                   @MaximumWeightKg
           )
        BEGIN

            THROW 51013,
                'Invalid shipment package weight.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE ORDER ITEM QUANTITIES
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

              AND
              (
                  P.IsActive = 0

                  OR OI.ReservedQuantity <
                     SI.Quantity

                  OR CAST(OI.ShippedQuantity AS BIGINT)
                     + SI.Quantity > OI.Quantity

                  OR OI.ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 51014,
                'Invalid order item quantities or inactive product.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE SHIPMENT ALLOCATIONS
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
                    ) AS UnshippedQuantity

                FROM dbo.ShipmentItems AS SI
                    WITH (UPDLOCK, HOLDLOCK)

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

                  OR CAST(OI.ReservedQuantity AS BIGINT)
                     + OI.ShippedQuantity <> OI.Quantity
              )
        )
        BEGIN

            THROW 51015,
                'Order and shipment allocations are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE ORDER INVENTORY LEDGER
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON I.ProductId = OI.ProductId

               AND I.WarehouseId = OI.WarehouseId

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM
                        (
                            CAST(IM.NewReserved AS BIGINT)
                            - IM.PreviousReserved
                        ),
                        0
                    ) AS LedgerReservedQuantity,

                    COALESCE
                    (
                        SUM
                        (
                            CASE

                                WHEN IM.MovementType = 'SALE'

                                THEN CAST(IM.Quantity AS BIGINT)

                                ELSE 0

                            END
                        ),
                        0
                    ) AS LedgerShippedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS L

            WHERE OI.OrderId = @OrderId

              AND
              (
                  I.InventoryId IS NULL

                  OR L.LedgerReservedQuantity <>
                     OI.ReservedQuantity

                  OR L.LedgerShippedQuantity <>
                     OI.ShippedQuantity
              )
        )
        BEGIN

            THROW 51016,
                'Order inventory ledger is inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE PHYSICAL STOCK
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems AS SI

            INNER JOIN dbo.OrderItems AS OI

                ON OI.OrderItemId =
                   SI.OrderItemId

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON I.ProductId = OI.ProductId

               AND I.WarehouseId = OI.WarehouseId

            WHERE SI.ShipmentId = @ShipmentId

              AND
              (
                  I.InventoryId IS NULL

                  OR I.StockQuantity <
                     SI.Quantity

                  OR I.ReservedQuantity <
                     SI.Quantity
              )
        )
        BEGIN

            THROW 51017,
                'Insufficient physical or reserved stock.',
                1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE STATUS HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastTrackingStatus = NewStatus,

            @LastTrackingEventAt = EventAt

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND EventType = 'STATUS_CHANGE'

        ORDER BY

            EventAt DESC,

            ShipmentTrackingHistoryId DESC;


        SELECT TOP (1)

            @LastOrderStatus = NewStatus,

            @LastOrderEventAt = CreatedAt

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;


        IF @LastTrackingStatus IS NULL

           OR @LastTrackingStatus <> 'READY_TO_SHIP'

           OR @LastOrderStatus IS NULL

           OR @LastOrderStatus <> 'PROCESSING'
        BEGIN

            THROW 51018,
                'Order or shipment status history is inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 16. SET TRANSACTION TIMESTAMP
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        IF @ReadyToShipAt > @Now

           OR @LastTrackingEventAt > @Now

           OR @LastOrderEventAt > @Now
        BEGIN

            THROW 51019,
                'Invalid shipment dispatch chronology.',
                1;

        END;


        --------------------------------------------------
        -- 17. CALCULATE ESTIMATED DELIVERY
        --------------------------------------------------

        SET @EstimatedDeliveryStartDate =

            DATEADD
            (
                DAY,
                @MinimumDeliveryDays,
                CAST(@Now AS DATE)
            );


        SET @EstimatedDeliveryEndDate =

            DATEADD
            (
                DAY,
                @MaximumDeliveryDays,
                CAST(@Now AS DATE)
            );


        --------------------------------------------------
        -- 18. DEDUCT PHYSICAL AND RESERVED STOCK
        --------------------------------------------------

        UPDATE I

        SET

            I.StockQuantity =
                I.StockQuantity - SI.Quantity,

            I.ReservedQuantity =
                I.ReservedQuantity - SI.Quantity,

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            deleted.StockQuantity
                - inserted.StockQuantity,

            deleted.StockQuantity,

            inserted.StockQuantity,

            deleted.ReservedQuantity,

            inserted.ReservedQuantity

        INTO @StockChanges
        (
            InventoryId,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved
        )

        FROM dbo.Inventory AS I

        INNER JOIN dbo.OrderItems AS OI

            ON OI.ProductId = I.ProductId

           AND OI.WarehouseId = I.WarehouseId

        INNER JOIN dbo.ShipmentItems AS SI

            ON SI.OrderItemId =
               OI.OrderItemId

        WHERE SI.ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 19. CREATE INVENTORY MOVEMENTS
        --------------------------------------------------

        INSERT INTO dbo.InventoryMovements
        (
            InventoryId,
            MovementType,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            ReferenceType,
            ReferenceId,
            Description,
            CreatedByUserId,
            CreatedAt
        )

        SELECT

            SC.InventoryId,

            'SALE',

            SC.Quantity,

            SC.PreviousStock,

            SC.NewStock,

            SC.PreviousReserved,

            SC.NewReserved,

            'ORDER',

            @OrderId,

            CONCAT
            (
                N'Stock dispatched through shipment ID: ',
                @ShipmentId
            ),

            @ShippedByUserId,

            @Now

        FROM @StockChanges AS SC;


        --------------------------------------------------
        -- 20. UPDATE ORDER ITEM QUANTITIES
        --------------------------------------------------

        UPDATE OI

        SET

            OI.ReservedQuantity =
                OI.ReservedQuantity - SI.Quantity,

            OI.ShippedQuantity =
                OI.ShippedQuantity + SI.Quantity,

            OI.UpdatedAt = @Now

        FROM dbo.OrderItems AS OI

        INNER JOIN dbo.ShipmentItems AS SI

            ON SI.OrderItemId =
               OI.OrderItemId

        WHERE SI.ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 21. UPDATE SHIPMENT ITEMS
        --------------------------------------------------

        UPDATE dbo.ShipmentItems

        SET

            ShippedQuantity = Quantity,

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 22. UPDATE SHIPMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'SHIPPED',

            TrackingNumber = @TrackingNumber,

            ActualShippingCost = @ActualShippingCost,

            EstimatedDeliveryStartDate =
                @EstimatedDeliveryStartDate,

            EstimatedDeliveryEndDate =
                @EstimatedDeliveryEndDate,

            ShippedByUserId = @ShippedByUserId,

            ShippedAt = @Now,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 23. CREATE SHIPMENT TRACKING EVENT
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

            'READY_TO_SHIP',

            'SHIPPED',

            'STATUS_CHANGE',

            'WAREHOUSE',

            N'Shipment has been handed over to the carrier.',

            1,

            @ShippedByUserId,

            @Now,

            @Now
        );


        --------------------------------------------------
        -- 24. CALCULATE REMAINING ORDER QUANTITY
        --------------------------------------------------

        SELECT

            @RemainingOrderQuantity =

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
        -- 25. SYNCHRONIZE ORDER STATUS
        --------------------------------------------------

        SET @FinalOrderStatus = 'PROCESSING';


        IF @RemainingOrderQuantity = 0
        BEGIN

            UPDATE dbo.Orders

            SET

                OrderStatus = 'SHIPPED',

                ShippedAt = @Now,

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

                'PROCESSING',

                'SHIPPED',

                @ShippedByUserId,

                'STAFF',

                N'All order items have been dispatched.',

                N'Order status synchronized with shipment fulfillment.',

                @Now
            );


            SET @FinalOrderStatus = 'SHIPPED';

        END;

        ELSE

        BEGIN

            UPDATE dbo.Orders

            SET UpdatedAt = @Now

            WHERE OrderId = @OrderId;

        END;


        --------------------------------------------------
        -- 26. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 27. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            'READY_TO_SHIP' AS PreviousShipmentStatus,

            'SHIPPED' AS NewShipmentStatus,

            @FinalOrderStatus AS OrderStatus,

            @TrackingNumber AS TrackingNumber,

            @TotalShippedQuantity AS ShippedQuantity,

            @RemainingOrderQuantity AS RemainingOrderQuantity,

            @ActualShippingCost AS ActualShippingCost,

            @EstimatedDeliveryStartDate
                AS EstimatedDeliveryStartDate,

            @EstimatedDeliveryEndDate
                AS EstimatedDeliveryEndDate,

            @Now AS ShippedAt,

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

PRINT 'usp_ShipShipment created successfully.';
GO