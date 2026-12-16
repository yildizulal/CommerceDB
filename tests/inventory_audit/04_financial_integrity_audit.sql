USE CommerceDB;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS #FinancialAuditResults;

CREATE TABLE #FinancialAuditResults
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
-- AUDIT 01: Product Price Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-001',
    'Product Price Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Product cost and sale prices must be valid and non-negative.'

FROM dbo.Products

WHERE CostPrice IS NULL

   OR SalePrice IS NULL

   OR CostPrice < 0

   OR SalePrice < 0;

GO

--------------------------------------------------
-- AUDIT 02: Discount Price Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-002',
    'Discount Price Integrity',
    'HIGH',

    COUNT_BIG(*),

    'Discount prices must be non-negative and must not exceed regular sale prices.'

FROM dbo.Products

WHERE DiscountPrice IS NOT NULL

AND
(
    DiscountPrice < 0

    OR DiscountPrice > SalePrice
);

GO

--------------------------------------------------
-- AUDIT 03: Below-Cost Pricing
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-003',
    'Below-Cost Pricing',
    'WARNING',

    COUNT_BIG(*),

    'Active products priced below their cost require financial review.'

FROM dbo.Products

WHERE IsActive = 1

  AND COALESCE(DiscountPrice, SalePrice) < CostPrice;

GO

SELECT

    ProductId,
    ProductName,
    SKU,

    CostPrice,
    SalePrice,
    DiscountPrice,

    COALESCE(DiscountPrice, SalePrice)
        AS EffectiveSalePrice,

    COALESCE(DiscountPrice, SalePrice) - CostPrice
        AS UnitGrossProfit

FROM dbo.Products

WHERE IsActive = 1

  AND COALESCE(DiscountPrice, SalePrice) < CostPrice;

GO

--------------------------------------------------
-- INDEPENDENT INVENTORY VALUATION
--------------------------------------------------

DROP TABLE IF EXISTS #ExpectedInventoryValuation;

SELECT

    I.InventoryId,
    I.ProductId,
    I.WarehouseId,

    P.ProductName,
    P.SKU,

    I.StockQuantity,
    I.ReservedQuantity,
    I.AvailableQuantity,

    P.CostPrice,
    P.SalePrice,
    P.DiscountPrice,

    COALESCE(P.DiscountPrice, P.SalePrice)
        AS EffectiveSalePrice,

    CAST
    (
        I.StockQuantity * P.CostPrice

        AS DECIMAL(28, 2)

    ) AS ExpectedInventoryCost,

    CAST
    (
        I.ReservedQuantity * P.CostPrice

        AS DECIMAL(28, 2)

    ) AS ExpectedReservedCost,

    CAST
    (
        I.AvailableQuantity * P.CostPrice

        AS DECIMAL(28, 2)

    ) AS ExpectedAvailableCost,

    CAST
    (
        I.StockQuantity *
        COALESCE(P.DiscountPrice, P.SalePrice)

        AS DECIMAL(28, 2)

    ) AS ExpectedPotentialRevenue,

    CAST
    (
        I.AvailableQuantity *
        COALESCE(P.DiscountPrice, P.SalePrice)

        AS DECIMAL(28, 2)

    ) AS ExpectedAvailableRevenue,

    CAST
    (
        I.StockQuantity *
        (
            COALESCE(P.DiscountPrice, P.SalePrice)
            - P.CostPrice
        )

        AS DECIMAL(28, 2)

    ) AS ExpectedGrossProfit,

    CAST
    (
        I.AvailableQuantity *
        (
            COALESCE(P.DiscountPrice, P.SalePrice)
            - P.CostPrice
        )

        AS DECIMAL(28, 2)

    ) AS ExpectedAvailableGrossProfit

INTO #ExpectedInventoryValuation

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId;

GO

SELECT *

FROM #ExpectedInventoryValuation

ORDER BY InventoryId;

GO

--------------------------------------------------
-- INVENTORY VALUATION RECONCILIATION
--------------------------------------------------

DROP TABLE IF EXISTS #FinancialReconciliation;

SELECT

    E.InventoryId,
    E.ProductId,
    E.WarehouseId,

    E.ProductName,
    E.SKU,

    E.ExpectedInventoryCost,

    V.TotalInventoryCost
        AS ReportedInventoryCost,

    E.ExpectedReservedCost,

    V.ReservedInventoryCost
        AS ReportedReservedCost,

    E.ExpectedAvailableCost,

    V.AvailableInventoryCost
        AS ReportedAvailableCost,

    E.ExpectedPotentialRevenue,

    V.PotentialSalesRevenue
        AS ReportedPotentialRevenue,

    E.ExpectedAvailableRevenue,

    V.AvailableSalesRevenue
        AS ReportedAvailableRevenue,

    E.ExpectedGrossProfit,

    V.PotentialGrossProfit
        AS ReportedGrossProfit,

    E.ExpectedAvailableGrossProfit,

    V.AvailableGrossProfit
        AS ReportedAvailableGrossProfit,

    CASE

        WHEN V.ProductId IS NULL THEN 0

        ELSE 1

    END AS ViewRecordExists

INTO #FinancialReconciliation

FROM #ExpectedInventoryValuation AS E

LEFT JOIN dbo.vw_InventoryValuation AS V

    ON E.ProductId = V.ProductId

   AND E.WarehouseId = V.WarehouseId;

GO

--------------------------------------------------
-- AUDIT 04: Inventory Valuation Coverage
--------------------------------------------------

;WITH CoverageViolations AS
(
    SELECT

        ProductId,
        WarehouseId

    FROM #FinancialReconciliation

    WHERE ViewRecordExists = 0

    UNION ALL

    SELECT

        V.ProductId,
        V.WarehouseId

    FROM dbo.vw_InventoryValuation AS V

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM #ExpectedInventoryValuation AS E

        WHERE E.ProductId = V.ProductId

          AND E.WarehouseId = V.WarehouseId
    )

    UNION ALL

    SELECT

        ProductId,
        WarehouseId

    FROM dbo.vw_InventoryValuation

    GROUP BY ProductId, WarehouseId

    HAVING COUNT_BIG(*) > 1
)

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-004',
    'Inventory Valuation Coverage',
    'CRITICAL',

    COUNT_BIG(*),

    'Inventory valuation must contain exactly one record for each inventory position.'

FROM CoverageViolations;

GO

--------------------------------------------------
-- AUDIT 05: Inventory Cost Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-005',
    'Inventory Cost Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Reported inventory cost must equal physical stock multiplied by product cost.'

FROM #FinancialReconciliation

WHERE ReportedInventoryCost IS NULL

   OR ExpectedInventoryCost <>
      ReportedInventoryCost;

GO

--------------------------------------------------
-- AUDIT 06: Reserved Inventory Cost Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-006',
    'Reserved Inventory Cost Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Reserved inventory cost must equal reserved stock multiplied by product cost.'

FROM #FinancialReconciliation

WHERE ReportedReservedCost IS NULL

   OR ExpectedReservedCost <>
      ReportedReservedCost;

GO

--------------------------------------------------
-- AUDIT 07: Available Inventory Cost Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-007',
    'Available Inventory Cost Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Available inventory cost must equal available stock multiplied by product cost.'

FROM #FinancialReconciliation

WHERE ReportedAvailableCost IS NULL

   OR ExpectedAvailableCost <>
      ReportedAvailableCost;

GO

--------------------------------------------------
-- AUDIT 08: Inventory Cost Reconciliation
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-008',
    'Inventory Cost Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Total inventory cost must equal reserved cost plus available cost.'

FROM dbo.vw_InventoryValuation

WHERE TotalInventoryCost IS NULL

   OR ReservedInventoryCost IS NULL

   OR AvailableInventoryCost IS NULL

   OR TotalInventoryCost <>
      ReservedInventoryCost + AvailableInventoryCost;

