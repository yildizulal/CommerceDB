USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_LowStockProducts
AS

WITH LowStockCalculation AS
(
    SELECT

        -- Inventory information

        IO.InventoryId,

        -- Product information

        IO.ProductId,
        IO.ProductName,

        -- Warehouse information

        IO.WarehouseId,
        IO.WarehouseName,

        -- Current stock quantities

        IO.StockQuantity,
        IO.ReservedQuantity,
        IO.AvailableQuantity,

        -- Stock thresholds

        IO.MinimumStockLevel,
        IO.MaximumStockLevel,
        IO.ReorderLevel,

        -- Current stock status

        IO.StockStatus,
        IO.RequiresReorder,

        -- Minimum stock deficit

        CASE

            WHEN IO.AvailableQuantity <
                 IO.MinimumStockLevel

                THEN IO.MinimumStockLevel -
                     IO.AvailableQuantity

            ELSE 0

        END AS MinimumStockDeficit,

        -- Reorder stock deficit

        CASE

            WHEN IO.AvailableQuantity <
                 IO.ReorderLevel

                THEN IO.ReorderLevel -
                     IO.AvailableQuantity

            ELSE 0

        END AS ReorderStockDeficit,

        -- Maximum physical stock deficit

        CASE

            WHEN IO.StockQuantity <
                 IO.MaximumStockLevel

                THEN IO.MaximumStockLevel -
                     IO.StockQuantity

            ELSE 0

        END AS MaximumStockDeficit,

        -- Replenishment priority

        CASE

            WHEN IO.StockStatus IN
            (
                'OUT_OF_STOCK',
                'FULLY_RESERVED'
            )
                THEN 'URGENT'

            WHEN IO.StockStatus = 'CRITICAL_STOCK'
                THEN 'HIGH'

            ELSE 'MEDIUM'

        END AS PriorityLevel,

        -- Numeric priority for sorting

        CASE

            WHEN IO.StockStatus IN
            (
                'OUT_OF_STOCK',
                'FULLY_RESERVED'
            )
                THEN 1

            WHEN IO.StockStatus = 'CRITICAL_STOCK'
                THEN 2

            ELSE 3

        END AS PriorityRank,

        -- Stock percentages

        IO.StockUtilizationPercentage,
        IO.ReservationPercentage,

        IO.UpdatedAt

    FROM dbo.vw_InventoryOverview AS IO

    WHERE IO.IsProductActive = 1
      AND IO.IsWarehouseActive = 1
      AND IO.RequiresReorder = 1
)

SELECT

    InventoryId,

    ProductId,
    ProductName,

    WarehouseId,
    WarehouseName,

    StockQuantity,
    ReservedQuantity,
    AvailableQuantity,

    MinimumStockLevel,
    MaximumStockLevel,
    ReorderLevel,

    StockStatus,
    RequiresReorder,

    MinimumStockDeficit,
    ReorderStockDeficit,
    MaximumStockDeficit,

    -- Suggested replenishment quantity

    MaximumStockDeficit AS SuggestedOrderQuantity,

    -- Stock coverage percentage

    CAST
    (
        CAST(AvailableQuantity AS DECIMAL(19, 4))
        * 100.0
        / NULLIF(ReorderLevel, 0)

        AS DECIMAL(19, 2)

    ) AS ReorderCoveragePercentage,

    -- Replenishment priority

    PriorityLevel,
    PriorityRank,

    -- Recommended action

    CASE

        WHEN Suggested.MaximumOrderQuantity = 0
            THEN 'REVIEW_RESERVATIONS'

        WHEN PriorityRank = 1
            THEN 'IMMEDIATE_REPLENISHMENT'

        WHEN PriorityRank = 2
            THEN 'PRIORITY_REPLENISHMENT'

        ELSE 'STANDARD_REPLENISHMENT'

    END AS RecommendedAction,

    StockUtilizationPercentage,
    ReservationPercentage,

    UpdatedAt

FROM LowStockCalculation

CROSS APPLY
(
    SELECT MaximumStockDeficit AS MaximumOrderQuantity
) AS Suggested;

GO