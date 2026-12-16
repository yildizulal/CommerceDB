USE CommerceDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ApproveStockTransfer
    @TransferId BIGINT,
    @ApprovedByUserId INT
AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE @SourceWarehouseId INT;
        DECLARE @DestinationWarehouseId INT;
        DECLARE @Status VARCHAR(20);
        DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

        -- 1. Validate approving user

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @ApprovedByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN
            THROW 50001,
                'User is not authorized to approve stock transfers.',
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
            THROW 50002,
                'Stock transfer was not found.',
                1;
        END;

        -- 3. Validate transfer status

        IF @Status <> 'PENDING'
        BEGIN
            THROW 50003,
                'Only pending transfers can be approved.',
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
            THROW 50004,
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
            THROW 50005,
                'Stock transfer does not contain any items.',
                1;
        END;

        -- 6. Validate products

        IF EXISTS
        (
            SELECT 1
            FROM @RequiredStock AS RS

            INNER JOIN dbo.Products AS P WITH (HOLDLOCK)
                ON RS.ProductId = P.ProductId

            WHERE P.IsActive = 0
        )
        BEGIN
            THROW 50006,
                'Transfer contains inactive products.',
                1;
        END;

        -- 7. Validate available inventory

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RS.ProductId = I.ProductId
                AND I.WarehouseId = @SourceWarehouseId

            WHERE I.InventoryId IS NULL
               OR I.AvailableQuantity < RS.RequiredQuantity
        )
        BEGIN
            THROW 50007,
                'Insufficient available stock for transfer.',
                1;
        END;

        -- 8. Store inventory changes

        DECLARE @InventoryChanges TABLE
        (
            InventoryId INT,
            Quantity INT,
            PreviousStock INT,
            NewStock INT,
            PreviousReserved INT,
            NewReserved INT
        );

        -- 9. Reserve inventory

        UPDATE I

        SET ReservedQuantity =
            I.ReservedQuantity + RS.RequiredQuantity,

            UpdatedAt = @Now

        OUTPUT
            inserted.InventoryId,
            inserted.ReservedQuantity -
                deleted.ReservedQuantity,
            deleted.StockQuantity,
            inserted.StockQuantity,
            deleted.ReservedQuantity,
            inserted.ReservedQuantity

        INTO @InventoryChanges

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredStock AS RS
            ON I.ProductId = RS.ProductId

        WHERE I.WarehouseId = @SourceWarehouseId;

        -- 10. Create inventory movement records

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
            'RESERVATION',
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            'STOCK_TRANSFER',
            @TransferId,
            N'Stock reserved for approved warehouse transfer.',
            @ApprovedByUserId,
            @Now

        FROM @InventoryChanges;

        -- 11. Approve stock transfer

        UPDATE dbo.StockTransfers

        SET Status = 'APPROVED',
            ApprovedByUserId = @ApprovedByUserId,
            ApprovedAt = @Now

        WHERE TransferId = @TransferId;

        COMMIT TRANSACTION;

        -- 12. Return operation result

        SELECT
            @TransferId AS TransferId,
            'APPROVED' AS TransferStatus,
            COUNT(*) AS ReservedProductCount,
            SUM(Quantity) AS TotalReservedQuantity

        FROM @InventoryChanges;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO