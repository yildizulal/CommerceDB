USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_InventoryValuation
AS

WITH InventoryPricing AS
(
    SELECT

        -- Inventory information

        IO.InventoryId,

        -- Product information

        IO.ProductId,
        IO.ProductName,
        P.SKU,
        IO.IsProductActive,

        -- Warehouse information

        IO.WarehouseId,
        IO.WarehouseName,
        W.Country,
        W.City,
        IO.IsWarehouseActive,

        -- Stock quantities

        IO.StockQuantity,
        IO.ReservedQuantity,
        IO.AvailableQuantity,

        -- Stock thresholds

        IO.MinimumStockLevel,
        IO.MaximumStockLevel,
        IO.ReorderLevel,

        IO.StockStatus,
        IO.RequiresReorder,

        -- Product pricing

        P.CostPrice,
        P.SalePrice,
        P.DiscountPrice,

        COALESCE
        (
            P.DiscountPrice,
            P.SalePrice

        ) AS EffectiveSalePrice,

        -- Discount availability

        CAST
        (
            CASE
                WHEN P.DiscountPrice IS NOT NULL
                    THEN 1
                ELSE 0
            END

            AS BIT

        ) AS HasDiscount,

        -- Suggested replenishment quantity

        COALESCE
        (
            LSP.SuggestedOrderQuantity,
            0

        ) AS SuggestedOrderQuantity,

        IO.UpdatedAt

    FROM dbo.vw_InventoryOverview AS IO

    INNER JOIN dbo.Products AS P
        ON IO.ProductId = P.ProductId

    INNER JOIN dbo.Warehouses AS W
        ON IO.WarehouseId = W.WarehouseId

    LEFT JOIN dbo.vw_LowStockProducts AS LSP
        ON IO.InventoryId = LSP.InventoryId
),

FinancialCalculation AS
(
    SELECT

        IP.*,

        -- Unit gross profit

        EffectiveSalePrice - CostPrice
            AS UnitGrossProfit,

        -- Unit discount amount

        SalePrice - EffectiveSalePrice
            AS UnitDiscountAmount,

        -- Inventory cost calculations

        CAST
        (
            StockQuantity * CostPrice
            AS DECIMAL(30, 2)

        ) AS TotalInventoryCost,

        CAST
        (
            ReservedQuantity * CostPrice
            AS DECIMAL(30, 2)

        ) AS ReservedInventoryCost,

        CAST
        (
            AvailableQuantity * CostPrice
            AS DECIMAL(30, 2)

        ) AS AvailableInventoryCost,

        -- Regular price inventory value

        CAST
        (
            StockQuantity * SalePrice
            AS DECIMAL(30, 2)

        ) AS RegularSalesValue,

        -- Potential sales revenue

        CAST
        (
            StockQuantity * EffectiveSalePrice
            AS DECIMAL(30, 2)

        ) AS PotentialSalesRevenue,

        CAST
        (
            ReservedQuantity * EffectiveSalePrice
            AS DECIMAL(30, 2)

        ) AS ReservedSalesRevenue,

        CAST
        (
            AvailableQuantity * EffectiveSalePrice
            AS DECIMAL(30, 2)

        ) AS AvailableSalesRevenue,

        -- Maximum inventory cost

        CAST
        (
            MaximumStockLevel * CostPrice
            AS DECIMAL(30, 2)

        ) AS MaximumInventoryCost,

        -- Suggested replenishment cost

        CAST
        (
            SuggestedOrderQuantity * CostPrice
            AS DECIMAL(30, 2)

        ) AS ReplenishmentCost

    FROM InventoryPricing AS IP
)

SELECT

    -- Inventory information

    InventoryId,

    -- Product information

    ProductId,
    ProductName,
    SKU,
    IsProductActive,

    -- Warehouse information

    WarehouseId,
    WarehouseName,
    Country,
    City,
    IsWarehouseActive,

    -- Stock information

    StockQuantity,
    ReservedQuantity,
    AvailableQuantity,

    MinimumStockLevel,
    MaximumStockLevel,
    ReorderLevel,

    StockStatus,
    RequiresReorder,

    -- Pricing information

    CostPrice,
    SalePrice,
    DiscountPrice,
    EffectiveSalePrice,
    HasDiscount,

    UnitDiscountAmount,
    UnitGrossProfit,

    -- Discount percentage

    CAST
    (
        UnitDiscountAmount * 100.0
        / NULLIF(SalePrice, 0)

        AS DECIMAL(28, 2)

    ) AS DiscountPercentage,

    -- Inventory cost

    TotalInventoryCost,
    ReservedInventoryCost,
    AvailableInventoryCost,

    -- Sales revenue

    RegularSalesValue,
    PotentialSalesRevenue,
    ReservedSalesRevenue,
    AvailableSalesRevenue,

    -- Potential discount impact

    RegularSalesValue - PotentialSalesRevenue
        AS PotentialDiscountImpact,

    -- Gross profit calculations

    PotentialSalesRevenue - TotalInventoryCost
        AS PotentialGrossProfit,

    ReservedSalesRevenue - ReservedInventoryCost
        AS ReservedGrossProfit,

    AvailableSalesRevenue - AvailableInventoryCost
        AS AvailableGrossProfit,

    -- Gross profit margin

    CAST
    (
        UnitGrossProfit * 100.0
        / NULLIF(EffectiveSalePrice, 0)

        AS DECIMAL(28, 2)

    ) AS GrossProfitMargin,

    -- Markup percentage

    CAST
    (
        UnitGrossProfit * 100.0
        / NULLIF(CostPrice, 0)

        AS DECIMAL(28, 2)

    ) AS MarkupPercentage,

    -- Profitability classification

    CASE

        WHEN UnitGrossProfit < 0
            THEN 'LOSS'

        WHEN UnitGrossProfit = 0
            THEN 'BREAK_EVEN'

        ELSE 'PROFITABLE'

    END AS ProfitabilityStatus,

    -- Replenishment information

    MaximumInventoryCost,
    SuggestedOrderQuantity,
    ReplenishmentCost,

    UpdatedAt

FROM FinancialCalculation;

GO