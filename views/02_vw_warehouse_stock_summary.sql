USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_WarehouseStockSummary
AS

WITH WarehouseAggregation AS
(
    SELECT

        -- Warehouse information

        W.WarehouseId,
        W.WarehouseName,
        W.IsActive AS IsWarehouseActive,

        -- Product variety

        COUNT(IO.InventoryId)
            AS TotalProductCount,

        COUNT
        (
            CASE
                WHEN IO.IsProductActive = 1
                    THEN 1
            END
        ) AS ActiveProductCount,

        COUNT
        (
            CASE
                WHEN IO.IsProductActive = 0
                    THEN 1
            END
        ) AS InactiveProductCount,

        -- Stock quantities

        COALESCE
        (
            SUM(CAST(IO.StockQuantity AS BIGINT)),
            0
        ) AS TotalStock,

        COALESCE
        (
            SUM(CAST(IO.ReservedQuantity AS BIGINT)),
            0
        ) AS TotalReserved,

        COALESCE
        (
            SUM(CAST(IO.AvailableQuantity AS BIGINT)),
            0
        ) AS TotalAvailable,

        -- Stock thresholds

        COALESCE
        (
            SUM(CAST(IO.MinimumStockLevel AS BIGINT)),
            0
        ) AS TotalMinimumStockLevel,

        COALESCE
        (
            SUM(CAST(IO.MaximumStockLevel AS BIGINT)),
            0
        ) AS TotalMaximumStockLevel,

        COALESCE
        (
            SUM(CAST(IO.ReorderLevel AS BIGINT)),
            0
        ) AS TotalReorderLevel,

        -- Stock status distribution

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'OUT_OF_STOCK'
                    THEN 1
            END
        ) AS OutOfStockProductCount,

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'FULLY_RESERVED'
                    THEN 1
            END
        ) AS FullyReservedProductCount,

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'CRITICAL_STOCK'
                    THEN 1
            END
        ) AS CriticalStockProductCount,

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'LOW_STOCK'
                    THEN 1
            END
        ) AS LowStockProductCount,

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'OVERSTOCK'
                    THEN 1
            END
        ) AS OverstockProductCount,

        COUNT
        (
            CASE
                WHEN IO.StockStatus = 'IN_STOCK'
                    THEN 1
            END
        ) AS InStockProductCount,

        -- Reorder requirements

        COUNT
        (
            CASE
                WHEN IO.RequiresReorder = 1
                    THEN 1
            END
        ) AS ReorderRequiredProductCount

    FROM dbo.Warehouses AS W

    LEFT JOIN dbo.vw_InventoryOverview AS IO
        ON W.WarehouseId = IO.WarehouseId

    GROUP BY
        W.WarehouseId,
        W.WarehouseName,
        W.IsActive
)

SELECT

    -- Warehouse information

    WarehouseId,
    WarehouseName,
    IsWarehouseActive,

    -- Product variety

    TotalProductCount,
    ActiveProductCount,
    InactiveProductCount,

    -- Stock quantities

    TotalStock,
    TotalReserved,
    TotalAvailable,

    -- Stock thresholds

    TotalMinimumStockLevel,
    TotalMaximumStockLevel,
    TotalReorderLevel,

    -- Stock status distribution

    OutOfStockProductCount,
    FullyReservedProductCount,
    CriticalStockProductCount,
    LowStockProductCount,
    OverstockProductCount,
    InStockProductCount,
    ReorderRequiredProductCount,

    -- Stock utilization percentage

    CAST
    (
        CAST(TotalStock AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(TotalMaximumStockLevel, 0)

        AS DECIMAL(19, 2)

    ) AS StockUtilizationPercentage,

    -- Reservation percentage

    CAST
    (
        COALESCE
        (
            CAST(TotalReserved AS DECIMAL(28, 4))
            * 100.0
            / NULLIF(TotalStock, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS ReservationPercentage,

    -- Reorder requirement percentage

    CAST
    (
        COALESCE
        (
            CAST(ReorderRequiredProductCount AS DECIMAL(19, 4))
            * 100.0
            / NULLIF(ActiveProductCount, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS ReorderRequiredPercentage,

    -- Warehouse operational status

    CASE

        WHEN IsWarehouseActive = 0
            THEN 'INACTIVE'

        WHEN TotalProductCount = 0
            THEN 'EMPTY'

        WHEN TotalStock = 0
            THEN 'OUT_OF_STOCK'

        WHEN TotalAvailable = 0
            THEN 'FULLY_RESERVED'

        WHEN ReorderRequiredProductCount > 0
            THEN 'REPLENISHMENT_REQUIRED'

        ELSE 'OPERATIONAL'

    END AS WarehouseStatus

FROM WarehouseAggregation;

GO