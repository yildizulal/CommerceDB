:ON ERROR EXIT
-- SQLCMD Mode required. Replace AuditPath with the actual absolute folder path.
USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- CENTRAL AUDIT INITIALIZATION
--------------------------------------------------

DROP TABLE IF EXISTS #CentralAuditResults;
DROP TABLE IF EXISTS #ExpectedAuditModules;
DROP TABLE IF EXISTS #ExpectedAuditCodes;
DROP TABLE IF EXISTS #AuditExecutionInfo;
DROP TABLE IF EXISTS #AuditDataBefore;

CREATE TABLE #CentralAuditResults
(
    AuditId INT IDENTITY(1,1) PRIMARY KEY,

    AuditModule VARCHAR(30) NOT NULL,

    AuditCode VARCHAR(30) NOT NULL UNIQUE,

    AuditName NVARCHAR(150) NOT NULL,

    Severity VARCHAR(20) NOT NULL,

    ViolationCount BIGINT NOT NULL,

    AuditDescription NVARCHAR(500) NOT NULL,

    CheckedAt DATETIME2 NOT NULL,

    CHECK
    (
        Severity IN
        (
            'CRITICAL',
            'HIGH',
            'WARNING'
        )
    ),

    CHECK (ViolationCount >= 0)
);

CREATE TABLE #AuditExecutionInfo
(
    AuditRunId UNIQUEIDENTIFIER NOT NULL,

    StartedAt DATETIME2 NOT NULL
);

INSERT INTO #AuditExecutionInfo
VALUES
(
    NEWID(),
    SYSUTCDATETIME()
);

GO

--------------------------------------------------
-- EXPECTED AUDIT MODULES
--------------------------------------------------

CREATE TABLE #ExpectedAuditModules
(
    AuditModule VARCHAR(30) PRIMARY KEY,

    ExpectedAuditCount INT NOT NULL
);

INSERT INTO #ExpectedAuditModules
(
    AuditModule,
    ExpectedAuditCount
)

VALUES

    ('INVENTORY', 10),

    ('MOVEMENT', 12),

    ('TRANSFER', 15),

    ('FINANCIAL', 14);

GO

--------------------------------------------------
-- EXPECTED AUDIT CODES
--------------------------------------------------

CREATE TABLE #ExpectedAuditCodes
(
    AuditCode VARCHAR(30) PRIMARY KEY,

    AuditModule VARCHAR(30) NOT NULL
);

;WITH AuditNumbers AS
(
    SELECT Number

    FROM
    (
        VALUES

        (1), (2), (3), (4), (5),

        (6), (7), (8), (9), (10),

        (11), (12), (13), (14), (15)

    ) AS N(Number)
)

INSERT INTO #ExpectedAuditCodes
(
    AuditCode,
    AuditModule
)

SELECT

    CASE AuditModule

        WHEN 'INVENTORY' THEN 'INV-'

        WHEN 'MOVEMENT' THEN 'MOV-'

        WHEN 'TRANSFER' THEN 'TRF-'

        WHEN 'FINANCIAL' THEN 'FIN-'

    END

    +

    RIGHT
    (
        '000' + CAST(Number AS VARCHAR(3)),
        3
    ),

    AuditModule

FROM #ExpectedAuditModules

CROSS JOIN AuditNumbers

WHERE Number <= ExpectedAuditCount;

GO

SELECT *

FROM #ExpectedAuditCodes

ORDER BY AuditModule, AuditCode;

GO

--------------------------------------------------
-- PRE-AUDIT DATA SNAPSHOT
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS InventoryRecords,

    COALESCE
    (
        SUM(CAST(StockQuantity AS BIGINT)), 0
    ) AS PhysicalStock,

    COALESCE
    (
        SUM(CAST(ReservedQuantity AS BIGINT)), 0
    ) AS ReservedStock,

    COALESCE
    (
        SUM(CAST(AvailableQuantity AS BIGINT)), 0
    ) AS AvailableStock,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.InventoryMovements

    ) AS InventoryMovements,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.StockTransfers

    ) AS StockTransfers,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.StockTransferItems

    ) AS StockTransferItems

INTO #AuditDataBefore

FROM dbo.Inventory;

GO

--------------------------------------------------
-- EXECUTE ALL AUDIT MODULES
--------------------------------------------------

:ON ERROR EXIT

PRINT 'Executing Inventory Integrity Audit...';
GO

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\inventory_audit\01_inventory_integrity_audit.sql"
GO

PRINT 'Executing Inventory Movement Audit...';
GO

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\inventory_audit\02_inventory_movement_audit.sql"
GO

PRINT 'Executing Stock Transfer Integrity Audit...';
GO

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\inventory_audit\03_stock_transfer_integrity_audit.sql"
GO

PRINT 'Executing Financial Integrity Audit...';
GO

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\inventory_audit\04_financial_integrity_audit.sql"
GO

PRINT 'All audit modules executed.';
GO
--------------------------------------------------
-- CENTRALIZED AUDIT DETAIL REPORT
--------------------------------------------------

SELECT

    AuditId,

    AuditModule,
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

FROM #CentralAuditResults

ORDER BY AuditId;

GO

--------------------------------------------------
-- AUDIT MODULE SUMMARY
--------------------------------------------------

;WITH ModuleSummary AS
(
    SELECT

        E.AuditModule,

        E.ExpectedAuditCount,

        COUNT(A.AuditId)
            AS ExecutedAudits,

        COUNT
        (
            CASE

                WHEN A.ViolationCount = 0

                    THEN 1

            END

        ) AS PassedAudits,

        COUNT
        (
            CASE

                WHEN A.ViolationCount > 0

                 AND A.Severity <> 'WARNING'

                    THEN 1

            END

        ) AS FailedAudits,

        COUNT
        (
            CASE

                WHEN A.ViolationCount > 0

                 AND A.Severity = 'WARNING'

                    THEN 1

            END

        ) AS WarningAudits,

        COALESCE(SUM(A.ViolationCount), 0)
            AS TotalViolations

    FROM #ExpectedAuditModules AS E

    LEFT JOIN #CentralAuditResults AS A

        ON E.AuditModule = A.AuditModule

    GROUP BY

        E.AuditModule,
        E.ExpectedAuditCount
)

SELECT

    MS.*,

    CAST
    (
        PassedAudits * 100.0

        / NULLIF(ExpectedAuditCount, 0)

        AS DECIMAL(19, 2)

    ) AS PassPercentage,

    CASE

        WHEN ExecutedAudits <> ExpectedAuditCount

            THEN 'INCOMPLETE'

        WHEN FailedAudits > 0

            THEN 'UNHEALTHY'

        WHEN WarningAudits > 0

            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS ModuleStatus

FROM ModuleSummary AS MS

ORDER BY AuditModule;

GO

--------------------------------------------------
-- AUDIT EXECUTION COMPLETENESS
--------------------------------------------------

SELECT

    E.AuditCode,
    E.AuditModule AS ExpectedModule,

    A.AuditModule AS ActualModule,

    CASE

        WHEN A.AuditCode IS NULL

            THEN 'MISSING_AUDIT'

        WHEN A.AuditModule <> E.AuditModule

            THEN 'INVALID_MODULE'

        ELSE 'PASS'

    END AS ExecutionStatus

FROM #ExpectedAuditCodes AS E

LEFT JOIN #CentralAuditResults AS A

    ON E.AuditCode = A.AuditCode

ORDER BY E.AuditCode;

GO

SELECT

    A.AuditCode,
    A.AuditModule,
    A.AuditName

FROM #CentralAuditResults AS A

WHERE NOT EXISTS
(
    SELECT 1

    FROM #ExpectedAuditCodes AS E

    WHERE E.AuditCode = A.AuditCode
);

GO

--------------------------------------------------
-- SEVERITY DISTRIBUTION REPORT
--------------------------------------------------

SELECT

    Severity,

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

                THEN 1

        END

    ) AS AuditsWithViolations,

    SUM(ViolationCount)
        AS TotalViolations

FROM #CentralAuditResults

GROUP BY Severity

ORDER BY

    CASE Severity

        WHEN 'CRITICAL' THEN 1

        WHEN 'HIGH' THEN 2

        WHEN 'WARNING' THEN 3

    END;

GO

--------------------------------------------------
-- EXCEPTION AND ACTION REPORT
--------------------------------------------------

SELECT

    AuditModule,
    AuditCode,
    AuditName,

    Severity,
    ViolationCount,
    AuditDescription,

    CASE

        WHEN Severity = 'CRITICAL'

            THEN 'IMMEDIATE_INVESTIGATION'

        WHEN Severity = 'HIGH'

            THEN 'PRIORITY_REVIEW'

        ELSE 'OPERATIONAL_REVIEW'

    END AS RecommendedAction,

    CASE

        WHEN Severity = 'CRITICAL' THEN 1

        WHEN Severity = 'HIGH' THEN 2

        ELSE 3

    END AS ActionPriority

FROM #CentralAuditResults

WHERE ViolationCount > 0

ORDER BY

    ActionPriority,

    ViolationCount DESC,

    AuditCode;

GO

--------------------------------------------------
-- GLOBAL INVENTORY SYSTEM HEALTH REPORT
--------------------------------------------------

;WITH GlobalSummary AS
(
    SELECT

        COUNT(*) AS ExecutedAudits,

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

    FROM #CentralAuditResults
),

ExecutionValidation AS
(
    SELECT

        (
            SELECT COUNT(*)

            FROM #ExpectedAuditCodes

        ) AS ExpectedAudits,

        (
            SELECT COUNT(*)

            FROM #ExpectedAuditCodes AS E

            LEFT JOIN #CentralAuditResults AS A

                ON E.AuditCode = A.AuditCode

            WHERE A.AuditCode IS NULL

               OR A.AuditModule <> E.AuditModule

        ) AS MissingOrInvalidAudits,

        (
            SELECT COUNT(*)

            FROM #CentralAuditResults AS A

            WHERE NOT EXISTS
            (
                SELECT 1

                FROM #ExpectedAuditCodes AS E

                WHERE E.AuditCode = A.AuditCode
            )

        ) AS UnexpectedAudits
)

SELECT

    EI.AuditRunId,

    EI.StartedAt,

    SYSUTCDATETIME() AS ReportGeneratedAt,

    DATEDIFF_BIG
    (
        MILLISECOND,

        EI.StartedAt,

        SYSUTCDATETIME()

    ) AS ExecutionDurationMilliseconds,

    EV.ExpectedAudits,

    GS.ExecutedAudits,
    GS.PassedAudits,
    GS.FailedAudits,
    GS.WarningAudits,
    GS.CriticalFailures,
    GS.TotalViolations,

    EV.MissingOrInvalidAudits,
    EV.UnexpectedAudits,

    CAST
    (
        GS.PassedAudits * 100.0

        / NULLIF(EV.ExpectedAudits, 0)

        AS DECIMAL(19, 2)

    ) AS GlobalPassPercentage,

    CASE

        WHEN GS.ExecutedAudits <> EV.ExpectedAudits

          OR EV.MissingOrInvalidAudits > 0

          OR EV.UnexpectedAudits > 0

            THEN 'INCOMPLETE_AUDIT'

        WHEN GS.CriticalFailures > 0

            THEN 'CRITICAL'

        WHEN GS.FailedAudits > 0

            THEN 'UNHEALTHY'

        WHEN GS.WarningAudits > 0

            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS GlobalSystemStatus

FROM GlobalSummary AS GS

CROSS JOIN ExecutionValidation AS EV

CROSS JOIN #AuditExecutionInfo AS EI;

GO

--------------------------------------------------
-- DYNAMIC DATA PROTECTION TEST
--------------------------------------------------

;WITH AuditDataAfter AS
(
    SELECT

        COUNT_BIG(*) AS InventoryRecords,

        COALESCE
        (
            SUM(CAST(StockQuantity AS BIGINT)), 0
        ) AS PhysicalStock,

        COALESCE
        (
            SUM(CAST(ReservedQuantity AS BIGINT)), 0
        ) AS ReservedStock,

        COALESCE
        (
            SUM(CAST(AvailableQuantity AS BIGINT)), 0
        ) AS AvailableStock,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.InventoryMovements

        ) AS InventoryMovements,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.StockTransfers

        ) AS StockTransfers,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.StockTransferItems

        ) AS StockTransferItems

    FROM dbo.Inventory
)

SELECT

    V.MetricName,

    V.BeforeValue,
    V.AfterValue,

    CASE

        WHEN V.BeforeValue = V.AfterValue

            THEN 'PASS'

        ELSE 'FAIL'

    END AS DataProtectionStatus

FROM #AuditDataBefore AS B

CROSS JOIN AuditDataAfter AS A

CROSS APPLY
(
    VALUES

    (
        'Inventory Records',

        B.InventoryRecords,
        A.InventoryRecords
    ),

    (
        'Physical Stock',

        B.PhysicalStock,
        A.PhysicalStock
    ),

    (
        'Reserved Stock',

        B.ReservedStock,
        A.ReservedStock
    ),

    (
        'Available Stock',

        B.AvailableStock,
        A.AvailableStock
    ),

    (
        'Inventory Movements',

        B.InventoryMovements,
        A.InventoryMovements
    ),

    (
        'Stock Transfers',

        B.StockTransfers,
        A.StockTransfers
    ),

    (
        'Stock Transfer Items',

        B.StockTransferItems,
        A.StockTransferItems
    )

) AS V
(
    MetricName,
    BeforeValue,
    AfterValue
);

GO

SELECT

    @@TRANCOUNT AS OpenTransactions,

    XACT_STATE() AS TransactionState,

    CASE

        WHEN @@TRANCOUNT = 0

         AND XACT_STATE() = 0

            THEN 'PASS'

        ELSE 'FAIL'

    END AS TransactionHealthTest;

GO

--------------------------------------------------
-- AUTOMATED AUDIT VALIDATION
--------------------------------------------------

IF EXISTS
(
    SELECT 1

    FROM #ExpectedAuditCodes AS E

    LEFT JOIN #CentralAuditResults AS A

        ON E.AuditCode = A.AuditCode

    WHERE A.AuditCode IS NULL

       OR A.AuditModule <> E.AuditModule
)
BEGIN

    THROW 50501,
    'Central audit execution is incomplete.',
    1;

END;

IF EXISTS
(
    SELECT 1

    FROM #CentralAuditResults AS A

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM #ExpectedAuditCodes AS E

        WHERE E.AuditCode = A.AuditCode
    )
)
BEGIN

    THROW 50502,
    'Unexpected audit codes detected.',
    1;

END;

IF EXISTS
(
    SELECT 1

    FROM #CentralAuditResults

    WHERE ViolationCount > 0

      AND Severity <> 'WARNING'
)
BEGIN

    THROW 50503,
    'Inventory integrity audit detected failures.',
    1;

END;

IF EXISTS
(
    SELECT 1

    FROM #CentralAuditResults

    WHERE ViolationCount > 0

      AND Severity = 'WARNING'
)
BEGIN

    PRINT 'AUDIT COMPLETED WITH WARNINGS.';

END;

ELSE
BEGIN

    PRINT 'ALL CENTRAL INVENTORY AUDITS PASSED.';

END;

GO

--------------------------------------------------
-- CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #AuditDataBefore;

DROP TABLE IF EXISTS #AuditExecutionInfo;

DROP TABLE IF EXISTS #ExpectedAuditCodes;

DROP TABLE IF EXISTS #ExpectedAuditModules;

DROP TABLE IF EXISTS #CentralAuditResults;

GO

