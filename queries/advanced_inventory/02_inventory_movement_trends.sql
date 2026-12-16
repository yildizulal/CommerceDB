USE CommerceDB;
GO

--------------------------------------------------
-- ANALYSIS 1: Daily Inventory Movement Summary
--------------------------------------------------

SELECT

    MovementDate,

    COUNT_BIG(*) AS TotalMovements,

    COUNT(DISTINCT ProductId)
        AS AffectedProducts,

    COUNT(DISTINCT WarehouseId)
        AS AffectedWarehouses,

    SUM
    (
        CASE
            WHEN StockChange > 0
                THEN CAST(StockChange AS BIGINT)
            ELSE 0
        END
    ) AS TotalInboundQuantity,

    SUM
    (
        CASE
            WHEN StockChange < 0
                THEN -CAST(StockChange AS BIGINT)
            ELSE 0
        END
    ) AS TotalOutboundQuantity,

    SUM(CAST(StockChange AS BIGINT))
        AS NetStockChange,

    SUM
    (
        CASE
            WHEN ReservedChange > 0
                THEN CAST(ReservedChange AS BIGINT)
            ELSE 0
        END
    ) AS TotalReservationQuantity,

    SUM
    (
        CASE
            WHEN ReservedChange < 0
                THEN -CAST(ReservedChange AS BIGINT)
            ELSE 0
        END
    ) AS TotalReleasedQuantity,

    SUM(CAST(ReservedChange AS BIGINT))
        AS NetReservedChange,

    SUM(CAST(AvailableChange AS BIGINT))
        AS NetAvailableChange,

    SUM(CurrentStockValueChange)
        AS NetStockValueChange

FROM dbo.vw_InventoryMovementHistory

GROUP BY MovementDate

ORDER BY MovementDate;

GO

--------------------------------------------------
-- ANALYSIS 2: Monthly Inventory Movement Summary
--------------------------------------------------

SELECT

    CAST
    (
        DATETRUNC(MONTH, CreatedAt)
        AS DATE
    ) AS MovementMonth,

    COUNT_BIG(*) AS TotalMovements,

    COUNT(DISTINCT ProductId)
        AS AffectedProducts,

    COUNT(DISTINCT WarehouseId)
        AS AffectedWarehouses,

    SUM
    (
        CASE
            WHEN MovementType = 'OPENING'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS OpeningQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'PURCHASE'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS PurchaseQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'SALE'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS SalesQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'RETURN'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS ReturnQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'TRANSFER_IN'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS TransferInQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'TRANSFER_OUT'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS TransferOutQuantity,

    SUM
    (
        CASE
            WHEN MovementType = 'DAMAGED'
                THEN CAST(Quantity AS BIGINT)
            ELSE 0
        END
    ) AS DamagedQuantity,

    SUM(CAST(StockChange AS BIGINT))
        AS NetStockChange,

    SUM(CAST(ReservedChange AS BIGINT))
        AS NetReservedChange,

    SUM(CurrentStockValueChange)
        AS NetStockValueChange

FROM dbo.vw_InventoryMovementHistory

GROUP BY
    CAST(DATETRUNC(MONTH, CreatedAt) AS DATE)

ORDER BY MovementMonth;

GO

--------------------------------------------------
-- ANALYSIS 3: Continuous Daily Inventory Trend
--------------------------------------------------

DECLARE @StartDate DATE;
DECLARE @EndDate DATE;

SELECT
    @StartDate = MIN(MovementDate)
FROM dbo.vw_InventoryMovementHistory;

SET @EndDate = CAST(SYSUTCDATETIME() AS DATE);

;WITH DateSeries AS
(
    SELECT
        @StartDate AS ReportDate

    WHERE @StartDate IS NOT NULL
      AND @StartDate <= @EndDate

    UNION ALL

    SELECT
        DATEADD(DAY, 1, ReportDate)

    FROM DateSeries

    WHERE ReportDate < @EndDate
),

DailyMovements AS
(
    SELECT

        MovementDate,

        COUNT_BIG(*) AS TotalMovements,

        SUM(CAST(StockChange AS BIGINT))
            AS NetStockChange,

        SUM(CAST(ReservedChange AS BIGINT))
            AS NetReservedChange,

        SUM(CAST(AvailableChange AS BIGINT))
            AS NetAvailableChange

    FROM dbo.vw_InventoryMovementHistory

    GROUP BY MovementDate
),

DailyReport AS
(
    SELECT

        DS.ReportDate,

        COALESCE(DM.TotalMovements, 0)
            AS TotalMovements,

        COALESCE(DM.NetStockChange, 0)
            AS NetStockChange,

        COALESCE(DM.NetReservedChange, 0)
            AS NetReservedChange,

        COALESCE(DM.NetAvailableChange, 0)
            AS NetAvailableChange

    FROM DateSeries AS DS

    LEFT JOIN DailyMovements AS DM
        ON DS.ReportDate = DM.MovementDate
)

SELECT

    ReportDate,
    TotalMovements,
    NetStockChange,
    NetReservedChange,
    NetAvailableChange,

    SUM(NetStockChange) OVER
    (
        ORDER BY ReportDate

        ROWS BETWEEN
            UNBOUNDED PRECEDING
            AND CURRENT ROW

    ) AS ClosingPhysicalStock,

    SUM(NetReservedChange) OVER
    (
        ORDER BY ReportDate

        ROWS BETWEEN
            UNBOUNDED PRECEDING
            AND CURRENT ROW

    ) AS ClosingReservedStock,

    SUM(NetAvailableChange) OVER
    (
        ORDER BY ReportDate

        ROWS BETWEEN
            UNBOUNDED PRECEDING
            AND CURRENT ROW

    ) AS ClosingAvailableStock,

    CASE

        WHEN TotalMovements = 0
            THEN 'NO_ACTIVITY'

        ELSE 'ACTIVE_DAY'

    END AS ActivityStatus

FROM DailyReport

ORDER BY ReportDate

OPTION (MAXRECURSION 0);

GO

--------------------------------------------------
-- ANALYSIS 4: Moving Average & Daily Growth
--------------------------------------------------

DECLARE @TrendStartDate DATE;
DECLARE @TrendEndDate DATE;

SELECT
    @TrendStartDate = MIN(MovementDate)
FROM dbo.vw_InventoryMovementHistory;

SET @TrendEndDate =
    CAST(SYSUTCDATETIME() AS DATE);

;WITH DateSeries AS
(
    SELECT
        @TrendStartDate AS ReportDate

    WHERE @TrendStartDate IS NOT NULL
      AND @TrendStartDate <= @TrendEndDate

    UNION ALL

    SELECT
        DATEADD(DAY, 1, ReportDate)

    FROM DateSeries

    WHERE ReportDate < @TrendEndDate
),

DailyActivity AS
(
    SELECT

        MovementDate,

        COUNT_BIG(*) AS TotalMovements,

        SUM(CAST(Quantity AS BIGINT))
            AS TotalProcessedQuantity

    FROM dbo.vw_InventoryMovementHistory

    WHERE MovementType <> 'OPENING'

    GROUP BY MovementDate
),

ContinuousActivity AS
(
    SELECT

        DS.ReportDate,

        COALESCE(DA.TotalMovements, 0)
            AS TotalMovements,

        COALESCE(DA.TotalProcessedQuantity, 0)
            AS TotalProcessedQuantity

    FROM DateSeries AS DS

    LEFT JOIN DailyActivity AS DA
        ON DS.ReportDate = DA.MovementDate
),

TrendCalculation AS
(
    SELECT

        CA.*,

        LAG(TotalMovements) OVER
        (
            ORDER BY ReportDate
        ) AS PreviousDayMovements,

        LEAD(TotalMovements) OVER
        (
            ORDER BY ReportDate
        ) AS NextDayMovements,

        AVG
        (
            CAST(TotalMovements AS DECIMAL(19, 4))
        ) OVER
        (
            ORDER BY ReportDate

            ROWS BETWEEN
                6 PRECEDING
                AND CURRENT ROW

        ) AS MovingAverage7Days,

        AVG
        (
            CAST(TotalMovements AS DECIMAL(19, 4))
        ) OVER
        (
            ORDER BY ReportDate

            ROWS BETWEEN
                29 PRECEDING
                AND CURRENT ROW

        ) AS MovingAverage30Days,

        COUNT(*) OVER
        (
            ORDER BY ReportDate

            ROWS BETWEEN
                6 PRECEDING
                AND CURRENT ROW

        ) AS ObservationDays7,

        COUNT(*) OVER
        (
            ORDER BY ReportDate

            ROWS BETWEEN
                29 PRECEDING
                AND CURRENT ROW

        ) AS ObservationDays30

    FROM ContinuousActivity AS CA
)

SELECT

    ReportDate,

    TotalMovements,
    TotalProcessedQuantity,

    PreviousDayMovements,
    NextDayMovements,

    TotalMovements - PreviousDayMovements
        AS DailyMovementChange,

    CAST
    (
        (
            CAST(TotalMovements AS DECIMAL(28, 4)) -
            PreviousDayMovements
        ) * 100.0
        / NULLIF(PreviousDayMovements, 0)

        AS DECIMAL(19, 2)

    ) AS DailyGrowthPercentage,

    CAST(MovingAverage7Days AS DECIMAL(19, 2))
        AS MovingAverage7Days,

    CAST(MovingAverage30Days AS DECIMAL(19, 2))
        AS MovingAverage30Days,

    ObservationDays7,
    ObservationDays30,

    CASE

        WHEN PreviousDayMovements IS NULL
            THEN 'FIRST_PERIOD'

        WHEN TotalMovements > PreviousDayMovements
            THEN 'INCREASING'

        WHEN TotalMovements < PreviousDayMovements
            THEN 'DECREASING'

        ELSE 'STABLE'

    END AS DailyTrend,

    CASE

        WHEN ObservationDays7 < 7
            THEN 'INSUFFICIENT_HISTORY'

        WHEN TotalMovements > MovingAverage7Days
            THEN 'ABOVE_AVERAGE'

        WHEN TotalMovements < MovingAverage7Days
            THEN 'BELOW_AVERAGE'

        ELSE 'AT_AVERAGE'

    END AS ActivityLevel

FROM TrendCalculation

ORDER BY ReportDate

OPTION (MAXRECURSION 0);

GO

--------------------------------------------------
-- ANALYSIS 5: Warehouse Activity Trend
--------------------------------------------------

WITH WarehouseDailyActivity AS
(
    SELECT

        WarehouseId,
        WarehouseName,
        MovementDate,

        COUNT_BIG(*) AS TotalMovements,

        SUM
        (
            CASE
                WHEN StockChange > 0
                    THEN CAST(StockChange AS BIGINT)
                ELSE 0
            END
        ) AS InboundQuantity,

        SUM
        (
            CASE
                WHEN StockChange < 0
                    THEN -CAST(StockChange AS BIGINT)
                ELSE 0
            END
        ) AS OutboundQuantity,

        SUM(CAST(StockChange AS BIGINT))
            AS NetStockChange

    FROM dbo.vw_InventoryMovementHistory

    GROUP BY

        WarehouseId,
        WarehouseName,
        MovementDate
),

WarehouseTrend AS
(
    SELECT

        WDA.*,

        LAG(TotalMovements) OVER
        (
            PARTITION BY WarehouseId
            ORDER BY MovementDate

        ) AS PreviousActivityDayMovements,

        SUM(NetStockChange) OVER
        (
            PARTITION BY WarehouseId
            ORDER BY MovementDate

            ROWS BETWEEN
                UNBOUNDED PRECEDING
                AND CURRENT ROW

        ) AS ClosingWarehouseStock,

        SUM(TotalMovements) OVER
        (
            PARTITION BY WarehouseId

        ) AS WarehouseTotalMovements

    FROM WarehouseDailyActivity AS WDA
)

SELECT

    WarehouseId,
    WarehouseName,
    MovementDate,

    TotalMovements,
    InboundQuantity,
    OutboundQuantity,
    NetStockChange,

    PreviousActivityDayMovements,

    TotalMovements - PreviousActivityDayMovements
        AS ActivityChange,

    ClosingWarehouseStock,
    WarehouseTotalMovements,

    CAST
    (
        CAST(TotalMovements AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(WarehouseTotalMovements, 0)

        AS DECIMAL(19, 2)

    ) AS DailyActivityShare

FROM WarehouseTrend

ORDER BY

    WarehouseId,
    MovementDate;

GO

--------------------------------------------------
-- ANALYSIS 6: Movement Type Distribution
--------------------------------------------------

WITH MovementDistribution AS
(
    SELECT

        MovementType,
        MovementCategory,

        COUNT_BIG(*) AS TotalMovements,

        SUM(CAST(Quantity AS BIGINT))
            AS TotalProcessedQuantity,

        SUM(CAST(StockChange AS BIGINT))
            AS NetStockChange,

        SUM(CAST(ReservedChange AS BIGINT))
            AS NetReservedChange

    FROM dbo.vw_InventoryMovementHistory

    GROUP BY

        MovementType,
        MovementCategory
)

SELECT

    MovementType,
    MovementCategory,

    TotalMovements,
    TotalProcessedQuantity,

    NetStockChange,
    NetReservedChange,

    CAST
    (
        CAST(TotalMovements AS DECIMAL(28, 4))
        * 100.0
        / NULLIF(SUM(TotalMovements) OVER (), 0)

        AS DECIMAL(19, 2)

    ) AS MovementFrequencyPercentage,

    DENSE_RANK() OVER
    (
        ORDER BY TotalMovements DESC

    ) AS MovementFrequencyRank

FROM MovementDistribution

ORDER BY

    MovementFrequencyRank,
    MovementType;

GO