GO

--------------------------------------------------
-- AUDIT 09: Potential Revenue Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-009',
    'Potential Revenue Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Potential and available revenue must match inventory quantities and effective sale prices.'

FROM #FinancialReconciliation

WHERE ReportedPotentialRevenue IS NULL

   OR ReportedAvailableRevenue IS NULL

   OR ExpectedPotentialRevenue <>
      ReportedPotentialRevenue

   OR ExpectedAvailableRevenue <>
      ReportedAvailableRevenue;

GO

--------------------------------------------------
-- AUDIT 10: Potential Gross Profit Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-010',
    'Potential Gross Profit Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Potential gross profit must match independently calculated revenue minus inventory cost.'

FROM #FinancialReconciliation

WHERE ReportedGrossProfit IS NULL

   OR ReportedAvailableGrossProfit IS NULL

   OR ExpectedGrossProfit <>
      ReportedGrossProfit

   OR ExpectedAvailableGrossProfit <>
      ReportedAvailableGrossProfit

   OR ReportedGrossProfit <>
      ReportedPotentialRevenue - ReportedInventoryCost

   OR ReportedAvailableGrossProfit <>
      ReportedAvailableRevenue - ReportedAvailableCost;

GO

--------------------------------------------------
-- FINANCIAL RECONCILIATION DETAIL REPORT
--------------------------------------------------

SELECT

    InventoryId,
    ProductName,
    SKU,
    WarehouseId,

    ExpectedInventoryCost,
    ReportedInventoryCost,

    ExpectedPotentialRevenue,
    ReportedPotentialRevenue,

    ExpectedGrossProfit,
    ReportedGrossProfit,

    CASE

        WHEN ViewRecordExists = 1

         AND ExpectedInventoryCost =
             ReportedInventoryCost

         AND ExpectedReservedCost =
             ReportedReservedCost

         AND ExpectedAvailableCost =
             ReportedAvailableCost

         AND ExpectedPotentialRevenue =
             ReportedPotentialRevenue

         AND ExpectedAvailableRevenue =
             ReportedAvailableRevenue

         AND ExpectedGrossProfit =
             ReportedGrossProfit

         AND ExpectedAvailableGrossProfit =
             ReportedAvailableGrossProfit

            THEN 'PASS'

        ELSE 'FAIL'

    END AS FinancialReconciliationStatus

FROM #FinancialReconciliation

ORDER BY InventoryId;

GO

--------------------------------------------------
-- AUDIT 11: Replenishment Cost Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-011',
    'Replenishment Cost Integrity',
    'HIGH',

    COUNT_BIG(*),

    'Replenishment cost must match suggested order quantity multiplied by product cost.'

FROM dbo.vw_InventoryValuation AS V

INNER JOIN dbo.Products AS P
    ON V.ProductId = P.ProductId

WHERE V.SuggestedOrderQuantity IS NULL

   OR V.ReplenishmentCost IS NULL

   OR V.SuggestedOrderQuantity < 0

   OR V.ReplenishmentCost < 0

   OR V.ReplenishmentCost <>

      CAST
      (
          V.SuggestedOrderQuantity * P.CostPrice

          AS DECIMAL(28, 2)
      );

GO

SELECT

    COUNT_BIG
    (
        CASE
            WHEN RequiresReorder = 1 THEN 1
        END
    ) AS ReorderRequiredRecords,

    SUM(CAST(SuggestedOrderQuantity AS BIGINT))
        AS TotalSuggestedOrderQuantity,

    SUM(ReplenishmentCost)
        AS TotalReplenishmentCost

FROM dbo.vw_InventoryValuation;

GO

--------------------------------------------------
-- INDEPENDENT TRANSIT VALUATION
--------------------------------------------------

DROP TABLE IF EXISTS #ExpectedTransitValuation;

SELECT

    COALESCE
    (
        SUM
        (
            CAST(STI.ShippedQuantity AS BIGINT)
            - STI.ReceivedQuantity
        ),
        0

    ) AS ExpectedTransitQuantity,

    COALESCE
    (
        SUM
        (
            CAST
            (
                (
                    CAST(STI.ShippedQuantity AS BIGINT)
                    - STI.ReceivedQuantity
                ) * P.CostPrice

                AS DECIMAL(28, 2)
            )
        ),
        0

    ) AS ExpectedTransitCost,

    COALESCE
    (
        SUM
        (
            CAST
            (
                (
                    CAST(STI.ShippedQuantity AS BIGINT)
                    - STI.ReceivedQuantity
                ) *
                COALESCE(P.DiscountPrice, P.SalePrice)

                AS DECIMAL(28, 2)
            )
        ),
        0

    ) AS ExpectedTransitRevenue

INTO #ExpectedTransitValuation

FROM dbo.StockTransferItems AS STI

INNER JOIN dbo.StockTransfers AS ST
    ON STI.TransferId = ST.TransferId

INNER JOIN dbo.Products AS P
    ON STI.ProductId = P.ProductId

WHERE ST.Status = 'IN_TRANSIT'

  AND STI.ShippedQuantity > STI.ReceivedQuantity;

GO

--------------------------------------------------
-- AUDIT 12: Transit Inventory Valuation
--------------------------------------------------

;WITH ReportedTransit AS
(
    SELECT

        COALESCE
        (
            SUM(CAST(InTransitQuantity AS BIGINT)),
            0
        ) AS ReportedTransitQuantity,

        COALESCE(SUM(TransitInventoryCost), 0)
            AS ReportedTransitCost,

        COALESCE(SUM(TransitPotentialRevenue), 0)
            AS ReportedTransitRevenue,

        COALESCE(SUM(TransitPotentialGrossProfit), 0)
            AS ReportedTransitGrossProfit

    FROM dbo.vw_TransitStock
)

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-012',
    'Transit Inventory Valuation',
    'CRITICAL',

    CASE

        WHEN E.ExpectedTransitQuantity =
             R.ReportedTransitQuantity

         AND E.ExpectedTransitCost =
             R.ReportedTransitCost

         AND E.ExpectedTransitRevenue =
             R.ReportedTransitRevenue

         AND E.ExpectedTransitRevenue -
             E.ExpectedTransitCost =
             R.ReportedTransitGrossProfit

            THEN 0

        ELSE 1

    END,

    'Transit stock financial values must match independent transfer calculations.'

FROM #ExpectedTransitValuation AS E

CROSS JOIN ReportedTransit AS R;

GO

SELECT *
FROM #ExpectedTransitValuation;

GO

--------------------------------------------------
-- AUDIT 13: Company Financial Reconciliation
--------------------------------------------------

;WITH ExpectedCompanyFinancials AS
(
    SELECT

        COALESCE(SUM(ExpectedInventoryCost), 0)
            AS ExpectedPhysicalCost,

        COALESCE(SUM(ExpectedPotentialRevenue), 0)
            AS ExpectedPhysicalRevenue,

        COALESCE(SUM(ExpectedGrossProfit), 0)
            AS ExpectedPhysicalGrossProfit

    FROM #ExpectedInventoryValuation
),

ReportedCompanyFinancials AS
(
    SELECT

        COALESCE(SUM(TotalInventoryCost), 0)
            AS ReportedPhysicalCost,

        COALESCE(SUM(PotentialSalesRevenue), 0)
            AS ReportedPhysicalRevenue,

        COALESCE(SUM(PotentialGrossProfit), 0)
            AS ReportedPhysicalGrossProfit

    FROM dbo.vw_InventoryValuation
)

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-013',
    'Company Financial Reconciliation',
    'CRITICAL',

    CASE

        WHEN E.ExpectedPhysicalCost =
             R.ReportedPhysicalCost

         AND E.ExpectedPhysicalRevenue =
             R.ReportedPhysicalRevenue

         AND E.ExpectedPhysicalGrossProfit =
             R.ReportedPhysicalGrossProfit

         AND E.ExpectedPhysicalRevenue -
             E.ExpectedPhysicalCost =
             E.ExpectedPhysicalGrossProfit

            THEN 0

        ELSE 1

    END,

    'Company inventory financial totals must reconcile with independent calculations.'

