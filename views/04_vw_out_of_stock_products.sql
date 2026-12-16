USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_OutOfStockProducts
AS

WITH UnavailableProducts AS
(
    SELECT
        IO.InventoryId,

        IO.ProductId,
        IO.ProductName,

        IO.WarehouseId,
        IO.WarehouseName,

        IO.StockQuantity,
        IO.ReservedQuantity,
        IO.AvailableQuantity,

        IO.MinimumStockLevel,
        IO.MaximumStockLevel,
        IO.ReorderLevel,

        IO.StockStatus,

        -- Maximum physical replenishment requirement

        CASE

            WHEN IO.MaximumStockLevel > IO.StockQuantity

                THEN IO.MaximumStockLevel -
                     IO.StockQuantity

            ELSE 0

        END AS ReplenishmentQuantity,

        IO.UpdatedAt

    FROM dbo.vw_InventoryOverview AS IO

    WHERE IO.IsProductActive = 1
      AND IO.IsWarehouseActive = 1
      AND IO.AvailableQuantity = 0
),

AlternativeWarehouseStock AS
(
    SELECT
        IO.ProductId,
        IO.WarehouseId,
        IO.WarehouseName,
        IO.AvailableQuantity,
        IO.ReorderLevel,

        -- Protect the source warehouse reorder level

        CASE

            WHEN IO.AvailableQuantity > IO.ReorderLevel

                THEN IO.AvailableQuantity -
                     IO.ReorderLevel

            ELSE 0

        END AS TransferableQuantity

    FROM dbo.vw_InventoryOverview AS IO

    WHERE IO.IsProductActive = 1
      AND IO.IsWarehouseActive = 1
      AND IO.AvailableQuantity > 0
)

SELECT

    -- Inventory information

    UP.InventoryId,

    -- Product information

    UP.ProductId,
    UP.ProductName,

    -- Warehouse information

    UP.WarehouseId,
    UP.WarehouseName,

    -- Current stock quantities

    UP.StockQuantity,
    UP.ReservedQuantity,
    UP.AvailableQuantity,

    -- Stock thresholds

    UP.MinimumStockLevel,
    UP.MaximumStockLevel,
    UP.ReorderLevel,

    UP.StockStatus,

    -- Replenishment requirement

    UP.ReplenishmentQuantity,

    -- Alternative warehouse information

    AlternativeStock.AlternativeWarehouseCount,

    COALESCE
    (
        AlternativeStock.AlternativeAvailableStock,
        0
    ) AS AlternativeAvailableStock,

    COALESCE
    (
        AlternativeStock.TransferableStock,
        0
    ) AS TransferableStock,

    -- Best transfer warehouse

    BestWarehouse.WarehouseId
        AS BestTransferWarehouseId,

    BestWarehouse.WarehouseName
        AS BestTransferWarehouseName,

    COALESCE
    (
        BestWarehouse.TransferableQuantity,
        0
    ) AS BestTransferableQuantity,

    -- Suggested quantities

    Recommendation.SuggestedTransferQuantity,

    UP.ReplenishmentQuantity -
        Recommendation.SuggestedTransferQuantity
            AS SuggestedPurchaseQuantity,

    -- Recommended action

    CASE

        WHEN UP.ReplenishmentQuantity = 0

            THEN 'REVIEW_RESERVATIONS'

        WHEN Recommendation.SuggestedTransferQuantity
             = UP.ReplenishmentQuantity

            THEN 'STOCK_TRANSFER'

        WHEN Recommendation.SuggestedTransferQuantity > 0

            THEN 'TRANSFER_AND_PURCHASE'

        ELSE 'PURCHASE_REQUIRED'

    END AS RecommendedAction,

    UP.UpdatedAt

FROM UnavailableProducts AS UP

-- Aggregate stock in alternative warehouses

OUTER APPLY
(
    SELECT

        COUNT(*) AS AlternativeWarehouseCount,

        SUM(CAST(AWS.AvailableQuantity AS BIGINT))
            AS AlternativeAvailableStock,

        SUM(CAST(AWS.TransferableQuantity AS BIGINT))
            AS TransferableStock

    FROM AlternativeWarehouseStock AS AWS

    WHERE AWS.ProductId = UP.ProductId
      AND AWS.WarehouseId <> UP.WarehouseId

) AS AlternativeStock

-- Find the best warehouse for transfer

OUTER APPLY
(
    SELECT TOP (1)

        AWS.WarehouseId,
        AWS.WarehouseName,
        AWS.TransferableQuantity

    FROM AlternativeWarehouseStock AS AWS

    WHERE AWS.ProductId = UP.ProductId
      AND AWS.WarehouseId <> UP.WarehouseId
      AND AWS.TransferableQuantity > 0
      AND UP.ReplenishmentQuantity > 0

    ORDER BY
        AWS.TransferableQuantity DESC,
        AWS.WarehouseId ASC

) AS BestWarehouse

-- Calculate suggested transfer quantity

CROSS APPLY
(
    SELECT

        CASE

            WHEN COALESCE
                 (
                     BestWarehouse.TransferableQuantity,
                     0
                 ) >= UP.ReplenishmentQuantity

                THEN UP.ReplenishmentQuantity

            ELSE COALESCE
                 (
                     BestWarehouse.TransferableQuantity,
                     0
                 )

        END AS SuggestedTransferQuantity

) AS Recommendation;

GO