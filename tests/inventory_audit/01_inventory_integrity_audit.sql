USE CommerceDB;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS #InventoryAuditResults;

CREATE TABLE #InventoryAuditResults
(
    AuditId INT IDENTITY(1,1) PRIMARY KEY,

    AuditCode VARCHAR(30) NOT NULL,

    AuditName NVARCHAR(150) NOT NULL,

    Severity VARCHAR(20) NOT NULL,

    ViolationCount BIGINT NOT NULL,

    AuditDescription NVARCHAR(500) NOT NULL,

    CheckedAt DATETIME2 NOT NULL
        DEFAULT SYSUTCDATETIME()
);

GO

--------------------------------------------------
-- AUDIT 01: Negative Stock
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-001',

    'Negative Stock Quantity',

    'CRITICAL',

    COUNT_BIG(*),

    'Inventory quantities must not be negative.'

FROM dbo.Inventory

WHERE StockQuantity < 0

   OR ReservedQuantity < 0

   OR AvailableQuantity < 0;

GO

--------------------------------------------------
-- AUDIT 02: Reserved Stock Integrity
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-002',

    'Reserved Stock Integrity',

    'CRITICAL',

    COUNT_BIG(*),

    'Reserved stock must not exceed physical stock.'

FROM dbo.Inventory

WHERE ReservedQuantity > StockQuantity;

GO

--------------------------------------------------
-- AUDIT 03: Available Stock Integrity
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-003',

    'Available Stock Calculation',

    'CRITICAL',

    COUNT_BIG(*),

    'Available stock must equal physical stock minus reserved stock.'

FROM dbo.Inventory

WHERE CAST(AvailableQuantity AS BIGINT) <>

      CAST(StockQuantity AS BIGINT) -
      CAST(ReservedQuantity AS BIGINT);

GO

--------------------------------------------------
-- AUDIT 04: Stock Level Configuration
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-004',

    'Stock Level Configuration',

    'HIGH',

    COUNT_BIG(*),

    'Stock thresholds must follow minimum <= reorder <= maximum.'

FROM dbo.Inventory

WHERE MinimumStockLevel < 0

   OR MaximumStockLevel < 0

   OR ReorderLevel < 0

   OR MinimumStockLevel > ReorderLevel

   OR ReorderLevel > MaximumStockLevel;

GO

--------------------------------------------------
-- AUDIT 05: Duplicate Inventory Records
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-005',

    'Duplicate Product-Warehouse Records',

    'CRITICAL',

    COUNT_BIG(*),

    'Each product and warehouse combination must be unique.'

FROM
(
    SELECT

        ProductId,
        WarehouseId

    FROM dbo.Inventory

    GROUP BY

        ProductId,
        WarehouseId

    HAVING COUNT_BIG(*) > 1

) AS DuplicateRecords;

GO

--------------------------------------------------
-- AUDIT 06: Orphan Product References
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-006',

    'Orphan Product References',

    'CRITICAL',

    COUNT_BIG(*),

    'Every inventory record must reference an existing product.'

FROM dbo.Inventory AS I

LEFT JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

WHERE P.ProductId IS NULL;

GO

--------------------------------------------------
-- AUDIT 07: Orphan Warehouse References
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-007',

    'Orphan Warehouse References',

    'CRITICAL',

    COUNT_BIG(*),

    'Every inventory record must reference an existing warehouse.'

FROM dbo.Inventory AS I

LEFT JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

WHERE W.WarehouseId IS NULL;

GO

--------------------------------------------------
-- AUDIT 08: Inactive Product Stock
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-008',

    'Inactive Products With Stock',

    'WARNING',

    COUNT_BIG(*),

    'Inactive products with remaining stock require operational review.'

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

WHERE P.IsActive = 0

  AND I.StockQuantity > 0;

GO

--------------------------------------------------
-- AUDIT 09: Inactive Warehouse Stock
--------------------------------------------------

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-009',

    'Inactive Warehouses With Stock',

    'WARNING',

    COUNT_BIG(*),

    'Inactive warehouses with remaining stock require operational review.'

FROM dbo.Inventory AS I

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

WHERE W.IsActive = 0

  AND I.StockQuantity > 0;

GO

--------------------------------------------------
-- AUDIT 10: Inventory Date Integrity
--------------------------------------------------

DECLARE @AuditDate DATETIME2 = SYSUTCDATETIME();

