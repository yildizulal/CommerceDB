USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- REMOVE SHIPMENT ITEM PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_RemoveShipmentItem

    @ShipmentId BIGINT,

    @OrderItemId BIGINT,

    @Quantity INT,

    @RemovedByUserId INT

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

            @ShipmentItemId BIGINT,

            @ExistingQuantity INT,

            @RemainingQuantity INT,

            @ShippedQuantity INT,

            @DeliveredQuantity INT,

            @ReturnedQuantity INT,

            @OrderedQuantity INT,

            @ReservedQuantity INT,

            @AllocatedQuantity BIGINT,

            @AllocatedUnshippedQuantity BIGINT,

            @RemainingItemCount INT,

            @KnownItemsWeightKg DECIMAL(28,3),

            @ResultAction VARCHAR(20);


        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @OrderItemId IS NULL
           OR @OrderItemId <= 0

           OR @Quantity IS NULL
           OR @Quantity <= 0

           OR @RemovedByUserId IS NULL
           OR @RemovedByUserId <= 0

        BEGIN

            THROW 51001,
                'Invalid shipment item removal parameters.',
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

            WHERE U.UserId = @RemovedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51002,
                'User is not authorized to remove shipment items.',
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

            THROW 51003,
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

            THROW 51004,
                'Order status does not allow shipment item removal.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = S.ShipmentStatus,

            @WarehouseId = S.WarehouseId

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

            THROW 51005,
                'Shipment status does not allow item removal.',
                1;

        END;


        --------------------------------------------------
        -- 06. LOCK AND VALIDATE ORDER ITEM
        --------------------------------------------------

        SELECT

            @OrderedQuantity = OI.Quantity,

            @ReservedQuantity = OI.ReservedQuantity

        FROM dbo.OrderItems AS OI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OI.OrderItemId = @OrderItemId

          AND OI.OrderId = @OrderId

          AND OI.WarehouseId = @WarehouseId;


        IF @OrderedQuantity IS NULL
        BEGIN

            THROW 51006,
                'Order item does not belong to this order or warehouse.',
                1;

        END;


        --------------------------------------------------
        -- 07. LOCK AND VALIDATE SHIPMENT ITEM
        --------------------------------------------------

        SELECT

            @ShipmentItemId = SI.ShipmentItemId,

            @ExistingQuantity = SI.Quantity,

            @ShippedQuantity = SI.ShippedQuantity,

            @DeliveredQuantity = SI.DeliveredQuantity,

            @ReturnedQuantity = SI.ReturnedQuantity

        FROM dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE SI.ShipmentId = @ShipmentId

          AND SI.OrderItemId = @OrderItemId;


        IF @ShipmentItemId IS NULL
        BEGIN

            THROW 51007,
                'Shipment item does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE PROCESSED QUANTITIES
        --------------------------------------------------

        IF @ShippedQuantity <> 0

           OR @DeliveredQuantity <> 0

           OR @ReturnedQuantity <> 0

        BEGIN

            THROW 51008,
                'Processed shipment items cannot be removed.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE REMOVAL QUANTITY
        --------------------------------------------------

        IF @Quantity > @ExistingQuantity
        BEGIN

            THROW 51009,
                'Removal quantity exceeds shipment item quantity.',
                1;

        END;


        SET @RemainingQuantity =

            @ExistingQuantity - @Quantity;


        SET @Now = SYSUTCDATETIME();


        --------------------------------------------------
        -- 10. DELETE OR UPDATE SHIPMENT ITEM
        --------------------------------------------------

        IF @RemainingQuantity = 0
        BEGIN

            DELETE FROM dbo.ShipmentItems

            WHERE ShipmentItemId =
                  @ShipmentItemId;


            SET @ResultAction = 'DELETED';

        END;

        ELSE

        BEGIN

            UPDATE dbo.ShipmentItems

            SET

                Quantity = @RemainingQuantity,

                UpdatedAt = @Now

            WHERE ShipmentItemId =
                  @ShipmentItemId;


            SET @ResultAction = 'UPDATED';

        END;


        --------------------------------------------------
        -- 11. RECALCULATE ORDER ITEM ALLOCATIONS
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
        -- 12. RECALCULATE SHIPMENT ITEM SUMMARY
        --------------------------------------------------

        SELECT

            @RemainingItemCount = COUNT(*),

            @KnownItemsWeightKg =

                COALESCE
                (
                    SUM(TotalWeightKg),
                    0
                )

        FROM dbo.ShipmentItems

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 13. UPDATE SHIPMENT TIMESTAMP
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 14. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 15. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentItemId AS ShipmentItemId,

            @ShipmentId AS ShipmentId,

            @OrderItemId AS OrderItemId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @ExistingQuantity AS PreviousQuantity,

            @Quantity AS RemovedQuantity,

            @RemainingQuantity AS ShipmentItemQuantity,

            @AllocatedQuantity AS TotalAllocatedQuantity,

            CAST(@OrderedQuantity AS BIGINT)
                - @AllocatedQuantity
                AS RemainingAllocationQuantity,

            CAST(@ReservedQuantity AS BIGINT)
                - @AllocatedUnshippedQuantity
                AS RemainingReservedAllocationQuantity,

            @RemainingItemCount AS RemainingItemCount,

            @KnownItemsWeightKg AS KnownItemsWeightKg,

            CASE

                WHEN @RemainingItemCount = 0
                    THEN CAST(1 AS BIT)

                ELSE CAST(0 AS BIT)

            END AS IsShipmentEmpty,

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

PRINT 'usp_RemoveShipmentItem created successfully.';
GO