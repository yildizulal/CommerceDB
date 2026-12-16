USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_InventoryOverview
AS

SELECT

    -- Inventory information

    I.InventoryId,

    -- Product information

    P.ProductId,
    P.ProductName,
    P.IsActive AS IsProductActive,

    -- Warehouse information

    W.WarehouseId,
    W.WarehouseName,
    W.IsActive AS IsWarehouseActive,

    -- Stock quantities

    I.StockQuantity,
    I.ReservedQuantity,
    I.AvailableQuantity,

    -- Stock thresholds

    I.MinimumStockLevel,
    I.MaximumStockLevel,
    I.ReorderLevel,

    -- Dynamic stock status

    CASE

        WHEN I.StockQuantity = 0
            THEN 'OUT_OF_STOCK'

        WHEN I.AvailableQuantity = 0
            THEN 'FULLY_RESERVED'

        WHEN I.AvailableQuantity <= I.MinimumStockLevel
            THEN 'CRITICAL_STOCK'

        WHEN I.AvailableQuantity <= I.ReorderLevel
            THEN 'LOW_STOCK'

        WHEN I.StockQuantity > I.MaximumStockLevel
            THEN 'OVERSTOCK'

        ELSE 'IN_STOCK'

    END AS StockStatus,

    -- Reorder requirement

    CAST
    (
        CASE

            WHEN P.IsActive = 1
             AND W.IsActive = 1
             AND I.AvailableQuantity <= I.ReorderLevel
                THEN 1

            ELSE 0

        END AS BIT

    ) AS RequiresReorder,

    -- Stock utilization percentage

    CAST
    (
        CAST(I.StockQuantity AS DECIMAL(19, 4))
        * 100.0
        / NULLIF(I.MaximumStockLevel, 0)

        AS DECIMAL(19, 2)

    ) AS StockUtilizationPercentage,

    -- Reservation percentage

    CAST
    (
        COALESCE
        (
            CAST(I.ReservedQuantity AS DECIMAL(19, 4))
            * 100.0
            / NULLIF(I.StockQuantity, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS ReservationPercentage,

    -- Audit information

    I.CreatedAt,
    I.UpdatedAt

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId;

GO