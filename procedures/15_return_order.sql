USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_ReturnOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ReturnOrder

    @OrderId BIGINT,

    @ReturnedByUserId INT,

    @ReturnReason NVARCHAR(500)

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

        DECLARE @ReturnedItemCount INT;
        DECLARE @TotalReturnedQuantity BIGINT;

        DECLARE @ReturnedProductCost DECIMAL(19,2);

        --------------------------------------------------
        -- 02. RETURN REASON VALIDATION
        --------------------------------------------------

        SET @ReturnReason =
            NULLIF(TRIM(@ReturnReason), N'');

        IF @ReturnReason IS NULL
        BEGIN

            THROW 53001,
                'Return reason is required.',
                1;

        END;

        --------------------------------------------------
        -- 03. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 53002,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus NOT IN
        (
            'DELIVERED',
            'COMPLETED'
        )
        BEGIN

            THROW 53003,
                'Only delivered or completed orders can be returned.',
                1;

        END;

        --------------------------------------------------
        -- 04. USER VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @ReturnedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 53004,
                'Returning user does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 05. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @ReturnedByUserId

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

            WHERE UR.UserId = @ReturnedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 53005,
                'User is not authorized to return orders.',
                1;

        END;


        --------------------------------------------------
        -- 05.1. SHIPPING MANAGEMENT INTEGRATION
        --------------------------------------------------

        IF OBJECT_ID(N'dbo.Shipments', N'U') IS NOT NULL
        BEGIN

            --------------------------------------------------
            -- PREVENT DUPLICATE INVENTORY RETURNS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.Shipments
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE OrderId = @OrderId
            )
            BEGIN

                THROW 53020,
                    'Order is managed by Shipping Management. Use usp_InitiateShipmentReturn and usp_CompleteShipmentReturn instead.',
                    1;

            END;

        END;

        --------------------------------------------------
        -- 06. STATUS HISTORY VALIDATION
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

           OR @LatestHistoryStatus <> @OrderStatus
        BEGIN

            THROW 53006,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07. PREPARE RETURN QUANTITIES
        --------------------------------------------------

        DECLARE @RequiredReturn TABLE
        (
            ProductId INT NOT NULL,

            WarehouseId INT NOT NULL,

            ReturnQuantity BIGINT NOT NULL,

            PRIMARY KEY (ProductId, WarehouseId)
        );

        INSERT INTO @RequiredReturn
        (
            ProductId,
            WarehouseId,
            ReturnQuantity
        )
        SELECT

            ProductId,

            WarehouseId,

            SUM(CAST(ShippedQuantity AS BIGINT))

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        GROUP BY

            ProductId,

            WarehouseId;

        IF NOT EXISTS
        (
            SELECT 1
            FROM @RequiredReturn
        )
        BEGIN

            THROW 53007,
                'An empty order cannot be returned.',
                1;

        END;

        --------------------------------------------------
        -- 08. ORDER ITEM CONSISTENCY VALIDATION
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

            THROW 53008,
                'Order items are not eligible for return.',
                1;

        END;

        --------------------------------------------------
        -- 09. WAREHOUSE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredReturn AS RR

            LEFT JOIN dbo.Warehouses AS W
                WITH (HOLDLOCK)

                ON RR.WarehouseId = W.WarehouseId

            WHERE W.WarehouseId IS NULL

               OR W.IsActive = 0
        )
        BEGIN

            THROW 53009,
                'Return warehouse does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 10. INVENTORY VALIDATION AND LOCKING
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredReturn AS RR

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RR.ProductId = I.ProductId

               AND RR.WarehouseId = I.WarehouseId

            WHERE I.InventoryId IS NULL
        )
        BEGIN

            THROW 53010,
                'Return inventory record was not found.',
                1;

        END;

        --------------------------------------------------
        -- 11. INVENTORY OVERFLOW PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredReturn AS RR

            INNER JOIN dbo.Inventory AS I

                ON RR.ProductId = I.ProductId

               AND RR.WarehouseId = I.WarehouseId

            WHERE CAST(I.StockQuantity AS BIGINT)
                  + RR.ReturnQuantity > 2147483647
        )
        BEGIN

            THROW 53011,
                'Returned quantity exceeds inventory integer capacity.',
                1;

        END;

        --------------------------------------------------
        -- 12. DUPLICATE RETURN PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

              AND MovementType = 'RETURN'
        )
        BEGIN

            THROW 53012,
                'Return movements already exist for this order.',
                1;

        END;

        --------------------------------------------------
        -- 13. SALE MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredReturn AS RR

            INNER JOIN dbo.Inventory AS I

                ON RR.ProductId = I.ProductId

               AND RR.WarehouseId = I.WarehouseId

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

            WHERE COALESCE(M.TotalSaleQuantity, 0)
                  <> RR.ReturnQuantity

               OR COALESCE(M.NetReservedQuantity, 0)
                  <> 0
        )
        BEGIN

            THROW 53013,
                'Order sale movement history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 14. PREPARE INVENTORY CHANGE TRACKING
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
        -- 15. RESTORE PHYSICAL INVENTORY
        --------------------------------------------------

        UPDATE I

        SET

            I.StockQuantity =
                I.StockQuantity
                + CAST(RR.ReturnQuantity AS INT),

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            inserted.StockQuantity
                - deleted.StockQuantity,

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

        INNER JOIN @RequiredReturn AS RR

            ON I.ProductId = RR.ProductId

           AND I.WarehouseId = RR.WarehouseId;

        --------------------------------------------------
        -- 16. INVENTORY UPDATE COUNT VALIDATION
        --------------------------------------------------

        IF
        (
            SELECT COUNT(*)
            FROM @InventoryChanges
        )
        <>
        (
            SELECT COUNT(*)
            FROM @RequiredReturn
        )
        BEGIN

            THROW 53014,
                'Unexpected inventory return count.',
                1;

        END;

        --------------------------------------------------
        -- 17. CREATE RETURN MOVEMENTS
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

            'RETURN',

            Quantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            'ORDER',

            @OrderId,

            N'Returned customer products restored to inventory.',

            @ReturnedByUserId,

            @Now

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 18. UPDATE ORDER ITEM RETURN QUANTITIES
        --------------------------------------------------

        UPDATE dbo.OrderItems

        SET

            ReturnedQuantity = ShippedQuantity,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        SET @ReturnedItemCount = @@ROWCOUNT;

        SELECT

            @TotalReturnedQuantity =
                SUM(CAST(Quantity AS BIGINT))

        FROM @InventoryChanges;

        SELECT

            @ReturnedProductCost =
                SUM(LineCost)

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 19. FINAL INVENTORY BALANCE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT InventoryId

            FROM dbo.InventoryMovements
                WITH (HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

            GROUP BY InventoryId

            HAVING SUM
            (
                CAST(NewStock AS BIGINT)
                - PreviousStock
            ) <> 0

            OR SUM
            (
                CAST(NewReserved AS BIGINT)
                - PreviousReserved
            ) <> 0
        )
        BEGIN

            THROW 53015,
                'Order inventory balance was not fully restored.',
                1;

        END;

        --------------------------------------------------
        -- 20. UPDATE ORDER STATUS
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            OrderStatus = 'RETURNED',

            ReturnedAt = @Now,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 21. CREATE STATUS HISTORY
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

            @OrderStatus,

            'RETURNED',

            @ReturnedByUserId,

            @ChangeSource,

            @ReturnReason,

            N'All returned products successfully restored to inventory.',

            @Now
        );

        --------------------------------------------------
        -- 22. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 23. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            @OrderStatus AS PreviousStatus,

            O.OrderStatus,

            O.DeliveredAt,

            O.CompletedAt,

            O.ReturnedAt,

            O.CurrencyCode,

            O.TotalAmount AS OriginalOrderAmount,

            @ReturnedItemCount AS ReturnedItemCount,

            @TotalReturnedQuantity AS TotalReturnedQuantity,

            @ReturnedProductCost AS ReturnedProductCost,

            @ReturnReason AS ReturnReason,

            @ReturnedByUserId AS ReturnedByUserId,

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