FROM ExpectedCompanyFinancials AS E

CROSS JOIN ReportedCompanyFinancials AS R;

GO

--------------------------------------------------
-- COMPANY FINANCIAL SUMMARY
--------------------------------------------------

;WITH PhysicalFinancials AS
(
    SELECT

        COALESCE(SUM(ExpectedInventoryCost), 0)
            AS PhysicalInventoryCost,

        COALESCE(SUM(ExpectedPotentialRevenue), 0)
            AS PhysicalPotentialRevenue,

        COALESCE(SUM(ExpectedGrossProfit), 0)
            AS PhysicalPotentialGrossProfit

    FROM #ExpectedInventoryValuation
),

CompanyFinancials AS
(
    SELECT

        P.PhysicalInventoryCost,

        T.ExpectedTransitCost
            AS TransitInventoryCost,

        P.PhysicalInventoryCost +
        T.ExpectedTransitCost

            AS CompanyInventoryCost,

        P.PhysicalPotentialRevenue +
        T.ExpectedTransitRevenue

            AS CompanyPotentialRevenue,

        P.PhysicalPotentialGrossProfit +

        T.ExpectedTransitRevenue -
        T.ExpectedTransitCost

            AS CompanyPotentialGrossProfit

    FROM PhysicalFinancials AS P

    CROSS JOIN #ExpectedTransitValuation AS T
)

SELECT

    CF.*,

    CAST
    (
        CompanyPotentialGrossProfit * 100.0

        / NULLIF(CompanyPotentialRevenue, 0)

        AS DECIMAL(19, 2)

    ) AS CompanyGrossProfitMargin,

    CAST
    (
        CompanyPotentialGrossProfit * 100.0

        / NULLIF(CompanyInventoryCost, 0)

        AS DECIMAL(19, 2)

    ) AS PotentialReturnOnInventoryCapital

FROM CompanyFinancials AS CF;

GO

--------------------------------------------------
-- AUDIT 14: Movement Financial Integrity
--------------------------------------------------

INSERT INTO #FinancialAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'FIN-014',
    'Movement Financial Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Movement financial values must match movement quantities and current product cost.'

FROM dbo.vw_InventoryMovementHistory AS V

INNER JOIN dbo.InventoryMovements AS IM
    ON V.MovementId = IM.MovementId

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

WHERE V.CurrentUnitCost IS NULL

   OR V.CurrentMovementValue IS NULL

   OR V.CurrentStockValueChange IS NULL

   OR V.CurrentReservedValueChange IS NULL

   OR V.CurrentUnitCost <> P.CostPrice

   OR V.CurrentMovementValue <>

      CAST
      (
          IM.Quantity * P.CostPrice

          AS DECIMAL(28, 2)
      )

   OR V.CurrentStockValueChange <>

      CAST
      (
          (
              CAST(IM.NewStock AS BIGINT)
              - IM.PreviousStock
          ) * P.CostPrice

          AS DECIMAL(28, 2)
      )

   OR V.CurrentReservedValueChange <>

      CAST
      (
          (
              CAST(IM.NewReserved AS BIGINT)
              - IM.PreviousReserved
          ) * P.CostPrice

          AS DECIMAL(28, 2)
      );

GO

SELECT

    MovementType,

    COUNT_BIG(*) AS TotalMovements,

    SUM(CurrentMovementValue)
        AS TotalMovementValue,

    SUM(CurrentStockValueChange)
        AS NetStockValueChange,

    SUM(CurrentReservedValueChange)
        AS NetReservedValueChange

FROM dbo.vw_InventoryMovementHistory

