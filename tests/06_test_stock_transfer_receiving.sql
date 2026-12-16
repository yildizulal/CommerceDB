USE CommerceDB;
GO

SET NOCOUNT ON;
-- Run on a fresh seeded test database, in lifecycle order; stop on any error.
IF NOT EXISTS (SELECT 1 FROM dbo.StockTransfers WHERE TransferNumber = 'TRF-0003' AND Status = 'IN_TRANSIT')
 OR NOT EXISTS (SELECT 1 FROM dbo.StockTransfers WHERE TransferNumber = 'TRF-0002' AND Status = 'PENDING')
    THROW 51015, 'Unexpected lifecycle state. Use a fresh test database.', 1;

DECLARE @AdminId INT = 1;
DECLARE @CustomerId INT = 2;

DECLARE @PendingTransferId BIGINT;
DECLARE @ApprovedTransferId BIGINT;
DECLARE @InTransitTransferId BIGINT;
DECLARE @CancelledTransferId BIGINT;

SELECT @PendingTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0001';

SELECT @ApprovedTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0002';

SELECT @InTransitTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0003';

SELECT @CancelledTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0004';

-- Create an intentionally inconsistent, isolated negative-test fixture.
DECLARE @InvalidTransferId BIGINT;
DECLARE @FixtureNumber NVARCHAR(50) = N'TEST-' + CONVERT(NVARCHAR(36), NEWID());
DECLARE @FixtureNow DATETIME2 = SYSUTCDATETIME();
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.StockTransfers
        (TransferNumber, SourceWarehouseId, DestinationWarehouseId, Status,
         RequestedByUserId, ApprovedByUserId, RequestedAt, ApprovedAt)
    SELECT @FixtureNumber, SourceWarehouseId, DestinationWarehouseId, 'APPROVED',
           @AdminId, @AdminId, @FixtureNow, @FixtureNow
    FROM dbo.StockTransfers WHERE TransferId = @ApprovedTransferId;
    SET @InvalidTransferId = CONVERT(BIGINT, SCOPE_IDENTITY());
    INSERT dbo.StockTransferItems (TransferId, ProductId, RequestedQuantity)
    SELECT @InvalidTransferId, ProductId, RequestedQuantity
    FROM dbo.StockTransferItems WHERE TransferId = @ApprovedTransferId;
    IF @@ROWCOUNT = 0 THROW 51012, 'Fixture items missing.', 1;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;

-- Define test scenarios

DECLARE @TestCases TABLE
(
    TestId INT PRIMARY KEY,
    TestName NVARCHAR(150),
    TransferId BIGINT,
    UserId INT,
    ExpectedError INT
);

INSERT INTO @TestCases
VALUES
(
    1,
    N'Unauthorized User',
    @InTransitTransferId,
    @CustomerId,
    50201
),
(
    2,
    N'Nonexistent Transfer',
    -1,
    @AdminId,
    50202
),
(
    3,
    N'Pending Transfer',
    @PendingTransferId,
    @AdminId,
    50203
),
(
    4,
    N'Approved Transfer',
    @InvalidTransferId,
    @AdminId,
    50203
),
(
    5,
    N'Cancelled Transfer',
    @CancelledTransferId,
    @AdminId,
    50203
);

-- Validate test fixtures

IF EXISTS
(
    SELECT 1
    FROM @TestCases
    WHERE TransferId IS NULL
)
BEGIN
    THROW 51001, 'Required test transfers are missing.', 1;
END;

-- Store test results

DECLARE @TestResults TABLE
(
    TestId INT,
    TestName NVARCHAR(150),
    ExpectedError INT,
    ActualError INT NULL,
    TestResult VARCHAR(10),
    ErrorMessage NVARCHAR(4000)
);

DECLARE @TestId INT = 1;
DECLARE @TestName NVARCHAR(150);
DECLARE @TransferId BIGINT;
DECLARE @UserId INT;
DECLARE @ExpectedError INT;

-- Execute test scenarios

WHILE @TestId <= 5
BEGIN

    SELECT
        @TestName = TestName,
        @TransferId = TransferId,
        @UserId = UserId,
        @ExpectedError = ExpectedError

    FROM @TestCases

    WHERE TestId = @TestId;

    BEGIN TRY

        EXEC dbo.usp_ReceiveStockTransfer
            @TransferId = @TransferId,
            @ReceivedByUserId = @UserId;

        INSERT INTO @TestResults
        VALUES
        (
            @TestId,
            @TestName,
            @ExpectedError,
            NULL,
            'FAIL',
            N'Operation succeeded unexpectedly.'
        );

        BREAK;

    END TRY

    BEGIN CATCH

        INSERT INTO @TestResults
        VALUES
        (
            @TestId,
            @TestName,
            @ExpectedError,
            ERROR_NUMBER(),

            CASE
                WHEN ERROR_NUMBER() = @ExpectedError
                    THEN 'PASS'
                ELSE 'FAIL'
            END,

            ERROR_MESSAGE()
        );

    END CATCH;

    SET @TestId = @TestId + 1;

END;

-- Remove only the isolated fixture; preserve evidence if an unexpected mutation occurred.
IF EXISTS (SELECT 1 FROM dbo.InventoryMovements WHERE ReferenceType = 'STOCK_TRANSFER' AND ReferenceId = @InvalidTransferId)
   OR EXISTS (SELECT 1 FROM dbo.StockTransfers WHERE TransferId = @InvalidTransferId AND Status <> 'APPROVED')
    THROW 51013, 'Unexpected fixture mutation; inspect before cleanup.', 1;
BEGIN TRY
    BEGIN TRANSACTION;
    DELETE dbo.StockTransferItems WHERE TransferId = @InvalidTransferId;
    DELETE dbo.StockTransfers WHERE TransferId = @InvalidTransferId;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;

-- Display test results

SELECT *
FROM @TestResults
ORDER BY TestId;

-- Display test summary

SELECT
    COUNT(*) AS TotalTests,

    SUM(CASE
        WHEN TestResult = 'PASS' THEN 1
        ELSE 0
    END) AS PassedTests,

    SUM(CASE
        WHEN TestResult = 'FAIL' THEN 1
        ELSE 0
    END) AS FailedTests

FROM @TestResults;
IF (SELECT COUNT(*) FROM @TestResults WHERE TestResult = 'PASS') <> 5
    THROW 51014, 'Negative tests failed. Do not continue.', 1;
GO


