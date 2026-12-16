USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Product Profitability Metrics
--------------------------------------------------

DROP TABLE IF EXISTS #ProductProfitability;

;WITH ProductPricing AS
(
    SELECT

        ProductId,
        ProductName,
        SKU,

        CostPrice,
        SalePrice,
        DiscountPrice,

        COALESCE(DiscountPrice, SalePrice)
            AS EffectiveSalePrice

    FROM dbo.Products

    WHERE IsActive = 1
),

ProfitCalculation AS
(
    SELECT

        PP.*,

        SalePrice - CostPrice
            AS RegularUnitGrossProfit,

        EffectiveSalePrice - CostPrice
            AS EffectiveUnitGrossProfit,

        SalePrice - EffectiveSalePrice
            AS UnitDiscountAmount

    FROM ProductPricing AS PP
)

SELECT

    PC.*,

    CAST
    (
        RegularUnitGrossProfit * 100.0
        / NULLIF(SalePrice, 0)

        AS DECIMAL(19, 4)

    ) AS RegularGrossProfitMargin,

    CAST
    (
        EffectiveUnitGrossProfit * 100.0
        / NULLIF(EffectiveSalePrice, 0)

        AS DECIMAL(19, 4)

    ) AS EffectiveGrossProfitMargin,

    CAST
    (
        EffectiveUnitGrossProfit * 100.0
        / NULLIF(CostPrice, 0)

        AS DECIMAL(19, 4)

    ) AS MarkupPercentage,

    CAST
    (
        UnitDiscountAmount * 100.0
        / NULLIF(SalePrice, 0)

        AS DECIMAL(19, 4)

    ) AS DiscountPercentage,

    CASE

        WHEN EffectiveUnitGrossProfit < 0
            THEN 'LOSS'

        WHEN EffectiveUnitGrossProfit = 0
            THEN 'BREAK_EVEN'

        ELSE 'PROFITABLE'

    END AS ProfitabilityStatus

INTO #ProductProfitability

FROM ProfitCalculation AS PC;

GO

SELECT *

FROM #ProductProfitability

ORDER BY

    EffectiveUnitGrossProfit DESC,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 2: Product Inventory Profitability
--------------------------------------------------

DROP TABLE IF EXISTS #InventoryProfitability;

;WITH InventorySummary AS
(
    SELECT

        I.ProductId,

        COUNT(DISTINCT I.WarehouseId)
            AS WarehouseCount,

        SUM(CAST(I.StockQuantity AS BIGINT))
            AS TotalStock,

        SUM(CAST(I.ReservedQuantity AS BIGINT))
            AS TotalReservedStock,

        SUM(CAST(I.AvailableQuantity AS BIGINT))
            AS TotalAvailableStock

    FROM dbo.Inventory AS I

    INNER JOIN dbo.Warehouses AS W
        ON I.WarehouseId = W.WarehouseId

    WHERE W.IsActive = 1

    GROUP BY I.ProductId
)

SELECT

    PP.*,

    COALESCE(ISU.WarehouseCount, 0)
        AS WarehouseCount,

    COALESCE(ISU.TotalStock, 0)
        AS TotalStock,

    COALESCE(ISU.TotalReservedStock, 0)
        AS TotalReservedStock,

    COALESCE(ISU.TotalAvailableStock, 0)
        AS TotalAvailableStock,

    CAST
    (
        COALESCE(ISU.TotalStock, 0) * PP.CostPrice

        AS DECIMAL(28, 2)

    ) AS InventoryCapital,

    CAST
    (
        COALESCE(ISU.TotalStock, 0) * PP.SalePrice

        AS DECIMAL(28, 2)

    ) AS RegularPotentialRevenue,

    CAST
    (
        COALESCE(ISU.TotalStock, 0)
        * PP.EffectiveSalePrice

        AS DECIMAL(28, 2)

    ) AS PotentialRevenue,

    CAST
    (
        COALESCE(ISU.TotalStock, 0)
        * PP.EffectiveUnitGrossProfit

        AS DECIMAL(28, 2)

    ) AS PotentialGrossProfit,

    CAST
    (
        COALESCE(ISU.TotalAvailableStock, 0)
        * PP.EffectiveUnitGrossProfit

        AS DECIMAL(28, 2)

    ) AS AvailablePotentialGrossProfit,

    CAST
    (
        COALESCE(ISU.TotalStock, 0)
        * PP.UnitDiscountAmount

        AS DECIMAL(28, 2)

    ) AS PotentialDiscountImpact

