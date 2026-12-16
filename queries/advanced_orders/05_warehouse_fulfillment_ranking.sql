USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 05
-- WAREHOUSE FULFILLMENT RANKING
--------------------------------------------------

--------------------------------------------------
-- 01. PERFORMANCE PARAMETERS
--------------------------------------------------

DECLARE @ReservationWeight DECIMAL(5,2) = 20;
DECLARE @ShipmentWeight DECIMAL(5,2) = 25;
DECLARE @DeliveryWeight DECIMAL(5,2) = 20;
DECLARE @OnTimeDeliveryWeight DECIMAL(5,2) = 25;
DECLARE @ReturnWeight DECIMAL(5,2) = 10;

DECLARE @MinimumOrderCount INT = 10;

DECLARE @ExcellentScore DECIMAL(5,2) = 90;
DECLARE @GoodScore DECIMAL(5,2) = 75;
DECLARE @AcceptableScore DECIMAL(5,2) = 60;

DROP TABLE IF EXISTS #WarehouseFulfillmentRanking;


--------------------------------------------------
-- 02. PARAMETER VALIDATION
--------------------------------------------------

IF
(
    @ReservationWeight
    + @ShipmentWeight
    + @DeliveryWeight
    + @OnTimeDeliveryWeight
    + @ReturnWeight
) <> 100

    THROW 52001,
          'Performance weights must total 100.',
          1;


--------------------------------------------------
-- 03. WAREHOUSE BASE METRICS
--------------------------------------------------

;WITH WarehouseMetrics AS
(
    SELECT

        WarehouseId,
        WarehouseCode,
        WarehouseName,
        Country,
        City,
        IsWarehouseActive,

        TotalOrders,
        DistinctCustomers,
        TotalOrderItems,

        ActiveOrders,
        PendingOrders,
        ConfirmedOrders,
        ProcessingOrders,
        ShippedOrders,
        DeliveredOrders,
        CompletedOrders,
        CancelledOrders,
        ReturnedOrders,

        HistoricallyConfirmedOrders,
        HistoricallyShippedOrders,
        HistoricallyDeliveredOrders,

        MultiWarehouseOrders,

        TotalOrderedQuantity,
        TotalReservedQuantity,
        TotalShippedQuantity,
        TotalReturnedQuantity,
        NetShippedQuantity,
        RemainingShipmentQuantity,
        CompletedSalesQuantity,
        CancelledQuantity,

        RequiredReservationQuantity,
        PendingReservationQuantity,

        ReservationFulfillmentRate,
        ShipmentFulfillmentRate,
        DeliveryCompletionRate,
        OrderCompletionRate,
        ProductReturnRate,

        AverageConfirmationHours,
        AveragePreparationHours,
        AverageDeliveryHours,
        AverageCompletionHours,

        ConfirmationSLABreaches,
        PreparationSLABreaches,
        DeliverySLABreaches,

        OnTimeDeliveredOrders,
        LateDeliveredOrders,
        OnTimeDeliveryRate,

        OverduePendingOrders,
        OverdueProcessingOrders,
        OverdueShippedOrders,
        TotalOverdueOrders,

        FirstOrderDate,
        LastOrderDate,
        LastShipmentDate,
        LastDeliveryDate,
        OldestActiveOrderDate,

        OperationalHealthStatus,
        IsReservationConsistent,

        --------------------------------------------------
        -- RETURN-FREE PRODUCT RATE
        --------------------------------------------------

        CASE

            WHEN TotalShippedQuantity > 0

            THEN CAST
            (
                100.0 - ProductReturnRate
                AS DECIMAL(19,2)
            )

        END AS ReturnFreeProductRate,

        --------------------------------------------------
        -- WORKLOAD METRICS
        --------------------------------------------------

        CAST
        (
            ActiveOrders * 100.0
            / NULLIF(TotalOrders, 0)

            AS DECIMAL(19,2)

        ) AS ActiveOrderRate,

        CAST
        (
            TotalOverdueOrders * 100.0
            / NULLIF(ActiveOrders, 0)

            AS DECIMAL(19,2)

        ) AS OverdueOrderRate,

        CAST
        (
            CancelledOrders * 100.0
            / NULLIF(TotalOrders, 0)

            AS DECIMAL(19,2)

        ) AS CancellationRate

    FROM dbo.vw_OrderFulfillmentSummary
),

--------------------------------------------------
-- 04. WEIGHTED PERFORMANCE COMPONENTS
--------------------------------------------------

PerformanceComponents AS
(
    SELECT

        WM.*,

        CASE

            WHEN RequiredReservationQuantity > 0
             AND ReservationFulfillmentRate IS NOT NULL

            THEN ReservationFulfillmentRate
                 * @ReservationWeight / 100.0

        END AS ReservationScore,

        CASE

            WHEN ShipmentFulfillmentRate IS NOT NULL

            THEN ShipmentFulfillmentRate
                 * @ShipmentWeight / 100.0

        END AS ShipmentScore,

        CASE

            WHEN HistoricallyShippedOrders > 0
             AND DeliveryCompletionRate IS NOT NULL

            THEN DeliveryCompletionRate
                 * @DeliveryWeight / 100.0

        END AS DeliveryScore,

        CASE

            WHEN HistoricallyDeliveredOrders > 0
             AND OnTimeDeliveryRate IS NOT NULL

            THEN OnTimeDeliveryRate
                 * @OnTimeDeliveryWeight / 100.0

        END AS OnTimeDeliveryScore,

        CASE

            WHEN TotalShippedQuantity > 0
             AND ReturnFreeProductRate IS NOT NULL

            THEN ReturnFreeProductRate
                 * @ReturnWeight / 100.0

        END AS ReturnScore

    FROM WarehouseMetrics AS WM
),

--------------------------------------------------
-- 05. AVAILABLE PERFORMANCE WEIGHTS
--------------------------------------------------

PerformanceWeights AS
(
    SELECT

        PC.*,

        CASE WHEN ReservationScore IS NOT NULL
            THEN @ReservationWeight ELSE 0 END

        + CASE WHEN ShipmentScore IS NOT NULL
            THEN @ShipmentWeight ELSE 0 END

        + CASE WHEN DeliveryScore IS NOT NULL
            THEN @DeliveryWeight ELSE 0 END

        + CASE WHEN OnTimeDeliveryScore IS NOT NULL
            THEN @OnTimeDeliveryWeight ELSE 0 END

        + CASE WHEN ReturnScore IS NOT NULL
            THEN @ReturnWeight ELSE 0 END

            AS AvailablePerformanceWeight,

        COALESCE(ReservationScore, 0)

        + COALESCE(ShipmentScore, 0)

        + COALESCE(DeliveryScore, 0)

        + COALESCE(OnTimeDeliveryScore, 0)

        + COALESCE(ReturnScore, 0)

            AS RawPerformanceScore

    FROM PerformanceComponents AS PC
),

--------------------------------------------------
-- 06. NORMALIZED PERFORMANCE SCORE
--------------------------------------------------

NormalizedPerformance AS
(
    SELECT

        PW.*,

        CASE

            WHEN IsWarehouseActive = 0
                THEN NULL

            WHEN TotalOrders = 0
                THEN NULL

            WHEN IsReservationConsistent = 0
                THEN NULL

            ELSE CAST
            (
                RawPerformanceScore * 100.0

                / NULLIF(AvailablePerformanceWeight, 0)

                AS DECIMAL(19,2)
            )

        END AS FulfillmentPerformanceScore,

        AvailablePerformanceWeight
            AS MetricCoveragePercentage,

        CASE

            WHEN TotalOrders = 0
                THEN 'NO_DATA'

            WHEN TotalOrders < @MinimumOrderCount
                THEN 'LIMITED_SAMPLE'

            ELSE 'SUFFICIENT_SAMPLE'

        END AS EvaluationSampleStatus

    FROM PerformanceWeights AS PW
),

--------------------------------------------------
-- 07. WAREHOUSE PERFORMANCE CLASSIFICATION
--------------------------------------------------

PerformanceClassification AS
(
    SELECT

        NP.*,

        CASE

            WHEN IsWarehouseActive = 0
                THEN 'INACTIVE_WAREHOUSE'

            WHEN IsReservationConsistent = 0
                THEN 'DATA_INCONSISTENCY'

            WHEN TotalOrders = 0
                THEN 'NO_ORDER_ACTIVITY'

            WHEN FulfillmentPerformanceScore IS NULL
                THEN 'INSUFFICIENT_METRICS'

            WHEN FulfillmentPerformanceScore >=
                 @ExcellentScore

                THEN 'EXCELLENT'

            WHEN FulfillmentPerformanceScore >=
                 @GoodScore

                THEN 'GOOD'

            WHEN FulfillmentPerformanceScore >=
                 @AcceptableScore

                THEN 'ACCEPTABLE'

            ELSE 'NEEDS_IMPROVEMENT'

        END AS PerformanceCategory,

        CASE

            WHEN IsWarehouseActive = 0
                THEN 'NONE'

            WHEN IsReservationConsistent = 0
                THEN 'CRITICAL'

            WHEN TotalOverdueOrders > 0
                THEN 'HIGH'

            WHEN FulfillmentPerformanceScore <
                 @AcceptableScore

                THEN 'HIGH'

            WHEN ActiveOrders > 0
                THEN 'MEDIUM'

            ELSE 'LOW'

        END AS OperationalPriority

    FROM NormalizedPerformance AS NP
)

--------------------------------------------------
-- 08. FINAL WAREHOUSE RANKING DATASET
--------------------------------------------------

SELECT

    PC.*,

    --------------------------------------------------
    -- GLOBAL PERFORMANCE RANK
    --------------------------------------------------

    CASE

        WHEN FulfillmentPerformanceScore IS NOT NULL

        THEN DENSE_RANK() OVER
        (
            PARTITION BY

                CASE
                    WHEN FulfillmentPerformanceScore
                         IS NOT NULL
                        THEN 1
                    ELSE 0
                END

            ORDER BY FulfillmentPerformanceScore DESC
        )

    END AS GlobalPerformanceRank,

    --------------------------------------------------
    -- COUNTRY PERFORMANCE RANK
    --------------------------------------------------

    CASE

        WHEN FulfillmentPerformanceScore IS NOT NULL

        THEN DENSE_RANK() OVER
        (
            PARTITION BY

                Country,

                CASE
                    WHEN FulfillmentPerformanceScore
                         IS NOT NULL
                        THEN 1
                    ELSE 0
                END

            ORDER BY FulfillmentPerformanceScore DESC
        )

    END AS CountryPerformanceRank,

    --------------------------------------------------
    -- COMPLETED SALES QUANTITY RANK
    --------------------------------------------------

    CASE

        WHEN IsWarehouseActive = 1
         AND CompletedSalesQuantity > 0

        THEN DENSE_RANK() OVER
        (
            PARTITION BY

                CASE
                    WHEN IsWarehouseActive = 1
                     AND CompletedSalesQuantity > 0
                        THEN 1
                    ELSE 0
                END

            ORDER BY CompletedSalesQuantity DESC
        )

    END AS CompletedSalesRank,

    --------------------------------------------------
    -- WAREHOUSE SALES CONTRIBUTION
    --------------------------------------------------

    CAST
    (
        CompletedSalesQuantity * 100.0

        / NULLIF
        (
            SUM(CompletedSalesQuantity) OVER (),
            0
        )

        AS DECIMAL(19,2)

    ) AS SalesQuantityContribution,

    --------------------------------------------------
    -- WAREHOUSE WORKLOAD CONTRIBUTION
    --------------------------------------------------

    CAST
    (
        RemainingShipmentQuantity * 100.0

        / NULLIF
        (
            SUM(RemainingShipmentQuantity) OVER (),
            0
        )

        AS DECIMAL(19,2)

    ) AS PendingShipmentContribution,

    --------------------------------------------------
    -- RECOMMENDED OPERATIONAL ACTION
    --------------------------------------------------

    CASE

        WHEN IsWarehouseActive = 0
            THEN 'NO_ACTION'

        WHEN IsReservationConsistent = 0
            THEN 'INVESTIGATE_RESERVATION_DATA'

        WHEN TotalOverdueOrders > 0
            THEN 'RESOLVE_OVERDUE_ORDERS'

        WHEN TotalOrders = 0
            THEN 'MONITOR_ORDER_ACTIVITY'

        WHEN EvaluationSampleStatus = 'LIMITED_SAMPLE'
            THEN 'COLLECT_MORE_PERFORMANCE_DATA'

        WHEN ProductReturnRate >= 10
            THEN 'INVESTIGATE_PRODUCT_RETURNS'

        WHEN FulfillmentPerformanceScore <
             @AcceptableScore

            THEN 'IMPROVE_FULFILLMENT_PROCESS'

        WHEN FulfillmentPerformanceScore >=
             @ExcellentScore

            THEN 'MAINTAIN_PERFORMANCE'

        ELSE 'MONITOR_PERFORMANCE'

    END AS RecommendedAction

INTO #WarehouseFulfillmentRanking

FROM PerformanceClassification AS PC;


--------------------------------------------------
-- 09. GLOBAL WAREHOUSE PERFORMANCE RANKING
--------------------------------------------------

SELECT

    WarehouseId,
    WarehouseCode,
    WarehouseName,
    Country,
    City,

    TotalOrders,
    ActiveOrders,
    CompletedOrders,

    FulfillmentPerformanceScore,
    MetricCoveragePercentage,
    GlobalPerformanceRank,
    CountryPerformanceRank,

    PerformanceCategory,
    EvaluationSampleStatus,
    OperationalPriority,
    RecommendedAction

FROM #WarehouseFulfillmentRanking

ORDER BY

    CASE WHEN GlobalPerformanceRank IS NULL
        THEN 1 ELSE 0 END,

    GlobalPerformanceRank,
    WarehouseId;


--------------------------------------------------
-- 10. PERFORMANCE SCORE BREAKDOWN
--------------------------------------------------

SELECT

    WarehouseCode,
    WarehouseName,

    ReservationFulfillmentRate,
    ReservationScore,

    ShipmentFulfillmentRate,
    ShipmentScore,

    DeliveryCompletionRate,
    DeliveryScore,

    OnTimeDeliveryRate,
    OnTimeDeliveryScore,

    ReturnFreeProductRate,
    ReturnScore,

    RawPerformanceScore,
    AvailablePerformanceWeight,
    FulfillmentPerformanceScore,

    MetricCoveragePercentage,
    EvaluationSampleStatus

FROM #WarehouseFulfillmentRanking

WHERE IsWarehouseActive = 1

ORDER BY
    FulfillmentPerformanceScore DESC,
    WarehouseId;


--------------------------------------------------
-- 11. WAREHOUSE WORKLOAD ANALYSIS
--------------------------------------------------

SELECT

    WarehouseCode,
    WarehouseName,

    ActiveOrders,
    PendingOrders,
    ConfirmedOrders,
    ProcessingOrders,
    ShippedOrders,
    DeliveredOrders,

    PendingReservationQuantity,
    RequiredReservationQuantity,
    TotalReservedQuantity,
    RemainingShipmentQuantity,

    PendingShipmentContribution,

    TotalOverdueOrders,
    OverdueOrderRate,

    OperationalPriority,
    OperationalHealthStatus

FROM #WarehouseFulfillmentRanking

WHERE IsWarehouseActive = 1

ORDER BY

    TotalOverdueOrders DESC,
    RemainingShipmentQuantity DESC,
    WarehouseId;


--------------------------------------------------
-- 12. DELIVERY AND SLA PERFORMANCE
--------------------------------------------------

SELECT

    WarehouseCode,
    WarehouseName,

    HistoricallyShippedOrders,
    HistoricallyDeliveredOrders,

    AverageConfirmationHours,
    AveragePreparationHours,
    AverageDeliveryHours,
    AverageCompletionHours,

    ConfirmationSLABreaches,
    PreparationSLABreaches,
    DeliverySLABreaches,

    OnTimeDeliveredOrders,
    LateDeliveredOrders,
    OnTimeDeliveryRate,

    DeliveryCompletionRate,
    EvaluationSampleStatus

FROM #WarehouseFulfillmentRanking

WHERE IsWarehouseActive = 1

ORDER BY

    OnTimeDeliveryRate DESC,
    HistoricallyDeliveredOrders DESC,
    WarehouseId;


--------------------------------------------------
-- 13. WAREHOUSE SALES CONTRIBUTION
--------------------------------------------------

SELECT

    WarehouseCode,
    WarehouseName,
    Country,

    CompletedOrders,
    CompletedSalesQuantity,
    NetShippedQuantity,

    SalesQuantityContribution,
    CompletedSalesRank

FROM #WarehouseFulfillmentRanking

WHERE CompletedSalesQuantity > 0

ORDER BY
    CompletedSalesQuantity DESC,
    WarehouseId;


--------------------------------------------------
-- 14. WAREHOUSE FINANCIAL PERFORMANCE
-- Monetary values separated by currency
--------------------------------------------------

;WITH WarehouseFinancials AS
(
    SELECT

        WarehouseId,
        CurrencyCode,

        COUNT(DISTINCT OrderId)
            AS CompletedOrders,

        SUM(CAST(CompletedSalesQuantity AS BIGINT))
            AS SoldQuantity,

        SUM(CompletedNetRevenue)
            AS NetRevenue,

        SUM(CompletedProductCost)
            AS ProductCost,

        SUM(CompletedGrossProfit)
            AS GrossProfit

    FROM dbo.vw_OrderItemDetails

    WHERE OrderStatus = 'COMPLETED'

    GROUP BY
        WarehouseId,
        CurrencyCode
)

SELECT

    WF.CurrencyCode,

    W.WarehouseCode,
    W.WarehouseName,
    W.Country,

    WF.CompletedOrders,
    WF.SoldQuantity,
    WF.NetRevenue,
    WF.ProductCost,
    WF.GrossProfit,

    CAST
    (
        WF.GrossProfit * 100.0
        / NULLIF(WF.NetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    DENSE_RANK() OVER
    (
        PARTITION BY WF.CurrencyCode

        ORDER BY WF.NetRevenue DESC

    ) AS RevenueRank,

    DENSE_RANK() OVER
    (
        PARTITION BY WF.CurrencyCode

        ORDER BY WF.GrossProfit DESC

    ) AS ProfitRank,

    CAST
    (
        WF.NetRevenue * 100.0

        / NULLIF
        (
            SUM(WF.NetRevenue) OVER
            (
                PARTITION BY WF.CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage

FROM WarehouseFinancials AS WF

INNER JOIN dbo.Warehouses AS W
    ON WF.WarehouseId = W.WarehouseId

ORDER BY

    WF.CurrencyCode,
    RevenueRank,
    WF.WarehouseId;


--------------------------------------------------
-- 15. OPERATIONAL ATTENTION REPORT
--------------------------------------------------

SELECT

    WarehouseCode,
    WarehouseName,

    FulfillmentPerformanceScore,
    EvaluationSampleStatus,

    TotalOverdueOrders,
    ProductReturnRate,
    IsReservationConsistent,

    OperationalPriority,
    RecommendedAction

FROM #WarehouseFulfillmentRanking

WHERE IsWarehouseActive = 1

  AND OperationalPriority IN
  (
      'CRITICAL',
      'HIGH'
  )

ORDER BY

    CASE OperationalPriority
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        ELSE 3
    END,

    TotalOverdueOrders DESC,
    WarehouseId;


--------------------------------------------------
-- 16. VALIDATION
--------------------------------------------------

SELECT

    'Warehouse Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #WarehouseFulfillmentRanking
        )
        =
        (
            SELECT COUNT_BIG(*)
            FROM dbo.Warehouses
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'Performance Score Range',

    CASE

        WHEN NOT EXISTS
        (
            SELECT 1

            FROM #WarehouseFulfillmentRanking

            WHERE FulfillmentPerformanceScore < 0

               OR FulfillmentPerformanceScore > 100

               OR MetricCoveragePercentage < 0

               OR MetricCoveragePercentage > 100
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Sales Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE
            (
                SUM(CompletedSalesQuantity),
                0
            )

            FROM #WarehouseFulfillmentRanking
        )
        =
        (
            SELECT COALESCE
            (
                SUM(CAST(CompletedSalesQuantity AS BIGINT)),
                0
            )

            FROM dbo.vw_OrderItemDetails
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Reservation Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE
            (
                SUM(TotalReservedQuantity),
                0
            )

            FROM #WarehouseFulfillmentRanking
        )
        =
        (
            SELECT COALESCE
            (
                SUM(CAST(ReservedQuantity AS BIGINT)),
                0
            )

            FROM dbo.OrderItems
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Inactive Warehouse Ranking Protection',

    CASE

        WHEN NOT EXISTS
        (
            SELECT 1

            FROM #WarehouseFulfillmentRanking

            WHERE IsWarehouseActive = 0

              AND
              (
                  GlobalPerformanceRank IS NOT NULL

                  OR FulfillmentPerformanceScore IS NOT NULL
              )
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 17. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #WarehouseFulfillmentRanking;

GO