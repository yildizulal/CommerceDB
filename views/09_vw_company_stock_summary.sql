USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_CompanyStockSummary
AS

WITH ProductSummary AS
(
    SELECT

        COUNT_BIG(*) AS TotalProducts,

        COUNT_BIG
        (
            CASE WHEN IsActive = 1 THEN 1 END
        ) AS ActiveProducts,

        COUNT_BIG
        (
            CASE WHEN IsActive = 0 THEN 1 END
        ) AS InactiveProducts

    FROM dbo.Products
),

WarehouseSummary AS
(
    SELECT

        COUNT_BIG(*) AS TotalWarehouses,

        COUNT_BIG
        (
            CASE WHEN IsActive = 1 THEN 1 END
        ) AS ActiveWarehouses,

        COUNT_BIG
        (
            CASE WHEN IsActive = 0 THEN 1 END
        ) AS InactiveWarehouses

    FROM dbo.Warehouses
),

InventorySummary AS
(
    SELECT

        -- Inventory records

        COUNT_BIG(*) AS TotalInventoryRecords,

        COUNT(DISTINCT ProductId)
            AS ProductsWithInventory,

        COUNT(DISTINCT WarehouseId)
            AS WarehousesWithInventory,

        -- Physical stock

        COALESCE
        (
            SUM(CAST(StockQuantity AS BIGINT)), 0
        ) AS TotalPhysicalStock,

        COALESCE
        (
            SUM(CAST(ReservedQuantity AS BIGINT)), 0
        ) AS TotalReservedStock,

        COALESCE
        (
            SUM(CAST(AvailableQuantity AS BIGINT)), 0
        ) AS TotalAvailableStock,

        COALESCE
        (
            SUM(CAST(MaximumStockLevel AS BIGINT)), 0
        ) AS TotalMaximumStockCapacity,

        -- Stock health

        COUNT_BIG
        (
            CASE
                WHEN StockQuantity = 0
                    THEN 1
            END
        ) AS OutOfStockInventoryRecords,

        COUNT_BIG
        (
            CASE
                WHEN AvailableQuantity = 0
                    THEN 1
            END
        ) AS UnavailableInventoryRecords,

        COUNT_BIG
        (
            CASE
                WHEN RequiresReorder = 1
                    THEN 1
            END
        ) AS ReorderRequiredInventoryRecords,

        COUNT
        (
            DISTINCT CASE
                WHEN RequiresReorder = 1
                    THEN ProductId
            END
        ) AS UniqueProductsRequiringReorder,

        -- Physical inventory valuation

        COALESCE
        (
            SUM(TotalInventoryCost), 0
        ) AS PhysicalInventoryCost,

        COALESCE
        (
            SUM(ReservedInventoryCost), 0
        ) AS ReservedInventoryCost,

        COALESCE
        (
            SUM(AvailableInventoryCost), 0
        ) AS AvailableInventoryCost,

        -- Potential revenue

        COALESCE
        (
            SUM(PotentialSalesRevenue), 0
        ) AS PhysicalPotentialRevenue,

        COALESCE
        (
            SUM(AvailableSalesRevenue), 0
        ) AS AvailablePotentialRevenue,

        -- Potential gross profit

        COALESCE
        (
            SUM(PotentialGrossProfit), 0
        ) AS PhysicalPotentialGrossProfit,

        COALESCE
        (
            SUM(AvailableGrossProfit), 0
        ) AS AvailablePotentialGrossProfit,

        -- Procurement requirements

        COALESCE
        (
            SUM(CAST(SuggestedOrderQuantity AS BIGINT)), 0
        ) AS TotalSuggestedOrderQuantity,

        COALESCE
        (
            SUM(ReplenishmentCost), 0
        ) AS TotalReplenishmentCost

    FROM dbo.vw_InventoryValuation
),

TransitSummary AS
(
    SELECT

        COUNT_BIG(*) AS TotalTransitRecords,

        COUNT(DISTINCT TransferId)
            AS TransfersWithTransitStock,

        COUNT(DISTINCT ProductId)
            AS ProductsInTransit,

        COALESCE
        (
            SUM(CAST(InTransitQuantity AS BIGINT)), 0
        ) AS TotalTransitStock,

        COALESCE
        (
            SUM(TransitInventoryCost), 0
        ) AS TotalTransitInventoryCost,

        COALESCE
        (
            SUM(TransitPotentialRevenue), 0
        ) AS TotalTransitPotentialRevenue,

        COALESCE
        (
            SUM(TransitPotentialGrossProfit), 0
        ) AS TotalTransitPotentialGrossProfit

    FROM dbo.vw_TransitStock
),

