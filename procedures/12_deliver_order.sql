USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_DeliverOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_DeliverOrder

    @OrderId BIGINT,

    @DeliveredByUserId INT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @Now DATETIME2(0);

        DECLARE @OrderStatus VARCHAR(20);

        DECLARE @ChangeSource VARCHAR(20);

        DECLARE @LatestHistoryStatus VARCHAR(20);

        DECLARE @TotalItems BIGINT;

        DECLARE @TotalDeliveredQuantity BIGINT;

        --------------------------------------------------
        -- 02. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 52701,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'SHIPPED'
        BEGIN

            THROW 52702,
                'Only shipped orders can be delivered.',
                1;

        END;

        --------------------------------------------------
        -- 03. USER VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @DeliveredByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52703,
                'Delivering user does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 04. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @DeliveredByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @ChangeSource = 'ADMIN';

        END

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @DeliveredByUserId

              AND R.RoleName IN
              (
                  'WarehouseManager',
                  'SalesManager'
              )
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52704,
                'User is not authorized to record order delivery.',
                1;

        END;

        --------------------------------------------------
        -- 04.1. SHIPPING MANAGEMENT INTEGRATION
        --------------------------------------------------

        IF OBJECT_ID(N'dbo.Shipments', N'U') IS NOT NULL
        BEGIN

            IF EXISTS
            (
                SELECT 1

                FROM dbo.Shipments
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE OrderId = @OrderId
            )
            BEGIN

                THROW 52720,
                    'Order is managed by Shipping Management. Use usp_DeliverShipment instead.',
                    1;

            END;

        END;

        --------------------------------------------------
        -- 05. STATUS HISTORY VALIDATION
        --------------------------------------------------

        SELECT TOP (1)

            @LatestHistoryStatus = NewStatus

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;

        IF @LatestHistoryStatus IS NULL

           OR @LatestHistoryStatus <> 'SHIPPED'
        BEGIN

            THROW 52705,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 06. ORDER ITEM VALIDATION
        --------------------------------------------------

        SELECT

            @TotalItems = COUNT_BIG(*),

            @TotalDeliveredQuantity =
                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @TotalItems = 0
        BEGIN

            THROW 52706,
                'An empty order cannot be delivered.',
                1;

        END;

        --------------------------------------------------
        -- 07. SHIPMENT CONSISTENCY VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND
              (
                  ShippedQuantity <> Quantity

                  OR ReservedQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 52707,
                'Order items are not fully shipped.',
                1;

        END;

        --------------------------------------------------
        -- 08. SALE MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            INNER JOIN dbo.Inventory AS I
                WITH (HOLDLOCK)

                ON OI.ProductId = I.ProductId

               AND OI.WarehouseId = I.WarehouseId

            OUTER APPLY
            (
                SELECT

                    SUM
                    (
                        CASE

                            WHEN IM.MovementType = 'SALE'

                                THEN CAST(IM.Quantity AS BIGINT)

                            ELSE CAST(0 AS BIGINT)

                        END
                    ) AS TotalSaleQuantity,

                    SUM
                    (
                        CAST(IM.NewReserved AS BIGINT)
                        - IM.PreviousReserved
                    ) AS NetReservedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS M

            WHERE OI.OrderId = @OrderId

              AND
              (
                  COALESCE(M.TotalSaleQuantity, 0)
                      <> OI.ShippedQuantity

                  OR COALESCE(M.NetReservedQuantity, 0)
                      <> 0
              )
        )
        BEGIN

            THROW 52708,
                'Order shipment movement history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 09. RETURN MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

              AND MovementType = 'RETURN'
        )
        BEGIN

            THROW 52709,
                'Order already contains return movements.',
                1;

        END;

        --------------------------------------------------
        -- 10. SHIPPING ADDRESS VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses
                WITH (HOLDLOCK)

            WHERE OrderId = @OrderId

              AND AddressType = 'SHIPPING'
        )
        BEGIN

            THROW 52710,
                'Order shipping address was not found.',
                1;

        END;

        --------------------------------------------------
        -- 11. UPDATE ORDER STATUS
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        UPDATE dbo.Orders

        SET

            OrderStatus = 'DELIVERED',

            DeliveredAt = @Now,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 12. CREATE STATUS HISTORY
        --------------------------------------------------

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

            @ChangeSource,

            N'Order delivered.',

            N'All shipped products recorded as delivered to the customer.',

            @Now
        );

        --------------------------------------------------
        -- 13. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 14. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            O.OrderStatus,

            O.ConfirmedAt,

            O.ProcessingAt,

            O.ShippedAt,

            O.DeliveredAt,

            O.TotalAmount,

            O.CurrencyCode,

            @TotalItems AS TotalItems,

            @TotalDeliveredQuantity
                AS TotalDeliveredQuantity,

            @DeliveredByUserId AS DeliveredByUserId,

            DATEDIFF_BIG
            (
                SECOND,
                O.ShippedAt,
                O.DeliveredAt
            ) AS DeliveryDurationSeconds,

            'SUCCESS' AS ExecutionStatus

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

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