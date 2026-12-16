USE CommerceDB;
GO

SET NOCOUNT ON;
-- Run on a fresh seeded test database, in lifecycle order; stop on any error.
IF NOT EXISTS (SELECT 1 FROM dbo.StockTransfers WHERE TransferNumber = 'TRF-0003' AND Status = 'COMPLETED')
 OR NOT EXISTS (SELECT 1 FROM dbo.StockTransfers WHERE TransferNumber = 'TRF-0002' AND Status = 'PENDING')
    THROW 51015, 'Unexpected lifecycle state. Use a fresh test database.', 1;

DECLARE @AdminId INT = 1;
DECLARE @CustomerId INT = 2;

DECLARE @PendingTransferId BIGINT;
DECLARE @ApprovedTransferId BIGINT;
DECLARE @CompletedTransferId BIGINT;
DECLARE @CancelledTransferId BIGINT;

SELECT @PendingTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0001';

SELECT @ApprovedTransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0002';

SELECT @CompletedTransferId = TransferId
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
    CancellationReason NVARCHAR(500),
    ExpectedError INT
);

INSERT INTO @TestCases
VALUES
(
    1,
    N'Unauthorized User',
    @PendingTransferId,
    @CustomerId,
    N'Test cancellation.',
    50301
),
(
    2,
    N'Empty Cancellation Reason',
    @PendingTransferId,
    @AdminId,
    N'   ',
    50302
),
(
    3,
    N'Nonexistent Transfer',
    -1,
    @AdminId,
    N'Test cancellation.',
    50303
),
(
    4,
    N'Completed Transfer',
    @CompletedTransferId,
    @AdminId,
    N'Test cancellation.',
    50304
),
(
    5,
    N'Already Cancelled Transfer',
    @CancelledTransferId,
    @AdminId,
    N'Test cancellation.',
    50304
),
(
    6,
    N'Approved Transfer Without Reservation',
    @InvalidTransferId,
    @AdminId,
    N'Test cancellation.',
    50310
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
DECLARE @CancellationReason NVARCHAR(500);
DECLARE @ExpectedError INT;

-- Execute test scenarios

WHILE @TestId <= 6
BEGIN

    SELECT
        @TestName = TestName,
        @TransferId = TransferId,
        @UserId = UserId,
        @CancellationReason = CancellationReason,
        @ExpectedError = ExpectedError

    FROM @TestCases

    WHERE TestId = @TestId;

    BEGIN TRY

        EXEC dbo.usp_CancelStockTransfer
            @TransferId = @TransferId,
            @CancelledByUserId = @UserId,
            @CancellationReason = @CancellationReason;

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
IF (SELECT COUNT(*) FROM @TestResults WHERE TestResult = 'PASS') <> 6
    THROW 51014, 'Negative tests failed. Do not continue.', 1;
GO

-- TEST 7: Cancel pending transfer

DECLARE @TransferId BIGINT;

SELECT @TransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0001';

EXEC dbo.usp_CancelStockTransfer
    @TransferId = @TransferId,
    @CancelledByUserId = 1,
    @CancellationReason =
        N'Transfer is no longer required.';

GO

-- Approve the valid pending seed using the actual business procedure.
DECLARE @TransferId BIGINT;
SELECT @TransferId = TransferId FROM dbo.StockTransfers WHERE TransferNumber = 'TRF-0002';
EXEC dbo.usp_ApproveStockTransfer @TransferId = @TransferId, @ApprovedByUserId = 1;
GO

-- TEST 8: Cancel approved transfer

DECLARE @TransferId BIGINT;

SELECT @TransferId = TransferId
FROM dbo.StockTransfers
WHERE TransferNumber = 'TRF-0002';

EXEC dbo.usp_CancelStockTransfer
    @TransferId = @TransferId,
    @CancelledByUserId = 1,
    @CancellationReason =
        N'Warehouse replenishment request was cancelled.';

GO
-- Final inventory and transfer checks
SELECT TransferNumber, Status, CancellationReason FROM dbo.StockTransfers ORDER BY TransferNumber;
SELECT COUNT(*) AS TotalInventoryRecords, SUM(CAST(StockQuantity AS BIGINT)) AS TotalStock,
 SUM(CAST(ReservedQuantity AS BIGINT)) AS TotalReserved, SUM(CAST(AvailableQuantity AS BIGINT)) AS TotalAvailable FROM dbo.Inventory;
SELECT MovementType, COUNT(*) AS TotalMovements, SUM(CAST(Quantity AS BIGINT)) AS TotalQuantity FROM dbo.InventoryMovements GROUP BY MovementType;
SELECT COUNT(*) AS TotalInventoryMovements FROM dbo.InventoryMovements;
SELECT COUNT(*) AS ActiveTransferCount FROM dbo.StockTransfers WHERE Status IN ('PENDING','APPROVED','IN_TRANSIT');
SELECT @@TRANCOUNT AS OpenTransactions, XACT_STATE() AS TransactionState;
GO
