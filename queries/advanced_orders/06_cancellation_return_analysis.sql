USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 06
-- CANCELLATION AND RETURN ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. ANALYSIS PARAMETERS
--------------------------------------------------

DECLARE @CurrencyCode CHAR(3) = 'TRY';

DECLARE @HighCancellationRate DECIMAL(5,2) = 20.00;
DECLARE @HighReturnRate DECIMAL(5,2) = 10.00;

DECLARE @MinimumOrderCount INT = 10;
DECLARE @MinimumShippedQuantity INT = 10;
DECLARE @MinimumDeliveredOrders INT = 10;

DROP TABLE IF EXISTS #ClosureAnalysis;
DROP TABLE IF EXISTS #ProductClosureAnalysis;


--------------------------------------------------
-- 02. CANCELLATION AND RETURN BASE DATA
--------------------------------------------------

SELECT *

INTO #ClosureAnalysis

FROM dbo.vw_OrderCancellationReturnSummary

WHERE CurrencyCode = @CurrencyCode;


--------------------------------------------------
-- 03. EXECUTIVE CANCELLATION AND RETURN OVERVIEW
--------------------------------------------------

SELECT

    CurrencyCode,

    TotalOrders,

    CancelledOrders,

    ReturnedOrders,

    HistoricallyDeliveredOrders,

    CancellationRate,

    OrderReturnRate,

    ProductReturnRate,

    CancelledOrderValue,

    ReturnedOrderValue,

    ClosedUnsuccessfulOrderValue,

    UnrealizedNetProductRevenue,

    UnrealizedGrossProfit,

    ReleasedReservationQuantity,

    RestockedQuantity,

    RecoveredInventoryCost,

    InconsistentClosedOrders

FROM dbo.vw_CompanyOrderSummary

WHERE CurrencyCode = @CurrencyCode;


--------------------------------------------------
-- 04. CANCELLATION AND RETURN REASON ANALYSIS
--------------------------------------------------

;WITH ReasonAggregation AS
(
    SELECT

        ClosureType,

        COALESCE
        (
            NULLIF(TRIM(ClosureReason), N''),
            N'Unknown'
        ) AS ClosureReason,

        COUNT_BIG(*) AS AffectedOrders,

        COUNT(DISTINCT CustomerId)
            AS AffectedCustomers,

        SUM(TotalOrderedQuantity)
            AS AffectedProductQuantity,

        SUM(ClosedUnsuccessfulOrderValue)
            AS AffectedOrderValue,

        SUM(UnrealizedNetProductRevenue)
            AS UnrealizedNetRevenue,

        SUM(UnrealizedGrossProfit)
            AS UnrealizedGrossProfit,

        AVG(TotalClosureDurationHours)
            AS AverageClosureDurationHours

    FROM #ClosureAnalysis

    GROUP BY

        ClosureType,

        COALESCE
        (
            NULLIF(TRIM(ClosureReason), N''),
            N'Unknown'
        )
)

SELECT

    @CurrencyCode AS CurrencyCode,

    RA.*,

    CAST
    (
        AffectedOrders * 100.0

        / NULLIF
        (
            SUM(AffectedOrders) OVER
            (
                PARTITION BY ClosureType
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS ReasonFrequencyPercentage,

    CAST
    (
        AffectedOrderValue * 100.0

        / NULLIF
        (
            SUM(AffectedOrderValue) OVER
            (
                PARTITION BY ClosureType
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS FinancialImpactPercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY ClosureType

        ORDER BY AffectedOrders DESC

    ) AS ReasonFrequencyRank

FROM ReasonAggregation AS RA

ORDER BY

    ClosureType,

    ReasonFrequencyRank,

    AffectedOrderValue DESC;


--------------------------------------------------
-- 05. CLOSURE STAGE ANALYSIS
--------------------------------------------------

SELECT

    ClosureType,

    ClosureStage,

    StatusBeforeClosure,

    COUNT_BIG(*) AS AffectedOrders,

    SUM(TotalOrderedQuantity)
        AS AffectedQuantity,

    SUM(ClosedUnsuccessfulOrderValue)
        AS AffectedOrderValue,

    SUM(UnrealizedGrossProfit)
        AS UnrealizedGrossProfit,

    SUM(HistoricallyReservedQuantity)
        AS HistoricallyReservedQuantity,

    SUM(ReleasedReservationQuantity)
        AS ReleasedReservationQuantity,

    SUM(RestockedQuantity)
        AS RestockedQuantity,

    CAST
    (
        AVG(TotalClosureDurationHours)
        AS DECIMAL(19,2)

    ) AS AverageClosureDurationHours

FROM #ClosureAnalysis

GROUP BY

    ClosureType,

    ClosureStage,

    StatusBeforeClosure

ORDER BY

    ClosureType,

    AffectedOrders DESC;


--------------------------------------------------
-- 06. PRODUCT CANCELLATION AND RETURN METRICS
--------------------------------------------------

;WITH ProductAggregation AS
(
    SELECT

        ProductId,

        COUNT(DISTINCT OrderId)
            AS TotalOrders,

        COUNT
        (
            DISTINCT CASE
                WHEN OrderStatus = 'CANCELLED'
                    THEN OrderId
            END
        ) AS CancelledOrders,

        COUNT
        (
            DISTINCT CASE
                WHEN ReturnedQuantity > 0
                    THEN OrderId
            END
        ) AS ReturnedOrders,

        SUM(CAST(OrderedQuantity AS BIGINT))
            AS OrderedQuantity,

        SUM(CAST(CancelledQuantity AS BIGINT))
            AS CancelledQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS ShippedQuantity,

        SUM(CAST(ReturnedQuantity AS BIGINT))
            AS ReturnedQuantity,

        SUM(CancelledLineAmount)
            AS CancelledLineValue,

        SUM(ReturnedLineAmount)
            AS ReturnedLineValue,

        SUM(ReturnedNetRevenue)
            AS ReturnedNetRevenue,

        SUM(ReturnedProductCost)
            AS ReturnedProductCost

    FROM dbo.vw_OrderItemDetails

    WHERE CurrencyCode = @CurrencyCode

    GROUP BY ProductId
)

SELECT

    @CurrencyCode AS CurrencyCode,

    ProductId,

    ProductName,

    SKU,

    CategoryName,

    IsProductActive,

    TotalOrders,

    CancelledOrders,

    ReturnedOrders,

    OrderedQuantity,

    CancelledQuantity,

    ShippedQuantity,

    ReturnedQuantity,

    CancelledLineValue,

    ReturnedLineValue,

    ReturnedNetRevenue,

    ReturnedProductCost,

    CancellationRate,

    ReturnRate,

    --------------------------------------------------
    -- SAMPLE RELIABILITY
    --------------------------------------------------

    CASE

        WHEN TotalOrders < @MinimumOrderCount
            THEN 'LIMITED_SAMPLE'

        ELSE 'SUFFICIENT_SAMPLE'

    END AS CancellationSampleStatus,

    CASE

        WHEN ShippedQuantity = 0
            THEN 'NO_SHIPMENT_DATA'

        WHEN ShippedQuantity < @MinimumShippedQuantity
            THEN 'LIMITED_SAMPLE'

        ELSE 'SUFFICIENT_SAMPLE'

    END AS ReturnSampleStatus,

    --------------------------------------------------
    -- PRODUCT RISK CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN CancelledQuantity = 0
         AND ReturnedQuantity = 0
            THEN 'NO_OBSERVED_CLOSURE'

        WHEN ReturnRate >= @HighReturnRate
         AND ShippedQuantity >= @MinimumShippedQuantity
            THEN 'HIGH_RETURN_RISK'

        WHEN CancellationRate >= @HighCancellationRate
         AND TotalOrders >= @MinimumOrderCount
            THEN 'HIGH_CANCELLATION_RISK'

        WHEN
        (
            ReturnedQuantity > 0

            AND ShippedQuantity < @MinimumShippedQuantity
        )
        OR
        (
            CancelledQuantity > 0

            AND TotalOrders < @MinimumOrderCount
        )
            THEN 'LIMITED_SAMPLE_REVIEW'

        ELSE 'MONITOR'

    END AS ProductRiskStatus

INTO #ProductClosureAnalysis

FROM
(
    SELECT

        P.ProductId,

        P.ProductName,

        P.SKU,

        C.CategoryName,

        P.IsActive AS IsProductActive,

        PA.TotalOrders,

        PA.CancelledOrders,

        PA.ReturnedOrders,

        PA.OrderedQuantity,

        PA.CancelledQuantity,

        PA.ShippedQuantity,

        PA.ReturnedQuantity,

        PA.CancelledLineValue,

        PA.ReturnedLineValue,

        PA.ReturnedNetRevenue,

        PA.ReturnedProductCost,

        CAST
        (
            PA.CancelledQuantity * 100.0
            / NULLIF(PA.OrderedQuantity, 0)

            AS DECIMAL(19,2)

        ) AS CancellationRate,

        CAST
        (
            PA.ReturnedQuantity * 100.0
            / NULLIF(PA.ShippedQuantity, 0)

            AS DECIMAL(19,2)

        ) AS ReturnRate

    FROM ProductAggregation AS PA

    INNER JOIN dbo.Products AS P
        ON PA.ProductId = P.ProductId

    INNER JOIN dbo.Categories AS C
        ON P.CategoryId = C.CategoryId

) AS PM;


--------------------------------------------------
-- 07. PRODUCT CANCELLATION AND RETURN REPORT
--------------------------------------------------

SELECT

    ProductId,

    ProductName,

    CategoryName,

    TotalOrders,

    OrderedQuantity,

    CancelledQuantity,

    CancellationRate,

    ShippedQuantity,

    ReturnedQuantity,

    ReturnRate,

    CancelledLineValue,

    ReturnedLineValue,

    CancellationSampleStatus,

    ReturnSampleStatus,

    ProductRiskStatus,

    CASE ProductRiskStatus

        WHEN 'HIGH_RETURN_RISK'
            THEN 'INVESTIGATE_PRODUCT_QUALITY'

        WHEN 'HIGH_CANCELLATION_RISK'
            THEN 'REVIEW_ORDER_PROCESS'

        WHEN 'LIMITED_SAMPLE_REVIEW'
            THEN 'COLLECT_MORE_DATA'

        ELSE 'MONITOR_PERFORMANCE'

    END AS RecommendedAction

FROM #ProductClosureAnalysis

WHERE CancelledQuantity > 0

   OR ReturnedQuantity > 0

ORDER BY

    ReturnedLineValue DESC,

    CancelledLineValue DESC,

    ProductId;


--------------------------------------------------
-- 08. CUSTOMER CANCELLATION AND RETURN ANALYSIS
--------------------------------------------------

SELECT

    CustomerId,

    CustomerEmail,

    CurrencyCode,

    TotalOrders,

    CompletedOrders,

    ActiveOrders,

    CancelledOrders,

    ReturnedOrders,

    HistoricallyDeliveredOrders,

    CancellationRate,

    OrderReturnRate,

    CompletedOrderValue,

    CancelledOrderValue,

    ReturnedOrderValue,

    CASE

        WHEN CancelledOrders = 0
         AND ReturnedOrders = 0
            THEN 'NO_CLOSURE_HISTORY'

        WHEN OrderReturnRate >= @HighReturnRate
         AND HistoricallyDeliveredOrders >=
             @MinimumDeliveredOrders
            THEN 'HIGH_RETURN_FREQUENCY'

        WHEN CancellationRate >= @HighCancellationRate
         AND TotalOrders >= @MinimumOrderCount
            THEN 'HIGH_CANCELLATION_FREQUENCY'

        WHEN TotalOrders < @MinimumOrderCount

          OR
          (
              ReturnedOrders > 0

              AND HistoricallyDeliveredOrders <
                  @MinimumDeliveredOrders
          )

            THEN 'LIMITED_SAMPLE_REVIEW'

        ELSE 'MONITOR'

    END AS CustomerClosureSegment

FROM dbo.vw_CustomerOrderSummary

WHERE CurrencyCode = @CurrencyCode

ORDER BY

    ReturnedOrderValue DESC,

    CancelledOrderValue DESC,

    CustomerId;


--------------------------------------------------
-- 09. GEOGRAPHIC CANCELLATION AND RETURN ANALYSIS
--------------------------------------------------

;WITH GeographicAggregation AS
(
    SELECT

        COALESCE(ShippingCountry, N'Unknown')
            AS Country,

        COUNT_BIG(*) AS TotalOrders,

        SUM(CAST(IsCancelledOrder AS BIGINT))
            AS CancelledOrders,

        SUM(CAST(IsReturnedOrder AS BIGINT))
            AS ReturnedOrders,

        SUM
        (
            CASE WHEN DeliveredAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyDeliveredOrders,

        SUM(CancelledOrderAmount)
            AS CancelledOrderValue,

        SUM(ReturnedOrderAmount)
            AS ReturnedOrderValue,

        SUM(TotalAmount)
            AS TotalPlacedOrderValue

    FROM dbo.vw_OrderOverview

    WHERE CurrencyCode = @CurrencyCode

    GROUP BY COALESCE(ShippingCountry, N'Unknown')
)

SELECT

    @CurrencyCode AS CurrencyCode,

    GA.*,

    CAST
    (
        CancelledOrders * 100.0
        / NULLIF(TotalOrders, 0)

        AS DECIMAL(19,2)

    ) AS CancellationRate,

    CAST
    (
        ReturnedOrders * 100.0
        / NULLIF(HistoricallyDeliveredOrders, 0)

        AS DECIMAL(19,2)

    ) AS ReturnRate,

    CAST
    (
        (
            CancelledOrderValue
            + ReturnedOrderValue
        ) * 100.0

        / NULLIF(TotalPlacedOrderValue, 0)

        AS DECIMAL(19,2)

    ) AS ClosedOrderValuePercentage

FROM GeographicAggregation AS GA

ORDER BY

    CancelledOrders + ReturnedOrders DESC,

    Country;


--------------------------------------------------
-- 10. MONTHLY CLOSURE TRENDS
--------------------------------------------------

;WITH MonthlyClosure AS
(
    SELECT

        DATEFROMPARTS
        (
            ClosureYear,
            ClosureMonth,
            1

        ) AS ReportingMonth,

        SUM
        (
            CASE WHEN ClosureType = 'CANCELLATION'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS CancelledOrders,

        SUM
        (
            CASE WHEN ClosureType = 'RETURN'
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS ReturnedOrders,

        SUM(CancelledOrderValue)
            AS CancelledOrderValue,

        SUM(ReturnedOrderValue)
            AS ReturnedOrderValue,

        SUM(UnrealizedGrossProfit)
            AS UnrealizedGrossProfit,

        SUM(ReleasedReservationQuantity)
            AS ReleasedReservationQuantity,

        SUM(RestockedQuantity)
            AS RestockedQuantity

    FROM #ClosureAnalysis

    WHERE ClosureDate IS NOT NULL

    GROUP BY

        ClosureYear,

        ClosureMonth
)

SELECT

    @CurrencyCode AS CurrencyCode,

    MC.*,

    CancelledOrders + ReturnedOrders
        AS TotalClosedOrders,

    SUM(CancelledOrders) OVER
    (
        PARTITION BY YEAR(ReportingMonth)

        ORDER BY ReportingMonth

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS YearToDateCancelledOrders,

    SUM(ReturnedOrders) OVER
    (
        PARTITION BY YEAR(ReportingMonth)

        ORDER BY ReportingMonth

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS YearToDateReturnedOrders,

    SUM(UnrealizedGrossProfit) OVER
    (
        PARTITION BY YEAR(ReportingMonth)

        ORDER BY ReportingMonth

        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW

    ) AS YearToDateUnrealizedGrossProfit

FROM MonthlyClosure AS MC

ORDER BY ReportingMonth;


--------------------------------------------------
-- 11. FINANCIAL IMPACT SUMMARY
--------------------------------------------------

SELECT

    @CurrencyCode AS CurrencyCode,

    ClosureType,

    COUNT_BIG(*) AS TotalClosedOrders,

    SUM(ClosedUnsuccessfulOrderValue)
        AS AffectedOrderValue,

    SUM(UnrealizedNetProductRevenue)
        AS UnrealizedNetProductRevenue,

    SUM(UnrealizedGrossProfit)
        AS UnrealizedGrossProfit,

    SUM(RecoveredInventoryCost)
        AS RecoveredInventoryCost,

    CAST
    (
        AVG
        (
            CAST
            (
                ClosedUnsuccessfulOrderValue
                AS DECIMAL(28,2)
            )
        )

        AS DECIMAL(19,2)

    ) AS AverageAffectedOrderValue

FROM #ClosureAnalysis

GROUP BY ClosureType

ORDER BY ClosureType;


--------------------------------------------------
-- 12. INVENTORY RECOVERY REPORT
--------------------------------------------------

SELECT

    OrderNumber,

    ClosureType,

    ClosureStage,

    TotalOrderedQuantity,

    HistoricallyReservedQuantity,

    ReleasedReservationQuantity,

    InventorySaleQuantity,

    RestockedQuantity,

    NetPhysicalStockChange,

    NetReservationChange,

    ReservationReleaseRate,

    InventoryRecoveryRate,

    RecoveredInventoryCost,

    IsInventoryConsistent,

    IsClosureHistoryConsistent,

    IsClosureReasonConsistent,

    CASE

        WHEN IsInventoryConsistent = 0
            THEN 'INVENTORY_REVIEW_REQUIRED'

        WHEN IsClosureHistoryConsistent = 0
            THEN 'HISTORY_REVIEW_REQUIRED'

        WHEN IsClosureReasonConsistent = 0
            THEN 'REASON_REVIEW_REQUIRED'

        ELSE 'CONSISTENT'

    END AS RecoveryStatus

FROM #ClosureAnalysis

ORDER BY OrderId;


--------------------------------------------------
-- 13. VALIDATION
--------------------------------------------------

SELECT

    'Closure Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #ClosureAnalysis
        )
        =
        (
            SELECT COUNT_BIG(*)

            FROM dbo.Orders

            WHERE CurrencyCode = @CurrencyCode

              AND OrderStatus IN
              (
                  'CANCELLED',
                  'RETURNED'
              )
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'Cancelled Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(CancelledQuantity), 0)

            FROM #ProductClosureAnalysis
        )
        =
        (
            SELECT COALESCE(SUM(TotalOrderedQuantity), 0)

            FROM #ClosureAnalysis

            WHERE ClosureType = 'CANCELLATION'
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Returned Quantity Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(ReturnedQuantity), 0)

            FROM #ProductClosureAnalysis
        )
        =
        (
            SELECT COALESCE(SUM(TotalReturnedQuantity), 0)

            FROM #ClosureAnalysis

            WHERE ClosureType = 'RETURN'
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Financial Impact Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE
            (
                SUM(ClosedUnsuccessfulOrderValue),
                0
            )

            FROM #ClosureAnalysis
        )
        =
        (
            SELECT COALESCE(SUM(TotalAmount), 0)

            FROM dbo.Orders

            WHERE CurrencyCode = @CurrencyCode

              AND OrderStatus IN
              (
                  'CANCELLED',
                  'RETURNED'
              )
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Inventory Recovery Integrity',

    CASE

        WHEN NOT EXISTS
        (
            SELECT 1

            FROM #ClosureAnalysis

            WHERE IsInventoryConsistent = 0

               OR NetPhysicalStockChange <> 0

               OR NetReservationChange <> 0
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 14. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #ProductClosureAnalysis;
DROP TABLE IF EXISTS #ClosureAnalysis;

GO