INSERT INTO #InventoryAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'INV-010',

    'Inventory Date Integrity',

    'HIGH',

    COUNT_BIG(*),

    'Inventory timestamps must follow chronological order.'

FROM dbo.Inventory

WHERE CreatedAt > @AuditDate

   OR UpdatedAt < CreatedAt

   OR UpdatedAt > @AuditDate;

GO

--------------------------------------------------
-- INVENTORY AUDIT REPORT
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

FROM #InventoryAuditResults

ORDER BY AuditId;

GO

--------------------------------------------------
-- INVENTORY AUDIT EXECUTIVE SUMMARY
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
                 AND Severity = 'WARNING'

                    THEN 1

            END
        ) AS WarningAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0
                 AND Severity = 'CRITICAL'

                    THEN 1

            END
        ) AS CriticalFailures,

        COALESCE(SUM(ViolationCount), 0)
            AS TotalViolations

    FROM #InventoryAuditResults
)

SELECT

    TotalAudits,
    PassedAudits,
    FailedAudits,
    WarningAudits,
    CriticalFailures,
    TotalViolations,

    CAST
    (
        PassedAudits * 100.0
        / NULLIF(TotalAudits, 0)

        AS DECIMAL(19, 2)

    ) AS AuditPassPercentage,

    CASE

        WHEN TotalAudits <> 10
            THEN 'INCOMPLETE_AUDIT'

        WHEN CriticalFailures > 0
            THEN 'CRITICAL'

        WHEN FailedAudits > 0
            THEN 'UNHEALTHY'

        WHEN WarningAudits > 0
            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS InventorySystemStatus

FROM AuditSummary;

GO

--------------------------------------------------
-- CHECK CONSTRAINT HEALTH
--------------------------------------------------

SELECT

    OBJECT_SCHEMA_NAME(parent_object_id)
        AS SchemaName,

    OBJECT_NAME(parent_object_id)
        AS TableName,

    name AS ConstraintName,

    is_disabled AS IsDisabled,

    is_not_trusted AS IsNotTrusted,

    definition AS ConstraintDefinition,

    CASE

        WHEN is_disabled = 1
            THEN 'DISABLED'

        WHEN is_not_trusted = 1
            THEN 'NOT_TRUSTED'

        ELSE 'HEALTHY'

    END AS ConstraintStatus

FROM sys.check_constraints

WHERE parent_object_id IN
(
    OBJECT_ID('dbo.Inventory'),
    OBJECT_ID('dbo.InventoryMovements'),
    OBJECT_ID('dbo.StockTransfers'),
    OBJECT_ID('dbo.StockTransferItems')
)

ORDER BY

    TableName,
    ConstraintName;

GO

--------------------------------------------------
-- FOREIGN KEY CONSTRAINT HEALTH
--------------------------------------------------

SELECT

    name AS ForeignKeyName,

    OBJECT_NAME(parent_object_id)
        AS SourceTable,

    OBJECT_NAME(referenced_object_id)
        AS ReferencedTable,

    is_disabled AS IsDisabled,

    is_not_trusted AS IsNotTrusted,

    delete_referential_action_desc
        AS DeleteAction,

    update_referential_action_desc
        AS UpdateAction,

    CASE

        WHEN is_disabled = 1
            THEN 'DISABLED'

        WHEN is_not_trusted = 1
            THEN 'NOT_TRUSTED'

        ELSE 'HEALTHY'

    END AS ConstraintStatus

FROM sys.foreign_keys

WHERE parent_object_id IN
(
    OBJECT_ID('dbo.Inventory'),
    OBJECT_ID('dbo.InventoryMovements'),
    OBJECT_ID('dbo.StockTransfers'),
    OBJECT_ID('dbo.StockTransferItems')
)

ORDER BY

    SourceTable,
    ForeignKeyName;

GO

--------------------------------------------------
-- NATIVE SQL SERVER CONSTRAINT VALIDATION
--------------------------------------------------

DBCC CHECKCONSTRAINTS ('dbo.Inventory')
WITH ALL_CONSTRAINTS;

GO

DBCC CHECKCONSTRAINTS ('dbo.InventoryMovements')
WITH ALL_CONSTRAINTS;

GO

DBCC CHECKCONSTRAINTS ('dbo.StockTransfers')
WITH ALL_CONSTRAINTS;

GO

DBCC CHECKCONSTRAINTS ('dbo.StockTransferItems')
WITH ALL_CONSTRAINTS;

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

        'INVENTORY',

        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt

    FROM #InventoryAuditResults;

END;

GO