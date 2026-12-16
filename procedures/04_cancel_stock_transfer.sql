USE CommerceDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CancelStockTransfer
    @TransferId BIGINT,
    @CancelledByUserId INT,
    @CancellationReason NVARCHAR(500)
AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE @SourceWarehouseId INT;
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

            WHERE U.UserId = @CancelledByUserId
              AND U.IsActive = 1
              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN
            THROW 50301,
                'User is not authorized to cancel stock transfers.',
                1;
        END;

        -- 2. Validate cancellation reason

        IF @CancellationReason IS NULL
           OR LEN(TRIM(@CancellationReason)) = 0
        BEGIN
            THROW 50302,
                'Cancellation reason is required.',
                1;
        END;

        -- 3. Retrieve and lock transfer

        SELECT
            @SourceWarehouseId = SourceWarehouseId,
            @Status = Status

        FROM dbo.StockTransfers WITH (UPDLOCK, HOLDLOCK)

        WHERE TransferId = @TransferId;

        IF @Status IS NULL
        BEGIN
            THROW 50303,
                'Stock transfer was not found.',
                1;
        END;

        -- 4. Validate transfer status

        IF @Status NOT IN ('PENDING', 'APPROVED')
        BEGIN
            THROW 50304,
                'Only pending or approved transfers can be cancelled.',
                1;
        END;

        -- 5. Validate transfer item quantities

        IF EXISTS
        (
            SELECT 1
            FROM dbo.StockTransferItems WITH (UPDLOCK, HOLDLOCK)

            WHERE TransferId = @TransferId
              AND
              (
                  ShippedQuantity <> 0
                  OR ReceivedQuantity <> 0
              )
        )
        BEGIN
            THROW 50305,
                'Transfer contains shipped or received items.',
                1;
        END;

        -- 6. Prevent cancellation of physically moved stock

        IF EXISTS
        (
            SELECT 1
            FROM dbo.InventoryMovements WITH (HOLDLOCK)

            WHERE ReferenceType = 'STOCK_TRANSFER'
              AND ReferenceId = @TransferId
              AND MovementType IN
              (
                  'TRANSFER_OUT',
                  'TRANSFER_IN'
              )
        )
        BEGIN
            THROW 50306,
                'Transfer contains physical stock movements.',
                1;
        END;

        -- 7. Prepare transfer requirements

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

        -- 8. Calculate transfer-specific reservations

        DECLARE @TransferReservations TABLE
        (
            InventoryId INT PRIMARY KEY,
            ProductId INT NOT NULL,
            WarehouseId INT NOT NULL,
            NetReservedQuantity BIGINT NOT NULL
        );

        INSERT INTO @TransferReservations
        (
            InventoryId,
            ProductId,
            WarehouseId,
            NetReservedQuantity
        )
        SELECT
            I.InventoryId,
            I.ProductId,
            I.WarehouseId,

            SUM
            (
                CASE
                    WHEN IM.MovementType = 'RESERVATION'
                        THEN CAST(IM.Quantity AS BIGINT)

                    WHEN IM.MovementType = 'RELEASE'
                        THEN -CAST(IM.Quantity AS BIGINT)

                    ELSE 0
                END
            )

        FROM dbo.InventoryMovements AS IM WITH (HOLDLOCK)

        INNER JOIN dbo.Inventory AS I
            ON IM.InventoryId = I.InventoryId

        WHERE IM.ReferenceType = 'STOCK_TRANSFER'
          AND IM.ReferenceId = @TransferId
          AND IM.MovementType IN
          (
              'RESERVATION',
              'RELEASE'
          )

        GROUP BY
            I.InventoryId,
            I.ProductId,
            I.WarehouseId;

        -- 9. Validate reservation history

        IF EXISTS
        (
            SELECT 1
            FROM @TransferReservations AS TR

            LEFT JOIN @RequiredStock AS RS
                ON TR.ProductId = RS.ProductId

            WHERE TR.NetReservedQuantity < 0

               OR
               (
                   TR.NetReservedQuantity > 0
                   AND
                   (
                       TR.WarehouseId <> @SourceWarehouseId
                       OR RS.ProductId IS NULL
                       OR TR.NetReservedQuantity >
                          RS.RequiredQuantity
                   )
               )
        )
        BEGIN
            THROW 50307,
                'Transfer reservation history is invalid.',
                1;
        END;

        -- 10. Pending transfers must not have reservations

        IF @Status = 'PENDING'
           AND EXISTS
           (
               SELECT 1
               FROM @TransferReservations
               WHERE NetReservedQuantity <> 0
           )
        BEGIN
            THROW 50308,
                'Pending transfer contains active reservations.',
                1;
        END;

        -- 11. Approved transfers must have valid reservations

        IF @Status = 'APPROVED'
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1 FROM @RequiredStock
            )
            BEGIN
                THROW 50309,
                    'Approved transfer does not contain any items.',
                    1;
            END;

            IF EXISTS
            (
                SELECT 1
                FROM @RequiredStock AS RS

                LEFT JOIN @TransferReservations AS TR
                    ON RS.ProductId = TR.ProductId
                    AND TR.WarehouseId = @SourceWarehouseId

                WHERE ISNULL(TR.NetReservedQuantity, 0)
                    <> RS.RequiredQuantity
            )
            BEGIN
                THROW 50310,
                    'Approved transfer has missing or invalid reservations.',
                    1;
            END;

        END;

        -- 12. Validate current reserved inventory

        IF EXISTS
        (
            SELECT 1

            FROM @TransferReservations AS TR

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON TR.InventoryId = I.InventoryId

            WHERE TR.NetReservedQuantity > 0
              AND
              (
                  I.InventoryId IS NULL
                  OR I.ReservedQuantity <
                     TR.NetReservedQuantity
              )
        )
        BEGIN
            THROW 50311,
                'Insufficient reserved inventory to cancel transfer.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        -- 13. Prepare inventory change history

        DECLARE @ReleasedStock TABLE
        (
            InventoryId INT,
            Quantity INT,
            PreviousStock INT,
            NewStock INT,
            PreviousReserved INT,
            NewReserved INT
        );

        -- 14. Release reserved inventory

        IF @Status = 'APPROVED'
        BEGIN

            UPDATE I

            SET
                ReservedQuantity =
                    I.ReservedQuantity -
                    TR.NetReservedQuantity,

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

            INNER JOIN @TransferReservations AS TR
                ON I.InventoryId = TR.InventoryId

            WHERE TR.NetReservedQuantity > 0;

        END;

        -- 15. Create reservation release movements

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
            N'Reservation released due to transfer cancellation.',
            @CancelledByUserId,
            @Now

        FROM @ReleasedStock;

        -- 16. Cancel stock transfer

        UPDATE dbo.StockTransfers

        SET
            Status = 'CANCELLED',
            CancelledAt = @Now,
            CancellationReason = TRIM(@CancellationReason)

        WHERE TransferId = @TransferId;

        COMMIT TRANSACTION;

        -- 17. Return operation result

        SELECT
            @TransferId AS TransferId,
            @Status AS PreviousStatus,
            'CANCELLED' AS TransferStatus,

            COUNT(*) AS ReleasedProductCount,

            COALESCE
            (
                SUM(CAST(Quantity AS BIGINT)),
                0
            ) AS TotalReleasedQuantity

        FROM @ReleasedStock;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO