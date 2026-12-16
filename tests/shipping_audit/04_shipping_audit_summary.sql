:ON ERROR EXIT

USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- AUDIT: Central Shipping Audit Summary
-- MODULE: Shipping Management
-- EXECUTION: SQLCMD Mode
--------------------------------------------------

DROP TABLE IF EXISTS #ShippingAuditResults;
DROP TABLE IF EXISTS #ExpectedShippingAuditModules;

--------------------------------------------------
-- CENTRAL AUDIT RESULT TABLE
--------------------------------------------------

CREATE TABLE #ShippingAuditResults
(
    AuditModule VARCHAR(40) NOT NULL,
    CheckId INT NOT NULL,
    CheckCategory VARCHAR(30) NOT NULL,
    CheckName NVARCHAR(200) NOT NULL,
    Severity VARCHAR(20) NOT NULL,
    FailedRecordCount BIGINT NOT NULL,
    AuditResult VARCHAR(10) NOT NULL,

    PRIMARY KEY (AuditModule, CheckId),

    CHECK (FailedRecordCount >= 0),

    CHECK
    (
        AuditResult IN
        (
            'PASS',
            'FAIL',
            'REVIEW'
        )
    )
);

--------------------------------------------------
-- EXPECTED AUDIT MODULES
--------------------------------------------------

CREATE TABLE #ExpectedShippingAuditModules
(
    AuditModule VARCHAR(40) PRIMARY KEY,
    ExpectedCheckCount INT NOT NULL
);

INSERT INTO #ExpectedShippingAuditModules
(
    AuditModule,
    ExpectedCheckCount
)
VALUES

    ('SHIPPING_INTEGRITY', 20),
    ('SHIPPING_TRACKING', 22),
    ('SHIPPING_INTEGRATION', 32);

GO

--------------------------------------------------
-- EXECUTE SHIPPING AUDIT SCRIPTS
--------------------------------------------------

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\shipping_audit\01_shipping_integrity_audit.sql"

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\shipping_audit\02_shipping_tracking_audit.sql"

:r "C:\Users\zulal\OneDrive\Desktop\CommerceDB\tests\shipping_audit\03_shipping_integration_audit.sql"

GO

--------------------------------------------------
-- 01. AUDIT EXECUTION COMPLETENESS
--------------------------------------------------

SELECT

    E.AuditModule,

    E.ExpectedCheckCount,

    COUNT(R.CheckId) AS ExecutedCheckCount,

    CASE

        WHEN COUNT(R.CheckId) = E.ExpectedCheckCount
            THEN 'COMPLETE'

        ELSE 'INCOMPLETE'

    END AS ExecutionStatus

FROM #ExpectedShippingAuditModules AS E

LEFT JOIN #ShippingAuditResults AS R
    ON E.AuditModule = R.AuditModule

GROUP BY

    E.AuditModule,
    E.ExpectedCheckCount

ORDER BY E.AuditModule;

--------------------------------------------------
-- VALIDATE AUDIT EXECUTION
--------------------------------------------------

IF EXISTS
(
    SELECT E.AuditModule

    FROM #ExpectedShippingAuditModules AS E

    LEFT JOIN #ShippingAuditResults AS R
        ON E.AuditModule = R.AuditModule

    GROUP BY
        E.AuditModule,
        E.ExpectedCheckCount

    HAVING COUNT(R.CheckId) <> E.ExpectedCheckCount
)
OR EXISTS
(
    SELECT 1

    FROM #ShippingAuditResults AS R

    LEFT JOIN #ExpectedShippingAuditModules AS E
        ON R.AuditModule = E.AuditModule

    WHERE E.AuditModule IS NULL
)
BEGIN

    THROW 54001,
          'Shipping audit execution is incomplete.',
          1;

END;

--------------------------------------------------
-- 02. DETAILED AUDIT RESULTS
--------------------------------------------------

SELECT

    AuditModule,
    CheckId,
    CheckCategory,
    CheckName,
    Severity,
    FailedRecordCount,
    AuditResult

FROM #ShippingAuditResults

ORDER BY

    CASE AuditResult

        WHEN 'FAIL' THEN 1
        WHEN 'REVIEW' THEN 2
        ELSE 3

    END,

    CASE Severity

        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        ELSE 4

    END,

    AuditModule,
    CheckId;

--------------------------------------------------
-- 03. MODULE PERFORMANCE SUMMARY
--------------------------------------------------

SELECT

    AuditModule,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE WHEN AuditResult = 'PASS'
            THEN 1 ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'FAIL'
            THEN 1 ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'REVIEW'
            THEN 1 ELSE 0
        END
    ) AS ReviewChecks,

    SUM
    (
        CASE

            WHEN AuditResult = 'FAIL'
                 AND Severity = 'CRITICAL'

                THEN 1

            ELSE 0

        END
    ) AS CriticalFailedChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings,

    CAST
    (
        SUM
        (
            CASE WHEN AuditResult = 'PASS'
                THEN 1 ELSE 0
            END
        ) * 100.0

        / NULLIF(COUNT(*), 0)

        AS DECIMAL(5, 2)

    ) AS AuditSuccessRate,

    CASE

        WHEN SUM
        (
            CASE

                WHEN AuditResult = 'FAIL'
                     AND Severity = 'CRITICAL'

                    THEN 1

                ELSE 0

            END
        ) > 0

            THEN 'CRITICAL_ISSUES_DETECTED'

        WHEN SUM
        (
            CASE WHEN AuditResult = 'FAIL'
                THEN 1 ELSE 0
            END
        ) > 0

            THEN 'ISSUES_DETECTED'

        WHEN SUM
        (
            CASE WHEN AuditResult = 'REVIEW'
                THEN 1 ELSE 0
            END
        ) > 0

            THEN 'REVIEW_REQUIRED'

        ELSE 'HEALTHY'

    END AS ModuleHealthStatus

FROM #ShippingAuditResults

GROUP BY AuditModule

ORDER BY AuditModule;

--------------------------------------------------
-- 04. CATEGORY SUMMARY
--------------------------------------------------

SELECT

    CheckCategory,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE WHEN AuditResult = 'PASS'
            THEN 1 ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'FAIL'
            THEN 1 ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'REVIEW'
            THEN 1 ELSE 0
        END
    ) AS ReviewChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings

FROM #ShippingAuditResults

GROUP BY CheckCategory

ORDER BY CheckCategory;

--------------------------------------------------
-- 05. SEVERITY SUMMARY
--------------------------------------------------

SELECT

    Severity,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE WHEN AuditResult = 'PASS'
            THEN 1 ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'FAIL'
            THEN 1 ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'REVIEW'
            THEN 1 ELSE 0
        END
    ) AS ReviewChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings

FROM #ShippingAuditResults

GROUP BY Severity

ORDER BY

    CASE Severity

        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        ELSE 4

    END;

--------------------------------------------------
-- 06. ISSUES REQUIRING ATTENTION
--------------------------------------------------

SELECT

    AuditModule,
    CheckId,
    CheckCategory,
    CheckName,
    Severity,
    FailedRecordCount,
    AuditResult,

    CASE

        WHEN AuditResult = 'FAIL'
             AND Severity = 'CRITICAL'

            THEN 'IMMEDIATE_ACTION_REQUIRED'

        WHEN AuditResult = 'FAIL'
             AND Severity = 'HIGH'

            THEN 'HIGH_PRIORITY_REVIEW'

        WHEN AuditResult = 'FAIL'

            THEN 'INVESTIGATE_DATA_INCONSISTENCY'

        WHEN AuditResult = 'REVIEW'

            THEN 'OPERATIONAL_REVIEW_REQUIRED'

    END AS RecommendedAction

FROM #ShippingAuditResults

WHERE AuditResult IN
(
    'FAIL',
    'REVIEW'
)

ORDER BY

    CASE AuditResult
        WHEN 'FAIL' THEN 1
        ELSE 2
    END,

    CASE Severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        ELSE 4
    END,

    AuditModule,
    CheckId;

--------------------------------------------------
-- 07. SHIPPING DATABASE STATISTICS
--------------------------------------------------

SELECT

    (
        SELECT COUNT_BIG(*)
        FROM dbo.ShippingCarriers

    ) AS TotalShippingCarriers,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.ShippingMethods

    ) AS TotalShippingMethods,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.Shipments

    ) AS TotalShipments,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.ShipmentItems

    ) AS TotalShipmentItems,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.ShipmentTrackingHistory

    ) AS TotalTrackingEvents,

    (
        SELECT COUNT(DISTINCT OrderId)
        FROM dbo.Shipments

    ) AS OrdersWithShipments,

    (
        SELECT COUNT(DISTINCT WarehouseId)
        FROM dbo.Shipments

    ) AS UsedWarehouses,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.Shipments
        WHERE ShippedAt IS NOT NULL

    ) AS DispatchedShipments,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.Shipments
        WHERE ShipmentStatus = 'DELIVERED'

    ) AS DeliveredShipments,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.Shipments
        WHERE ShipmentStatus = 'RETURNED'

    ) AS ReturnedShipments,

    (
        SELECT COUNT_BIG(*)
        FROM dbo.Shipments
        WHERE ShipmentStatus = 'CANCELLED'

    ) AS CancelledShipments;

--------------------------------------------------
-- 08. FINAL SHIPPING AUDIT SUMMARY
--------------------------------------------------

SELECT

    'CommerceDB' AS DatabaseName,

    'Shipping Management' AS ModuleName,

    COUNT(DISTINCT AuditModule)
        AS ExecutedAuditModules,

    (
        SELECT SUM(ExpectedCheckCount)
        FROM #ExpectedShippingAuditModules

    ) AS ExpectedChecks,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE WHEN AuditResult = 'PASS'
            THEN 1 ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'FAIL'
            THEN 1 ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE WHEN AuditResult = 'REVIEW'
            THEN 1 ELSE 0
        END
    ) AS ReviewChecks,

    SUM
    (
        CASE

            WHEN AuditResult = 'FAIL'
                 AND Severity = 'CRITICAL'

                THEN 1

            ELSE 0

        END
    ) AS CriticalFailedChecks,

    SUM
    (
        CASE

            WHEN AuditResult = 'FAIL'
                 AND Severity = 'HIGH'

                THEN 1

            ELSE 0

        END
    ) AS HighPriorityFailedChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings,

    CAST
    (
        SUM
        (
            CASE WHEN AuditResult = 'PASS'
                THEN 1 ELSE 0
            END
        ) * 100.0

        / NULLIF(COUNT(*), 0)

        AS DECIMAL(5, 2)

    ) AS AuditSuccessRate,

    CASE

        WHEN SUM
        (
            CASE

                WHEN AuditResult = 'FAIL'
                     AND Severity = 'CRITICAL'

                    THEN 1

                ELSE 0

            END
        ) > 0

            THEN 'CRITICAL_ISSUES_DETECTED'

        WHEN SUM
        (
            CASE WHEN AuditResult = 'FAIL'
                THEN 1 ELSE 0
            END
        ) > 0

            THEN 'ISSUES_DETECTED'

        WHEN SUM
        (
            CASE WHEN AuditResult = 'REVIEW'
                THEN 1 ELSE 0
            END
        ) > 0

            THEN 'REVIEW_REQUIRED'

        ELSE 'HEALTHY'

    END AS OverallAuditStatus,

    CASE

        WHEN SUM
        (
            CASE WHEN AuditResult <> 'PASS'
                THEN 1 ELSE 0
            END
        ) = 0

            THEN 'ALL_CONFIGURED_CHECKS_PASSED'

        ELSE 'FURTHER_INVESTIGATION_REQUIRED'

    END AS AuditConclusion,

    SYSUTCDATETIME() AS AuditGeneratedAt

FROM #ShippingAuditResults;

--------------------------------------------------
-- CLEANUP
--------------------------------------------------

DROP TABLE #ExpectedShippingAuditModules;
DROP TABLE #ShippingAuditResults;

GO