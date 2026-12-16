USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Prevent execution inside another transaction

IF @@TRANCOUNT <> 0
BEGIN
    THROW 51000,
        'Run this test without an existing transaction.',
        1;
END;

DECLARE @TransferId BIGINT;
DECLARE @TransferNumber NVARCHAR(50);

DECLARE @ProductId INT;
DECLARE @AdminUserId INT = 1;

DECLARE @SourceWarehouseId INT = 1;
DECLARE @DestinationWarehouseId INT = 2;

DECLARE @Quantity INT = 10;

DECLARE @InitialPhysicalStock BIGINT;
DECLARE @InitialReservedStock BIGINT;
DECLARE @InitialAvailableStock BIGINT;
DECLARE @InitialTransitStock BIGINT;

DECLARE @InitialInventoryCost DECIMAL(37, 2);
DECLARE @InitialMovementCount BIGINT;
DECLARE @InitialTransferCount BIGINT;
DECLARE @InitialTransferItemCount BIGINT;

DECLARE @SourceInitialStock INT;
DECLARE @DestinationInitialStock INT;
DECLARE @SourceInitialReserved INT;

DECLARE @ExpectedTransitCost DECIMAL(30, 2);
DECLARE @ExpectedTransitRevenue DECIMAL(30, 2);

DECLARE @Now DATETIME2(0);

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- STEP 1: Capture initial inventory state
    --------------------------------------------------

    SELECT

        @InitialPhysicalStock =
            SUM(CAST(StockQuantity AS BIGINT)),

        @InitialReservedStock =
            SUM(CAST(ReservedQuantity AS BIGINT)),

        @InitialAvailableStock =
            SUM(CAST(AvailableQuantity AS BIGINT))

    FROM dbo.Inventory;

    SELECT

        @InitialTransitStock =
            COALESCE
            (
                SUM(CAST(InTransitQuantity AS BIGINT)),
                0
            )

    FROM dbo.vw_TransitStock;

    SELECT

        @InitialInventoryCost =
            COALESCE(SUM(TotalInventoryCost), 0)

    FROM dbo.vw_InventoryValuation;

    SELECT @InitialMovementCount = COUNT_BIG(*)
    FROM dbo.InventoryMovements;

    SELECT @InitialTransferCount = COUNT_BIG(*)
    FROM dbo.StockTransfers;

    SELECT @InitialTransferItemCount = COUNT_BIG(*)
    FROM dbo.StockTransferItems;

    IF @InitialTransitStock <> 0
    BEGIN
        THROW 51001,
            'This test requires an empty transit stock.',
            1;
    END;

    SELECT

        'INITIAL' AS TestStage,

        @InitialPhysicalStock AS PhysicalStock,
        @InitialReservedStock AS ReservedStock,
        @InitialAvailableStock AS AvailableStock,
        @InitialTransitStock AS TransitStock,

        @InitialPhysicalStock +
            @InitialTransitStock AS CompanyStock,

        @InitialInventoryCost AS CompanyInventoryCost,

        @InitialMovementCount AS InventoryMovementCount;


    --------------------------------------------------
    -- STEP 2: Select a suitable product
    --------------------------------------------------

    SELECT TOP (1)

        @ProductId = P.ProductId,

        @SourceInitialStock = SI.StockQuantity,

        @SourceInitialReserved = SI.ReservedQuantity,

        @DestinationInitialStock = DI.StockQuantity,

        @ExpectedTransitCost =
            @Quantity * P.CostPrice,

        @ExpectedTransitRevenue =
            @Quantity *
            COALESCE(P.DiscountPrice, P.SalePrice)

    FROM dbo.Products AS P

    INNER JOIN dbo.Inventory AS SI

        ON P.ProductId = SI.ProductId

        AND SI.WarehouseId = @SourceWarehouseId

    INNER JOIN dbo.Inventory AS DI

        ON P.ProductId = DI.ProductId

        AND DI.WarehouseId = @DestinationWarehouseId

    WHERE P.IsActive = 1

      AND SI.AvailableQuantity >= @Quantity

      AND DI.StockQuantity <= 2147483647 - @Quantity

    ORDER BY

        SI.AvailableQuantity DESC,

        P.ProductId;

    IF @ProductId IS NULL
    BEGIN
        THROW 51002,
            'No suitable product was found.',
            1;
    END;

    SELECT

        ProductId,
        ProductName,
        CostPrice,
        SalePrice,
        DiscountPrice,

        @Quantity AS TestTransferQuantity,

        @ExpectedTransitCost AS ExpectedTransitCost,

        @ExpectedTransitRevenue AS ExpectedTransitRevenue

    FROM dbo.Products

    WHERE ProductId = @ProductId;


    --------------------------------------------------
    -- STEP 3: Create a temporary transfer
    --------------------------------------------------

    SET @TransferNumber =
        CONCAT
        (
            'TEST-TRANSIT-',
            CONVERT(VARCHAR(36), NEWID())
        );

    SET @Now = SYSUTCDATETIME();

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
        @TransferNumber,
        @SourceWarehouseId,
        @DestinationWarehouseId,
        'PENDING',
        'Temporary transit lifecycle integration test.',
        @AdminUserId,
        @Now
    );

    SET @TransferId =
        CONVERT(BIGINT, SCOPE_IDENTITY());

    INSERT INTO dbo.StockTransferItems
    (
        TransferId,
        ProductId,
        RequestedQuantity
    )
    VALUES
    (
        @TransferId,
        @ProductId,
        @Quantity
    );

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.vw_StockTransferSummary

        WHERE TransferId = @TransferId
          AND Status = 'PENDING'
          AND PendingShipmentQuantity = @Quantity
          AND InTransitQuantity = 0
    )
    BEGIN
        THROW 51003,
            'Pending transfer validation failed.',
            1;
    END;

    SELECT

        'PENDING' AS TestStage,

        TransferNumber,
        Status,
        TotalRequestedQuantity,
        PendingShipmentQuantity,
        InTransitQuantity,

        'PASS' AS TestResult

    FROM dbo.vw_StockTransferSummary

    WHERE TransferId = @TransferId;


    --------------------------------------------------
    -- STEP 4: Approve the transfer
    --------------------------------------------------

    EXEC dbo.usp_ApproveStockTransfer

        @TransferId = @TransferId,

        @ApprovedByUserId = @AdminUserId;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Inventory

        WHERE ProductId = @ProductId
          AND WarehouseId = @SourceWarehouseId
          AND StockQuantity = @SourceInitialStock
          AND ReservedQuantity =
              @SourceInitialReserved + @Quantity
    )
    BEGIN
        THROW 51004,
            'Inventory reservation validation failed.',
            1;
    END;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.vw_TransitStock
        WHERE TransferId = @TransferId
    )
    BEGIN
        THROW 51005,
            'Approved transfer appeared in transit stock.',
            1;
    END;

    SELECT

        'APPROVED' AS TestStage,

        SUM(CAST(StockQuantity AS BIGINT))
            AS PhysicalStock,

        SUM(CAST(ReservedQuantity AS BIGINT))
            AS ReservedStock,

        SUM(CAST(AvailableQuantity AS BIGINT))
            AS AvailableStock,

        'PASS' AS TestResult

    FROM dbo.Inventory;


    --------------------------------------------------
    -- STEP 5: Ship the transfer
    --------------------------------------------------

    EXEC dbo.usp_ShipStockTransfer

        @TransferId = @TransferId,

        @ShippedByUserId = @AdminUserId;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Inventory

        WHERE ProductId = @ProductId
          AND WarehouseId = @SourceWarehouseId
          AND StockQuantity =
              @SourceInitialStock - @Quantity
          AND ReservedQuantity =
              @SourceInitialReserved
    )
    BEGIN
        THROW 51006,
            'Source inventory shipping validation failed.',
            1;
    END;

    IF
    (
        SELECT COUNT(*)
        FROM dbo.vw_TransitStock
        WHERE TransferId = @TransferId
    ) <> 1
    BEGIN
        THROW 51007,
            'Transit stock record count is incorrect.',
            1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.vw_TransitStock

        WHERE TransferId = @TransferId

          AND ProductId = @ProductId

          AND Status = 'IN_TRANSIT'

          AND InTransitQuantity = @Quantity

          AND TransitInventoryCost =
              @ExpectedTransitCost

          AND TransitPotentialRevenue =
              @ExpectedTransitRevenue

          AND TransitPotentialGrossProfit =
              @ExpectedTransitRevenue -
              @ExpectedTransitCost

          AND TransitAgeSeconds >= 0
    )
    BEGIN
        THROW 51008,
            'Transit stock calculation failed.',
            1;
    END;


    --------------------------------------------------
    -- STEP 6: Validate transit stock report
    --------------------------------------------------

    SELECT

        'IN_TRANSIT' AS TestStage,

        TransferNumber,
        ProductName,

        SourceWarehouseName,
        DestinationWarehouseName,

        ShippedQuantity,
        ReceivedQuantity,
        InTransitQuantity,

        TransitInventoryCost,
        TransitPotentialRevenue,
        TransitPotentialGrossProfit,

        TransitAgeSeconds,
        TransitAgeCategory,

        'PASS' AS TestResult

    FROM dbo.vw_TransitStock

    WHERE TransferId = @TransferId;


    --------------------------------------------------
    -- STEP 7: Validate company stock conservation
    --------------------------------------------------

    DECLARE @CurrentPhysicalStock BIGINT;
    DECLARE @CurrentTransitStock BIGINT;

    DECLARE @CurrentPhysicalCost DECIMAL(37, 2);
    DECLARE @CurrentTransitCost DECIMAL(37, 2);

    SELECT

        @CurrentPhysicalStock =
            SUM(CAST(StockQuantity AS BIGINT))

    FROM dbo.Inventory;

    SELECT

        @CurrentTransitStock =
            COALESCE
            (
                SUM(CAST(InTransitQuantity AS BIGINT)),
                0
            ),

        @CurrentTransitCost =
            COALESCE(SUM(TransitInventoryCost), 0)

    FROM dbo.vw_TransitStock;

    SELECT

        @CurrentPhysicalCost =
            COALESCE(SUM(TotalInventoryCost), 0)

    FROM dbo.vw_InventoryValuation;

    IF @CurrentPhysicalStock <>
       @InitialPhysicalStock - @Quantity

       OR @CurrentTransitStock <> @Quantity

       OR @CurrentPhysicalStock +
          @CurrentTransitStock <>
          @InitialPhysicalStock
    BEGIN
        THROW 51009,
            'Company stock conservation failed.',
            1;
    END;

    IF @CurrentPhysicalCost +
       @CurrentTransitCost <>
       @InitialInventoryCost
    BEGIN
        THROW 51010,
            'Company inventory value conservation failed.',
            1;
    END;

    SELECT

        'STOCK_CONSERVATION' AS TestStage,

        @CurrentPhysicalStock AS PhysicalStock,

        @CurrentTransitStock AS TransitStock,

        @CurrentPhysicalStock +
            @CurrentTransitStock AS CompanyStock,

        @CurrentPhysicalCost AS PhysicalInventoryCost,

        @CurrentTransitCost AS TransitInventoryCost,

        @CurrentPhysicalCost +
            @CurrentTransitCost AS CompanyInventoryCost,

        'PASS' AS TestResult;


    --------------------------------------------------
    -- STEP 8: Receive the transfer
    --------------------------------------------------

    EXEC dbo.usp_ReceiveStockTransfer

        @TransferId = @TransferId,

        @ReceivedByUserId = @AdminUserId;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.vw_TransitStock
        WHERE TransferId = @TransferId
    )
    BEGIN
        THROW 51011,
            'Completed transfer remains in transit stock.',
            1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Inventory

        WHERE ProductId = @ProductId
          AND WarehouseId = @DestinationWarehouseId
          AND StockQuantity =
              @DestinationInitialStock + @Quantity
    )
    BEGIN
        THROW 51012,
            'Destination inventory validation failed.',
            1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.vw_StockTransferSummary

        WHERE TransferId = @TransferId
          AND Status = 'COMPLETED'
          AND TotalReceivedQuantity = @Quantity
          AND CompletionPercentage = 100
    )
    BEGIN
        THROW 51013,
            'Transfer completion validation failed.',
            1;
    END;

    SELECT

        'COMPLETED' AS TestStage,

        TransferNumber,
        Status,
        TotalRequestedQuantity,
        TotalShippedQuantity,
        TotalReceivedQuantity,
        CompletionPercentage,

        'PASS' AS TestResult

    FROM dbo.vw_StockTransferSummary

    WHERE TransferId = @TransferId;


    --------------------------------------------------
    -- STEP 9: Validate inventory movement history
    --------------------------------------------------

    SELECT

        MovementType,

        COUNT(*) AS MovementCount,

        SUM(CAST(Quantity AS BIGINT))
            AS TotalQuantity

    FROM dbo.InventoryMovements

    WHERE ReferenceType = 'STOCK_TRANSFER'

      AND ReferenceId = @TransferId

    GROUP BY MovementType

    ORDER BY MovementType;

    IF
    (
        SELECT COUNT(*)
        FROM dbo.InventoryMovements

        WHERE ReferenceType = 'STOCK_TRANSFER'
          AND ReferenceId = @TransferId
    ) <> 4
    BEGIN
        THROW 51014,
            'Inventory movement count is incorrect.',
            1;
    END;

    IF
    (
        SELECT COUNT(DISTINCT MovementType)
        FROM dbo.InventoryMovements

        WHERE ReferenceType = 'STOCK_TRANSFER'
          AND ReferenceId = @TransferId
          AND MovementType IN
          (
              'RESERVATION',
              'RELEASE',
              'TRANSFER_OUT',
              'TRANSFER_IN'
          )
          AND Quantity = @Quantity
    ) <> 4
    BEGIN
        THROW 51015,
            'Inventory movement validation failed.',
            1;
    END;


    --------------------------------------------------
    -- STEP 10: Roll back temporary test data
    --------------------------------------------------

    IF @@TRANCOUNT <> 1
    BEGIN
        THROW 51016,
            'Unexpected transaction count.',
            1;
    END;

    ROLLBACK TRANSACTION;

    SELECT

        'ROLLBACK_COMPLETED' AS TestStage,

        'PASS' AS TestResult;

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    SELECT

        ERROR_NUMBER() AS ErrorNumber,

        ERROR_MESSAGE() AS ErrorMessage,

        ERROR_LINE() AS ErrorLine,

        'FAIL' AS TestResult;

    THROW;

