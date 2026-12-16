USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- PAYMENT METHOD PERFORMANCE
--------------------------------------------------

--------------------------------------------------
-- 01. PAYMENT METHOD PERFORMANCE OVERVIEW
--------------------------------------------------

SELECT
    CurrencyCode,
    PaymentMethodCode,
    PaymentMethodName,
    IsPaymentMethodActive,
    TotalPaymentCount,
    DistinctOrderCount,
    DistinctCustomerCount,
    SuccessfulCollectionPaymentCount,
    FullyCapturedPaymentCount,
    FailedPaymentCount,
    CancelledPaymentCount,
    ActivePaymentCount,
    TotalPaymentAttemptAmount,
    TotalCapturedAmount,
    TotalRefundedAmount,
    TotalNetPaidAmount,
    AverageCapturedPaymentAmount,
    PaymentUsagePercentage,
    PaymentCollectionRatePercentage,
    FullCaptureRatePercentage,
    PaymentFailureRatePercentage,
    RefundAmountRatePercentage,
    PaymentMethodPerformanceStatus

FROM dbo.vw_PaymentMethodSummary

WHERE TotalPaymentCount > 0

ORDER BY
    CurrencyCode,
    TotalPaymentCount DESC,
    PaymentMethodId;


--------------------------------------------------
-- 02. PAYMENT METHOD FINANCIAL RANKING
--------------------------------------------------

;WITH FinancialRanking AS
(
    SELECT
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,
        TotalPaymentCount,
        TotalCapturedAmount,
        TotalRefundedAmount,
        TotalNetPaidAmount,

        CapturedAmountSharePercentage,
        NetPaidAmountSharePercentage,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY TotalCapturedAmount DESC
        ) AS GrossCollectionRank,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY TotalNetPaidAmount DESC
        ) AS NetCollectionRank,

        SUM(TotalNetPaidAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                TotalNetPaidAmount DESC,
                PaymentMethodId

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW

        ) AS CumulativeNetPaidAmount,

        SUM(TotalNetPaidAmount) OVER
        (
            PARTITION BY CurrencyCode
        ) AS CompanyNetPaidAmount

    FROM dbo.vw_PaymentMethodSummary

    WHERE TotalCapturedAmount > 0
)

SELECT
    CurrencyCode,
    PaymentMethodCode,
    PaymentMethodName,
    TotalPaymentCount,
    TotalCapturedAmount,
    TotalRefundedAmount,
    TotalNetPaidAmount,
    CapturedAmountSharePercentage,
    NetPaidAmountSharePercentage,
    GrossCollectionRank,
    NetCollectionRank,

    CAST
    (
        CumulativeNetPaidAmount
        AS DECIMAL(28,2)
    ) AS CumulativeNetPaidAmount,

    CAST
    (
        CAST(CumulativeNetPaidAmount AS DECIMAL(28,2))
        * 100.0

        / NULLIF
          (
              CAST(CompanyNetPaidAmount AS DECIMAL(28,2)),
              0
          )

        AS DECIMAL(10,2)

    ) AS CumulativeNetPaymentSharePercentage

FROM FinancialRanking

ORDER BY
    CurrencyCode,
    NetCollectionRank,
    PaymentMethodId;


--------------------------------------------------
-- 03. PAYMENT METHOD BENCHMARK ANALYSIS
--------------------------------------------------

;WITH MethodPerformance AS
(
    SELECT
        CurrencyCode,
        PaymentMethodCode,
        PaymentMethodName,
        TotalPaymentCount,
        SuccessfulCollectionPaymentCount,
        FailedPaymentCount,
        TotalCapturedAmount,
        TotalRefundedAmount,
        PaymentCollectionRatePercentage,
        PaymentFailureRatePercentage,
        RefundAmountRatePercentage

    FROM dbo.vw_PaymentMethodSummary

    WHERE TotalPaymentCount > 0
),

CompanyBenchmark AS
(
    SELECT
        CurrencyCode,

        CAST
        (
            SUM(SuccessfulCollectionPaymentCount) * 100.0
            / NULLIF(SUM(TotalPaymentCount), 0)

            AS DECIMAL(10,2)

        ) AS CompanyCollectionRate,

        CAST
        (
            SUM(FailedPaymentCount) * 100.0
            / NULLIF(SUM(TotalPaymentCount), 0)

            AS DECIMAL(10,2)

        ) AS CompanyFailureRate,

        CAST
        (
            CAST(SUM(TotalRefundedAmount) AS DECIMAL(28,2))
            * 100.0

            / NULLIF
              (
                  CAST(SUM(TotalCapturedAmount) AS DECIMAL(28,2)),
                  0
              )

            AS DECIMAL(10,2)

        ) AS CompanyRefundRate

    FROM MethodPerformance

    GROUP BY CurrencyCode
)

SELECT
    MP.CurrencyCode,
    MP.PaymentMethodCode,
    MP.PaymentMethodName,
    MP.TotalPaymentCount,

    MP.PaymentCollectionRatePercentage,
    CB.CompanyCollectionRate,

    MP.PaymentCollectionRatePercentage
        - CB.CompanyCollectionRate
        AS CollectionRateDifference,

    MP.PaymentFailureRatePercentage,
    CB.CompanyFailureRate,

    MP.PaymentFailureRatePercentage
        - CB.CompanyFailureRate
        AS FailureRateDifference,

    MP.RefundAmountRatePercentage,
    CB.CompanyRefundRate,

    MP.RefundAmountRatePercentage
        - CB.CompanyRefundRate
        AS RefundRateDifference,

    CASE

        WHEN MP.TotalPaymentCount < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN MP.PaymentCollectionRatePercentage
             > CB.CompanyCollectionRate
            THEN 'ABOVE_BENCHMARK'

        WHEN MP.PaymentCollectionRatePercentage
             < CB.CompanyCollectionRate
            THEN 'BELOW_BENCHMARK'

        ELSE 'AT_BENCHMARK'

    END AS PerformanceClassification

FROM MethodPerformance AS MP

INNER JOIN CompanyBenchmark AS CB
    ON MP.CurrencyCode = CB.CurrencyCode

ORDER BY
    MP.CurrencyCode,
    MP.PaymentCollectionRatePercentage DESC,
    MP.PaymentMethodCode;


--------------------------------------------------
-- 04. ONLINE VS OFFLINE PAYMENT ANALYSIS
--------------------------------------------------

;WITH ChannelMetrics AS
(
    SELECT
        CurrencyCode,

        CASE
            WHEN IsOnlinePayment = 1
                THEN 'ONLINE'
            ELSE 'OFFLINE'
        END AS PaymentChannel,

        SUM(TotalPaymentCount)
            AS TotalPaymentCount,

        SUM(SuccessfulCollectionPaymentCount)
            AS SuccessfulCollectionPaymentCount,

        SUM(FailedPaymentCount)
            AS FailedPaymentCount,

        SUM(ActivePaymentCount)
            AS ActivePaymentCount,

        CAST
        (
            SUM(TotalPaymentAttemptAmount)
            AS DECIMAL(28,2)
        ) AS TotalPaymentAttemptAmount,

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
        ) AS TotalNetPaidAmount

    FROM dbo.vw_PaymentMethodSummary

    WHERE TotalPaymentCount > 0

    GROUP BY
        CurrencyCode,
        IsOnlinePayment
)

SELECT
    CM.*,

    CAST
    (
        TotalPaymentCount * 100.0

        / NULLIF
          (
              SUM(TotalPaymentCount) OVER
              (
                  PARTITION BY CurrencyCode
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS ChannelUsagePercentage,

    CAST
    (
        SuccessfulCollectionPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS CollectionRatePercentage,

    CAST
    (
        FailedPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS FailureRatePercentage,

    CAST
    (
        TotalRefundedAmount * 100.0
        / NULLIF(TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundRatePercentage

FROM ChannelMetrics AS CM

ORDER BY
    CurrencyCode,
    TotalNetPaidAmount DESC;


--------------------------------------------------
-- 05. PAYMENT METHOD OPERATIONAL RECOMMENDATIONS
--------------------------------------------------

SELECT
    CurrencyCode,
    PaymentMethodCode,
    PaymentMethodName,
    IsPaymentMethodActive,
    TotalPaymentCount,
    ActivePaymentCount,
    FailedPaymentCount,
    PaymentsWithActiveRefundCount,
    TotalActiveRefundAmount,
    PaymentCollectionRatePercentage,
    PaymentFailureRatePercentage,
    RefundAmountRatePercentage,
    InconsistentPaymentCount,

    CASE

        WHEN IsFinanciallyConsistent = 0
            THEN 'CRITICAL'

        WHEN IsPaymentMethodActive = 0
         AND ActivePaymentCount > 0
            THEN 'HIGH'

        WHEN FailedPaymentCount > 0
         AND SuccessfulCollectionPaymentCount = 0
            THEN 'HIGH'

        WHEN PaymentsWithActiveRefundCount > 0
            THEN 'MEDIUM'

        WHEN ActivePaymentCount > 0
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS ReviewPriority,

    CASE

        WHEN IsFinanciallyConsistent = 0
            THEN 'INVESTIGATE_FINANCIAL_INCONSISTENCY'

        WHEN IsPaymentMethodActive = 0
         AND ActivePaymentCount > 0
            THEN 'REVIEW_INACTIVE_METHOD_PENDING_PAYMENTS'

        WHEN IsPaymentMethodActive = 0
            THEN 'METHOD_CURRENTLY_DISABLED'

        WHEN TotalPaymentCount = 0
            THEN 'MONITOR_METHOD_ADOPTION'

        WHEN FailedPaymentCount > 0
         AND SuccessfulCollectionPaymentCount = 0
            THEN 'INVESTIGATE_PAYMENT_FAILURES'

        WHEN PaymentsWithActiveRefundCount > 0
            THEN 'MONITOR_ACTIVE_REFUNDS'

        WHEN ActivePaymentCount > 0
            THEN 'MONITOR_PENDING_COLLECTIONS'

        WHEN TotalPaymentCount < 10
            THEN 'COLLECT_MORE_PERFORMANCE_DATA'

        WHEN PaymentFailureRatePercentage >= 10
            THEN 'REVIEW_PAYMENT_RELIABILITY'

        WHEN RefundAmountRatePercentage >= 20
            THEN 'ANALYZE_HIGH_REFUND_RATE'

        ELSE 'MAINTAIN_CURRENT_CONFIGURATION'

    END AS RecommendedAction

FROM dbo.vw_PaymentMethodSummary

WHERE CurrencyCode = 'TRY'

ORDER BY
    CASE
        WHEN IsFinanciallyConsistent = 0 THEN 1

        WHEN IsPaymentMethodActive = 0
         AND ActivePaymentCount > 0 THEN 2

        WHEN FailedPaymentCount > 0
         AND SuccessfulCollectionPaymentCount = 0 THEN 2

        WHEN PaymentsWithActiveRefundCount > 0 THEN 3

        WHEN ActivePaymentCount > 0 THEN 3

        ELSE 4
    END,

    TotalPaymentCount DESC,
    PaymentMethodId;

GO