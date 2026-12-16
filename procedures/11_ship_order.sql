USE [CommerceDB]
GO
/****** Nesnesi: StoredProcedure [dbo].[usp_ShipOrder] Betik Tarihi: 13.12.2026 16:44:36 ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

--------------------------------------------------
-- PROCEDURE: usp_ShipOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE [dbo].[usp_ShipOrder]

    @OrderId BIGINT,

    @ShippedByUserId INT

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

        DECLARE @ShippedItemCount INT;

        DECLARE @TotalShippedQuantity BIGINT;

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

            THROW 52601,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'PROCESSING'
        BEGIN

            THROW 52602,
                'Only processing orders can be shipped.',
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

            WHERE UserId = @ShippedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52603,
                'Shipping user does not exist or is inactive.',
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

            WHERE UR.UserId = @ShippedByUserId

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

            WHERE UR.UserId = @ShippedByUserId

              AND R.RoleName = 'WarehouseManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52604,
                'User is not authorized to ship orders.',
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

                THROW 52614,
                    'Order is managed by Shipping Management. Use usp_ShipShipment instead.',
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

           OR @LatestHistoryStatus <> 'PROCESSING'
        BEGIN

            THROW 52605,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 06. PREPARE SHIPMENT QUANTITIES
        --------------------------------------------------

        DECLARE @RequiredStock TABLE
        (
            ProductId INT NOT NULL,

            WarehouseId INT NOT NULL,

            RequiredQuantity BIGINT NOT NULL,

            PRIMARY KEY (ProductId, WarehouseId)
        );

        INSERT INTO @RequiredStock
        (
            ProductId,
            WarehouseId,
            RequiredQuantity
        )
        SELECT

            ProductId,

            WarehouseId,

            SUM(CAST(Quantity AS BIGINT))

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        GROUP BY

            ProductId,

            WarehouseId;

        IF NOT EXISTS
        (
            SELECT 1
            FROM @RequiredStock
        )
        BEGIN

            THROW 52606,
                'An empty order cannot be shipped.',
                1;

        END;

        --------------------------------------------------
        -- 07. ORDER ITEM CONSISTENCY VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND
              (
                  ReservedQuantity <> Quantity

                  OR ShippedQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 52607,
                'Order items are not ready for shipment.',
                1;

        END;

        --------------------------------------------------
        -- 08. WAREHOUSE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Warehouses AS W
                WITH (HOLDLOCK)

                ON RS.WarehouseId = W.WarehouseId

            WHERE W.WarehouseId IS NULL

               OR W.IsActive = 0
        )
        BEGIN

            THROW 52608,
                'Order contains inactive or invalid warehouses.',
                1;

        END;

        --------------------------------------------------
        -- 09. SHIPPING ADDRESS VALIDATION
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

            THROW 52609,
                'A shipping address is required.',
                1;

        END;

        --------------------------------------------------
        -- 10. INVENTORY VALIDATION AND LOCKING
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RS.ProductId = I.ProductId

               AND RS.WarehouseId = I.WarehouseId

            WHERE I.InventoryId IS NULL

               OR I.StockQuantity
                  < RS.RequiredQuantity

               OR I.ReservedQuantity
                  < RS.RequiredQuantity
        )
        BEGIN

            THROW 52610,
                'Insufficient physical or reserved stock.',
                1;

        END;

        --------------------------------------------------
        -- 11. ORDER RESERVATION HISTORY VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            INNER JOIN dbo.Inventory AS I

                ON RS.ProductId = I.ProductId

               AND RS.WarehouseId = I.WarehouseId

            OUTER APPLY
            (
                SELECT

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

            WHERE COALESCE(M.NetReservedQuantity, 0)
                  <> RS.RequiredQuantity
        )
        BEGIN

            THROW 52611,
                'Order reservation history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 12. DUPLICATE SHIPMENT PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

              AND MovementType IN
              (
                  'SALE',
                  'RETURN'
              )
        )
        BEGIN

            THROW 52612,
                'Order already contains sale or return movements.',
                1;

        END;

        --------------------------------------------------
        -- 13. PREPARE INVENTORY CHANGE TRACKING
        --------------------------------------------------

        DECLARE @InventoryChanges TABLE
        (
            InventoryId INT PRIMARY KEY,

            Quantity INT NOT NULL,

            PreviousStock INT NOT NULL,

            NewStock INT NOT NULL,

            PreviousReserved INT NOT NULL,

            NewReserved INT NOT NULL
        );

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 14. REDUCE PHYSICAL AND RESERVED STOCK
        --------------------------------------------------

        UPDATE I

        SET

            I.StockQuantity =
                I.StockQuantity
                - CAST(RS.RequiredQuantity AS INT),

            I.ReservedQuantity =
                I.ReservedQuantity
                - CAST(RS.RequiredQuantity AS INT),

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            deleted.StockQuantity
                - inserted.StockQuantity,

            deleted.StockQuantity,

            inserted.StockQuantity,

            deleted.ReservedQuantity,

            inserted.ReservedQuantity

        INTO @InventoryChanges
        (
            InventoryId,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved
        )

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredStock AS RS

            ON I.ProductId = RS.ProductId

           AND I.WarehouseId = RS.WarehouseId;

        --------------------------------------------------
        -- 15. INVENTORY UPDATE COUNT VALIDATION
        --------------------------------------------------

        IF
        (
            SELECT COUNT(*)
            FROM @InventoryChanges
        )
        <>
        (
            SELECT COUNT(*)
            FROM @RequiredStock
        )
        BEGIN

            THROW 52613,
                'Unexpected inventory update count.',
                1;

        END;

        --------------------------------------------------
        -- 16. CREATE SALE INVENTORY MOVEMENTS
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

            InventoryId,

            'SALE',

            Quantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            'ORDER',

            @OrderId,

            N'Reserved inventory shipped for customer order.',

            @ShippedByUserId,

            @Now

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 17. UPDATE ORDER ITEM SHIPMENT QUANTITIES
        --------------------------------------------------

        UPDATE dbo.OrderItems

        SET

            ShippedQuantity = Quantity,

            ReservedQuantity = 0,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        SET @ShippedItemCount = @@ROWCOUNT;

        SELECT

            @TotalShippedQuantity =
                SUM(CAST(Quantity AS BIGINT))

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 18. UPDATE ORDER STATUS
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            OrderStatus = 'SHIPPED',

            ShippedAt = @Now,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 19. CREATE STATUS HISTORY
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

            'PROCESSING',

            'SHIPPED',

            @ShippedByUserId,

            @ChangeSource,

            N'Order shipped.',

            N'Physical and reserved inventory successfully reduced.',

            @Now
        );

        --------------------------------------------------
        -- 20. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 21. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            O.OrderStatus,

            O.ConfirmedAt,

            O.ProcessingAt,

            O.ShippedAt,

            O.TotalAmount,

            O.CurrencyCode,

            @ShippedItemCount AS ShippedItemCount,

            @TotalShippedQuantity AS TotalShippedQuantity,

            @ShippedByUserId AS ShippedByUserId,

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

PRINT 'usp_ShipOrder integration updated successfully.';
GO