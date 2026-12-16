USE CommerceDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ReceiveStockTransfer
    @TransferId BIGINT,
    @ReceivedByUserId INT
AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE @SourceWarehouseId INT;
        DECLARE @DestinationWarehouseId INT;
        DECLARE @Status VARCHAR(20);
        DECLARE @Now DATETIME2;

        -- 1. Validate user authorization

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @ReceivedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN
            THROW 50201,
                'User is not authorized to receive stock transfers.',
                1;
        END;

        -- 2. Retrieve and lock transfer

        SELECT
            @SourceWarehouseId = SourceWarehouseId,
            @DestinationWarehouseId = DestinationWarehouseId,
            @Status = Status

        FROM dbo.StockTransfers WITH (UPDLOCK, HOLDLOCK)

        WHERE TransferId = @TransferId;

        IF @Status IS NULL
        BEGIN
            THROW 50202,
                'Stock transfer was not found.',
                1;
        END;

        -- 3. Validate transfer status

        IF @Status <> 'IN_TRANSIT'
        BEGIN
            THROW 50203,
                'Only in-transit transfers can be received.',
                1;
        END;

        -- 4. Validate destination warehouse

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.Warehouses WITH (HOLDLOCK)

            WHERE WarehouseId = @DestinationWarehouseId
              AND IsActive = 1
        )
        BEGIN
            THROW 50204,
                'Destination warehouse is inactive.',
                1;
        END;

        -- 5. Prepare receiving requirements

        DECLARE @ReceivingStock TABLE
        (
            ProductId INT PRIMARY KEY,
            ReceivedQuantity BIGINT NOT NULL
        );

        INSERT INTO @ReceivingStock
        (
            ProductId,
            ReceivedQuantity
        )
        SELECT
            ProductId,
            SUM(CAST(ShippedQuantity AS BIGINT))

        FROM dbo.StockTransferItems WITH (UPDLOCK, HOLDLOCK)

        WHERE TransferId = @TransferId

        GROUP BY ProductId;

        IF NOT EXISTS
        (
            SELECT 1 FROM @ReceivingStock
        )
        BEGIN
            THROW 50205,
                'Stock transfer does not contain any items.',
                1;
        END;

        -- 6. Validate shipped and received quantities

        IF EXISTS
        (
            SELECT 1
            FROM dbo.StockTransferItems

            WHERE TransferId = @TransferId
              AND
              (
                  ShippedQuantity <= 0
                  OR ShippedQuantity <> RequestedQuantity
                  OR ReceivedQuantity <> 0
              )
        )
        BEGIN
            THROW 50206,
                'Transfer items contain invalid receiving quantities.',
                1;
        END;

        -- 7. Validate source warehouse movement history

        IF EXISTS
        (
            SELECT 1

            FROM @ReceivingStock AS RS

            OUTER APPLY
            (
                SELECT
                    SUM(CAST(IM.Quantity AS BIGINT))
                        AS TotalShippedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                INNER JOIN dbo.Inventory AS I
                    ON IM.InventoryId = I.InventoryId

                WHERE I.ProductId = RS.ProductId
                  AND I.WarehouseId = @SourceWarehouseId
                  AND IM.MovementType = 'TRANSFER_OUT'
                  AND IM.ReferenceType = 'STOCK_TRANSFER'
                  AND IM.ReferenceId = @TransferId

            ) AS Shipment

            WHERE ISNULL
            (
                Shipment.TotalShippedQuantity,
                0
            ) <> RS.ReceivedQuantity
        )
        BEGIN
            THROW 50207,
                'Transfer-out movement history is missing or invalid.',
                1;
        END;

        -- 8. Prevent duplicate receiving movements

        IF EXISTS
        (
            SELECT 1
            FROM dbo.InventoryMovements WITH (HOLDLOCK)

            WHERE ReferenceType = 'STOCK_TRANSFER'
              AND ReferenceId = @TransferId
              AND MovementType = 'TRANSFER_IN'
        )
        BEGIN
            THROW 50208,
                'Transfer-in movements already exist.',
                1;
        END;

        -- 9. Validate destination inventory records

        IF EXISTS
        (
            SELECT 1

            FROM @ReceivingStock AS RS

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RS.ProductId = I.ProductId
                AND I.WarehouseId = @DestinationWarehouseId

            WHERE I.InventoryId IS NULL
        )
        BEGIN
            THROW 50209,
                'Destination inventory record is missing.',
                1;
        END;

        -- 10. Prevent integer overflow

        IF EXISTS
        (
            SELECT 1

            FROM @ReceivingStock AS RS

            INNER JOIN dbo.Inventory AS I
                ON RS.ProductId = I.ProductId
                AND I.WarehouseId = @DestinationWarehouseId

            WHERE CAST(I.StockQuantity AS BIGINT)
                + RS.ReceivedQuantity > 2147483647
        )
        BEGIN
            THROW 50210,
                'Receiving quantity exceeds inventory capacity.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        -- 11. Prepare inventory change history

        DECLARE @InventoryChanges TABLE
        (
            InventoryId INT,
            Quantity INT,
            PreviousStock INT,
            NewStock INT,
            PreviousReserved INT,
            NewReserved INT
        );

        -- 12. Increase destination warehouse stock

        UPDATE I

        SET
            StockQuantity =
                I.StockQuantity + RS.ReceivedQuantity,

            UpdatedAt = @Now

        OUTPUT
            inserted.InventoryId,
            inserted.StockQuantity -
                deleted.StockQuantity,
            deleted.StockQuantity,
            inserted.StockQuantity,
            deleted.ReservedQuantity,
            inserted.ReservedQuantity

        INTO @InventoryChanges

        FROM dbo.Inventory AS I

        INNER JOIN @ReceivingStock AS RS
            ON I.ProductId = RS.ProductId

        WHERE I.WarehouseId = @DestinationWarehouseId;

        -- 13. Create transfer-in movements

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
            'TRANSFER_IN',
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            'STOCK_TRANSFER',
            @TransferId,
            N'Inventory received at destination warehouse.',
            @ReceivedByUserId,
            @Now

        FROM @InventoryChanges;

        -- 14. Update received quantities

        UPDATE dbo.StockTransferItems

        SET
            ReceivedQuantity = ShippedQuantity,
            UpdatedAt = @Now

        WHERE TransferId = @TransferId;

        -- 15. Complete stock transfer

        UPDATE dbo.StockTransfers

        SET
            Status = 'COMPLETED',
            CompletedByUserId = @ReceivedByUserId,
            CompletedAt = @Now

        WHERE TransferId = @TransferId;

        COMMIT TRANSACTION;

        -- 16. Return operation result

        SELECT
            @TransferId AS TransferId,
            'COMPLETED' AS TransferStatus,
            COUNT(*) AS ReceivedProductCount,
            SUM(CAST(Quantity AS BIGINT))
                AS TotalReceivedQuantity

        FROM @InventoryChanges;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO