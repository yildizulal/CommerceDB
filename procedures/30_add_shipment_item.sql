USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- ADD SHIPMENT ITEM PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_AddShipmentItem

    @ShipmentId BIGINT,

    @OrderItemId BIGINT,

    @Quantity INT,

    @AddedByUserId INT,

    @UnitWeightKg DECIMAL(10,3) = NULL,

    @Notes NVARCHAR(500) = NULL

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

            @ShipmentStatus VARCHAR(25),

            @OrderStatus VARCHAR(20),

            @OrderedQuantity INT,

            @ReservedQuantity INT,

            @OrderShippedQuantity INT,

            @AllocatedQuantity BIGINT,

            @AllocatedUnshippedQuantity BIGINT,

            @ShipmentItemId BIGINT,

            @ExistingQuantity INT,

            @ExistingUnitWeightKg DECIMAL(10,3),

            @EffectiveUnitWeightKg DECIMAL(10,3),

            @MaximumWeightKg DECIMAL(10,3),

            @PackageWeightKg DECIMAL(10,3),

            @KnownItemsWeightKg DECIMAL(28,3),

            @ResultAction VARCHAR(20);


        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @OrderItemId IS NULL
           OR @OrderItemId <= 0

           OR @Quantity IS NULL
           OR @Quantity <= 0

           OR @AddedByUserId IS NULL

        BEGIN

            THROW 51001,
                'Invalid shipment item parameters.',
                1;

        END;


        IF @UnitWeightKg IS NOT NULL

           AND @UnitWeightKg <= 0

        BEGIN

            THROW 51002,
                'Unit weight must be greater than zero.',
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

            WHERE U.UserId = @AddedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51003,
                'User is not authorized to add shipment items.',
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
                'Order status does not allow shipment item allocation.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = S.ShipmentStatus,

            @WarehouseId = S.WarehouseId,

            @ShippingMethodId = S.ShippingMethodId,

            @PackageWeightKg = S.PackageWeightKg

        FROM dbo.Shipments AS S
            WITH (UPDLOCK, HOLDLOCK)

        WHERE S.ShipmentId = @ShipmentId

          AND S.OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus NOT IN
           (
               'PENDING',
               'PREPARING'
           )

        BEGIN

            THROW 51006,
                'Shipment status does not allow item modifications.',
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
        -- 07. LOCK AND VALIDATE ORDER ITEM
        --------------------------------------------------

        SELECT

            @OrderedQuantity = OI.Quantity,

            @ReservedQuantity = OI.ReservedQuantity,

            @OrderShippedQuantity = OI.ShippedQuantity

        FROM dbo.OrderItems AS OI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OI.OrderItemId = @OrderItemId

          AND OI.OrderId = @OrderId

          AND OI.WarehouseId = @WarehouseId;


        IF @OrderedQuantity IS NULL
        BEGIN

            THROW 51008,
                'Order item does not belong to this order or warehouse.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE SHIPPING METHOD
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.ShippingMethods AS M
                WITH (HOLDLOCK)

            INNER JOIN dbo.ShippingCarriers AS C
                WITH (HOLDLOCK)

                ON C.ShippingCarrierId =
                   M.ShippingCarrierId

            WHERE M.ShippingMethodId =
                  @ShippingMethodId

              AND M.IsActive = 1

              AND C.IsActive = 1
        )
        BEGIN

            THROW 51009,
                'Shipping method or carrier is unavailable.',
                1;

        END;


        SELECT

            @MaximumWeightKg = MaximumWeightKg

        FROM dbo.ShippingMethods

        WHERE ShippingMethodId =
              @ShippingMethodId;


        --------------------------------------------------
        -- 09. CALCULATE EXISTING ALLOCATIONS
        --------------------------------------------------

        SELECT

            @AllocatedQuantity =

                COALESCE
                (
                    SUM(CAST(SI.Quantity AS BIGINT)),
                    0
                ),

            @AllocatedUnshippedQuantity =

                COALESCE
                (
                    SUM
                    (
                        CAST(SI.Quantity AS BIGINT)

                        -

                        CAST(SI.ShippedQuantity AS BIGINT)
                    ),
                    0
                )

        FROM dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN dbo.Shipments AS S

            ON S.ShipmentId = SI.ShipmentId

        WHERE SI.OrderItemId = @OrderItemId

          AND S.ShipmentStatus <> 'CANCELLED';


        --------------------------------------------------
        -- 10. VALIDATE ORDER QUANTITY
        --------------------------------------------------

        IF @AllocatedQuantity + @Quantity

           > @OrderedQuantity

        BEGIN

            THROW 51010,
                'Total shipment allocation exceeds ordered quantity.',
                1;

        END;


        IF @AllocatedUnshippedQuantity + @Quantity

           > CAST(@OrderedQuantity AS BIGINT)
             - @OrderShippedQuantity

        BEGIN

            THROW 51011,
                'Shipment allocation exceeds remaining order quantity.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE RESERVED QUANTITY
        --------------------------------------------------

        IF @AllocatedUnshippedQuantity + @Quantity

           > @ReservedQuantity

        BEGIN

            THROW 51012,
                'Shipment allocation exceeds reserved quantity.',
                1;

        END;


        --------------------------------------------------
        -- 12. CHECK EXISTING SHIPMENT ITEM
        --------------------------------------------------

        SELECT

            @ShipmentItemId = SI.ShipmentItemId,

            @ExistingQuantity = SI.Quantity,

            @ExistingUnitWeightKg = SI.UnitWeightKg

        FROM dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE SI.ShipmentId = @ShipmentId

          AND SI.OrderItemId = @OrderItemId;


        IF @ShipmentItemId IS NOT NULL
        BEGIN

            IF EXISTS
            (
                SELECT 1

                FROM dbo.ShipmentItems

                WHERE ShipmentItemId =
                      @ShipmentItemId

                  AND
                  (
                      ShippedQuantity <> 0

                      OR DeliveredQuantity <> 0

                      OR ReturnedQuantity <> 0
                  )
            )
            BEGIN

                THROW 51013,
                    'Processed shipment items cannot be modified.',
                    1;

            END;


            IF @ExistingUnitWeightKg IS NOT NULL

               AND @UnitWeightKg IS NOT NULL

               AND @ExistingUnitWeightKg <>
                   @UnitWeightKg

            BEGIN

                THROW 51014,
                    'Unit weight differs from the existing shipment item.',
                    1;

            END;

        END;


        SET @EffectiveUnitWeightKg =

            COALESCE
            (
                @ExistingUnitWeightKg,
                @UnitWeightKg
            );


        --------------------------------------------------
        -- 13. SET TRANSACTION TIMESTAMP
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        --------------------------------------------------
        -- 14. INSERT OR UPDATE SHIPMENT ITEM
        --------------------------------------------------

        IF @ShipmentItemId IS NULL
        BEGIN

            INSERT INTO dbo.ShipmentItems
            (
                ShipmentId,
                OrderItemId,
                OrderId,
                WarehouseId,
                Quantity,
                ShippedQuantity,
                DeliveredQuantity,
                ReturnedQuantity,
                UnitWeightKg,
                Notes,
                CreatedAt
            )

            VALUES
            (
                @ShipmentId,
                @OrderItemId,
                @OrderId,
                @WarehouseId,
                @Quantity,
                0,
                0,
                0,
                @EffectiveUnitWeightKg,
                @Notes,
                @Now
            );


            SET @ShipmentItemId =
                CAST(SCOPE_IDENTITY() AS BIGINT);

            SET @ResultAction = 'INSERTED';

        END;

        ELSE

        BEGIN

            UPDATE dbo.ShipmentItems

            SET

                Quantity =
                    Quantity + @Quantity,

                UnitWeightKg =
                    @EffectiveUnitWeightKg,

                Notes =
                    COALESCE(@Notes, Notes),

                UpdatedAt =
                    @Now

            WHERE ShipmentItemId =
                  @ShipmentItemId;


            SET @ResultAction = 'UPDATED';

        END;


        --------------------------------------------------
        -- 15. VALIDATE TOTAL SHIPMENT WEIGHT
        --------------------------------------------------

        SELECT

            @KnownItemsWeightKg =

                COALESCE
                (
                    SUM(TotalWeightKg),
                    0
                )

        FROM dbo.ShipmentItems

        WHERE ShipmentId = @ShipmentId;


        IF @MaximumWeightKg IS NOT NULL

           AND @KnownItemsWeightKg >
               @MaximumWeightKg

        BEGIN

            THROW 51015,
                'Total item weight exceeds shipping method weight limit.',
                1;

        END;


        IF @PackageWeightKg IS NOT NULL

           AND @KnownItemsWeightKg >
               @PackageWeightKg

        BEGIN

            THROW 51016,
                'Total item weight exceeds declared package weight.',
                1;

        END;


        --------------------------------------------------
        -- 16. UPDATE SHIPMENT TIMESTAMP
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 17. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 18. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentItemId AS ShipmentItemId,

            @ShipmentId AS ShipmentId,

            @OrderItemId AS OrderItemId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @Quantity AS AddedQuantity,

            COALESCE(@ExistingQuantity, 0)
                + @Quantity AS ShipmentItemQuantity,

            @AllocatedQuantity + @Quantity
                AS TotalAllocatedQuantity,

            CAST(@OrderedQuantity AS BIGINT)
                - @AllocatedQuantity
                - @Quantity
                AS RemainingAllocationQuantity,

            CAST(@ReservedQuantity AS BIGINT)
                - @AllocatedUnshippedQuantity
                - @Quantity
                AS RemainingReservedAllocationQuantity,

            @KnownItemsWeightKg
                AS KnownItemsWeightKg,

            @ResultAction AS ActionType,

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

PRINT 'usp_AddShipmentItem created successfully.';
GO