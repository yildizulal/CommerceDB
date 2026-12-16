USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- PAYMENT COLLECTION ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. COMPANY COLLECTION PERFORMANCE
--------------------------------------------------

SELECT
    CurrencyCode,
    TotalOrderCount,
    TotalOrderAmount,
    TotalNonCancelledNonReturnedOrderAmount,
    TotalPaymentCount,
    SuccessfulCollectionPaymentCount,
    FullyCapturedPaymentCount,
    TotalPaymentAttemptAmount,
    TotalAuthorizedAmount,
    TotalCapturedAmount,
    TotalRefundedAmount,
    TotalNetPaidAmount,
    TotalOutstandingPaymentAmount,
    TotalAvailableNewPaymentAmount,
    TotalRemainingAuthorizedCaptureAmount,
    PaymentCollectionRatePercentage,
    FullCaptureRatePercentage,
    PaymentAttemptCaptureRatePercentage,
    NetCollectionRetentionPercentage,
    FinancialHealthStatus

FROM dbo.vw_PaymentFinancialSummary

WHERE TotalOrderCount > 0
   OR TotalPaymentCount > 0

ORDER BY CurrencyCode;


--------------------------------------------------
-- 02. ORDER COLLECTION PERFORMANCE
--------------------------------------------------

;WITH OrderCollectionMetrics AS
(
    SELECT
        CurrencyCode,
        OrderStatus,

        COUNT_BIG(*) AS TotalOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN IsFullyCollected = 1
                    THEN 1
            END
        ) AS FullyCollectedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN TotalCapturedAmount > 0
                 AND TotalCapturedAmount < OrderTotalAmount
                    THEN 1
            END
        ) AS PartiallyCollectedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN TotalCapturedAmount = 0
                 AND OrderTotalAmount > 0
                    THEN 1
            END
        ) AS UncollectedOrderCount,

        CAST
        (
            SUM(OrderTotalAmount)
            AS DECIMAL(28,2)
        ) AS TotalOrderAmount,

        CAST
        (
            SUM(TotalCapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(TotalRefundedAmount)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount,

        CAST
        (
            SUM(TotalNetPaidAmount)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount,

        CAST
        (
            SUM(OutstandingPaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalOutstandingPaymentAmount

    FROM dbo.vw_OrderPaymentSummary

    WHERE OrderStatus NOT IN ('CANCELLED', 'RETURNED')

      AND IsCurrencyConsistent = 1

    GROUP BY
        CurrencyCode,
        OrderStatus
)

SELECT
    OC.*,

    CAST
    (
        FullyCollectedOrderCount * 100.0
        / NULLIF(TotalOrderCount, 0)

        AS DECIMAL(10,2)

    ) AS FullyCollectedOrderPercentage,

    CAST
    (
        TotalCapturedAmount * 100.0
        / NULLIF(TotalOrderAmount, 0)

        AS DECIMAL(10,2)

    ) AS GrossCollectionPercentage,

    CAST
    (
        TotalNetPaidAmount * 100.0
        / NULLIF(TotalOrderAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetCollectionPercentage,

    CAST
    (
        TotalOutstandingPaymentAmount * 100.0
        / NULLIF(TotalOrderAmount, 0)

        AS DECIMAL(10,2)

    ) AS OutstandingPaymentPercentage

FROM OrderCollectionMetrics AS OC

ORDER BY
    CurrencyCode,
    TotalOutstandingPaymentAmount DESC;


--------------------------------------------------
-- 03. OUTSTANDING PAYMENT AGING ANALYSIS
--------------------------------------------------

;WITH OutstandingOrders AS
(
    SELECT
        OrderId,
        OrderNumber,
        OrderStatus,
        OrderPaymentStatus,
        CustomerId,
        CustomerEmail,
        CurrencyCode,
        OrderTotalAmount,
        TotalCapturedAmount,
        OutstandingPaymentAmount,
        ActivePaymentCount,
        OrderDate,

        DATEDIFF_BIG
        (
            SECOND,
            OrderDate,
            SYSUTCDATETIME()

        ) / 86400 AS OrderAgeDays

    FROM dbo.vw_OrderPaymentSummary

    WHERE OutstandingPaymentAmount > 0

      AND OrderStatus NOT IN ('CANCELLED', 'RETURNED')

      AND IsCurrencyConsistent = 1
),

AgingClassification AS
(
    SELECT
        OO.*,

        CASE

            WHEN OrderAgeDays < 7
                THEN '00-06 DAYS'

            WHEN OrderAgeDays < 15
                THEN '07-14 DAYS'

            WHEN OrderAgeDays < 31
                THEN '15-30 DAYS'

            WHEN OrderAgeDays < 61
                THEN '31-60 DAYS'

            ELSE '61+ DAYS'

        END AS AgingBucket,

        CASE

            WHEN OrderAgeDays < 7 THEN 1

            WHEN OrderAgeDays < 15 THEN 2

            WHEN OrderAgeDays < 31 THEN 3

            WHEN OrderAgeDays < 61 THEN 4

            ELSE 5

        END AS AgingBucketOrder

    FROM OutstandingOrders AS OO
),

AgingMetrics AS
(
    SELECT
        CurrencyCode,
        AgingBucket,
        AgingBucketOrder,

        COUNT_BIG(*) AS OutstandingOrderCount,

        COUNT(DISTINCT CustomerId)
            AS AffectedCustomerCount,

        CAST
        (
            SUM(OutstandingPaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalOutstandingAmount,

        CAST
        (
            AVG(OutstandingPaymentAmount)
            AS DECIMAL(19,2)
        ) AS AverageOutstandingAmount,

        MAX(OrderAgeDays)
            AS OldestOrderAgeDays

    FROM AgingClassification

    GROUP BY
        CurrencyCode,
        AgingBucket,
        AgingBucketOrder
)

SELECT
    AM.*,

    CAST
    (
        TotalOutstandingAmount * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(TotalOutstandingAmount) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS OutstandingAmountSharePercentage

FROM AgingMetrics AS AM

ORDER BY
    CurrencyCode,
    AgingBucketOrder;


--------------------------------------------------
-- 04. COLLECTION PRIORITY ANALYSIS
--------------------------------------------------

;WITH CollectionCandidates AS
(
    SELECT
        OrderId,
        OrderNumber,
        OrderStatus,
        OrderPaymentStatus,
        CustomerId,
        CustomerEmail,
        CurrencyCode,
        OrderTotalAmount,
        TotalCapturedAmount,
        TotalNetPaidAmount,
        OutstandingPaymentAmount,
        AvailableNewPaymentAmount,
        TotalRemainingAuthorizedCaptureAmount,
        ActivePaymentCount,
        FailedPaymentCount,
        OrderDate,

        IsCurrencyConsistent,
        IsFinanciallyConsistent,
        IsPaymentCommitmentConsistent,

        DATEDIFF_BIG
        (
            SECOND,
            OrderDate,
            SYSUTCDATETIME()

        ) / 86400 AS OrderAgeDays

    FROM dbo.vw_OrderPaymentSummary

    WHERE OutstandingPaymentAmount > 0

      AND OrderStatus NOT IN ('CANCELLED', 'RETURNED')
),

PriorityClassification AS
(
    SELECT
        CC.*,

        CASE

            WHEN IsCurrencyConsistent = 0
              OR IsFinanciallyConsistent = 0
              OR IsPaymentCommitmentConsistent = 0
                THEN 1

            WHEN OrderStatus IN
            (
                'SHIPPED',
                'DELIVERED',
                'COMPLETED'
            )
                THEN 2

            WHEN OrderAgeDays >= 30
                THEN 2

            WHEN OrderAgeDays >= 7
                THEN 3

            WHEN FailedPaymentCount > 0
                THEN 3

            ELSE 4

        END AS PriorityLevel

    FROM CollectionCandidates AS CC
)

SELECT
    PC.*,

    CASE PriorityLevel

        WHEN 1 THEN 'CRITICAL'

        WHEN 2 THEN 'HIGH'

        WHEN 3 THEN 'MEDIUM'

        ELSE 'LOW'

    END AS CollectionPriority,

    CASE

        WHEN PriorityLevel = 1
            THEN 'INVESTIGATE_DATA_INTEGRITY'

        WHEN TotalRemainingAuthorizedCaptureAmount > 0
            THEN 'REVIEW_AUTHORIZED_CAPTURE'

        WHEN ActivePaymentCount > 0
            THEN 'MONITOR_ACTIVE_PAYMENT'

        WHEN AvailableNewPaymentAmount > 0
         AND FailedPaymentCount > 0
            THEN 'REVIEW_PAYMENT_RETRY_OPTIONS'

        WHEN AvailableNewPaymentAmount > 0
            THEN 'REVIEW_NEW_PAYMENT_OPTIONS'

        ELSE 'REVIEW_EXISTING_PAYMENT_COMMITMENTS'

    END AS RecommendedAction,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY
            PriorityLevel,
            OutstandingPaymentAmount DESC

    ) AS CollectionPriorityRank

FROM PriorityClassification AS PC

ORDER BY
    CurrencyCode,
    CollectionPriorityRank,
    OrderId;


--------------------------------------------------
-- 05. AUTHORIZATION AND CAPTURE ANALYSIS
--------------------------------------------------

SELECT
    PaymentId,
    PaymentNumber,
    OrderNumber,
    OrderStatus,
    PaymentMethodCode,
    PaymentStatus,
    CurrencyCode,
    PaymentAmount,
    AuthorizedAmount,
    CapturedAmount,
    RemainingCaptureAmount,
    RemainingAuthorizedCaptureAmount,
    AuthorizedAt,
    CapturedAt,

    DATEDIFF_BIG
    (
        SECOND,
        AuthorizedAt,
        SYSUTCDATETIME()

    ) AS AuthorizationAgeSeconds,

    CAST
    (
        CapturedAmount * 100.0
        / NULLIF(AuthorizedAmount, 0)

        AS DECIMAL(10,2)

    ) AS AuthorizationUtilizationPercentage,

    CASE

        WHEN OrderStatus IN ('CANCELLED', 'RETURNED')
            THEN 'CLOSED_ORDER_REVIEW'

        WHEN RemainingAuthorizedCaptureAmount = 0
         AND RemainingCaptureAmount > 0
            THEN 'AUTHORIZATION_EXHAUSTED'

        WHEN RemainingAuthorizedCaptureAmount > 0
            THEN 'AUTHORIZED_AMOUNT_AVAILABLE'

        ELSE 'REVIEW_REQUIRED'

    END AS AuthorizationReviewStatus

FROM dbo.vw_PaymentOverview

WHERE PaymentStatus IN
(
    'AUTHORIZED',
    'PARTIALLY_CAPTURED'
)

AND PaymentMethodCode = 'CREDIT_CARD'

ORDER BY
    CurrencyCode,
    RemainingAuthorizedCaptureAmount DESC,
    PaymentId;


--------------------------------------------------
-- 06. SPLIT PAYMENT COLLECTION ANALYSIS
--------------------------------------------------

;WITH SplitPaymentMetrics AS
(
    SELECT
        OrderId,
        CurrencyCode,

        COUNT_BIG(*) AS SuccessfulPaymentCount,

        COUNT(DISTINCT PaymentMethodId)
            AS SuccessfulPaymentMethodCount,

        CAST
        (
            SUM(CapturedAmount)
            AS DECIMAL(28,2)
        ) AS SplitCapturedAmount,

        CAST
        (
            SUM(RefundedAmount)
            AS DECIMAL(28,2)
        ) AS SplitRefundedAmount,

        CAST
        (
            SUM(NetPaidAmount)
            AS DECIMAL(28,2)
        ) AS SplitNetPaidAmount,

        STRING_AGG
        (
            CAST(PaymentNumber AS NVARCHAR(MAX)),
            N', '
        )
        WITHIN GROUP
        (
            ORDER BY PaymentId
        ) AS PaymentNumbers

    FROM dbo.vw_PaymentOverview

    WHERE CapturedAmount > 0

    GROUP BY
        OrderId,
        CurrencyCode

    HAVING COUNT_BIG(*) > 1
)

SELECT
    OS.OrderId,
    OS.OrderNumber,
    OS.OrderStatus,
    OS.OrderPaymentStatus,
    OS.CustomerId,
    OS.CustomerEmail,
    OS.CurrencyCode,
    OS.OrderTotalAmount,
    SP.SuccessfulPaymentCount,
    SP.SuccessfulPaymentMethodCount,
    SP.PaymentNumbers,
    SP.SplitCapturedAmount,
    SP.SplitRefundedAmount,
    SP.SplitNetPaidAmount,
    OS.OutstandingPaymentAmount,

    CAST
    (
        SP.SplitCapturedAmount * 100.0
        / NULLIF(OS.OrderTotalAmount, 0)

        AS DECIMAL(10,2)

    ) AS SplitPaymentCoveragePercentage,

    CASE

        WHEN SP.SplitCapturedAmount > OS.OrderTotalAmount
            THEN 'OVERPAID'

        WHEN SP.SplitCapturedAmount = OS.OrderTotalAmount
            THEN 'FULLY_COLLECTED'

        ELSE 'PARTIALLY_COLLECTED'

    END AS SplitCollectionStatus

FROM SplitPaymentMetrics AS SP

INNER JOIN dbo.vw_OrderPaymentSummary AS OS

    ON SP.OrderId = OS.OrderId

    AND SP.CurrencyCode = OS.CurrencyCode

ORDER BY
    OS.CurrencyCode,
    SP.SplitCapturedAmount DESC;


--------------------------------------------------
-- 07. CUSTOMER OUTSTANDING BALANCE RANKING
--------------------------------------------------

;WITH CustomerBalanceMetrics AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

        COUNT_BIG(*) AS OutstandingOrderCount,

        CAST
        (
            SUM(OrderTotalAmount)
            AS DECIMAL(28,2)
        ) AS TotalOrderAmount,

        CAST
        (
            SUM(TotalCapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(OutstandingPaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalOutstandingAmount,

        SUM(ActivePaymentCount)
            AS ActivePaymentCount,

        MIN(OrderDate)
            AS OldestOutstandingOrderDate

    FROM dbo.vw_OrderPaymentSummary

    WHERE OutstandingPaymentAmount > 0

      AND OrderStatus NOT IN ('CANCELLED', 'RETURNED')

      AND IsCurrencyConsistent = 1

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
)

SELECT
    CB.*,

    CAST
    (
        TotalOutstandingAmount * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(TotalOutstandingAmount) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS CompanyOutstandingSharePercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY TotalOutstandingAmount DESC

    ) AS OutstandingBalanceRank

FROM CustomerBalanceMetrics AS CB

ORDER BY
    CurrencyCode,
    OutstandingBalanceRank,
    CustomerId;

GO