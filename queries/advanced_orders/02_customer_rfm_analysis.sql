USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED ORDER QUERY 02
-- CUSTOMER RFM ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. ANALYSIS PARAMETERS
--------------------------------------------------

DECLARE @AnalysisDate DATE =
    CAST(SYSUTCDATETIME() AS DATE);

DECLARE @CurrencyCode CHAR(3) = 'TRY';

DECLARE @MonetaryLevel5 DECIMAL(19,2) = 250000;
DECLARE @MonetaryLevel4 DECIMAL(19,2) = 100000;
DECLARE @MonetaryLevel3 DECIMAL(19,2) = 50000;
DECLARE @MonetaryLevel2 DECIMAL(19,2) = 10000;


--------------------------------------------------
-- 02. TEMPORARY RFM REPORT TABLE
--------------------------------------------------

DROP TABLE IF EXISTS #CustomerRFM;


--------------------------------------------------
-- 03. CUSTOMER PURCHASE AGGREGATION
--------------------------------------------------

;WITH CustomerPurchases AS
(
    SELECT

        CustomerId,

        COUNT_BIG(*) AS Frequency,

        MIN(CompletedAt)
            AS FirstPurchaseDate,

        MAX(CompletedAt)
            AS LastPurchaseDate,

        SUM(CompletedOrderAmount)
            AS MonetaryValue,

        SUM(CompletedNetProductRevenue)
            AS NetProductRevenue,

        SUM(CompletedProductCost)
            AS ProductCost,

        SUM(CompletedGrossProfit)
            AS GrossProfit,

        SUM(CAST(NetShippedQuantity AS BIGINT))
            AS PurchasedQuantity

    FROM dbo.vw_OrderOverview

    WHERE OrderStatus = 'COMPLETED'

      AND CurrencyCode = @CurrencyCode

      AND CompletedAt <
          DATEADD(DAY, 1, @AnalysisDate)

    GROUP BY CustomerId
),

--------------------------------------------------
-- 04. CUSTOMER BASE METRICS
--------------------------------------------------

CustomerMetrics AS
(
    SELECT

        C.CustomerId,

        U.UserId,

        U.Email AS CustomerEmail,

        C.LoyaltyPoints,

        U.IsActive AS IsCustomerActive,

        @CurrencyCode AS CurrencyCode,

        @AnalysisDate AS AnalysisDate,

        C.CreatedAt AS CustomerCreatedAt,

        CP.FirstPurchaseDate,

        CP.LastPurchaseDate,

        --------------------------------------------------
        -- RECENCY
        --------------------------------------------------

        DATEDIFF
        (
            DAY,
            CAST(CP.LastPurchaseDate AS DATE),
            @AnalysisDate

        ) AS RecencyDays,

        --------------------------------------------------
        -- FREQUENCY
        --------------------------------------------------

        COALESCE(CP.Frequency, 0)
            AS Frequency,

        --------------------------------------------------
        -- MONETARY
        --------------------------------------------------

        COALESCE(CP.MonetaryValue, 0)
            AS MonetaryValue,

        COALESCE(CP.NetProductRevenue, 0)
            AS NetProductRevenue,

        COALESCE(CP.ProductCost, 0)
            AS ProductCost,

        COALESCE(CP.GrossProfit, 0)
            AS GrossProfit,

        COALESCE(CP.PurchasedQuantity, 0)
            AS PurchasedQuantity,

        --------------------------------------------------
        -- CUSTOMER VALUE METRICS
        --------------------------------------------------

        CAST
        (
            CP.MonetaryValue
            / NULLIF(CP.Frequency, 0)

            AS DECIMAL(19,2)

        ) AS AverageOrderValue,

        CAST
        (
            CP.GrossProfit * 100.0
            / NULLIF(CP.NetProductRevenue, 0)

            AS DECIMAL(19,2)

        ) AS GrossProfitMargin,

        DATEDIFF
        (
            DAY,
            CAST(C.CreatedAt AS DATE),
            @AnalysisDate

        ) AS CustomerAgeDays,

        DATEDIFF
        (
            DAY,
            CP.FirstPurchaseDate,
            CP.LastPurchaseDate

        ) AS PurchaseHistoryDays

    FROM dbo.Customers AS C

    INNER JOIN dbo.Users AS U
        ON C.UserId = U.UserId

    LEFT JOIN CustomerPurchases AS CP
        ON C.CustomerId = CP.CustomerId

    WHERE C.CreatedAt <
          DATEADD(DAY, 1, @AnalysisDate)
),

--------------------------------------------------
-- 05. RFM SCORING
--------------------------------------------------

RFMScoring AS
(
    SELECT

        CM.*,

        --------------------------------------------------
        -- RECENCY SCORE
        --------------------------------------------------

        CASE

            WHEN Frequency = 0 THEN 0

            WHEN RecencyDays <= 30 THEN 5

            WHEN RecencyDays <= 60 THEN 4

            WHEN RecencyDays <= 90 THEN 3

            WHEN RecencyDays <= 180 THEN 2

            ELSE 1

        END AS RecencyScore,

        --------------------------------------------------
        -- FREQUENCY SCORE
        --------------------------------------------------

        CASE

            WHEN Frequency = 0 THEN 0

            WHEN Frequency >= 10 THEN 5

            WHEN Frequency >= 5 THEN 4

            WHEN Frequency >= 3 THEN 3

            WHEN Frequency = 2 THEN 2

            ELSE 1

        END AS FrequencyScore,

        --------------------------------------------------
        -- MONETARY SCORE
        --------------------------------------------------

        CASE

            WHEN Frequency = 0 THEN 0

            WHEN MonetaryValue >= @MonetaryLevel5
                THEN 5

            WHEN MonetaryValue >= @MonetaryLevel4
                THEN 4

            WHEN MonetaryValue >= @MonetaryLevel3
                THEN 3

            WHEN MonetaryValue >= @MonetaryLevel2
                THEN 2

            ELSE 1

        END AS MonetaryScore

    FROM CustomerMetrics AS CM
),

--------------------------------------------------
-- 06. CUSTOMER SEGMENTATION
--------------------------------------------------

CustomerSegmentation AS
(
    SELECT

        RS.*,

        CONCAT
        (
            RecencyScore,
            FrequencyScore,
            MonetaryScore

        ) AS RFMCode,

        RecencyScore
        + FrequencyScore
        + MonetaryScore

            AS TotalRFMScore,

        CASE

            WHEN IsCustomerActive = 0
                THEN 'INACTIVE_ACCOUNT'

            WHEN Frequency = 0
                THEN 'PROSPECTS'

            WHEN RecencyScore >= 4

             AND FrequencyScore >= 4

             AND MonetaryScore >= 4

                THEN 'CHAMPIONS'

            WHEN RecencyScore <= 2

             AND
             (
                 FrequencyScore >= 3

                 OR MonetaryScore >= 4
             )

                THEN 'AT_RISK'

            WHEN RecencyScore = 1
                THEN 'HIBERNATING'

            WHEN RecencyScore >= 3

             AND FrequencyScore >= 4

                THEN 'LOYAL_CUSTOMERS'

            WHEN RecencyScore >= 3

             AND MonetaryScore >= 4

                THEN 'BIG_SPENDERS'

            WHEN RecencyScore >= 4

             AND FrequencyScore >= 2

                THEN 'POTENTIAL_LOYALISTS'

            WHEN RecencyScore >= 4

             AND Frequency = 1

                THEN 'NEW_CUSTOMERS'

            ELSE 'NEEDS_ATTENTION'

        END AS CustomerSegment

    FROM RFMScoring AS RS
)

--------------------------------------------------
-- 07. FINAL CUSTOMER RFM DATASET
--------------------------------------------------

SELECT

    CS.*,

    --------------------------------------------------
    -- CUSTOMER VALUE CONTRIBUTION
    --------------------------------------------------

    CAST
    (
        MonetaryValue * 100.0

        / NULLIF
        (
            SUM(MonetaryValue) OVER
            (
                PARTITION BY CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS CustomerValueContribution,

    --------------------------------------------------
    -- CUSTOMER RANKING
    --------------------------------------------------

    CASE

        WHEN Frequency > 0

        THEN DENSE_RANK() OVER
        (
            PARTITION BY
                CurrencyCode,

                CASE WHEN Frequency > 0
                    THEN 1
                    ELSE 0
                END

            ORDER BY MonetaryValue DESC
        )

    END AS CustomerValueRank,

    --------------------------------------------------
    -- RFM RANKING
    --------------------------------------------------

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY TotalRFMScore DESC

    ) AS RFMRank,

    --------------------------------------------------
    -- CUSTOMER PRIORITY
    --------------------------------------------------

    CASE

        WHEN CustomerSegment = 'CHAMPIONS'
            THEN 'VIP'

        WHEN CustomerSegment IN
        (
            'LOYAL_CUSTOMERS',
            'BIG_SPENDERS',
            'AT_RISK'
        )
            THEN 'HIGH'

        WHEN CustomerSegment IN
        (
            'POTENTIAL_LOYALISTS',
            'NEW_CUSTOMERS',
            'NEEDS_ATTENTION'
        )
            THEN 'MEDIUM'

        WHEN CustomerSegment = 'INACTIVE_ACCOUNT'
            THEN 'NONE'

        ELSE 'LOW'

    END AS CustomerPriority,

    --------------------------------------------------
    -- RECOMMENDED BUSINESS ACTION
    --------------------------------------------------

    CASE CustomerSegment

        WHEN 'CHAMPIONS'
            THEN 'VIP_REWARDS'

        WHEN 'LOYAL_CUSTOMERS'
            THEN 'LOYALTY_PROGRAM'

        WHEN 'BIG_SPENDERS'
            THEN 'PREMIUM_PRODUCT_OFFERS'

        WHEN 'POTENTIAL_LOYALISTS'
            THEN 'REPEAT_PURCHASE_INCENTIVE'

        WHEN 'NEW_CUSTOMERS'
            THEN 'WELCOME_CAMPAIGN'

        WHEN 'NEEDS_ATTENTION'
            THEN 'PERSONALIZED_RECOMMENDATIONS'

        WHEN 'AT_RISK'
            THEN 'RETENTION_CAMPAIGN'

        WHEN 'HIBERNATING'
            THEN 'REACTIVATION_CAMPAIGN'

        WHEN 'PROSPECTS'
            THEN 'FIRST_PURCHASE_INCENTIVE'

        ELSE 'NO_ACTION'

    END AS RecommendedAction,

    --------------------------------------------------
    -- CUSTOMER FLAGS
    --------------------------------------------------

    CAST
    (
        CASE WHEN Frequency >= 2
            THEN 1
            ELSE 0
        END AS BIT

    ) AS IsRepeatCustomer,

    CAST
    (
        CASE WHEN GrossProfit > 0
            THEN 1
            ELSE 0
        END AS BIT

    ) AS IsProfitableCustomer

INTO #CustomerRFM

FROM CustomerSegmentation AS CS;


--------------------------------------------------
-- 08. INDIVIDUAL CUSTOMER RFM REPORT
--------------------------------------------------

SELECT

    CustomerId,

    CustomerEmail,

    CurrencyCode,

    RecencyDays,

    Frequency,

    MonetaryValue,

    GrossProfit,

    RecencyScore,

    FrequencyScore,

    MonetaryScore,

    RFMCode,

    TotalRFMScore,

    CustomerSegment,

    CustomerPriority,

    CustomerValueContribution,

    CustomerValueRank,

    RFMRank,

    RecommendedAction

FROM #CustomerRFM

ORDER BY

    TotalRFMScore DESC,

    MonetaryValue DESC,

    CustomerId;


--------------------------------------------------
-- 09. CUSTOMER SEGMENT PERFORMANCE
--------------------------------------------------

;WITH SegmentAggregation AS
(
    SELECT

        CurrencyCode,

        CustomerSegment,

        COUNT_BIG(*) AS TotalCustomers,

        SUM
        (
            CASE WHEN Frequency > 0
                THEN CAST(1 AS BIGINT)
                ELSE 0
            END
        ) AS PurchasingCustomers,

        SUM(CAST(IsRepeatCustomer AS BIGINT))
            AS RepeatCustomers,

        SUM(Frequency)
            AS TotalCompletedOrders,

        SUM(MonetaryValue)
            AS TotalCustomerValue,

        SUM(NetProductRevenue)
            AS TotalNetRevenue,

        SUM(GrossProfit)
            AS TotalGrossProfit,

        AVG(CAST(RecencyDays AS DECIMAL(19,2)))
            AS AverageRecencyDays,

        AVG(CAST(TotalRFMScore AS DECIMAL(19,2)))
            AS AverageRFMScore

    FROM #CustomerRFM

    GROUP BY

        CurrencyCode,

        CustomerSegment
)

SELECT

    SA.*,

    CAST
    (
        TotalCustomers * 100.0

        / NULLIF
        (
            SUM(TotalCustomers) OVER
            (
                PARTITION BY CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS CustomerDistributionPercentage,

    CAST
    (
        TotalCustomerValue * 100.0

        / NULLIF
        (
            SUM(TotalCustomerValue) OVER
            (
                PARTITION BY CurrencyCode
            ),
            0
        )

        AS DECIMAL(19,2)

    ) AS RevenueContributionPercentage,

    CAST
    (
        TotalCustomerValue
        / NULLIF(TotalCustomers, 0)

        AS DECIMAL(19,2)

    ) AS AverageValuePerCustomer,

    CAST
    (
        TotalGrossProfit * 100.0
        / NULLIF(TotalNetRevenue, 0)

        AS DECIMAL(19,2)

    ) AS SegmentGrossProfitMargin

FROM SegmentAggregation AS SA

ORDER BY

    TotalCustomerValue DESC,

    CustomerSegment;


--------------------------------------------------
-- 10. CUSTOMER RETENTION OPPORTUNITIES
--------------------------------------------------

SELECT

    CustomerId,

    CustomerEmail,

    CustomerSegment,

    CustomerPriority,

    LastPurchaseDate,

    RecencyDays,

    Frequency,

    MonetaryValue,

    GrossProfit,

    RecommendedAction

FROM #CustomerRFM

WHERE IsCustomerActive = 1

  AND CustomerSegment IN
  (
      'AT_RISK',
      'HIBERNATING',
      'NEEDS_ATTENTION'
  )

ORDER BY

    MonetaryValue DESC,

    RecencyDays DESC;


--------------------------------------------------
-- 11. CUSTOMER ACQUISITION OPPORTUNITIES
--------------------------------------------------

SELECT

    CustomerId,

    CustomerEmail,

    CustomerCreatedAt,

    CustomerAgeDays,

    LoyaltyPoints,

    CustomerSegment,

    RecommendedAction

FROM #CustomerRFM

WHERE CustomerSegment = 'PROSPECTS'

ORDER BY

    CustomerAgeDays DESC,

    CustomerId;


--------------------------------------------------
-- 12. RFM VALIDATION
--------------------------------------------------

SELECT

    'Customer Coverage' AS TestName,

    CASE

        WHEN
        (
            SELECT COUNT_BIG(*)
            FROM #CustomerRFM
        )
        =
        (
            SELECT COUNT_BIG(*)
            FROM dbo.Customers

            WHERE CreatedAt <
                  DATEADD(DAY, 1, @AnalysisDate)
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END AS TestResult

UNION ALL

SELECT

    'RFM Score Validation',

    CASE

        WHEN NOT EXISTS
        (
            SELECT 1

            FROM #CustomerRFM

            WHERE RecencyScore NOT BETWEEN 0 AND 5

               OR FrequencyScore NOT BETWEEN 0 AND 5

               OR MonetaryScore NOT BETWEEN 0 AND 5

               OR TotalRFMScore NOT BETWEEN 0 AND 15

               OR
               (
                   Frequency = 0
                   AND TotalRFMScore <> 0
               )

               OR
               (
                   Frequency > 0

                   AND
                   (
                       RecencyScore = 0
                       OR FrequencyScore = 0
                       OR MonetaryScore = 0
                   )
               )
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Monetary Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(MonetaryValue), 0)

            FROM #CustomerRFM
        )
        =
        (
            SELECT COALESCE(SUM(TotalAmount), 0)

            FROM dbo.Orders

            WHERE OrderStatus = 'COMPLETED'

              AND CurrencyCode = @CurrencyCode

              AND CompletedAt <
                  DATEADD(DAY, 1, @AnalysisDate)
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END

UNION ALL

SELECT

    'Frequency Reconciliation',

    CASE

        WHEN
        (
            SELECT COALESCE(SUM(Frequency), 0)

            FROM #CustomerRFM
        )
        =
        (
            SELECT COUNT_BIG(*)

            FROM dbo.Orders

            WHERE OrderStatus = 'COMPLETED'

              AND CurrencyCode = @CurrencyCode

              AND CompletedAt <
                  DATEADD(DAY, 1, @AnalysisDate)
        )

        THEN 'PASS'
        ELSE 'FAIL'

    END;


--------------------------------------------------
-- 13. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #CustomerRFM;

GO