USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Warehouse Stock Position
--------------------------------------------------

DROP TABLE IF EXISTS #WarehouseStockPosition;

SELECT

    I.InventoryId,

    P.ProductId,
    P.ProductName,
    P.SKU,

    W.WarehouseId,
    W.WarehouseName,
    W.Country,
    W.City,

    I.StockQuantity,
    I.ReservedQuantity,
    I.AvailableQuantity,

    I.MinimumStockLevel,
    I.MaximumStockLevel,
    I.ReorderLevel,

    P.CostPrice,

    -- Transferable stock surplus

    CASE

        WHEN I.AvailableQuantity > I.ReorderLevel

            THEN I.AvailableQuantity -
                 I.ReorderLevel

        ELSE 0

    END AS TransferableQuantity,

    -- Replenishment requirement

    CASE

        WHEN
        (
            I.AvailableQuantity = 0

            OR I.AvailableQuantity <= I.ReorderLevel

            OR I.AvailableQuantity < I.MinimumStockLevel
        )

        AND I.MaximumStockLevel > I.AvailableQuantity

            THEN I.MaximumStockLevel -
                 I.AvailableQuantity

        ELSE 0

    END AS RequiredQuantity,

    -- Minimum stock deficit

    CASE

        WHEN I.AvailableQuantity < I.MinimumStockLevel

            THEN I.MinimumStockLevel -
                 I.AvailableQuantity

        ELSE 0

    END AS MinimumStockDeficit,

    -- Stock position classification

    CASE

        WHEN I.StockQuantity = 0
            THEN 'OUT_OF_STOCK'

        WHEN I.AvailableQuantity = 0
            THEN 'FULLY_RESERVED'

        WHEN I.AvailableQuantity < I.MinimumStockLevel
            THEN 'CRITICAL'

        WHEN I.AvailableQuantity <= I.ReorderLevel
            THEN 'REORDER_REQUIRED'

        WHEN I.StockQuantity > I.MaximumStockLevel
            THEN 'OVERSTOCKED'

        ELSE 'HEALTHY'

    END AS StockPosition,

    CASE

        WHEN I.StockQuantity = 0 THEN 1

        WHEN I.AvailableQuantity = 0 THEN 2

        WHEN I.AvailableQuantity < I.MinimumStockLevel
            THEN 3

        WHEN I.AvailableQuantity <= I.ReorderLevel
            THEN 4

        ELSE 5

    END AS UrgencyLevel

INTO #WarehouseStockPosition

FROM dbo.Inventory AS I

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

WHERE P.IsActive = 1

  AND W.IsActive = 1;

GO

SELECT *

FROM #WarehouseStockPosition

ORDER BY

    ProductId,
    WarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 2: Product Stock Distribution
--------------------------------------------------

SELECT

    ProductId,
    ProductName,
    SKU,

    COUNT(*) AS WarehouseCount,

    SUM(CAST(StockQuantity AS BIGINT))
        AS CompanyStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS CompanyAvailableStock,

    MIN(AvailableQuantity)
        AS MinimumWarehouseStock,

    MAX(AvailableQuantity)
        AS MaximumWarehouseStock,

    MAX(AvailableQuantity) -
    MIN(AvailableQuantity)

        AS StockRange,

    CAST
    (
        AVG(CAST(AvailableQuantity AS DECIMAL(19, 4)))

        AS DECIMAL(19, 2)

    ) AS AverageWarehouseStock,

    SUM(CAST(TransferableQuantity AS BIGINT))
        AS TotalTransferableQuantity,

    SUM(CAST(RequiredQuantity AS BIGINT))
        AS TotalRequiredQuantity,

    COUNT
    (
        CASE
            WHEN TransferableQuantity > 0
                THEN 1
        END
    ) AS PotentialSourceWarehouses,

    COUNT
    (
        CASE
            WHEN RequiredQuantity > 0
                THEN 1
        END
    ) AS PotentialDestinationWarehouses

FROM #WarehouseStockPosition

GROUP BY

    ProductId,
    ProductName,
    SKU

ORDER BY

    StockRange DESC,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 3: Statistical Stock Imbalance
--------------------------------------------------

;WITH ProductStatistics AS
(
    SELECT

        ProductId,
        ProductName,
        SKU,

        COUNT(*) AS WarehouseCount,

        SUM(CAST(AvailableQuantity AS BIGINT))
            AS TotalAvailableStock,

        AVG(CAST(AvailableQuantity AS FLOAT))
            AS MeanStock,

        STDEVP(CAST(AvailableQuantity AS FLOAT))
            AS PopulationStandardDeviation,

        VARP(CAST(AvailableQuantity AS FLOAT))
            AS PopulationVariance,

        MIN(AvailableQuantity)
            AS MinimumStock,

        MAX(AvailableQuantity)
            AS MaximumStock

    FROM #WarehouseStockPosition

    GROUP BY

        ProductId,
        ProductName,
        SKU
),

ImbalanceCalculation AS
(
    SELECT

        PS.*,

        PopulationStandardDeviation * 100.0
        / NULLIF(MeanStock, 0)

            AS CoefficientOfVariation

    FROM ProductStatistics AS PS
)

SELECT

    ProductName,
    SKU,

    WarehouseCount,
    TotalAvailableStock,

    CAST(MeanStock AS DECIMAL(19, 2))
        AS MeanStock,

    CAST
    (
        PopulationStandardDeviation
        AS DECIMAL(19, 2)

    ) AS StandardDeviation,

    CAST
    (
        PopulationVariance
        AS DECIMAL(19, 2)

    ) AS Variance,

    MinimumStock,
    MaximumStock,

    CAST
    (
        CoefficientOfVariation
        AS DECIMAL(19, 2)

    ) AS CoefficientOfVariation,

    CASE

        WHEN TotalAvailableStock = 0
            THEN 'NO_AVAILABLE_STOCK'

        WHEN WarehouseCount < 2
            THEN 'INSUFFICIENT_WAREHOUSES'

        WHEN CoefficientOfVariation >= 75
            THEN 'SEVERE_IMBALANCE'

        WHEN CoefficientOfVariation >= 50
            THEN 'HIGH_IMBALANCE'

        WHEN CoefficientOfVariation >= 25
            THEN 'MODERATE_IMBALANCE'

        ELSE 'BALANCED'

    END AS ImbalanceStatus,

    DENSE_RANK() OVER
    (
        ORDER BY CoefficientOfVariation DESC

    ) AS ImbalanceRank

FROM ImbalanceCalculation

ORDER BY

    ImbalanceRank,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 4: Potential Transfer Opportunities
--------------------------------------------------

SELECT

    S.ProductId,
    S.ProductName,
    S.SKU,

    S.WarehouseId AS SourceWarehouseId,
    S.WarehouseName AS SourceWarehouse,
    S.Country AS SourceCountry,

    D.WarehouseId AS DestinationWarehouseId,
    D.WarehouseName AS DestinationWarehouse,
    D.Country AS DestinationCountry,

    S.AvailableQuantity
        AS SourceAvailableStock,

    S.TransferableQuantity
        AS SourceTransferableQuantity,

    D.AvailableQuantity
        AS DestinationAvailableStock,

    D.RequiredQuantity
        AS DestinationRequiredQuantity,

    D.StockPosition
        AS DestinationStockPosition,

    CASE

        WHEN S.TransferableQuantity < D.RequiredQuantity

            THEN S.TransferableQuantity

        ELSE D.RequiredQuantity

    END AS PotentialTransferQuantity,

    CASE

        WHEN S.Country = D.Country
            THEN 'DOMESTIC_TRANSFER'

        ELSE 'INTERNATIONAL_TRANSFER'

    END AS TransferType

FROM #WarehouseStockPosition AS S

INNER JOIN #WarehouseStockPosition AS D

    ON S.ProductId = D.ProductId

   AND S.WarehouseId <> D.WarehouseId

WHERE S.TransferableQuantity > 0

  AND S.RequiredQuantity = 0

  AND D.RequiredQuantity > 0

ORDER BY

    D.UrgencyLevel,

    CASE
        WHEN S.Country = D.Country THEN 0
        ELSE 1
    END,

    PotentialTransferQuantity DESC,

    S.ProductId,
    S.WarehouseId,
    D.WarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 5: Conflict-Free Transfer Allocation
--------------------------------------------------

DROP TABLE IF EXISTS #TransferAllocation;

;WITH SourceCumulative AS
(
    SELECT

        WSP.*,

        SUM(CAST(TransferableQuantity AS BIGINT)) OVER
        (
            PARTITION BY ProductId

            ORDER BY

                TransferableQuantity DESC,
                WarehouseId

            ROWS BETWEEN

                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS SupplyEnd

    FROM #WarehouseStockPosition AS WSP

    WHERE TransferableQuantity > 0

      AND RequiredQuantity = 0
),

SourceIntervals AS
(
    SELECT

        SC.*,

        SupplyEnd - TransferableQuantity
            AS SupplyStart

    FROM SourceCumulative AS SC
),

DestinationCumulative AS
(
    SELECT

        WSP.*,

        SUM(CAST(RequiredQuantity AS BIGINT)) OVER
        (
            PARTITION BY ProductId

            ORDER BY

                UrgencyLevel,
                MinimumStockDeficit DESC,
                WarehouseId

            ROWS BETWEEN

                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS DemandEnd

    FROM #WarehouseStockPosition AS WSP

    WHERE RequiredQuantity > 0
),

DestinationIntervals AS
(
    SELECT

        DC.*,

        DemandEnd - RequiredQuantity
            AS DemandStart

    FROM DestinationCumulative AS DC
),

IntervalAllocation AS
(
    SELECT

        S.ProductId,
        S.ProductName,
        S.SKU,

        S.InventoryId AS SourceInventoryId,

        S.WarehouseId AS SourceWarehouseId,
        S.WarehouseName AS SourceWarehouse,
        S.Country AS SourceCountry,

        D.InventoryId AS DestinationInventoryId,

        D.WarehouseId AS DestinationWarehouseId,
        D.WarehouseName AS DestinationWarehouse,
        D.Country AS DestinationCountry,

        D.UrgencyLevel,

        S.TransferableQuantity,
        D.RequiredQuantity,

        S.CostPrice,

        LEAST(S.SupplyEnd, D.DemandEnd)

        - GREATEST(S.SupplyStart, D.DemandStart)

            AS AllocatedTransferQuantity

    FROM SourceIntervals AS S

    INNER JOIN DestinationIntervals AS D

        ON S.ProductId = D.ProductId

       AND S.WarehouseId <> D.WarehouseId

       AND S.SupplyStart < D.DemandEnd

       AND D.DemandStart < S.SupplyEnd
)

SELECT

    IA.*,

    CAST
    (
        AllocatedTransferQuantity * CostPrice

        AS DECIMAL(28, 2)

    ) AS TransferInventoryValue,

    CASE

        WHEN SourceCountry = DestinationCountry

            THEN 'DOMESTIC_TRANSFER'

        ELSE 'INTERNATIONAL_TRANSFER'

    END AS TransferType

INTO #TransferAllocation

FROM IntervalAllocation AS IA

WHERE AllocatedTransferQuantity > 0;

GO

SELECT

    ProductName,
    SKU,

    SourceWarehouse,
    DestinationWarehouse,

    TransferType,

    AllocatedTransferQuantity,

    TransferInventoryValue,

    UrgencyLevel

FROM #TransferAllocation

ORDER BY

    UrgencyLevel,
    TransferInventoryValue DESC,
    ProductId,
    SourceWarehouseId,
    DestinationWarehouseId;

GO

--------------------------------------------------
-- ANALYSIS 6: Transfer Financial Impact
--------------------------------------------------

;WITH ProductDemand AS
(
    SELECT

        ProductId,
        ProductName,
        SKU,
        CostPrice,

        SUM(CAST(RequiredQuantity AS BIGINT))
            AS OriginalRequiredQuantity

    FROM #WarehouseStockPosition

    WHERE RequiredQuantity > 0

    GROUP BY

        ProductId,
        ProductName,
        SKU,
        CostPrice
),

ProductTransfers AS
(
    SELECT

        ProductId,

        SUM(AllocatedTransferQuantity)
            AS TotalAllocatedQuantity

    FROM #TransferAllocation

    GROUP BY ProductId
)

SELECT

    PD.ProductName,
    PD.SKU,

    PD.OriginalRequiredQuantity,

    COALESCE(PT.TotalAllocatedQuantity, 0)
        AS TransferCoveredQuantity,

    PD.OriginalRequiredQuantity -

    COALESCE(PT.TotalAllocatedQuantity, 0)

        AS RemainingPurchaseQuantity,

    CAST
    (
        PD.OriginalRequiredQuantity * PD.CostPrice

        AS DECIMAL(28, 2)

    ) AS OriginalPurchaseBudget,

    CAST
    (
        COALESCE(PT.TotalAllocatedQuantity, 0)
        * PD.CostPrice

        AS DECIMAL(28, 2)

    ) AS AvoidedPurchaseValue,

    CAST
    (
        (
            PD.OriginalRequiredQuantity -

            COALESCE(PT.TotalAllocatedQuantity, 0)

        ) * PD.CostPrice

        AS DECIMAL(28, 2)

    ) AS RemainingPurchaseBudget,

    CAST
    (
        COALESCE(PT.TotalAllocatedQuantity, 0)
        * 100.0

        / NULLIF(PD.OriginalRequiredQuantity, 0)

        AS DECIMAL(19, 2)

    ) AS TransferCoveragePercentage

FROM ProductDemand AS PD

LEFT JOIN ProductTransfers AS PT
    ON PD.ProductId = PT.ProductId

ORDER BY

    AvoidedPurchaseValue DESC,
    PD.ProductId;

GO

--------------------------------------------------
-- ANALYSIS 7: Post-Transfer Stock Simulation
--------------------------------------------------

DROP TABLE IF EXISTS #PostTransferSimulation;

;WITH OutgoingTransfers AS
(
    SELECT

        SourceInventoryId AS InventoryId,

        SUM(AllocatedTransferQuantity)
            AS OutgoingQuantity

    FROM #TransferAllocation

    GROUP BY SourceInventoryId
),

IncomingTransfers AS
(
    SELECT

        DestinationInventoryId AS InventoryId,

        SUM(AllocatedTransferQuantity)
            AS IncomingQuantity

    FROM #TransferAllocation

    GROUP BY DestinationInventoryId
),

SimulatedStock AS
(
    SELECT

        WSP.*,

        COALESCE(OT.OutgoingQuantity, 0)
            AS OutgoingQuantity,

        COALESCE(IT.IncomingQuantity, 0)
            AS IncomingQuantity,

        CAST(WSP.StockQuantity AS BIGINT)

        - COALESCE(OT.OutgoingQuantity, 0)

        + COALESCE(IT.IncomingQuantity, 0)

            AS SimulatedPhysicalStock,

        CAST(WSP.AvailableQuantity AS BIGINT)

        - COALESCE(OT.OutgoingQuantity, 0)

        + COALESCE(IT.IncomingQuantity, 0)

            AS SimulatedAvailableStock

    FROM #WarehouseStockPosition AS WSP

    LEFT JOIN OutgoingTransfers AS OT
        ON WSP.InventoryId = OT.InventoryId

    LEFT JOIN IncomingTransfers AS IT
        ON WSP.InventoryId = IT.InventoryId
)

SELECT

    SS.*,

    CASE

        WHEN SimulatedPhysicalStock = 0
            THEN 'OUT_OF_STOCK'

        WHEN SimulatedAvailableStock = 0
            THEN 'FULLY_RESERVED'

        WHEN SimulatedAvailableStock < MinimumStockLevel
            THEN 'CRITICAL'

        WHEN SimulatedAvailableStock <= ReorderLevel
            THEN 'REORDER_REQUIRED'

        WHEN SimulatedPhysicalStock > MaximumStockLevel
            THEN 'OVERSTOCKED'

        ELSE 'HEALTHY'

    END AS SimulatedStockPosition,

    RequiredQuantity - IncomingQuantity
        AS RemainingOriginalRequirement

INTO #PostTransferSimulation

FROM SimulatedStock AS SS;

GO

SELECT

    WarehouseName,
    ProductName,

    StockQuantity AS OriginalPhysicalStock,

    AvailableQuantity AS OriginalAvailableStock,

    OutgoingQuantity,
    IncomingQuantity,

    SimulatedPhysicalStock,
    SimulatedAvailableStock,

    StockPosition AS OriginalStockPosition,

    SimulatedStockPosition,

    RemainingOriginalRequirement

FROM #PostTransferSimulation

WHERE OutgoingQuantity > 0

   OR IncomingQuantity > 0

ORDER BY

    WarehouseId,
    ProductId;

GO

--------------------------------------------------
-- ANALYSIS 8: Company Redistribution Summary
--------------------------------------------------

SELECT

    COUNT(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS OriginalCompanyStock,

    SUM(SimulatedPhysicalStock)
        AS SimulatedCompanyStock,

    SUM(CAST(RequiredQuantity AS BIGINT))
        AS OriginalRequiredQuantity,

    SUM(IncomingQuantity)
        AS TotalRedistributedQuantity,

    SUM(RemainingOriginalRequirement)
        AS RemainingPurchaseQuantity,

    SUM
    (
        CAST
        (
            RequiredQuantity * CostPrice

            AS DECIMAL(28, 2)
        )

    ) AS OriginalPurchaseBudget,

    SUM
    (
        CAST
        (
            IncomingQuantity * CostPrice

            AS DECIMAL(28, 2)
        )

    ) AS AvoidedPurchaseValue,

    SUM
    (
        CAST
        (
            RemainingOriginalRequirement * CostPrice

            AS DECIMAL(28, 2)
        )

    ) AS RemainingPurchaseBudget,

    COUNT
    (
        CASE
            WHEN StockPosition = 'OUT_OF_STOCK'
                THEN 1
        END
    ) AS OriginalOutOfStockRecords,

    COUNT
    (
        CASE
            WHEN SimulatedStockPosition = 'OUT_OF_STOCK'
                THEN 1
        END
    ) AS SimulatedOutOfStockRecords,

    COUNT
    (
        CASE
            WHEN StockPosition = 'CRITICAL'
                THEN 1
        END
    ) AS OriginalCriticalRecords,

    COUNT
    (
        CASE
            WHEN SimulatedStockPosition = 'CRITICAL'
                THEN 1
        END
    ) AS SimulatedCriticalRecords,

    CAST
    (
        SUM(IncomingQuantity) * 100.0

        / NULLIF
        (
            SUM(CAST(RequiredQuantity AS BIGINT)), 0
        )

        AS DECIMAL(19, 2)

    ) AS RequirementCoveragePercentage

FROM #PostTransferSimulation;

GO