TransferSummary AS
(
    SELECT

        COUNT_BIG(*) AS TotalTransfers,

        COUNT_BIG
        (
            CASE WHEN Status = 'PENDING' THEN 1 END
        ) AS PendingTransfers,

        COUNT_BIG
        (
            CASE WHEN Status = 'APPROVED' THEN 1 END
        ) AS ApprovedTransfers,

        COUNT_BIG
        (
            CASE WHEN Status = 'IN_TRANSIT' THEN 1 END
        ) AS InTransitTransfers,

        COUNT_BIG
        (
            CASE WHEN Status = 'COMPLETED' THEN 1 END
        ) AS CompletedTransfers,

        COUNT_BIG
        (
            CASE WHEN Status = 'CANCELLED' THEN 1 END
        ) AS CancelledTransfers,

        COUNT_BIG
        (
            CASE
                WHEN Status IN
                (
                    'PENDING',
                    'APPROVED',
                    'IN_TRANSIT'
                )
                    THEN 1
            END
        ) AS ActiveTransfers,

        COUNT_BIG
        (
            CASE
                WHEN IsInternationalTransfer = 1
                    THEN 1
            END
        ) AS InternationalTransfers,

        COALESCE
        (
            SUM(PendingShipmentQuantity), 0
        ) AS TotalPendingShipmentQuantity

    FROM dbo.vw_StockTransferSummary
),

MovementSummary AS
(
    SELECT

        COUNT_BIG(*) AS TotalInventoryMovements,

        COUNT(DISTINCT InventoryId)
            AS InventoriesWithMovement,

        COALESCE
        (
            SUM(CAST(StockChange AS BIGINT)), 0
        ) AS LedgerPhysicalStock,

        COALESCE
        (
            SUM(CAST(ReservedChange AS BIGINT)), 0
        ) AS LedgerReservedStock,

        COALESCE
        (
            SUM(CAST(AvailableChange AS BIGINT)), 0
        ) AS LedgerAvailableStock,

        MAX(CreatedAt)
            AS LastInventoryMovementAt

    FROM dbo.vw_InventoryMovementHistory
),

CompanySummary AS
(
    SELECT

        PS.*,
        WS.*,
        INS.*,
        TS.*,
        TRS.*,
        MS.*,

        -- Company total stock

        INS.TotalPhysicalStock +
        TS.TotalTransitStock
            AS CompanyTotalStock,

        -- Company inventory valuation

        CAST(INS.PhysicalInventoryCost AS DECIMAL(37, 2)) +
        CAST(TS.TotalTransitInventoryCost AS DECIMAL(37, 2))
            AS CompanyTotalInventoryCost,

        -- Company potential revenue

        CAST(INS.PhysicalPotentialRevenue AS DECIMAL(37, 2)) +
        CAST(TS.TotalTransitPotentialRevenue AS DECIMAL(37, 2))
            AS CompanyPotentialRevenue,

        -- Company potential gross profit

        CAST(INS.PhysicalPotentialGrossProfit AS DECIMAL(37, 2)) +
        CAST(TS.TotalTransitPotentialGrossProfit AS DECIMAL(37, 2))
            AS CompanyPotentialGrossProfit

    FROM ProductSummary AS PS

    CROSS JOIN WarehouseSummary AS WS

    CROSS JOIN InventorySummary AS INS

    CROSS JOIN TransitSummary AS TS

    CROSS JOIN TransferSummary AS TRS

    CROSS JOIN MovementSummary AS MS
)

SELECT

    CS.*,

    -- Stock utilization percentage

    CAST
    (
        CAST(TotalPhysicalStock AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalMaximumStockCapacity, 0)

        AS DECIMAL(19, 2)

    ) AS StockUtilizationPercentage,

    -- Reservation percentage

    CAST
    (
        CAST(TotalReservedStock AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalPhysicalStock, 0)

        AS DECIMAL(19, 2)

    ) AS ReservationPercentage,

    -- Availability percentage

    CAST
    (
        CAST(TotalAvailableStock AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalPhysicalStock, 0)

        AS DECIMAL(19, 2)

    ) AS AvailabilityPercentage,

    -- Transit stock percentage

    CAST
    (
        CAST(TotalTransitStock AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(CompanyTotalStock, 0)

        AS DECIMAL(19, 2)

    ) AS TransitStockPercentage,

    -- Gross profit margin

    CAST
    (
        CompanyPotentialGrossProfit * 100.0
        / NULLIF(CompanyPotentialRevenue, 0)

        AS DECIMAL(28, 2)

    ) AS CompanyGrossProfitMargin,

    -- Transfer completion rate

    CAST
    (
        CAST(CompletedTransfers AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalTransfers, 0)

        AS DECIMAL(19, 2)

    ) AS TransferCompletionRate,

    -- Transfer cancellation rate

    CAST
    (
        CAST(CancelledTransfers AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalTransfers, 0)

        AS DECIMAL(19, 2)

    ) AS TransferCancellationRate,

    -- Aggregate stock ledger integrity

    CASE

        WHEN TotalPhysicalStock = LedgerPhysicalStock

         AND TotalReservedStock = LedgerReservedStock

         AND TotalAvailableStock = LedgerAvailableStock

            THEN 'PASS'

        ELSE 'FAIL'

    END AS StockLedgerIntegrityStatus,

    -- Report generation timestamp

    SYSUTCDATETIME() AS ReportGeneratedAt

FROM CompanySummary AS CS;

GO