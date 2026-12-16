USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    -- Define sample transfer requirements

    DECLARE @TransferPlan TABLE
    (
        TransferNumber NVARCHAR(50) PRIMARY KEY,
        ItemCount INT NOT NULL,
        RequestedQuantity INT NOT NULL,
        ExpectedStatus VARCHAR(20) NOT NULL
    );

    INSERT INTO @TransferPlan
    (
        TransferNumber,
        ItemCount,
        RequestedQuantity,
        ExpectedStatus
    )
    VALUES
        ('TRF-0001', 3, 5, 'PENDING'),
        ('TRF-0002', 3, 8, 'PENDING'),
        ('TRF-0003', 2, 4, 'PENDING'),
        ('TRF-0004', 2, 3, 'CANCELLED');

    -- Validate transfer records

    IF EXISTS
    (
        SELECT 1
        FROM @TransferPlan AS TP

        LEFT JOIN dbo.StockTransfers AS ST
            ON TP.TransferNumber = ST.TransferNumber

        WHERE ST.TransferId IS NULL
           OR (ST.Status <> TP.ExpectedStatus
               AND NOT EXISTS
               (
                   SELECT 1
                   FROM dbo.StockTransferItems AS STI
                   WHERE STI.TransferId = ST.TransferId
               ))
    )
    BEGIN
        THROW 50001,
            'Required transfers are missing or have unexpected statuses.',
            1;
    END;

    -- Select eligible products from source warehouses

    ;WITH EligibleProducts AS
    (
        SELECT
            ST.TransferId,
            TP.TransferNumber,
            TP.ItemCount,
            TP.RequestedQuantity,
            I.ProductId,

            ROW_NUMBER() OVER
            (
                PARTITION BY ST.TransferId
                ORDER BY
                    I.AvailableQuantity DESC,
                    I.ProductId
            ) AS RowNumber

        FROM @TransferPlan AS TP

        INNER JOIN dbo.StockTransfers AS ST
            ON TP.TransferNumber = ST.TransferNumber

        INNER JOIN dbo.Inventory AS I
            ON ST.SourceWarehouseId = I.WarehouseId

        INNER JOIN dbo.Products AS P
            ON I.ProductId = P.ProductId

        WHERE I.AvailableQuantity >= TP.RequestedQuantity
          AND P.IsActive = 1

          AND NOT EXISTS
          (
              SELECT 1
              FROM dbo.StockTransferItems AS STI
              WHERE STI.TransferId = ST.TransferId
          )
    )

    INSERT INTO dbo.StockTransferItems
    (
        TransferId,
        ProductId,
        RequestedQuantity,
        ShippedQuantity,
        ReceivedQuantity,
        Notes
    )
    SELECT
        TransferId,
        ProductId,
        RequestedQuantity,
        0,
        0,
        N'Sample warehouse transfer item.'

    FROM EligibleProducts

    WHERE RowNumber <= ItemCount;

    -- Validate expected item counts

    IF EXISTS
    (
        SELECT 1

        FROM @TransferPlan AS TP

        INNER JOIN dbo.StockTransfers AS ST
            ON TP.TransferNumber = ST.TransferNumber

        LEFT JOIN dbo.StockTransferItems AS STI
            ON ST.TransferId = STI.TransferId

        GROUP BY
            ST.TransferId,
            TP.ItemCount

        HAVING COUNT(STI.TransferItemId) <> TP.ItemCount
            OR MIN(STI.RequestedQuantity) <> MAX(TP.RequestedQuantity)
            OR MAX(STI.RequestedQuantity) <> MAX(TP.RequestedQuantity)
    )
    BEGIN
        THROW 50002,
            'Unexpected number of transfer items.',
            1;
    END;

    COMMIT TRANSACTION;

    PRINT 'Stock transfer items seeded successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO
