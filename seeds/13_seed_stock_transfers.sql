USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @AnkaraId INT;
    DECLARE @IstanbulId INT;
    DECLARE @IzmirId INT;
    DECLARE @ModenaId INT;
    DECLARE @MilanId INT;

    DECLARE @WarehouseManagerId INT;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    -- Resolve warehouse IDs

    SELECT @AnkaraId = WarehouseId
    FROM dbo.Warehouses
    WHERE WarehouseCode = 'WH-TR-ANK'
        AND IsActive = 1;

    SELECT @IstanbulId = WarehouseId
    FROM dbo.Warehouses
    WHERE WarehouseCode = 'WH-TR-IST'
        AND IsActive = 1;

    SELECT @IzmirId = WarehouseId
    FROM dbo.Warehouses
    WHERE WarehouseCode = 'WH-TR-IZM'
        AND IsActive = 1;

    SELECT @ModenaId = WarehouseId
    FROM dbo.Warehouses
    WHERE WarehouseCode = 'WH-IT-MOD'
        AND IsActive = 1;

    SELECT @MilanId = WarehouseId
    FROM dbo.Warehouses
    WHERE WarehouseCode = 'WH-IT-MIL'
        AND IsActive = 1;

    -- Resolve user IDs

    SELECT @WarehouseManagerId = UserId
    FROM dbo.Users
    WHERE Email = 'luca@example.com'
        AND IsActive = 1;

    -- Validate required records

    IF @AnkaraId IS NULL
        OR @IstanbulId IS NULL
        OR @IzmirId IS NULL
        OR @ModenaId IS NULL
        OR @MilanId IS NULL
        OR @WarehouseManagerId IS NULL
    BEGIN
        THROW 50001,
            'Required warehouses or users could not be found.',
            1;
    END;

    -- TRANSFER 1: Pending

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.StockTransfers
        WHERE TransferNumber = 'TRF-0001'
    )
    BEGIN

        INSERT INTO dbo.StockTransfers
        (
            TransferNumber,
            SourceWarehouseId,
            DestinationWarehouseId,
            Status,
            Notes,
            RequestedByUserId,
            RequestedAt
        )
        VALUES
        (
            'TRF-0001',
            @AnkaraId,
            @IstanbulId,
            'PENDING',
            N'Regular inventory replenishment request.',
            @WarehouseManagerId,
            DATEADD(DAY, -2, @Now)
        );

    END;

    -- TRANSFER 2: Pending, approval must use stored procedure

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.StockTransfers
        WHERE TransferNumber = 'TRF-0002'
    )
    BEGIN

        INSERT INTO dbo.StockTransfers
        (
            TransferNumber,
            SourceWarehouseId,
            DestinationWarehouseId,
            Status,
            Notes,
            RequestedByUserId,
            RequestedAt
        )
        VALUES
        (
            'TRF-0002',
            @IstanbulId,
            @IzmirId,
            'PENDING',
            N'Regional stock replenishment request.',
            @WarehouseManagerId,
            DATEADD(DAY, -3, @Now)
        );

    END;

    -- TRANSFER 3: Pending, to be processed later

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.StockTransfers
        WHERE TransferNumber = 'TRF-0003'
    )
    BEGIN

        INSERT INTO dbo.StockTransfers
        (
            TransferNumber,
            SourceWarehouseId,
            DestinationWarehouseId,
            Status,
            Notes,
            RequestedByUserId,
            RequestedAt
        )
        VALUES
        (
            'TRF-0003',
            @AnkaraId,
            @IzmirId,
            'PENDING',
            N'Transfer prepared for lifecycle testing.',
            @WarehouseManagerId,
            DATEADD(DAY, -1, @Now)
        );

    END;

    -- TRANSFER 4: Cancelled

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.StockTransfers
        WHERE TransferNumber = 'TRF-0004'
    )
    BEGIN

        INSERT INTO dbo.StockTransfers
        (
            TransferNumber,
            SourceWarehouseId,
            DestinationWarehouseId,
            Status,
            Notes,
            RequestedByUserId,
            RequestedAt,
            CancelledAt,
            CancellationReason
        )
        VALUES
        (
            'TRF-0004',
            @ModenaId,
            @MilanId,
            'CANCELLED',
            N'Cancelled warehouse transfer.',
            @WarehouseManagerId,
            DATEADD(DAY, -5, @Now),
            DATEADD(DAY, -4, @Now),
            N'Transfer is no longer required.'
        );

    END;

    COMMIT TRANSACTION;

    PRINT 'Stock transfer seed completed successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO
