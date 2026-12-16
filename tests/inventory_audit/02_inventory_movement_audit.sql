USE CommerceDB;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS #MovementAuditResults;

CREATE TABLE #MovementAuditResults
(
    AuditId INT IDENTITY(1,1) PRIMARY KEY,

    AuditCode VARCHAR(30) NOT NULL UNIQUE,

    AuditName NVARCHAR(150) NOT NULL,

    Severity VARCHAR(20) NOT NULL,

    ViolationCount BIGINT NOT NULL,

    AuditDescription NVARCHAR(500) NOT NULL,

    CheckedAt DATETIME2 NOT NULL
        DEFAULT SYSUTCDATETIME()
);

GO

--------------------------------------------------
-- AUDIT 01: Movement Quantity Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-001',
    'Movement Quantity Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Every inventory movement must have a positive quantity.'

FROM dbo.InventoryMovements

WHERE Quantity <= 0;

GO

--------------------------------------------------
-- AUDIT 02: Stock Snapshot Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-002',
    'Stock Snapshot Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Movement snapshots must contain valid physical and reserved stock quantities.'

FROM dbo.InventoryMovements

WHERE PreviousStock < 0

   OR NewStock < 0

   OR PreviousReserved < 0

   OR NewReserved < 0

   OR PreviousReserved > PreviousStock

   OR NewReserved > NewStock;

GO

--------------------------------------------------
-- AUDIT 03: Movement Type Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-003',
    'Movement Type Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Every movement must use a supported movement type.'

FROM dbo.InventoryMovements

WHERE MovementType NOT IN
(
    'OPENING',
    'PURCHASE',
    'SALE',
    'RETURN',
    'ADJUSTMENT_IN',
    'ADJUSTMENT_OUT',
    'TRANSFER_IN',
    'TRANSFER_OUT',
    'DAMAGED',
    'RESERVATION',
    'RELEASE'
);

GO

--------------------------------------------------
-- AUDIT 04: Stock Change Integrity
--------------------------------------------------

;WITH MovementChanges AS
(
    SELECT

        MovementId,
        MovementType,
        Quantity,

        PreviousStock,

        CAST(NewStock AS BIGINT) -
        CAST(PreviousStock AS BIGINT)

            AS StockChange,

        CAST(NewReserved AS BIGINT) -
        CAST(PreviousReserved AS BIGINT)

            AS ReservedChange

    FROM dbo.InventoryMovements
),

MovementValidation AS
(
    SELECT

        MC.*,

        CASE

            WHEN MovementType IN
            (
                'OPENING',
                'PURCHASE',
                'RETURN',
                'ADJUSTMENT_IN',
                'TRANSFER_IN'
            )

            AND StockChange = Quantity

            AND ReservedChange = 0

            AND
            (
                MovementType <> 'OPENING'
                OR PreviousStock = 0
            )

                THEN 1

            WHEN MovementType IN
            (
                'ADJUSTMENT_OUT',
                'TRANSFER_OUT',
                'DAMAGED'
            )

            AND StockChange = -CAST(Quantity AS BIGINT)

            AND ReservedChange = 0

                THEN 1

            WHEN MovementType = 'SALE'

            AND StockChange = -CAST(Quantity AS BIGINT)

            AND
            (
                ReservedChange = 0

                OR ReservedChange =
                   -CAST(Quantity AS BIGINT)
            )

                THEN 1

            WHEN MovementType = 'RESERVATION'

            AND StockChange = 0

            AND ReservedChange = Quantity

                THEN 1

            WHEN MovementType = 'RELEASE'

            AND StockChange = 0

            AND ReservedChange =
                -CAST(Quantity AS BIGINT)

                THEN 1

            ELSE 0

        END AS IsValidMovement

    FROM MovementChanges AS MC
)

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-004',
    'Stock Change Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Physical and reserved stock changes must match the movement type and quantity.'

FROM MovementValidation

WHERE IsValidMovement = 0;

GO

--------------------------------------------------
-- AUDIT 05: Reference Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-005',
    'Movement Reference Integrity',
    'HIGH',

    COUNT_BIG(*),

    'Reference type and reference ID must be consistently populated.'

FROM dbo.InventoryMovements

WHERE
(
    ReferenceType IS NULL
    AND ReferenceId IS NOT NULL
)

OR
(
    ReferenceType IS NOT NULL
    AND ReferenceId IS NULL
)

OR ReferenceId <= 0

OR
(
    ReferenceType IS NOT NULL
    AND LEN(TRIM(ReferenceType)) = 0
);

GO

--------------------------------------------------
-- AUDIT 06: Orphan Reference Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-006',
    'Orphan Movement References',
    'CRITICAL',

    COUNT_BIG(*),

    'Every movement must reference an existing inventory record and a valid user when provided.'

FROM dbo.InventoryMovements AS IM

LEFT JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

LEFT JOIN dbo.Users AS U
    ON IM.CreatedByUserId = U.UserId

WHERE I.InventoryId IS NULL

   OR
   (
       IM.CreatedByUserId IS NOT NULL

       AND U.UserId IS NULL
   );

GO

--------------------------------------------------
-- AUDIT 07: Opening Movement Integrity
--------------------------------------------------

;WITH RankedMovements AS
(
    SELECT

        MovementId,
        InventoryId,
        MovementType,
        PreviousStock,
        PreviousReserved,

        ROW_NUMBER() OVER
        (
            PARTITION BY InventoryId

            ORDER BY MovementId

        ) AS MovementSequence

    FROM dbo.InventoryMovements
),

OpeningValidation AS
(
    SELECT

        InventoryId,

        COUNT_BIG
        (
            CASE
                WHEN MovementType = 'OPENING'
                    THEN 1
            END
        ) AS OpeningCount,

        MAX
        (
            CASE

                WHEN MovementType = 'OPENING'

                AND
                (
                    MovementSequence <> 1

                    OR PreviousStock <> 0

                    OR PreviousReserved <> 0
                )

                    THEN 1

                ELSE 0

            END

        ) AS InvalidOpeningMovement

    FROM RankedMovements

    GROUP BY InventoryId
)

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-007',
    'Opening Movement Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Opening movements must be unique and occur at the beginning of the movement chain.'

FROM OpeningValidation

WHERE OpeningCount > 1

   OR InvalidOpeningMovement = 1;

GO

--------------------------------------------------
-- AUDIT 08: Movement Chain Integrity
--------------------------------------------------

DROP TABLE IF EXISTS #MovementChain;

SELECT

    IM.*,

    ROW_NUMBER() OVER
    (
        PARTITION BY InventoryId

        ORDER BY MovementId

    ) AS MovementSequence,

    LAG(MovementId) OVER
    (
        PARTITION BY InventoryId

        ORDER BY MovementId

    ) AS PreviousMovementId,

    LAG(NewStock) OVER
    (
        PARTITION BY InventoryId

        ORDER BY MovementId

    ) AS ExpectedPreviousStock,

    LAG(NewReserved) OVER
    (
        PARTITION BY InventoryId

        ORDER BY MovementId

    ) AS ExpectedPreviousReserved,

    LAG(CreatedAt) OVER
    (
        PARTITION BY InventoryId

        ORDER BY MovementId

    ) AS PreviousMovementDate

INTO #MovementChain

FROM dbo.InventoryMovements AS IM;

GO

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-008',
    'Movement Chain Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Every movement must continue from the previous movement stock and reservation balances.'

FROM #MovementChain

WHERE
(
    MovementSequence = 1

    AND
    (
        PreviousStock <> 0

        OR PreviousReserved <> 0
    )
)

OR
(
    MovementSequence > 1

    AND
    (
        PreviousStock <> ExpectedPreviousStock

        OR PreviousReserved <>
           ExpectedPreviousReserved
    )
);

GO

--------------------------------------------------
-- MOVEMENT CHAIN VIOLATION DETAILS
--------------------------------------------------

SELECT

    InventoryId,
    MovementId,
    MovementSequence,

    MovementType,
    Quantity,

    PreviousMovementId,

    ExpectedPreviousStock,
    PreviousStock,
    NewStock,

    ExpectedPreviousReserved,
    PreviousReserved,
    NewReserved,

    CreatedAt

FROM #MovementChain

WHERE
(
    MovementSequence = 1

    AND
    (
        PreviousStock <> 0
        OR PreviousReserved <> 0
    )
)

OR
(
    MovementSequence > 1

    AND
    (
        PreviousStock <> ExpectedPreviousStock

        OR PreviousReserved <>
           ExpectedPreviousReserved
    )
)

ORDER BY

    InventoryId,
    MovementId;

GO

--------------------------------------------------
-- AUDIT 09: Movement Chronology
--------------------------------------------------

DECLARE @AuditDate DATETIME2 = SYSUTCDATETIME();

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-009',
    'Movement Chronology Integrity',
    'HIGH',

    COUNT_BIG(*),

    'Movement timestamps must follow inventory creation and movement sequence.'

FROM #MovementChain AS MC

INNER JOIN dbo.Inventory AS I
    ON MC.InventoryId = I.InventoryId

WHERE MC.CreatedAt < I.CreatedAt

   OR MC.CreatedAt > @AuditDate

   OR MC.CreatedAt < MC.PreviousMovementDate;

GO

--------------------------------------------------
-- AUDIT 10: Current Stock Reconciliation
--------------------------------------------------

DROP TABLE IF EXISTS #CurrentStockReconciliation;

;WITH LatestMovements AS
(
    SELECT

        InventoryId,
        MovementId,
        NewStock,
        NewReserved,
        CreatedAt,

        ROW_NUMBER() OVER
        (
            PARTITION BY InventoryId

            ORDER BY MovementId DESC

        ) AS LatestMovementRank

    FROM dbo.InventoryMovements
)

SELECT

    I.InventoryId,
    I.ProductId,
    I.WarehouseId,

    I.StockQuantity AS CurrentStock,

    I.ReservedQuantity AS CurrentReserved,

    I.AvailableQuantity AS CurrentAvailable,

    LM.MovementId AS LastMovementId,

    LM.CreatedAt AS LastMovementDate,

    COALESCE(LM.NewStock, 0)
        AS ExpectedStock,

    COALESCE(LM.NewReserved, 0)
        AS ExpectedReserved,

    COALESCE(LM.NewStock, 0) -
    COALESCE(LM.NewReserved, 0)

        AS ExpectedAvailable

INTO #CurrentStockReconciliation

FROM dbo.Inventory AS I

LEFT JOIN LatestMovements AS LM

    ON I.InventoryId = LM.InventoryId

   AND LM.LatestMovementRank = 1;

GO

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-010',
    'Current Stock Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Current inventory balances must match the final movement snapshots.'

FROM #CurrentStockReconciliation

WHERE CurrentStock <> ExpectedStock

   OR CurrentReserved <> ExpectedReserved

   OR CurrentAvailable <> ExpectedAvailable;

GO

SELECT

    CSR.InventoryId,

    P.ProductName,

    W.WarehouseName,

    CSR.LastMovementId,

    CSR.CurrentStock,
    CSR.ExpectedStock,

    CSR.CurrentReserved,
    CSR.ExpectedReserved,

    CSR.CurrentAvailable,
    CSR.ExpectedAvailable,

    CASE

        WHEN CurrentStock = ExpectedStock

         AND CurrentReserved = ExpectedReserved

         AND CurrentAvailable = ExpectedAvailable

            THEN 'PASS'

        ELSE 'FAIL'

    END AS ReconciliationStatus

FROM #CurrentStockReconciliation AS CSR

INNER JOIN dbo.Products AS P
    ON CSR.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON CSR.WarehouseId = W.WarehouseId

ORDER BY

    CSR.InventoryId;

GO

--------------------------------------------------
-- AUDIT 11: Ledger Balance Reconciliation
--------------------------------------------------

DROP TABLE IF EXISTS #LedgerReconciliation;

;WITH LedgerBalances AS
(
    SELECT

        InventoryId,

        COUNT_BIG(*) AS MovementCount,

        SUM
        (
            CAST(NewStock AS BIGINT) -
            CAST(PreviousStock AS BIGINT)

        ) AS LedgerPhysicalStock,

        SUM
        (
            CAST(NewReserved AS BIGINT) -
            CAST(PreviousReserved AS BIGINT)

        ) AS LedgerReservedStock

    FROM dbo.InventoryMovements

    GROUP BY InventoryId
)

SELECT

    I.InventoryId,

    I.StockQuantity AS CurrentStock,

    I.ReservedQuantity AS CurrentReserved,

    I.AvailableQuantity AS CurrentAvailable,

    COALESCE(LB.MovementCount, 0)
        AS MovementCount,

    COALESCE(LB.LedgerPhysicalStock, 0)
        AS LedgerPhysicalStock,

    COALESCE(LB.LedgerReservedStock, 0)
        AS LedgerReservedStock,

    COALESCE(LB.LedgerPhysicalStock, 0) -

    COALESCE(LB.LedgerReservedStock, 0)

        AS LedgerAvailableStock

INTO #LedgerReconciliation

FROM dbo.Inventory AS I

LEFT JOIN LedgerBalances AS LB
    ON I.InventoryId = LB.InventoryId;

GO

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-011',
    'Ledger Balance Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Inventory balances must equal the cumulative stock movement ledger.'

FROM #LedgerReconciliation

WHERE CurrentStock <> LedgerPhysicalStock

   OR CurrentReserved <> LedgerReservedStock

   OR CurrentAvailable <> LedgerAvailableStock;

GO

SELECT

    COUNT_BIG(*) AS TotalInventoryRecords,

    SUM(MovementCount)
        AS TotalMovements,

    SUM(CAST(CurrentStock AS BIGINT))
        AS CurrentPhysicalStock,

    SUM(LedgerPhysicalStock)
        AS CalculatedPhysicalStock,

    SUM(CAST(CurrentReserved AS BIGINT))
        AS CurrentReservedStock,

    SUM(LedgerReservedStock)
        AS CalculatedReservedStock,

    SUM(CAST(CurrentAvailable AS BIGINT))
        AS CurrentAvailableStock,

    SUM(LedgerAvailableStock)
        AS CalculatedAvailableStock

FROM #LedgerReconciliation;

GO

--------------------------------------------------
-- AUDIT 12: Transfer Reference Integrity
--------------------------------------------------

INSERT INTO #MovementAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'MOV-012',
    'Transfer Movement Reference Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer movements must reference a valid transfer, product and corresponding warehouse.'

FROM dbo.InventoryMovements AS IM

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

LEFT JOIN dbo.StockTransfers AS ST

    ON IM.ReferenceId = ST.TransferId

   AND IM.ReferenceType = 'STOCK_TRANSFER'

WHERE
(
    IM.ReferenceType = 'STOCK_TRANSFER'

    OR IM.MovementType IN
    (
        'TRANSFER_IN',
        'TRANSFER_OUT'
    )
)

AND
(
    ST.TransferId IS NULL

    OR IM.MovementType NOT IN
    (
        'RESERVATION',
        'RELEASE',
        'TRANSFER_IN',
        'TRANSFER_OUT'
    )

    OR NOT EXISTS
    (
        SELECT 1

        FROM dbo.StockTransferItems AS STI

        WHERE STI.TransferId = ST.TransferId

          AND STI.ProductId = I.ProductId
    )

    OR
    (
        IM.MovementType IN
        (
            'RESERVATION',
            'RELEASE',
            'TRANSFER_OUT'
        )

        AND I.WarehouseId <> ST.SourceWarehouseId
    )

    OR
    (
        IM.MovementType = 'TRANSFER_IN'

        AND I.WarehouseId <>
            ST.DestinationWarehouseId
    )
);

GO

--------------------------------------------------
-- MOVEMENT DISTRIBUTION REPORT
--------------------------------------------------

SELECT

    MovementType,

    COUNT_BIG(*) AS MovementCount,

    SUM(CAST(Quantity AS BIGINT))
        AS TotalProcessedQuantity,

    SUM
    (
        CAST(NewStock AS BIGINT) -
        CAST(PreviousStock AS BIGINT)

    ) AS NetPhysicalStockChange,

    SUM
    (
        CAST(NewReserved AS BIGINT) -
        CAST(PreviousReserved AS BIGINT)

    ) AS NetReservedStockChange

FROM dbo.InventoryMovements

GROUP BY MovementType

ORDER BY

    MovementCount DESC,
    MovementType;

GO

--------------------------------------------------
-- CENTRALIZED MOVEMENT AUDIT REPORT
--------------------------------------------------

SELECT

    AuditId,
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,

    CASE

        WHEN ViolationCount = 0
            THEN 'PASS'

        WHEN Severity = 'WARNING'
            THEN 'WARNING'

        ELSE 'FAIL'

    END AS AuditStatus,

    AuditDescription,
    CheckedAt

FROM #MovementAuditResults

ORDER BY AuditId;

GO

--------------------------------------------------
-- MOVEMENT AUDIT EXECUTIVE SUMMARY
--------------------------------------------------

;WITH AuditSummary AS
(
    SELECT

        COUNT(*) AS TotalAudits,

        COUNT
        (
            CASE
                WHEN ViolationCount = 0
                    THEN 1
            END
        ) AS PassedAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                AND Severity <> 'WARNING'

                    THEN 1

            END
        ) AS FailedAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                AND Severity = 'CRITICAL'

                    THEN 1

            END
        ) AS CriticalFailures,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                AND Severity = 'WARNING'

                    THEN 1

            END
        ) AS WarningAudits,

        COALESCE(SUM(ViolationCount), 0)
            AS TotalViolations

    FROM #MovementAuditResults
)

SELECT

    TotalAudits,
    PassedAudits,
    FailedAudits,
    CriticalFailures,
    WarningAudits,
    TotalViolations,

    CAST
    (
        PassedAudits * 100.0
        / NULLIF(TotalAudits, 0)

        AS DECIMAL(19, 2)

    ) AS AuditPassPercentage,

    CASE

        WHEN TotalAudits <> 12
            THEN 'INCOMPLETE_AUDIT'

        WHEN CriticalFailures > 0
            THEN 'CRITICAL'

        WHEN FailedAudits > 0
            THEN 'UNHEALTHY'

        WHEN WarningAudits > 0
            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS MovementSystemStatus

FROM AuditSummary;

GO

--------------------------------------------------
-- SYNTHETIC MOVEMENT CHAIN TESTS
--------------------------------------------------

;WITH TestMovements AS
(
    SELECT *

    FROM
    (
        VALUES

        (1, 1,   0, 100,  0,  0, 'PASS'),
        (1, 2, 100, 150,  0,  0, 'PASS'),
        (1, 3, 150, 130,  0,  0, 'PASS'),

        -- Invalid physical stock chain
        (1, 4, 140, 110,  0,  0, 'FAIL'),

        (2, 1,   0, 100,  0,  0, 'PASS'),
        (2, 2, 100, 100,  0, 20, 'PASS'),

        -- Invalid reservation chain
        (2, 3, 100, 100, 15,  5, 'FAIL'),

        -- Invalid initial balance
        (3, 1,  50, 100,  0,  0, 'FAIL'),

        -- Valid reservation and release
        (4, 1,   0, 200,  0,  0, 'PASS'),
        (4, 2, 200, 200,  0, 50, 'PASS'),
        (4, 3, 200, 200, 50,  0, 'PASS')

    ) AS T
    (
        InventoryId,
        MovementId,
        PreviousStock,
        NewStock,
        PreviousReserved,
        NewReserved,
        ExpectedStatus
    )
),

MovementChain AS
(
    SELECT

        TM.*,

        ROW_NUMBER() OVER
        (
            PARTITION BY InventoryId

            ORDER BY MovementId

        ) AS MovementSequence,

        LAG(NewStock) OVER
        (
            PARTITION BY InventoryId

            ORDER BY MovementId

        ) AS ExpectedPreviousStock,

        LAG(NewReserved) OVER
        (
            PARTITION BY InventoryId

            ORDER BY MovementId

        ) AS ExpectedPreviousReserved

    FROM TestMovements AS TM
),

TestResults AS
(
    SELECT

        MC.*,

        CASE

            WHEN MovementSequence = 1

            AND
            (
                PreviousStock <> 0

                OR PreviousReserved <> 0
            )

                THEN 'FAIL'

            WHEN MovementSequence > 1

            AND
            (
                PreviousStock <> ExpectedPreviousStock

                OR PreviousReserved <>
                   ExpectedPreviousReserved
            )

                THEN 'FAIL'

            ELSE 'PASS'

        END AS ActualStatus

    FROM MovementChain AS MC
)

SELECT

    InventoryId,
    MovementId,

    PreviousStock,
    NewStock,

    PreviousReserved,
    NewReserved,

    ExpectedStatus,
    ActualStatus,

    CASE

        WHEN ExpectedStatus = ActualStatus
            THEN 'PASS'

        ELSE 'FAIL'

    END AS TestResult

FROM TestResults

ORDER BY

    InventoryId,
    MovementId;

GO

--------------------------------------------------
-- FINAL DATA PROTECTION
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalPhysicalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReservedStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailableStock

FROM dbo.Inventory;

GO

SELECT COUNT_BIG(*) AS TotalInventoryMovements
FROM dbo.InventoryMovements;

GO

SELECT COUNT_BIG(*) AS TotalStockTransfers
FROM dbo.StockTransfers;

GO

SELECT COUNT_BIG(*) AS TotalStockTransferItems
FROM dbo.StockTransferItems;

GO

SELECT

    @@TRANCOUNT AS OpenTransactions,

    XACT_STATE() AS TransactionState;

GO

--------------------------------------------------
-- EXPORT TO CENTRAL AUDIT
--------------------------------------------------

IF OBJECT_ID('tempdb..#CentralAuditResults') IS NOT NULL
BEGIN

    INSERT INTO #CentralAuditResults
    (
        AuditModule,
        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt
    )

    SELECT

        'MOVEMENT',

        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt

    FROM #MovementAuditResults;

END;

GO
