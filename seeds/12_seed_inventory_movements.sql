USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

BEGIN TRY

    BEGIN TRANSACTION;

    -- Opening balances must not contain reserved stock
    IF EXISTS (
        SELECT 1
        FROM dbo.Inventory
        WHERE ReservedQuantity <> 0
    )
    BEGIN
        THROW 50001, 'Opening inventory contains reserved stock.', 1;
    END;

    -- Prevent initialization after other movements
    IF EXISTS (
        SELECT 1
        FROM dbo.InventoryMovements
        WHERE MovementType <> 'OPENING'
           OR ReferenceType IS NULL
           OR ReferenceType <> 'OPENING_BALANCE'
    )
    BEGIN
        THROW 50002, 'Inventory movement history already exists.', 1;
    END;

    -- Insert opening inventory movements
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
        CreatedByUserId
    )
    SELECT
        I.InventoryId,
        'OPENING',
        I.StockQuantity,
        0,
        I.StockQuantity,
        0,
        0,
        'OPENING_BALANCE',
        I.InventoryId,
        N'Initial inventory balance',
        NULL

    FROM dbo.Inventory AS I

    WHERE I.StockQuantity > 0

        AND NOT EXISTS (
            SELECT 1
            FROM dbo.InventoryMovements AS IM
            WHERE IM.InventoryId = I.InventoryId
                AND IM.MovementType = 'OPENING'
                AND IM.ReferenceType = 'OPENING_BALANCE'
        );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    SELECT
        @InsertedCount AS InsertedMovementCount;

    PRINT 'Inventory movements seeded successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO