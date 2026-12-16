USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 04
-- ORDER FUNNEL ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. ANALYSIS PARAMETERS
--------------------------------------------------

DECLARE @CurrencyCode CHAR(3) = 'TRY';

DECLARE @AnalysisTime DATETIME2(0) =
    SYSUTCDATETIME();

DECLARE @ConfirmationTargetHours INT = 24;
DECLARE @ProcessingWaitTargetHours INT = 24;
DECLARE @PreparationTargetHours INT = 48;
DECLARE @DeliveryTargetHours INT = 72;
DECLARE @CompletionTargetHours INT = 24;

DROP TABLE IF EXISTS #OrderFunnelBase;
DROP TABLE IF EXISTS #OrderFunnel;

--------------------------------------------------
-- 02. ORDER FUNNEL BASE DATA
--------------------------------------------------

SELECT

    OrderId,
    OrderNumber,
    CustomerId,
    CurrencyCode,
    OrderStatus,
    TotalAmount,
    NetProductRevenue,
    PotentialGrossProfit,
    TotalOrderedQuantity,
    TotalReservedQuantity,
    TotalShippedQuantity,
    TotalReturnedQuantity,
    ShippingCountry,

    OrderDate,
    ConfirmedAt,
    ProcessingAt,
    ShippedAt,
    DeliveredAt,
    CompletedAt,
    CancelledAt,
    ReturnedAt,

    ConfirmationDurationSeconds,
    ProcessingWaitSeconds,
    PreparationDurationSeconds,
    DeliveryDurationSeconds,
    CompletionDurationSeconds,
    OrderLifecycleSeconds,

    IsActiveOrder,
    IsCompletedOrder,
    IsCancelledOrder,
    IsReturnedOrder

INTO #OrderFunnelBase

FROM dbo.vw_OrderOverview

WHERE CurrencyCode = @CurrencyCode;


--------------------------------------------------
-- 03. FUNNEL STAGE DEFINITIONS
--------------------------------------------------

;WITH StageDefinitions AS
(
    SELECT
        StageOrder,
        StageName

    FROM
    (
        VALUES

            (1, 'PENDING'),
            (2, 'CONFIRMED'),
            (3, 'PROCESSING'),
            (4, 'SHIPPED'),
            (5, 'DELIVERED'),
            (6, 'COMPLETED'),
            (7, 'NET_COMPLETED')

    ) AS S(StageOrder, StageName)
),

--------------------------------------------------
-- 04. HISTORICAL STAGE REACH
--------------------------------------------------

StageReach AS
(
    SELECT

        O.OrderId,
        O.CustomerId,
        O.TotalAmount,
        O.NetProductRevenue,
        O.PotentialGrossProfit,
        O.TotalOrderedQuantity,

        S.StageOrder,
        S.StageName,
        S.HasReachedStage

    FROM #OrderFunnelBase AS O

    CROSS APPLY
    (
        VALUES

        (
            1,
            'PENDING',
            1
        ),

        (
            2,
            'CONFIRMED',
            CASE WHEN O.ConfirmedAt IS NOT NULL
                THEN 1 ELSE 0 END
        ),

        (
            3,
            'PROCESSING',
            CASE WHEN O.ProcessingAt IS NOT NULL
                THEN 1 ELSE 0 END
        ),

        (
            4,
            'SHIPPED',
            CASE WHEN O.ShippedAt IS NOT NULL
                THEN 1 ELSE 0 END
        ),

        (
            5,
            'DELIVERED',
            CASE WHEN O.DeliveredAt IS NOT NULL
                THEN 1 ELSE 0 END
        ),

        (
            6,
            'COMPLETED',
            CASE WHEN O.CompletedAt IS NOT NULL
                THEN 1 ELSE 0 END
        ),

        (
            7,
            'NET_COMPLETED',
            CASE WHEN O.OrderStatus = 'COMPLETED'
                THEN 1 ELSE 0 END
        )

    ) AS S
    (
        StageOrder,
        StageName,
        HasReachedStage
    )
),

--------------------------------------------------
-- 05. FUNNEL STAGE AGGREGATION
--------------------------------------------------

StageAggregation AS
(
    SELECT

        StageOrder,

        COUNT_BIG(*) AS ReachedOrders,

        COUNT(DISTINCT CustomerId)
            AS DistinctCustomers,

        SUM(CAST(TotalOrderedQuantity AS BIGINT))
            AS AssociatedProductQuantity,

        SUM(TotalAmount)
            AS AssociatedOrderValue,

        SUM(NetProductRevenue)
            AS AssociatedNetRevenue,

        SUM(PotentialGrossProfit)
            AS AssociatedPotentialGrossProfit

    FROM StageReach

    WHERE HasReachedStage = 1

    GROUP BY StageOrder
),

--------------------------------------------------
-- 06. FUNNEL BASE METRICS
--------------------------------------------------

FunnelMetrics AS
(
    SELECT

        @CurrencyCode AS CurrencyCode,

        SD.StageOrder,
        SD.StageName,

        COALESCE(SA.ReachedOrders, 0)
            AS ReachedOrders,

        COALESCE(SA.DistinctCustomers, 0)
            AS DistinctCustomers,

        COALESCE(SA.AssociatedProductQuantity, 0)
            AS AssociatedProductQuantity,

        COALESCE(SA.AssociatedOrderValue, 0)
            AS AssociatedOrderValue,

        COALESCE(SA.AssociatedNetRevenue, 0)
            AS AssociatedNetRevenue,

        COALESCE(SA.AssociatedPotentialGrossProfit, 0)
            AS AssociatedPotentialGrossProfit

    FROM StageDefinitions AS SD

    LEFT JOIN StageAggregation AS SA
        ON SD.StageOrder = SA.StageOrder
),

--------------------------------------------------
-- 07. WINDOW FUNCTION ANALYSIS
--------------------------------------------------

FunnelWindow AS
(
    SELECT

        FM.*,

        FIRST_VALUE(ReachedOrders) OVER
        (
            ORDER BY StageOrder
        ) AS InitialOrders,

        LAG(ReachedOrders) OVER
        (
            ORDER BY StageOrder
        ) AS PreviousStageOrders,

        LEAD(ReachedOrders) OVER
        (
            ORDER BY StageOrder
        ) AS NextStageOrders,

        FIRST_VALUE(AssociatedOrderValue) OVER
        (
            ORDER BY StageOrder
        ) AS InitialOrderValue,

        LAG(AssociatedOrderValue) OVER
        (
            ORDER BY StageOrder
        ) AS PreviousStageOrderValue

    FROM FunnelMetrics AS FM
)

--------------------------------------------------
-- 08. FINAL FUNNEL DATASET
--------------------------------------------------

SELECT

    FW.*,

    CAST
    (
        ReachedOrders * 100.0
        / NULLIF(InitialOrders, 0)

        AS DECIMAL(19,2)

    ) AS OverallConversionRate,

    CAST
    (
        ReachedOrders * 100.0
        / NULLIF(PreviousStageOrders, 0)

        AS DECIMAL(19,2)

    ) AS StageConversionRate,

    PreviousStageOrders - ReachedOrders
        AS OrdersNotReachedFromPreviousStage,

    ReachedOrders - NextStageOrders
        AS OrdersNotReachedNextStage,

    CAST
    (
        (PreviousStageOrders - ReachedOrders)
        * 100.0
        / NULLIF(PreviousStageOrders, 0)

        AS DECIMAL(19,2)

    ) AS StageDropOffRate,

    CAST
    (
        AssociatedOrderValue * 100.0
        / NULLIF(InitialOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS FinancialConversionRate,

    CAST(PreviousStageOrderValue AS DECIMAL(28,2))
    - CAST(AssociatedOrderValue AS DECIMAL(28,2))

        AS StageOrderValueDifference

INTO #OrderFunnel

FROM FunnelWindow AS FW;


--------------------------------------------------
-- 09. ORDER CONVERSION FUNNEL REPORT
--------------------------------------------------

SELECT

    CurrencyCode,
    StageOrder,
    StageName,
    ReachedOrders,
    DistinctCustomers,
    OverallConversionRate,
    StageConversionRate,
    OrdersNotReachedFromPreviousStage,
    StageDropOffRate,

    REPLICATE
    (
        N'█',

        CAST
        (
            ROUND
            (
                COALESCE(OverallConversionRate, 0)
                / 5.0,
                0
            )
            AS INT
        )

    ) AS FunnelVisualization

FROM #OrderFunnel

ORDER BY StageOrder;


--------------------------------------------------
-- 10. FINANCIAL FUNNEL REPORT
--------------------------------------------------

SELECT

    CurrencyCode,
    StageOrder,
    StageName,
    ReachedOrders,
    AssociatedProductQuantity,
    AssociatedOrderValue,
    AssociatedNetRevenue,
    AssociatedPotentialGrossProfit,
    FinancialConversionRate,
    StageOrderValueDifference

FROM #OrderFunnel

ORDER BY StageOrder;


--------------------------------------------------
-- 11. CURRENT ACTIVE ORDER STAGES
--------------------------------------------------

;WITH ActiveStageDefinitions AS
(
    SELECT *

    FROM
    (
        VALUES

        (1, 'PENDING', @ConfirmationTargetHours),

        (2, 'CONFIRMED', @ProcessingWaitTargetHours),

        (3, 'PROCESSING', @PreparationTargetHours),

        (4, 'SHIPPED', @DeliveryTargetHours),

        (5, 'DELIVERED', @CompletionTargetHours)

    ) AS S
    (
        StageOrder,
        StageName,
        TargetHours
    )
),

ActiveOrderData AS
(
    SELECT

        OrderId,
        OrderStatus,
        TotalAmount,

        CASE OrderStatus

            WHEN 'PENDING'
                THEN OrderDate

            WHEN 'CONFIRMED'
                THEN ConfirmedAt

            WHEN 'PROCESSING'
                THEN ProcessingAt

            WHEN 'SHIPPED'
                THEN ShippedAt

            WHEN 'DELIVERED'
                THEN DeliveredAt

        END AS StageStartedAt

    FROM #OrderFunnelBase

    WHERE IsActiveOrder = 1
),

ActiveStageAggregation AS
(
    SELECT

        A.OrderStatus,

        COUNT_BIG(*) AS WaitingOrders,

        SUM(A.TotalAmount)
            AS WaitingOrderValue,

        MIN(A.StageStartedAt)
            AS OldestStageStartedAt,

        AVG
        (
            CAST
            (
                DATEDIFF_BIG
                (
                    SECOND,
                    A.StageStartedAt,
                    @AnalysisTime
                ) / 3600.0

                AS DECIMAL(19,2)
            )

        ) AS AverageWaitingHours,

        SUM
        (
            CASE

                WHEN DATEDIFF_BIG
                (
                    SECOND,
                    A.StageStartedAt,
                    @AnalysisTime
                ) > CAST(S.TargetHours AS BIGINT) * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS OverdueOrders

    FROM ActiveOrderData AS A

    INNER JOIN ActiveStageDefinitions AS S
        ON A.OrderStatus = S.StageName

    GROUP BY A.OrderStatus
)

SELECT

    S.StageOrder,
    S.StageName,
    S.TargetHours,

    COALESCE(A.WaitingOrders, 0)
        AS WaitingOrders,

    COALESCE(A.WaitingOrderValue, 0)
        AS WaitingOrderValue,

    A.AverageWaitingHours,

    A.OldestStageStartedAt,

    COALESCE(A.OverdueOrders, 0)
        AS OverdueOrders,

    CASE

        WHEN COALESCE(A.OverdueOrders, 0) > 0
            THEN 'REQUIRES_ATTENTION'

        WHEN COALESCE(A.WaitingOrders, 0) > 0
            THEN 'ACTIVE_QUEUE'

        ELSE 'NO_WAITING_ORDERS'

    END AS OperationalStatus

FROM ActiveStageDefinitions AS S

LEFT JOIN ActiveStageAggregation AS A
    ON S.StageName = A.OrderStatus

ORDER BY

    COALESCE(A.OverdueOrders, 0) DESC,
    COALESCE(A.WaitingOrders, 0) DESC,
    S.StageOrder;


--------------------------------------------------
-- 12. STAGE DURATION ANALYSIS
--------------------------------------------------

;WITH StageDurations AS
(
    SELECT

        O.OrderId,
        S.StageOrder,
        S.StageName,
        S.DurationSeconds,
        S.TargetHours

    FROM #OrderFunnelBase AS O

    CROSS APPLY
    (
        VALUES

        (
            1,
            'CONFIRMATION',
            O.ConfirmationDurationSeconds,
            @ConfirmationTargetHours
        ),

        (
            2,
            'PROCESSING_WAIT',
            O.ProcessingWaitSeconds,
            @ProcessingWaitTargetHours
        ),

        (
            3,
            'PREPARATION',
            O.PreparationDurationSeconds,
            @PreparationTargetHours
        ),

        (
            4,
            'DELIVERY',
            O.DeliveryDurationSeconds,
            @DeliveryTargetHours
        ),

        (
            5,
            'COMPLETION',
            O.CompletionDurationSeconds,
            @CompletionTargetHours
        )

    ) AS S
    (
        StageOrder,
        StageName,
        DurationSeconds,
        TargetHours
    )

    WHERE S.DurationSeconds IS NOT NULL
)

SELECT

    StageOrder,
    StageName,
    TargetHours,

    COUNT_BIG(*) AS CompletedStageCount,

    CAST
    (
        AVG(CAST(DurationSeconds AS DECIMAL(19,2)))
        / 3600.0

        AS DECIMAL(19,2)

    ) AS AverageDurationHours,

    CAST
    (
        MIN(DurationSeconds) / 3600.0

        AS DECIMAL(19,2)

    ) AS MinimumDurationHours,

    CAST
    (
        MAX(DurationSeconds) / 3600.0

        AS DECIMAL(19,2)

    ) AS MaximumDurationHours,

    SUM
    (
        CASE

            WHEN DurationSeconds >
                 CAST(TargetHours AS BIGINT) * 3600

                THEN CAST(1 AS BIGINT)

            ELSE 0

        END

    ) AS SLABreaches,

    CAST
    (
        SUM
        (
            CASE

                WHEN DurationSeconds <=
                     CAST(TargetHours AS BIGINT) * 3600

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) * 100.0

        / NULLIF(COUNT_BIG(*), 0)

        AS DECIMAL(19,2)

    ) AS SLAComplianceRate

FROM StageDurations

GROUP BY

    StageOrder,
    StageName,
    TargetHours

ORDER BY StageOrder;


--------------------------------------------------
-- 13. ACTUAL CANCELLATION AND RETURN ANALYSIS
--------------------------------------------------

SELECT

    ClosureType,
    ClosureStage,
    StatusBeforeClosure,

    COUNT_BIG(*) AS ClosedOrders,

    SUM(TotalOrderedQuantity)
        AS AffectedProductQuantity,

    SUM(ClosedUnsuccessfulOrderValue)
        AS AffectedOrderValue,

    SUM(UnrealizedGrossProfit)
        AS UnrealizedGrossProfit,

    SUM(ReleasedReservationQuantity)
        AS ReleasedReservationQuantity,

    SUM(RestockedQuantity)
        AS RestockedQuantity

FROM dbo.vw_OrderCancellationReturnSummary

WHERE CurrencyCode = @CurrencyCode

GROUP BY

    ClosureType,
    ClosureStage,
    StatusBeforeClosure

ORDER BY

    ClosedOrders DESC,
    ClosureType,
    ClosureStage;


--------------------------------------------------
-- 14. COUNTRY CONVERSION ANALYSIS
--------------------------------------------------

;WITH CountryFunnel AS
(
    SELECT

        COALESCE(ShippingCountry, N'Unknown')
            AS Country,

        COUNT_BIG(*) AS TotalOrders,

        SUM
        (
            CASE WHEN ConfirmedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ConfirmedOrders,

        SUM
        (
            CASE WHEN ShippedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ShippedOrders,

        SUM
        (
            CASE WHEN DeliveredAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DeliveredOrders,

        SUM(CAST(IsCompletedOrder AS BIGINT))
            AS CompletedOrders,

        SUM(CAST(IsCancelledOrder AS BIGINT))
            AS CancelledOrders,

        SUM(CAST(IsReturnedOrder AS BIGINT))
            AS ReturnedOrders,

        SUM(CAST(IsActiveOrder AS BIGINT))
            AS ActiveOrders

    FROM #OrderFunnelBase

    GROUP BY COALESCE(ShippingCountry, N'Unknown')
)

SELECT

    CF.*,

    CAST
    (
        ConfirmedOrders * 100.0
        / NULLIF(TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS ConfirmationRate,

    CAST
    (
        CompletedOrders * 100.0
        / NULLIF(TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CompletionRate,

    CAST
    (
        CancelledOrders * 100.0
        / NULLIF(TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CancellationRate,

    CAST
    (
        ReturnedOrders * 100.0
        / NULLIF(DeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS ReturnRate,

    DENSE_RANK() OVER
    (
        ORDER BY

            CAST(CompletedOrders AS DECIMAL(28,8))
            / NULLIF(TotalOrders, 0) DESC

    ) AS CountryConversionRank

FROM CountryFunnel AS CF

ORDER BY

    CountryConversionRank,
    Country;


--------------------------------------------------
-- 15. VALIDATION
--------------------------------------------------

SELECT

    'Funnel Stage Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT(*)
            FROM #OrderFunnel
        ) = 7

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'Initial Order Count',

    CASE

        WHEN
        (
            SELECT ReachedOrders
            FROM #OrderFunnel
            WHERE StageOrder = 1
        )
        =
        (
            SELECT COUNT_BIG(*)
            FROM #OrderFunnelBase
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Funnel Sequence Integrity',

    CASE

        WHEN NOT EXISTS
        (
            SELECT 1

            FROM #OrderFunnel

            WHERE ReachedOrders > PreviousStageOrders

               OR OverallConversionRate > 100

               OR StageConversionRate > 100
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Completed Order Reconciliation',

    CASE

        WHEN
        (
            SELECT ReachedOrders

            FROM #OrderFunnel

            WHERE StageName = 'NET_COMPLETED'
        )
        =
        (
            SELECT COUNT_BIG(*)

            FROM dbo.Orders

            WHERE OrderStatus = 'COMPLETED'

              AND CurrencyCode = @CurrencyCode
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Order Status Distribution',

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #OrderFunnelBase
        )
        =
        (
            SELECT COALESCE
            (
                SUM
                (
                    CAST(IsActiveOrder AS BIGINT)
                    + CAST(IsCompletedOrder AS BIGINT)
                    + CAST(IsCancelledOrder AS BIGINT)
                    + CAST(IsReturnedOrder AS BIGINT)
                ),
                0
            )

            FROM #OrderFunnelBase
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 16. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #OrderFunnel;
DROP TABLE IF EXISTS #OrderFunnelBase;

GO