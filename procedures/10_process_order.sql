USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_ProcessOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ProcessOrder

    @OrderId BIGINT,

    @ProcessedByUserId INT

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

        DECLARE @TotalReservedQuantity BIGINT;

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

            THROW 52501,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'CONFIRMED'
        BEGIN

            THROW 52502,
                'Only confirmed orders can be processed.',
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

            WHERE UserId = @ProcessedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52503,
                'Processing user does not exist or is inactive.',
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

            WHERE UR.UserId = @ProcessedByUserId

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

            WHERE UR.UserId = @ProcessedByUserId

              AND R.RoleName = 'WarehouseManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52504,
                'User is not authorized to process orders.',
                1;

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

           OR @LatestHistoryStatus <> 'CONFIRMED'
        BEGIN

            THROW 52505,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 06. ORDER ITEM VALIDATION
        --------------------------------------------------

        SELECT

            @TotalItems = COUNT_BIG(*),

            @TotalReservedQuantity =
                COALESCE
                (
                    SUM(CAST(ReservedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @TotalItems = 0
        BEGIN

            THROW 52506,
                'An empty order cannot be processed.',
                1;

        END;

        --------------------------------------------------
        -- 07. RESERVATION CONSISTENCY VALIDATION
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

            THROW 52507,
                'Order items are not fully reserved.',
                1;

        END;

        --------------------------------------------------
        -- 08. INVENTORY RESERVATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON OI.ProductId = I.ProductId

               AND OI.WarehouseId = I.WarehouseId

            WHERE OI.OrderId = @OrderId

              AND
              (
                  I.InventoryId IS NULL

                  OR I.ReservedQuantity
                     < OI.ReservedQuantity

                  OR I.StockQuantity
                     < OI.Quantity
              )
        )
        BEGIN

            THROW 52508,
                'Inventory reservation is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 09. INVENTORY MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            INNER JOIN dbo.Inventory AS I

                ON OI.ProductId = I.ProductId

               AND OI.WarehouseId = I.WarehouseId

            OUTER APPLY
            (
                SELECT

                    SUM
                    (
                        CAST
                        (
                            CASE

                                WHEN IM.MovementType = 'RESERVATION'
                                    THEN IM.Quantity

                                WHEN IM.MovementType = 'RELEASE'
                                    THEN -IM.Quantity

                                ELSE 0

                            END AS BIGINT
                        )
                    ) AS NetReservedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS M

            WHERE OI.OrderId = @OrderId

              AND COALESCE(M.NetReservedQuantity, 0)
                  <> OI.ReservedQuantity
        )
        BEGIN

            THROW 52509,
                'Order reservation movement history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 10. WAREHOUSE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            INNER JOIN dbo.Warehouses AS W
                WITH (HOLDLOCK)

                ON OI.WarehouseId = W.WarehouseId

            WHERE OI.OrderId = @OrderId

              AND W.IsActive = 0
        )
        BEGIN

            THROW 52510,
                'Order contains inactive warehouses.',
                1;

        END;

        --------------------------------------------------
        -- 11. UPDATE ORDER STATUS
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        UPDATE dbo.Orders

        SET

            OrderStatus = 'PROCESSING',

            ProcessingAt = @Now,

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

            'CONFIRMED',

            'PROCESSING',

            @ProcessedByUserId,

            @ChangeSource,

            N'Order processing started.',

            N'Reserved products are being prepared for shipment.',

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

            @TotalItems AS TotalItems,

            @TotalReservedQuantity
                AS TotalReservedQuantity,

            @ProcessedByUserId AS ProcessedByUserId,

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