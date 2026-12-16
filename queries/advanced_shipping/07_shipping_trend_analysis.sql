USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Shipping Trend Analysis
-- MODULE: Shipping Management
--------------------------------------------------

DECLARE @CurrentDateTime DATETIME2(0) = SYSUTCDATETIME();

DECLARE @CurrentMonth DATE =
    DATEFROMPARTS
    (
        YEAR(@CurrentDateTime),
        MONTH(@CurrentDateTime),
        1
    );

DECLARE @StartMonth DATE =
    DATEADD(MONTH, -11, @CurrentMonth);

DECLARE @EndMonth DATE =
    DATEADD(MONTH, 1, @CurrentMonth);

--------------------------------------------------
-- MONTHLY CALENDAR
--------------------------------------------------

;WITH MonthlyCalendar AS
(
    SELECT
        @StartMonth AS MonthStart

    UNION ALL

    SELECT
        DATEADD(MONTH, 1, MonthStart)

    FROM MonthlyCalendar

    WHERE DATEADD(MONTH, 1, MonthStart) < @EndMonth
),

--------------------------------------------------
-- CURRENCY DIMENSION
--------------------------------------------------

Currencies AS
(
    SELECT CurrencyCode

    FROM
    (
        VALUES
            ('TRY'),
            ('USD'),
            ('EUR')

    ) AS C(CurrencyCode)
),

--------------------------------------------------
-- MONTH AND CURRENCY COMBINATIONS
--------------------------------------------------

MonthlyDimensions AS
(
    SELECT

        M.MonthStart,
        C.CurrencyCode

    FROM MonthlyCalendar AS M

    CROSS JOIN Currencies AS C
),

--------------------------------------------------
-- BASE SHIPMENT DATA
--------------------------------------------------

ShipmentData AS
(
    SELECT

        ShipmentId,
        OrderId,

        CurrencyCode,
        ShipmentStatus,

        PackageCount,
        PackageWeightKg,

        TotalShippedQuantity,
        TotalDeliveredQuantity,
        TotalReturnedQuantity,

        ShippingCharge,
        ActualShippingCost,
        ShippingGrossProfit,

        EstimatedDeliveryEndDate,

        CreatedAt,
        ShippedAt,
        DeliveredAt,
        ReturningAt,
        ReturnedAt,
        CancelledAt

    FROM dbo.vw_ShipmentOverview
),

--------------------------------------------------
-- SHIPMENT EVENT DATA
--------------------------------------------------

ShipmentEvents AS
(
    --------------------------------------------------
    -- SHIPMENT CREATION EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        CreatedAt AS EventAt,

        'CREATED' AS EventType,

        CAST(0 AS BIGINT) AS ProductQuantity,

        CAST(0 AS BIGINT) AS PackageQuantity,

        CAST(0 AS DECIMAL(19, 3)) AS WeightKg,

        CAST(NULL AS DECIMAL(19, 2)) AS EventCost,

        CAST(NULL AS DECIMAL(19, 2)) AS EventCharge,

        CAST(NULL AS BIGINT) AS DeliverySeconds,

        CAST(NULL AS INT) AS IsOnTimeDelivery

    FROM ShipmentData

    UNION ALL

    --------------------------------------------------
    -- DISPATCH EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        ShippedAt,

        'DISPATCHED',

        CAST(TotalShippedQuantity AS BIGINT),

        CAST(PackageCount AS BIGINT),

        CAST(PackageWeightKg AS DECIMAL(19, 3)),

        ActualShippingCost,

        ShippingCharge,

        NULL,

        NULL

    FROM ShipmentData

    WHERE ShippedAt IS NOT NULL

    UNION ALL

    --------------------------------------------------
    -- DELIVERY EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        DeliveredAt,

        'DELIVERED',

        CAST(TotalDeliveredQuantity AS BIGINT),

        0,

        0,

        NULL,

        NULL,

        DATEDIFF_BIG
        (
            SECOND,
            ShippedAt,
            DeliveredAt
        ),

        CASE

            WHEN EstimatedDeliveryEndDate IS NULL
                THEN NULL

            WHEN CAST(DeliveredAt AS DATE)
                 <= EstimatedDeliveryEndDate
                THEN 1

            ELSE 0

        END

    FROM ShipmentData

    WHERE DeliveredAt IS NOT NULL

    UNION ALL

    --------------------------------------------------
    -- RETURN INITIATION EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        ReturningAt,

        'RETURN_INITIATED',

        0,
        0,
        0,

        NULL,
        NULL,
        NULL,
        NULL

    FROM ShipmentData

    WHERE ReturningAt IS NOT NULL

    UNION ALL

    --------------------------------------------------
    -- RETURN COMPLETION EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        ReturnedAt,

        'RETURNED',

        CAST(TotalReturnedQuantity AS BIGINT),

        0,
        0,

        NULL,
        NULL,
        NULL,
        NULL

    FROM ShipmentData

    WHERE ReturnedAt IS NOT NULL

    UNION ALL

    --------------------------------------------------
    -- CANCELLATION EVENTS
    --------------------------------------------------

    SELECT

        ShipmentId,
        OrderId,
        CurrencyCode,

        CancelledAt,

        'CANCELLED',

        0,
        0,
        0,

        NULL,
        NULL,
        NULL,
        NULL

    FROM ShipmentData

    WHERE CancelledAt IS NOT NULL
),

--------------------------------------------------
-- MONTHLY EVENT AGGREGATION
--------------------------------------------------

MonthlyEventMetrics AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(EventAt),
            MONTH(EventAt),
            1

        ) AS MonthStart,

        CurrencyCode,

        --------------------------------------------------
        -- SHIPMENT VOLUME
        --------------------------------------------------

        SUM
        (
            CASE WHEN EventType = 'CREATED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CreatedShipments,

        SUM
        (
            CASE WHEN EventType = 'DISPATCHED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DispatchedShipments,

        SUM
        (
            CASE WHEN EventType = 'DELIVERED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS DeliveredShipments,

        SUM
        (
            CASE WHEN EventType = 'RETURN_INITIATED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ReturnInitiatedShipments,

        SUM
        (
            CASE WHEN EventType = 'RETURNED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ReturnedShipments,

        SUM
        (
            CASE WHEN EventType = 'CANCELLED'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CancelledShipments,

        COUNT
        (
            DISTINCT CASE
                WHEN EventType = 'DISPATCHED'
                    THEN OrderId
            END
        ) AS DispatchedOrders,

        --------------------------------------------------
        -- PRODUCT AND PACKAGE QUANTITIES
        --------------------------------------------------

        SUM
        (
            CASE WHEN EventType = 'DISPATCHED'
                THEN ProductQuantity
                ELSE 0
            END
        ) AS ShippedProductQuantity,

        SUM
        (
            CASE WHEN EventType = 'DELIVERED'
                THEN ProductQuantity
                ELSE 0
            END
        ) AS DeliveredProductQuantity,

        SUM
        (
            CASE WHEN EventType = 'RETURNED'
                THEN ProductQuantity
                ELSE 0
            END
        ) AS ReturnedProductQuantity,

        SUM(PackageQuantity)
            AS DispatchedPackages,

        SUM(WeightKg)
            AS DispatchedWeightKg,

        --------------------------------------------------
        -- DELIVERY PERFORMANCE
        --------------------------------------------------

        AVG
        (
            CAST(DeliverySeconds AS DECIMAL(19, 2))

        ) AS AverageDeliverySeconds,

        MIN(DeliverySeconds)
            AS FastestDeliverySeconds,

        MAX(DeliverySeconds)
            AS SlowestDeliverySeconds,

        SUM
        (
            CASE WHEN IsOnTimeDelivery = 1
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS OnTimeDeliveries,

        SUM
        (
            CASE WHEN IsOnTimeDelivery = 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS LateDeliveries,

        --------------------------------------------------
        -- FINANCIAL PERFORMANCE
        --------------------------------------------------

        SUM(EventCharge)
            AS DispatchedShippingCharges,

        SUM(EventCost)
            AS KnownDispatchedShippingCost,

        AVG(EventCost)
            AS AverageDispatchedShippingCost,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCost IS NOT NULL

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS ShipmentsWithKnownCost,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCost IS NULL

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS ShipmentsWithUnknownCost,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCost IS NOT NULL

                    THEN ProductQuantity

                ELSE 0

            END
        ) AS KnownCostProductQuantity,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCost IS NOT NULL

                    THEN EventCharge

            END
        ) AS KnownCostShippingCharges,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCharge = 0

                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS FreeShippingShipments,

        SUM
        (
            CASE

                WHEN EventType = 'DISPATCHED'
                     AND EventCharge = 0

                    THEN EventCost

            END
        ) AS KnownFreeShippingCost

    FROM ShipmentEvents

    WHERE EventAt >= @StartMonth
      AND EventAt < @EndMonth
      AND EventAt <= @CurrentDateTime

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(EventAt),
            MONTH(EventAt),
            1
        ),

        CurrencyCode
),

--------------------------------------------------
-- DISPATCH COHORT METRICS
--------------------------------------------------

DispatchCohortMetrics AS
(
    SELECT

        DATEFROMPARTS
        (
            YEAR(ShippedAt),
            MONTH(ShippedAt),
            1

        ) AS MonthStart,

        CurrencyCode,

        COUNT_BIG(*) AS CohortDispatchedShipments,

        SUM
        (
            CASE

                WHEN DeliveredAt <= @CurrentDateTime
                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS CohortDeliveredShipments,

        SUM
        (
            CASE

                WHEN ReturnedAt <= @CurrentDateTime
                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END
        ) AS CohortReturnedShipments,

        SUM
        (
            CAST(TotalShippedQuantity AS BIGINT)

        ) AS CohortShippedQuantity,

        SUM
        (
            CASE

                WHEN ReturnedAt <= @CurrentDateTime
                    THEN CAST(TotalReturnedQuantity AS BIGINT)

                ELSE 0

            END
        ) AS CohortReturnedQuantity

    FROM ShipmentData

    WHERE ShippedAt >= @StartMonth
      AND ShippedAt < @EndMonth
      AND ShippedAt <= @CurrentDateTime

    GROUP BY

        DATEFROMPARTS
        (
            YEAR(ShippedAt),
            MONTH(ShippedAt),
            1
        ),

        CurrencyCode
),

--------------------------------------------------
-- COMPLETE MONTHLY DATASET
--------------------------------------------------

MonthlyData AS
(
    SELECT

        D.MonthStart,

        YEAR(D.MonthStart) AS ReportYear,

        MONTH(D.MonthStart) AS ReportMonth,

        D.CurrencyCode,

        COALESCE(M.CreatedShipments, 0)
            AS CreatedShipments,

        COALESCE(M.DispatchedShipments, 0)
            AS DispatchedShipments,

        COALESCE(M.DeliveredShipments, 0)
            AS DeliveredShipments,

        COALESCE(M.ReturnInitiatedShipments, 0)
            AS ReturnInitiatedShipments,

        COALESCE(M.ReturnedShipments, 0)
            AS ReturnedShipments,

        COALESCE(M.CancelledShipments, 0)
            AS CancelledShipments,

        COALESCE(M.DispatchedOrders, 0)
            AS DispatchedOrders,

        COALESCE(M.ShippedProductQuantity, 0)
            AS ShippedProductQuantity,

        COALESCE(M.DeliveredProductQuantity, 0)
            AS DeliveredProductQuantity,

        COALESCE(M.ReturnedProductQuantity, 0)
            AS ReturnedProductQuantity,

        COALESCE(M.DispatchedPackages, 0)
            AS DispatchedPackages,

        M.DispatchedWeightKg,

        M.AverageDeliverySeconds,
        M.FastestDeliverySeconds,
        M.SlowestDeliverySeconds,

        COALESCE(M.OnTimeDeliveries, 0)
            AS OnTimeDeliveries,

        COALESCE(M.LateDeliveries, 0)
            AS LateDeliveries,

        COALESCE(M.DispatchedShippingCharges, 0)
            AS DispatchedShippingCharges,

        M.KnownDispatchedShippingCost,

        M.AverageDispatchedShippingCost,

        COALESCE(M.ShipmentsWithKnownCost, 0)
            AS ShipmentsWithKnownCost,

        COALESCE(M.ShipmentsWithUnknownCost, 0)
            AS ShipmentsWithUnknownCost,

        COALESCE(M.KnownCostProductQuantity, 0)
            AS KnownCostProductQuantity,

        M.KnownCostShippingCharges,

        COALESCE(M.FreeShippingShipments, 0)
            AS FreeShippingShipments,

        M.KnownFreeShippingCost,

        COALESCE(C.CohortDispatchedShipments, 0)
            AS CohortDispatchedShipments,

        COALESCE(C.CohortDeliveredShipments, 0)
            AS CohortDeliveredShipments,

        COALESCE(C.CohortReturnedShipments, 0)
            AS CohortReturnedShipments,

        COALESCE(C.CohortShippedQuantity, 0)
            AS CohortShippedQuantity,

        COALESCE(C.CohortReturnedQuantity, 0)
            AS CohortReturnedQuantity

    FROM MonthlyDimensions AS D

    LEFT JOIN MonthlyEventMetrics AS M

        ON D.MonthStart = M.MonthStart

        AND D.CurrencyCode COLLATE Latin1_General_100_BIN2
            = M.CurrencyCode COLLATE Latin1_General_100_BIN2

    LEFT JOIN DispatchCohortMetrics AS C

        ON D.MonthStart = C.MonthStart

        AND D.CurrencyCode COLLATE Latin1_General_100_BIN2
            = C.CurrencyCode COLLATE Latin1_General_100_BIN2
),

--------------------------------------------------
-- MONTHLY PERFORMANCE RATES
--------------------------------------------------

MonthlyPerformance AS
(
    SELECT

        *,

        CAST
        (
            CohortDeliveredShipments * 100.0

            / NULLIF(CohortDispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS CohortDeliverySuccessRate,

        CAST
        (
            CohortReturnedShipments * 100.0

            / NULLIF(CohortDispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS CohortShipmentReturnRate,

        CAST
        (
            CohortReturnedQuantity * 100.0

            / NULLIF(CohortShippedQuantity, 0)

            AS DECIMAL(9, 2)

        ) AS CohortProductReturnRate,

        CAST
        (
            OnTimeDeliveries * 100.0

            / NULLIF
            (
                OnTimeDeliveries + LateDeliveries,
                0
            )

            AS DECIMAL(9, 2)

        ) AS OnTimeDeliveryRate,

        CAST
        (
            ShipmentsWithKnownCost * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS ShippingCostCoverageRate,

        CAST
        (
            CAST(KnownDispatchedShippingCost AS DECIMAL(28, 2))

            / NULLIF(KnownCostProductQuantity, 0)

            AS DECIMAL(19, 2)

        ) AS ShippingCostPerProduct,

        CAST
        (
            CAST(KnownCostShippingCharges AS DECIMAL(28, 2))

            -

            CAST(KnownDispatchedShippingCost AS DECIMAL(28, 2))

            AS DECIMAL(28, 2)

        ) AS KnownShippingGrossProfit,

        CAST
        (
            FreeShippingShipments * 100.0

            / NULLIF(DispatchedShipments, 0)

            AS DECIMAL(9, 2)

        ) AS FreeShippingRate

    FROM MonthlyData
),

--------------------------------------------------
-- HISTORICAL TREND CALCULATIONS
--------------------------------------------------

TrendMetrics AS
(
    SELECT

        *,

        --------------------------------------------------
        -- PREVIOUS MONTH METRICS
        --------------------------------------------------

        LAG(CreatedShipments) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY MonthStart

        ) AS PreviousMonthCreatedShipments,

        LAG(DispatchedShipments) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY MonthStart

        ) AS PreviousMonthDispatchedShipments,

        LAG(DeliveredShipments) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY MonthStart

        ) AS PreviousMonthDeliveredShipments,

        LAG
        (
            CASE

                WHEN ShippingCostCoverageRate = 100
                    THEN KnownDispatchedShippingCost

                WHEN DispatchedShipments = 0
                    THEN 0

            END

        ) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY MonthStart

        ) AS PreviousMonthShippingCost,

        --------------------------------------------------
        -- THREE MONTH MOVING AVERAGE
        --------------------------------------------------

        AVG
        (
            CAST(DispatchedShipments AS DECIMAL(19, 2))

        ) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW

        ) AS ThreeMonthAverageDispatchedShipments,

        COUNT(*) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY MonthStart

            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW

        ) AS MovingAverageMonthCount,

        --------------------------------------------------
        -- YEAR TO DATE METRICS
        --------------------------------------------------

        SUM(DispatchedShipments) OVER
        (
            PARTITION BY CurrencyCode, ReportYear

            ORDER BY MonthStart

            ROWS UNBOUNDED PRECEDING

        ) AS YTDDispatchedShipments,

        SUM(DeliveredShipments) OVER
        (
            PARTITION BY CurrencyCode, ReportYear

            ORDER BY MonthStart

            ROWS UNBOUNDED PRECEDING

        ) AS YTDDeliveredShipments,

        SUM(ReturnedShipments) OVER
        (
            PARTITION BY CurrencyCode, ReportYear

            ORDER BY MonthStart

            ROWS UNBOUNDED PRECEDING

        ) AS YTDReturnedShipments,

        SUM
        (
            COALESCE(KnownDispatchedShippingCost, 0)

        ) OVER
        (
            PARTITION BY CurrencyCode, ReportYear

            ORDER BY MonthStart

            ROWS UNBOUNDED PRECEDING

        ) AS YTDKnownShippingCost,

        SUM(ShipmentsWithUnknownCost) OVER
        (
            PARTITION BY CurrencyCode, ReportYear

            ORDER BY MonthStart

            ROWS UNBOUNDED PRECEDING

        ) AS YTDShipmentsWithUnknownCost

    FROM MonthlyPerformance
),

--------------------------------------------------
-- MONTH OVER MONTH GROWTH
--------------------------------------------------

GrowthMetrics AS
(
    SELECT

        *,

        CAST
        (
            (
                DispatchedShipments
                - PreviousMonthDispatchedShipments

            ) * 100.0

            / NULLIF(PreviousMonthDispatchedShipments, 0)

            AS DECIMAL(19, 2)

        ) AS DispatchGrowthRate,

        CAST
        (
            (
                DeliveredShipments
                - PreviousMonthDeliveredShipments

            ) * 100.0

            / NULLIF(PreviousMonthDeliveredShipments, 0)

            AS DECIMAL(19, 2)

        ) AS DeliveryGrowthRate,

        CASE

            WHEN ShippingCostCoverageRate = 100
                 OR DispatchedShipments = 0

            THEN CAST
            (
                (
                    CAST
                    (
                        COALESCE(KnownDispatchedShippingCost, 0)
                        AS DECIMAL(28, 2)
                    )

                    -

                    CAST
                    (
                        PreviousMonthShippingCost
                        AS DECIMAL(28, 2)
                    )

                ) * 100.0

                / NULLIF
                (
                    CAST
                    (
                        PreviousMonthShippingCost
                        AS DECIMAL(28, 2)
                    ),
                    0
                )

                AS DECIMAL(19, 2)
            )

        END AS ShippingCostGrowthRate

    FROM TrendMetrics
)

--------------------------------------------------
-- FINAL SHIPPING TREND REPORT
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- REPORT PERIOD
    --------------------------------------------------

    MonthStart,
    ReportYear,
    ReportMonth,
    CurrencyCode,

    CASE

        WHEN MonthStart = @CurrentMonth
            THEN 'CURRENT_PARTIAL_MONTH'

        ELSE 'COMPLETED_MONTH'

    END AS ReportingPeriodStatus,

    --------------------------------------------------
    -- MONTHLY SHIPMENT VOLUME
    --------------------------------------------------

    CreatedShipments,
    DispatchedShipments,
    DeliveredShipments,

    ReturnInitiatedShipments,
    ReturnedShipments,
    CancelledShipments,

    DispatchedOrders,

    --------------------------------------------------
    -- PRODUCT AND PACKAGE METRICS
    --------------------------------------------------

    ShippedProductQuantity,
    DeliveredProductQuantity,
    ReturnedProductQuantity,

    DispatchedPackages,
    DispatchedWeightKg,

    --------------------------------------------------
    -- DELIVERY PERFORMANCE
    --------------------------------------------------

    CAST
    (
        AverageDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS AverageDeliveryHours,

    CAST
    (
        FastestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS FastestDeliveryHours,

    CAST
    (
        SlowestDeliverySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS SlowestDeliveryHours,

    OnTimeDeliveries,
    LateDeliveries,
    OnTimeDeliveryRate,

    --------------------------------------------------
    -- DISPATCH COHORT PERFORMANCE
    --------------------------------------------------

    CohortDispatchedShipments,
    CohortDeliveredShipments,
    CohortReturnedShipments,

    CohortDeliverySuccessRate,
    CohortShipmentReturnRate,
    CohortProductReturnRate,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE
    --------------------------------------------------

    DispatchedShippingCharges,
    KnownDispatchedShippingCost,

    CAST
    (
        AverageDispatchedShippingCost
        AS DECIMAL(19, 2)

    ) AS AverageDispatchedShippingCost,

    KnownShippingGrossProfit,

    ShippingCostPerProduct,

    ShipmentsWithKnownCost,
    ShipmentsWithUnknownCost,
    ShippingCostCoverageRate,

    FreeShippingShipments,
    KnownFreeShippingCost,
    FreeShippingRate,

    --------------------------------------------------
    -- PREVIOUS MONTH COMPARISON
    --------------------------------------------------

    PreviousMonthCreatedShipments,
    PreviousMonthDispatchedShipments,
    PreviousMonthDeliveredShipments,
    PreviousMonthShippingCost,

    DispatchGrowthRate,
    DeliveryGrowthRate,
    ShippingCostGrowthRate,

    --------------------------------------------------
    -- MOVING AVERAGE
    --------------------------------------------------

    CASE

        WHEN MovingAverageMonthCount = 3

            THEN CAST
            (
                ThreeMonthAverageDispatchedShipments
                AS DECIMAL(19, 2)
            )

    END AS ThreeMonthAverageDispatchedShipments,

    --------------------------------------------------
    -- YEAR TO DATE PERFORMANCE
    --------------------------------------------------

    YTDDispatchedShipments,
    YTDDeliveredShipments,
    YTDReturnedShipments,

    YTDKnownShippingCost,
    YTDShipmentsWithUnknownCost,

    CASE

        WHEN DATEFROMPARTS(ReportYear, 1, 1) < @StartMonth

            THEN 'PARTIAL_YEAR_COVERAGE'

        ELSE 'FULL_YTD_COVERAGE'

    END AS YTDCoverageStatus,

    --------------------------------------------------
    -- SHIPMENT VOLUME TREND
    --------------------------------------------------

    CASE

        WHEN MonthStart = @CurrentMonth
            THEN 'PARTIAL_MONTH_MONITORING'

        WHEN PreviousMonthDispatchedShipments IS NULL
            THEN 'NO_COMPARISON_DATA'

        WHEN DispatchedShipments = 0
             AND PreviousMonthDispatchedShipments = 0

            THEN 'NO_DISPATCH_ACTIVITY'

        WHEN PreviousMonthDispatchedShipments = 0
             AND DispatchedShipments > 0

            THEN 'NEW_DISPATCH_ACTIVITY'

        WHEN DispatchGrowthRate >= 20
            THEN 'STRONG_GROWTH'

        WHEN DispatchGrowthRate > 0
            THEN 'MODERATE_GROWTH'

        WHEN DispatchGrowthRate = 0
            THEN 'STABLE'

        WHEN DispatchGrowthRate <= -20
            THEN 'SIGNIFICANT_DECLINE'

        ELSE 'MODERATE_DECLINE'

    END AS ShipmentVolumeTrend,

    --------------------------------------------------
    -- FINANCIAL DATA STATUS
    --------------------------------------------------

    CASE

        WHEN DispatchedShipments = 0
            THEN 'NO_DISPATCH_ACTIVITY'

        WHEN ShipmentsWithKnownCost = 0
            THEN 'NO_COST_DATA'

        WHEN ShipmentsWithUnknownCost > 0
            THEN 'INCOMPLETE_COST_DATA'

        ELSE 'COMPLETE_COST_DATA'

    END AS FinancialDataStatus,

    --------------------------------------------------
    -- REPORT INFORMATION
    --------------------------------------------------

    @CurrentDateTime AS ReportGeneratedAt

FROM GrowthMetrics

ORDER BY

    CurrencyCode,
    MonthStart

OPTION (MAXRECURSION 100);
GO