INTO #InventoryProfitability

FROM #ProductProfitability AS PP

LEFT JOIN InventorySummary AS ISU
    ON PP.ProductId = ISU.ProductId;

GO

SELECT

    ProductName,
    SKU,

    TotalStock,
    TotalAvailableStock,

    CostPrice,
    EffectiveSalePrice,

    EffectiveUnitGrossProfit,
    EffectiveGrossProfitMargin,

    InventoryCapital,
    PotentialRevenue,
    PotentialGrossProfit,

    PotentialDiscountImpact

FROM #InventoryProfitability

ORDER BY

    PotentialGrossProfit DESC,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 3: Multi-Dimensional Profitability Ranking
--------------------------------------------------

SELECT

    ProductId,
    ProductName,
    SKU,

    TotalStock,

    EffectiveUnitGrossProfit,
    EffectiveGrossProfitMargin,
    MarkupPercentage,

    InventoryCapital,
    PotentialRevenue,
    PotentialGrossProfit,

    DENSE_RANK() OVER
    (
        ORDER BY EffectiveUnitGrossProfit DESC

    ) AS UnitProfitRank,

    CASE

        WHEN EffectiveGrossProfitMargin IS NOT NULL

            THEN DENSE_RANK() OVER
            (
                ORDER BY EffectiveGrossProfitMargin DESC
            )

        ELSE NULL

    END AS ProfitMarginRank,

    DENSE_RANK() OVER
    (
        ORDER BY PotentialGrossProfit DESC

    ) AS TotalPotentialProfitRank,

    DENSE_RANK() OVER
    (
        ORDER BY InventoryCapital DESC

    ) AS InventoryCapitalRank,

    CAST
    (
        PotentialGrossProfit * 100.0

        / NULLIF
        (
            SUM(PotentialGrossProfit) OVER (), 0
        )

        AS DECIMAL(19, 4)

    ) AS CompanyProfitContributionPercentage

FROM #InventoryProfitability

ORDER BY

    TotalPotentialProfitRank,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 4: Discount Impact Analysis
--------------------------------------------------

SELECT

    ProductName,
    SKU,

    TotalStock,

    CostPrice,
    SalePrice,
    DiscountPrice,
    EffectiveSalePrice,

    DiscountPercentage,

    RegularUnitGrossProfit,
    EffectiveUnitGrossProfit,

    RegularGrossProfitMargin,
    EffectiveGrossProfitMargin,

    RegularGrossProfitMargin -
    EffectiveGrossProfitMargin

        AS MarginReductionPercentagePoints,

    CAST
    (
        (
            RegularUnitGrossProfit -
            EffectiveUnitGrossProfit
        ) * 100.0

        / NULLIF(RegularUnitGrossProfit, 0)

        AS DECIMAL(19, 2)

    ) AS UnitProfitReductionPercentage,

    PotentialDiscountImpact,

    CASE

        WHEN EffectiveUnitGrossProfit < 0
            THEN 'LOSS_MAKING_DISCOUNT'

        WHEN EffectiveUnitGrossProfit = 0
            THEN 'BREAK_EVEN_DISCOUNT'

        WHEN EffectiveGrossProfitMargin < 10
            THEN 'LOW_MARGIN_DISCOUNT'

        ELSE 'PROFITABLE_DISCOUNT'

    END AS DiscountRiskStatus

FROM #InventoryProfitability

WHERE UnitDiscountAmount > 0

ORDER BY

    PotentialDiscountImpact DESC,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 5: Profitability Classification
--------------------------------------------------

DROP TABLE IF EXISTS #ProfitabilityClassification;

SELECT

    IP.*,

    CASE

        WHEN EffectiveUnitGrossProfit < 0
            THEN 'LOSS_MAKING'

        WHEN EffectiveUnitGrossProfit = 0
            THEN 'BREAK_EVEN'

        WHEN EffectiveGrossProfitMargin IS NULL
            THEN 'UNDEFINED_MARGIN'

        WHEN EffectiveGrossProfitMargin < 10
            THEN 'LOW_MARGIN'

        WHEN EffectiveGrossProfitMargin < 20
            THEN 'MODERATE_MARGIN'

        WHEN EffectiveGrossProfitMargin < 30
            THEN 'GOOD_MARGIN'

        ELSE 'HIGH_MARGIN'

    END AS ProfitabilityClass

INTO #ProfitabilityClassification

FROM #InventoryProfitability AS IP;

GO

SELECT

    ProductName,
    SKU,

    CostPrice,
    EffectiveSalePrice,

    EffectiveUnitGrossProfit,
    EffectiveGrossProfitMargin,

    TotalStock,
    InventoryCapital,
    PotentialGrossProfit,

    ProfitabilityClass

FROM #ProfitabilityClassification

ORDER BY

    EffectiveGrossProfitMargin DESC,
    ProductId;

GO

SELECT

    ProfitabilityClass,

    COUNT(*) AS TotalProducts,

    SUM(TotalStock)
        AS TotalStock,

    SUM(InventoryCapital)
        AS TotalInventoryCapital,

    SUM(PotentialRevenue)
        AS TotalPotentialRevenue,

    SUM(PotentialGrossProfit)
        AS TotalPotentialGrossProfit,

    CAST
    (
        SUM(PotentialGrossProfit) * 100.0
        / NULLIF(SUM(PotentialRevenue), 0)

        AS DECIMAL(19, 2)

    ) AS WeightedGrossProfitMargin

FROM #ProfitabilityClassification

GROUP BY ProfitabilityClass

ORDER BY TotalPotentialGrossProfit DESC;

GO

--------------------------------------------------
-- ANALYSIS 6: Warehouse Profitability Analysis
--------------------------------------------------

;WITH WarehouseProfitability AS
(
    SELECT

        W.WarehouseId,
        W.WarehouseName,
        W.Country,

        COUNT(DISTINCT I.ProductId)
            AS TotalProducts,

        SUM(CAST(I.StockQuantity AS BIGINT))
            AS TotalStock,

        SUM
        (
            CAST
            (
                I.StockQuantity * PP.CostPrice
                AS DECIMAL(28, 2)
            )

        ) AS InventoryCapital,

        SUM
        (
            CAST
            (
                I.StockQuantity * PP.EffectiveSalePrice
                AS DECIMAL(28, 2)
            )

        ) AS PotentialRevenue,

        SUM
        (
            CAST
            (
                I.StockQuantity
                * PP.EffectiveUnitGrossProfit

                AS DECIMAL(28, 2)
            )

        ) AS PotentialGrossProfit

    FROM dbo.Inventory AS I

    INNER JOIN dbo.Warehouses AS W
        ON I.WarehouseId = W.WarehouseId

    INNER JOIN #ProductProfitability AS PP
        ON I.ProductId = PP.ProductId

    WHERE W.IsActive = 1

    GROUP BY

        W.WarehouseId,
        W.WarehouseName,
        W.Country
)

SELECT

    WarehouseName,
    Country,

    TotalProducts,
    TotalStock,

    InventoryCapital,
    PotentialRevenue,
    PotentialGrossProfit,

    CAST
    (
        PotentialGrossProfit * 100.0
        / NULLIF(PotentialRevenue, 0)

        AS DECIMAL(19, 2)

    ) AS WeightedGrossProfitMargin,

    CAST
    (
        PotentialGrossProfit * 100.0
        / NULLIF(InventoryCapital, 0)

        AS DECIMAL(19, 2)

    ) AS PotentialReturnOnInventoryCapital,

    DENSE_RANK() OVER
    (
        ORDER BY PotentialGrossProfit DESC

    ) AS WarehouseProfitRank,

    CAST
    (
        PotentialGrossProfit * 100.0

        / NULLIF
        (
            SUM(PotentialGrossProfit) OVER (), 0
        )

        AS DECIMAL(19, 2)

    ) AS CompanyProfitContribution

FROM WarehouseProfitability

ORDER BY

    WarehouseProfitRank,
    WarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 7: Target Margin Pricing Strategy
--------------------------------------------------

DECLARE @TargetMargin DECIMAL(9, 4) = 25.0000;

IF @TargetMargin < 0 OR @TargetMargin >= 100

    THROW 50401,
          'Target margin must be between 0 and 100.',
          1;

;WITH TargetPricing AS
(
    SELECT

        PC.*,

        CAST
        (
            CEILING
            (
                CostPrice * 100.0
                /
                NULLIF
                (
                    1 - @TargetMargin / 100.0,
                    0
                )
            ) / 100.0

            AS DECIMAL(28, 2)

        ) AS TargetSalePrice

    FROM #ProfitabilityClassification AS PC
)

SELECT

    ProductName,
    SKU,

    CostPrice,
    SalePrice,
    EffectiveSalePrice,

    EffectiveGrossProfitMargin,

    @TargetMargin AS TargetGrossProfitMargin,

    TargetSalePrice,

    TargetSalePrice - EffectiveSalePrice
        AS PriceDifferenceToTarget,

    CAST
    (
        (TargetSalePrice - EffectiveSalePrice)
        * 100.0
        / NULLIF(EffectiveSalePrice, 0)

        AS DECIMAL(19, 2)

    ) AS PriceAdjustmentPercentage,

    CASE

        WHEN SalePrice <= 0
            THEN NULL

        WHEN TargetSalePrice > SalePrice
            THEN 0

        ELSE

            CAST
            (
                FLOOR
                (
                    (
                        SalePrice - TargetSalePrice
                    ) * 10000.0
                    / NULLIF(SalePrice, 0)
                ) / 100.0

                AS DECIMAL(19, 2)

            )

    END AS MaximumDiscountPercentageAtTarget,

    CASE

        WHEN EffectiveSalePrice < TargetSalePrice

            THEN 'INCREASE_PRICE_OR_REDUCE_COST'

        ELSE 'TARGET_MARGIN_ACHIEVED'

    END AS PricingRecommendation

FROM TargetPricing

ORDER BY

    PriceDifferenceToTarget DESC,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 8: Company Profitability Summary
--------------------------------------------------

SELECT

    COUNT(*) AS TotalActiveProducts,

    COUNT
    (
        CASE
            WHEN ProfitabilityStatus = 'PROFITABLE'
                THEN 1
        END
    ) AS ProfitableProducts,

    COUNT
    (
        CASE
            WHEN ProfitabilityStatus = 'LOSS'
                THEN 1
        END
    ) AS LossMakingProducts,

    COUNT
    (
        CASE
            WHEN ProfitabilityStatus = 'BREAK_EVEN'
                THEN 1
        END
    ) AS BreakEvenProducts,

    COUNT
    (
        CASE
            WHEN UnitDiscountAmount > 0
                THEN 1
        END
    ) AS DiscountedProducts,

    SUM(TotalStock)
        AS TotalPhysicalStock,

    SUM(TotalAvailableStock)
        AS TotalAvailableStock,

    SUM(InventoryCapital)
        AS TotalInventoryCapital,

    SUM(RegularPotentialRevenue)
        AS RegularPotentialRevenue,

    SUM(PotentialRevenue)
        AS TotalPotentialRevenue,

    SUM(PotentialGrossProfit)
        AS TotalPotentialGrossProfit,

    SUM(PotentialDiscountImpact)
        AS TotalPotentialDiscountImpact,

    CAST
    (
        SUM(PotentialGrossProfit) * 100.0
        / NULLIF(SUM(PotentialRevenue), 0)

        AS DECIMAL(19, 2)

    ) AS CompanyGrossProfitMargin,

    CAST
    (
        SUM(PotentialGrossProfit) * 100.0
        / NULLIF(SUM(InventoryCapital), 0)

        AS DECIMAL(19, 2)

    ) AS PotentialReturnOnInventoryCapital

FROM #ProfitabilityClassification;

GO