END CATCH;


--------------------------------------------------
-- STEP 11: Final data protection validation
--------------------------------------------------

SELECT

    COUNT(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalPhysicalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReservedStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailableStock,

    CASE

        WHEN SUM(CAST(StockQuantity AS BIGINT))
             = @InitialPhysicalStock

         AND SUM(CAST(ReservedQuantity AS BIGINT))
             = @InitialReservedStock

         AND SUM(CAST(AvailableQuantity AS BIGINT))
             = @InitialAvailableStock

            THEN 'PASS'

        ELSE 'FAIL'

    END AS InventoryProtectionTest

FROM dbo.Inventory;


SELECT

    (SELECT COUNT_BIG(*)
     FROM dbo.StockTransfers)
        AS TotalTransfers,

    (SELECT COUNT_BIG(*)
     FROM dbo.StockTransferItems)
        AS TotalTransferItems,

    (SELECT COUNT_BIG(*)
     FROM dbo.InventoryMovements)
        AS TotalInventoryMovements,

    (SELECT COUNT(*)
     FROM dbo.vw_TransitStock)
        AS TransitRecords,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM dbo.StockTransfers
        ) = @InitialTransferCount

        AND
        (
            SELECT COUNT_BIG(*)
            FROM dbo.StockTransferItems
        ) = @InitialTransferItemCount

        AND
        (
            SELECT COUNT_BIG(*)
            FROM dbo.InventoryMovements
        ) = @InitialMovementCount

        AND NOT EXISTS
        (
            SELECT 1
            FROM dbo.StockTransfers
            WHERE TransferId = @TransferId
        )

        AND NOT EXISTS
        (
            SELECT 1
            FROM dbo.vw_TransitStock
        )

            THEN 'PASS'

        ELSE 'FAIL'

    END AS RollbackIntegrityTest;


SELECT

    SUM(TotalInventoryCost)
        AS FinalInventoryCost,

    CASE

        WHEN SUM(TotalInventoryCost) =
             @InitialInventoryCost

            THEN 'PASS'

        ELSE 'FAIL'

    END AS FinancialProtectionTest

FROM dbo.vw_InventoryValuation;


SELECT

    @@TRANCOUNT AS OpenTransactions,

    XACT_STATE() AS TransactionState,

    CASE

        WHEN @@TRANCOUNT = 0
         AND XACT_STATE() = 0

            THEN 'PASS'

        ELSE 'FAIL'

    END AS TransactionIntegrityTest;

GO