SELECT
    COUNT(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReserved,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailable

FROM dbo.Inventory;
GO

SELECT COUNT(*) AS TotalInventoryMovements
FROM dbo.InventoryMovements;
GO

SELECT
    @@TRANCOUNT AS OpenTransactions,
    XACT_STATE() AS TransactionState;
GO


SELECT
    ST.TransferNumber,
    ST.Status,
    P.ProductName,
    W.WarehouseName,
    I.StockQuantity,
    I.ReservedQuantity,
    I.AvailableQuantity,
    STI.RequestedQuantity,
    STI.ShippedQuantity,
    STI.ReceivedQuantity

FROM dbo.StockTransfers AS ST

INNER JOIN dbo.StockTransferItems AS STI
    ON ST.TransferId = STI.TransferId

INNER JOIN dbo.Products AS P
    ON STI.ProductId = P.ProductId

INNER JOIN dbo.Inventory AS I
    ON STI.ProductId = I.ProductId
    AND ST.DestinationWarehouseId = I.WarehouseId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

WHERE ST.TransferNumber = 'TRF-0003';

GO

-- TEST 6: Successful receiving

DECLARE @TransferId BIGINT;

SELECT @TransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0003';

EXEC dbo.usp_ReceiveStockTransfer
    @TransferId = @TransferId,
    @ReceivedByUserId = 1;

GO


-- TEST 7: Duplicate receiving

DECLARE @TransferId BIGINT;

SELECT @TransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0003';

BEGIN TRY

    EXEC dbo.usp_ReceiveStockTransfer
        @TransferId = @TransferId,
        @ReceivedByUserId = 1;

    SELECT
        'FAIL' AS TestResult,
        'Transfer was received twice.' AS Message;

END TRY

BEGIN CATCH

    SELECT
        CASE
            WHEN ERROR_NUMBER() = 50203 THEN 'PASS'
            ELSE 'FAIL'
        END AS TestResult,

        ERROR_NUMBER() AS ErrorNumber,
        ERROR_MESSAGE() AS ErrorMessage;

END CATCH;

GO


SELECT
    TransferNumber,
    Status,
    RequestedAt,
    ApprovedAt,
    ShippedAt,
    CompletedAt,
    CompletedByUserId,
    CancelledAt

FROM dbo.StockTransfers

ORDER BY TransferNumber;

GO

SELECT
    ST.TransferNumber,
    P.ProductName,
    STI.RequestedQuantity,
    STI.ShippedQuantity,
    STI.ReceivedQuantity,

    CASE
        WHEN STI.RequestedQuantity = STI.ShippedQuantity
         AND STI.ShippedQuantity = STI.ReceivedQuantity
            THEN 'PASS'
        ELSE 'FAIL'
    END AS QuantityIntegrityTest

FROM dbo.StockTransferItems AS STI

INNER JOIN dbo.StockTransfers AS ST
    ON STI.TransferId = ST.TransferId

INNER JOIN dbo.Products AS P
    ON STI.ProductId = P.ProductId

WHERE ST.TransferNumber = 'TRF-0003';

GO

SELECT
    COUNT(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReserved,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailable

FROM dbo.Inventory;

GO

SELECT
    MovementType,
    COUNT(*) AS TotalMovements,
    SUM(CAST(Quantity AS BIGINT)) AS TotalQuantity

FROM dbo.InventoryMovements

GROUP BY MovementType

ORDER BY MovementType;

GO

SELECT
    IM.MovementId,
    ST.TransferNumber,
    P.ProductName,
    W.WarehouseName,
    IM.MovementType,
    IM.Quantity,
    IM.PreviousStock,
    IM.NewStock,
    IM.PreviousReserved,
    IM.NewReserved,
    IM.CreatedAt

FROM dbo.InventoryMovements AS IM

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

INNER JOIN dbo.StockTransfers AS ST
    ON IM.ReferenceId = ST.TransferId

WHERE IM.ReferenceType = 'STOCK_TRANSFER'
    AND ST.TransferNumber = 'TRF-0003'

ORDER BY IM.MovementId;

GO


DECLARE @PhysicalStock BIGINT;
DECLARE @TransitStock BIGINT;

SELECT
    @PhysicalStock =
        COALESCE(SUM(CAST(StockQuantity AS BIGINT)), 0)

FROM dbo.Inventory;

SELECT
    @TransitStock =
        COALESCE
        (
            SUM
            (
                CAST(STI.ShippedQuantity AS BIGINT)
                - STI.ReceivedQuantity
            ),
            0
        )

FROM dbo.StockTransferItems AS STI

INNER JOIN dbo.StockTransfers AS ST
    ON STI.TransferId = ST.TransferId

WHERE ST.Status = 'IN_TRANSIT';

SELECT
    @PhysicalStock AS PhysicalStock,
    @TransitStock AS TransitStock,
    @PhysicalStock + @TransitStock AS TotalCompanyStock,

    CASE
        WHEN @PhysicalStock = 4809
         AND @TransitStock = 0
            THEN 'PASS'
        ELSE 'FAIL'
    END AS StockIntegrityTest;

GO


SELECT
    P.ProductId,
    P.ProductName,

    SUM
    (
        CASE
            WHEN IM.MovementType = 'TRANSFER_OUT'
                THEN CAST(IM.Quantity AS BIGINT)
            ELSE 0
        END
    ) AS TotalTransferredOut,

    SUM
    (
        CASE
            WHEN IM.MovementType = 'TRANSFER_IN'
                THEN CAST(IM.Quantity AS BIGINT)
            ELSE 0
        END
    ) AS TotalTransferredIn,

    CASE
        WHEN SUM
        (
            CASE
                WHEN IM.MovementType = 'TRANSFER_IN'
                    THEN CAST(IM.Quantity AS BIGINT)

                WHEN IM.MovementType = 'TRANSFER_OUT'
                    THEN -CAST(IM.Quantity AS BIGINT)

                ELSE 0
            END
        ) = 0
            THEN 'PASS'
        ELSE 'FAIL'
    END AS ProductIntegrityTest

FROM dbo.InventoryMovements AS IM

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.StockTransfers AS ST
    ON IM.ReferenceId = ST.TransferId

WHERE IM.ReferenceType = 'STOCK_TRANSFER'
    AND ST.TransferNumber = 'TRF-0003'
    AND IM.MovementType IN
    (
        'TRANSFER_OUT',
        'TRANSFER_IN'
    )

GROUP BY
    P.ProductId,
    P.ProductName;

GO


SELECT
    @@TRANCOUNT AS OpenTransactions,
    XACT_STATE() AS TransactionState,

    CASE
        WHEN @@TRANCOUNT = 0 AND XACT_STATE() = 0
            THEN 'PASS'
        ELSE 'FAIL'
    END AS TransactionTest;

GO