GROUP BY MovementType

ORDER BY TotalMovements DESC, MovementType;

GO

--------------------------------------------------
-- CENTRALIZED FINANCIAL AUDIT REPORT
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

FROM #FinancialAuditResults

ORDER BY AuditId;

GO

--------------------------------------------------
-- FINANCIAL AUDIT EXECUTIVE SUMMARY
--------------------------------------------------

;WITH AuditSummary AS
(
    SELECT

        COUNT(*) AS TotalAudits,

        COUNT
        (
            CASE
                WHEN ViolationCount = 0 THEN 1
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

    FROM #FinancialAuditResults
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

        WHEN TotalAudits <> 14
            THEN 'INCOMPLETE_AUDIT'

        WHEN CriticalFailures > 0
            THEN 'CRITICAL'

        WHEN FailedAudits > 0
            THEN 'UNHEALTHY'

        WHEN WarningAudits > 0
            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS FinancialSystemStatus

FROM AuditSummary;

GO

--------------------------------------------------
-- SYNTHETIC FINANCIAL BOUNDARY TESTS
--------------------------------------------------

;WITH TestCases AS
(
    SELECT *

    FROM
    (
        VALUES

        (1, 100,  0, 80.00, 100.00, NULL,
            8000.00, 10000.00, 2000.00),

        (2, 100, 20, 80.00, 100.00, 90.00,
            8000.00, 9000.00, 1000.00),

        (3, 100,  0, 80.00, 100.00, 70.00,
            8000.00, 7000.00, -1000.00),

        (4, 100,  0, 80.00, 100.00, 80.00,
            8000.00, 8000.00, 0.00),

        (5,   0,  0, 80.00, 100.00, NULL,
            0.00, 0.00, 0.00),

        (6, 100, 100, 80.00, 100.00, NULL,
            8000.00, 10000.00, 2000.00),

        (7, 100,  0, 0.00, 100.00, NULL,
            0.00, 10000.00, 10000.00),

        (8, 100,  0, 80.00, 100.00, 0.00,
            8000.00, 0.00, -8000.00),

        (9,   3,  1, 19.99, 29.99, NULL,
            59.97, 89.97, 30.00)

    ) AS T
    (
        TestId,
        StockQuantity,
        ReservedQuantity,
        CostPrice,
        SalePrice,
        DiscountPrice,
        ExpectedCost,
        ExpectedRevenue,
        ExpectedGrossProfit
    )
),

FinancialCalculations AS
(
    SELECT

        TC.*,

        StockQuantity - ReservedQuantity
            AS AvailableQuantity,

        StockQuantity * CostPrice
            AS CalculatedCost,

        ReservedQuantity * CostPrice
            AS CalculatedReservedCost,

        (StockQuantity - ReservedQuantity)
        * CostPrice

            AS CalculatedAvailableCost,

        StockQuantity *
        COALESCE(DiscountPrice, SalePrice)

            AS CalculatedRevenue,

        StockQuantity *
        (
            COALESCE(DiscountPrice, SalePrice)
            - CostPrice
        )

            AS CalculatedGrossProfit

    FROM TestCases AS TC
)

SELECT

    TestId,

    StockQuantity,
    ReservedQuantity,
    AvailableQuantity,

    ExpectedCost,
    CalculatedCost,

    ExpectedRevenue,
    CalculatedRevenue,

    ExpectedGrossProfit,
    CalculatedGrossProfit,

    CASE

        WHEN ExpectedCost = CalculatedCost

         AND ExpectedRevenue = CalculatedRevenue

         AND ExpectedGrossProfit =
             CalculatedGrossProfit

         AND CalculatedCost =

             CalculatedReservedCost +
             CalculatedAvailableCost

            THEN 'PASS'

        ELSE 'FAIL'

    END AS TestResult

FROM FinancialCalculations

ORDER BY TestId;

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

        'FINANCIAL',

        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt

    FROM #FinancialAuditResults;

END;

GO