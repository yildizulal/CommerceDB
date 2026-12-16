USE CommerceDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ShipStockTransfer
    @TransferId BIGINT,
    @ShippedByUserId INT
AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE @SourceWarehouseId INT;
        DECLARE @DestinationWarehouseId INT;
        DECLARE @Status VARCHAR(20);
        DECLARE @Now DATETIME2 = SYSUTCDATETIME();

        -- 1. Validate user authorization

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @ShippedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN
            THROW 50101,
                'User is not authorized to ship stock transfers.',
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
            THROW 50102,
                'Stock transfer was not found.',
                1;
        END;

        -- 3. Validate transfer status

        IF @Status <> 'APPROVED'
        BEGIN
            THROW 50103,
                'Only approved transfers can be shipped.',
                1;
        END;

        -- 4. Validate warehouses

        IF
        (
            SELECT COUNT(*)
            FROM dbo.Warehouses WITH (HOLDLOCK)

            WHERE WarehouseId IN
            (
                @SourceWarehouseId,
                @DestinationWarehouseId
            )
            AND IsActive = 1
        ) <> 2
        BEGIN
            THROW 50104,
                'Source or destination warehouse is inactive.',
                1;
        END;

        -- 5. Prepare transfer requirements

        DECLARE @RequiredStock TABLE
        (
            ProductId INT PRIMARY KEY,
            RequiredQuantity BIGINT NOT NULL
        );

        INSERT INTO @RequiredStock
        (
            ProductId,
            RequiredQuantity
        )
        SELECT
            ProductId,
            SUM(CAST(RequestedQuantity AS BIGINT))

        FROM dbo.StockTransferItems WITH (UPDLOCK, HOLDLOCK)

        WHERE TransferId = @TransferId

        GROUP BY ProductId;

        IF NOT EXISTS
        (
            SELECT 1 FROM @RequiredStock
        )
        BEGIN
            THROW 50105,
                'Stock transfer does not contain any items.',
                1;
        END;

        -- 6. Validate transfer item quantities

        IF EXISTS
        (
            SELECT 1
            FROM dbo.StockTransferItems

            WHERE TransferId = @TransferId
              AND
              (
                  ShippedQuantity <> 0
                  OR ReceivedQuantity <> 0
              )
        )
        BEGIN
            THROW 50106,
                'Transfer items contain unexpected shipping quantities.',
                1;
        END;

        -- 7. Validate inventory quantities

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RS.ProductId = I.ProductId
                AND I.WarehouseId = @SourceWarehouseId

            WHERE I.InventoryId IS NULL
               OR I.StockQuantity < RS.RequiredQuantity
               OR I.ReservedQuantity < RS.RequiredQuantity
        )
        BEGIN
            THROW 50107,
                'Insufficient stock or reserved quantity.',
                1;
        END;

        -- 8. Validate transfer-specific reservations

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            INNER JOIN dbo.Inventory AS I
                ON RS.ProductId = I.ProductId
                AND I.WarehouseId = @SourceWarehouseId

            OUTER APPLY
            (
                SELECT
                    SUM
                    (
                        CASE
                            WHEN IM.MovementType = 'RESERVATION'
                                THEN CAST(IM.Quantity AS BIGINT)

                            WHEN IM.MovementType = 'RELEASE'
                                THEN -CAST(IM.Quantity AS BIGINT)

                            ELSE 0
                        END
                    ) AS NetReservedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId
                  AND IM.ReferenceType = 'STOCK_TRANSFER'
                  AND IM.ReferenceId = @TransferId
            ) AS Reservation

            WHERE ISNULL
            (
                Reservation.NetReservedQuantity,
                0
            ) <> RS.RequiredQuantity
        )
        BEGIN
            THROW 50108,
                'Transfer-specific reservation is missing or invalid.',
                1;
        END;

        -- 9. Prepare inventory change tables

        DECLARE @ReleasedStock TABLE
        (
            InventoryId INT,
            Quantity INT,
            PreviousStock INT,
            NewStock INT,
            PreviousReserved INT,
            NewReserved INT
        );

        DECLARE @ShippedStock TABLE
        (
            InventoryId INT,
            Quantity INT,
            PreviousStock INT,
            NewStock INT,
            PreviousReserved INT,
            NewReserved INT
        );

        -- 10. Release reserved inventory

        UPDATE I

        SET ReservedQuantity =
            I.ReservedQuantity - RS.RequiredQuantity,

            UpdatedAt = @Now

        OUTPUT
            inserted.InventoryId,
            deleted.ReservedQuantity -
                inserted.ReservedQuantity,
            deleted.StockQuantity,
            inserted.StockQuantity,
            deleted.ReservedQuantity,
            inserted.ReservedQuantity

        INTO @ReleasedStock

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredStock AS RS
            ON I.ProductId = RS.ProductId

        WHERE I.WarehouseId = @SourceWarehouseId;

        -- 11. Record reservation release movements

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
            'RELEASE',
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            'STOCK_TRANSFER',
            @TransferId,
            N'Reservation released for warehouse shipment.',
            @ShippedByUserId,
            @Now

        FROM @ReleasedStock;

        -- 12. Deduct physical stock

        UPDATE I

        SET StockQuantity =
            I.StockQuantity - RS.RequiredQuantity,

            UpdatedAt = @Now

        OUTPUT
            inserted.InventoryId,
            deleted.StockQuantity -
                inserted.StockQuantity,
            deleted.StockQuantity,
            inserted.StockQuantity,
            deleted.ReservedQuantity,
            inserted.ReservedQuantity

        INTO @ShippedStock

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredStock AS RS
            ON I.ProductId = RS.ProductId

        WHERE I.WarehouseId = @SourceWarehouseId;

        -- 13. Record transfer-out movements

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
            'TRANSFER_OUT',
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            'STOCK_TRANSFER',
            @TransferId,
            N'Inventory shipped from source warehouse.',
            @ShippedByUserId,
            @Now

        FROM @ShippedStock;

        -- 14. Update shipped quantities

        UPDATE dbo.StockTransferItems

        SET
            ShippedQuantity = RequestedQuantity,
            UpdatedAt = @Now

        WHERE TransferId = @TransferId;

        -- 15. Update transfer status

        UPDATE dbo.StockTransfers

        SET
            Status = 'IN_TRANSIT',
            ShippedAt = @Now

        WHERE TransferId = @TransferId;

        COMMIT TRANSACTION;

        -- 16. Return operation result

        SELECT
            @TransferId AS TransferId,
            'IN_TRANSIT' AS TransferStatus,
            COUNT(*) AS ShippedProductCount,
            SUM(CAST(Quantity AS BIGINT))
                AS TotalShippedQuantity

        FROM @ShippedStock;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO