USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- PAYMENT FAILURE ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. FAILED PAYMENT DETAILS
--------------------------------------------------

SELECT
    PaymentId,
    PaymentNumber,
    OrderId,
    OrderNumber,
    OrderStatus,
    CustomerId,
    CustomerEmail,
    PaymentMethodCode,
    PaymentMethodName,
    CurrencyCode,
    PaymentAmount,
    PaymentStatus,
    ProviderName,
    FailureReason,
    TotalTransactionCount,
    FailedTransactionCount,
    CreatedAt,
    FailedAt,
    FailureDurationSeconds

FROM dbo.vw_PaymentOverview

WHERE PaymentStatus = 'FAILED'

ORDER BY
    FailedAt DESC,
    PaymentId DESC;


--------------------------------------------------
-- 02. PAYMENT FAILURE REASON ANALYSIS
--------------------------------------------------

;WITH FailureMetrics AS
(
    SELECT
        CurrencyCode,

        COALESCE
        (
            NULLIF(TRIM(FailureReason), N''),
            N'Unknown failure reason'
        ) AS FailureReason,

        COUNT_BIG(*) AS FailedPaymentCount,

        COUNT(DISTINCT OrderId)
            AS AffectedOrderCount,

        COUNT(DISTINCT CustomerId)
            AS AffectedCustomerCount,

        COUNT(DISTINCT PaymentMethodId)
            AS AffectedPaymentMethodCount,

        CAST
        (
            SUM(PaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalFailedAttemptAmount,

        CAST
        (
            AVG(PaymentAmount)
            AS DECIMAL(19,2)
        ) AS AverageFailedPaymentAmount,

        MIN(FailedAt) AS FirstFailureAt,

        MAX(FailedAt) AS LastFailureAt

    FROM dbo.vw_PaymentOverview

    WHERE PaymentStatus = 'FAILED'

    GROUP BY
        CurrencyCode,

        COALESCE
        (
            NULLIF(TRIM(FailureReason), N''),
            N'Unknown failure reason'
        )
)

SELECT
    FM.*,

    CAST
    (
        FailedPaymentCount * 100.0

        / NULLIF
          (
              SUM(FailedPaymentCount) OVER
              (
                  PARTITION BY CurrencyCode
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS FailureReasonSharePercentage,

    CAST
    (
        TotalFailedAttemptAmount * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(TotalFailedAttemptAmount) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS FailedAmountSharePercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY FailedPaymentCount DESC

    ) AS FailureReasonRank

FROM FailureMetrics AS FM

ORDER BY
    CurrencyCode,
    FailureReasonRank,
    FailureReason;


--------------------------------------------------
-- 03. PAYMENT METHOD FAILURE RANKING
--------------------------------------------------

;WITH MethodFailureMetrics AS
(
    SELECT
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,
        TotalPaymentCount,
        FailedPaymentCount,
        CancelledPaymentCount,
        SuccessfulCollectionPaymentCount,
        ActivePaymentCount,
        TotalPaymentAttemptAmount,
        TotalCapturedAmount,
        PaymentFailureRatePercentage

    FROM dbo.vw_PaymentMethodSummary

    WHERE TotalPaymentCount > 0
)

SELECT
    MF.*,

    CAST
    (
        FailedPaymentCount * 100.0

        / NULLIF
          (
              SUM(FailedPaymentCount) OVER
              (
                  PARTITION BY CurrencyCode
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS CompanyFailureContributionPercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY PaymentFailureRatePercentage DESC

    ) AS FailureRateRank,

    CASE

        WHEN FailedPaymentCount = 0
            THEN 'NO_RECORDED_FAILURE'

        WHEN TotalPaymentCount < 10
            THEN 'INSUFFICIENT_SAMPLE'

        WHEN PaymentFailureRatePercentage >= 20
            THEN 'HIGH_FAILURE_RATE'

        WHEN PaymentFailureRatePercentage >= 10
            THEN 'MODERATE_FAILURE_RATE'

        ELSE 'LOW_FAILURE_RATE'

    END AS FailureRiskClassification

FROM MethodFailureMetrics AS MF

ORDER BY
    CurrencyCode,
    FailureRateRank,
    PaymentMethodId;


--------------------------------------------------
-- 04. FAILED TRANSACTION ANALYSIS
--------------------------------------------------

;WITH TransactionFailureMetrics AS
(
    SELECT
        CurrencyCode,
        TransactionType,
        PaymentMethodCode,

        COALESCE
        (
            NULLIF(TRIM(ProviderName), N''),
            N'Manual / Internal'
        ) AS ProviderName,

        COALESCE
        (
            NULLIF(TRIM(ResponseCode), N''),
            N'NO_RESPONSE_CODE'
        ) AS ResponseCode,

        COALESCE
        (
            NULLIF(TRIM(FailureReason), N''),
            N'Unknown failure reason'
        ) AS FailureReason,

        COUNT_BIG(*) AS FailedTransactionCount,

        COUNT(DISTINCT PaymentId)
            AS AffectedPaymentCount,

        COUNT(DISTINCT OrderId)
            AS AffectedOrderCount,

        CAST
        (
            SUM(TransactionAmount)
            AS DECIMAL(28,2)
        ) AS FailedTransactionAmount,

        CAST
        (
            AVG
            (
                CAST
                (
                    ProcessingDurationSeconds
                    AS DECIMAL(19,2)
                )
            )

            AS DECIMAL(19,2)

        ) AS AverageProcessingDurationSeconds,

        MAX(ProcessedAt) AS LastFailureAt

    FROM dbo.vw_PaymentTransactionHistory

    WHERE TransactionStatus = 'FAILED'

    GROUP BY
        CurrencyCode,
        TransactionType,
        PaymentMethodCode,

        COALESCE
        (
            NULLIF(TRIM(ProviderName), N''),
            N'Manual / Internal'
        ),

        COALESCE
        (
            NULLIF(TRIM(ResponseCode), N''),
            N'NO_RESPONSE_CODE'
        ),

        COALESCE
        (
            NULLIF(TRIM(FailureReason), N''),
            N'Unknown failure reason'
        )
)

SELECT
    TF.*,

    CASE

        WHEN TransactionType = 'REFUND'
            THEN 'REFUND_EXECUTION_FAILURE'

        WHEN TransactionType = 'AUTHORIZATION'
            THEN 'AUTHORIZATION_FAILURE'

        WHEN TransactionType IN ('CAPTURE', 'SALE')
            THEN 'PAYMENT_COLLECTION_FAILURE'

        WHEN TransactionType = 'VOID'
            THEN 'AUTHORIZATION_VOID_FAILURE'

        ELSE 'OTHER_TRANSACTION_FAILURE'

    END AS FailureCategory,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY FailedTransactionCount DESC

    ) AS TransactionFailureRank

FROM TransactionFailureMetrics AS TF

ORDER BY
    CurrencyCode,
    TransactionFailureRank,
    TransactionType;


--------------------------------------------------
-- 05. PAYMENT RETRY ANALYSIS
--------------------------------------------------

;WITH FailedPayments AS
(
    SELECT
        PaymentId,
        PaymentNumber,
        OrderId,
        OrderNumber,
        CustomerId,
        CustomerEmail,
        CurrencyCode,
        PaymentMethodCode,
        PaymentAmount,
        FailedAt,
        FailureReason

    FROM dbo.vw_PaymentOverview

    WHERE PaymentStatus = 'FAILED'
),

RetryAnalysis AS
(
    SELECT
        FP.*,

        RP.PaymentId AS RetryPaymentId,

        RP.PaymentNumber AS RetryPaymentNumber,

        RP.PaymentMethodCode AS RetryPaymentMethodCode,

        RP.PaymentStatus AS RetryPaymentStatus,

        RP.PaymentAmount AS RetryPaymentAmount,

        RP.CapturedAmount AS RetryCapturedAmount,

        RP.NetPaidAmount AS RetryNetPaidAmount,

        RP.CreatedAt AS RetryCreatedAt,

        DATEDIFF_BIG
        (
            SECOND,
            FP.FailedAt,
            RP.CreatedAt

        ) AS RetryDurationSeconds

    FROM FailedPayments AS FP

    OUTER APPLY
    (
        SELECT TOP (1)
            P.PaymentId,
            P.PaymentNumber,
            P.PaymentMethodCode,
            P.PaymentStatus,
            P.PaymentAmount,
            P.CapturedAmount,
            P.NetPaidAmount,
            P.CreatedAt

        FROM dbo.vw_PaymentOverview AS P

        WHERE P.OrderId = FP.OrderId

          AND P.CurrencyCode = FP.CurrencyCode

          AND P.PaymentId <> FP.PaymentId

          AND
          (
              P.CreatedAt > FP.FailedAt

              OR
              (
                  P.CreatedAt = FP.FailedAt

                  AND P.PaymentId > FP.PaymentId
              )
          )

        ORDER BY
            P.CreatedAt,
            P.PaymentId

    ) AS RP
)

SELECT
    RA.*,

    CASE

        WHEN RetryPaymentId IS NULL
            THEN 'NO_RETRY_ATTEMPT'

        WHEN RetryPaymentMethodCode <> PaymentMethodCode
            THEN 'PAYMENT_METHOD_CHANGED'

        ELSE 'SAME_PAYMENT_METHOD'

    END AS RetryMethodClassification,

    CASE

        WHEN RetryPaymentId IS NULL
            THEN 'NO_RETRY'

        WHEN RetryCapturedAmount >= RetryPaymentAmount
            THEN 'FULLY_CAPTURED_RETRY'

        WHEN RetryCapturedAmount > 0
            THEN 'PARTIALLY_CAPTURED_RETRY'

        WHEN RetryPaymentStatus = 'FAILED'
            THEN 'RETRY_FAILED'

        WHEN RetryPaymentStatus = 'CANCELLED'
            THEN 'RETRY_CANCELLED'

        WHEN RetryPaymentStatus IN
        (
            'PENDING',
            'AUTHORIZED'
        )
            THEN 'RETRY_IN_PROGRESS'

        ELSE 'REVIEW_REQUIRED'

    END AS RetryOutcome

FROM RetryAnalysis AS RA

ORDER BY
    FailedAt DESC,
    PaymentId DESC;


--------------------------------------------------
-- 06. FINANCIAL EXPOSURE OF FAILED ORDERS
--------------------------------------------------

;WITH FailedOrderMetrics AS
(
    SELECT
        OrderId,
        CurrencyCode,

        COUNT_BIG(*) AS FailedAttemptCount,

        CAST
        (
            SUM(PaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalFailedAttemptAmount,

        MIN(FailedAt) AS FirstFailureAt,

        MAX(FailedAt) AS LastFailureAt

    FROM dbo.vw_PaymentOverview

    WHERE PaymentStatus = 'FAILED'

    GROUP BY
        OrderId,
        CurrencyCode
),

OrderExposure AS
(
    SELECT
        OS.OrderId,
        OS.OrderNumber,
        OS.OrderStatus,
        OS.OrderPaymentStatus,
        OS.CustomerId,
        OS.CustomerEmail,
        OS.CurrencyCode,
        OS.OrderTotalAmount,
        FM.FailedAttemptCount,
        FM.TotalFailedAttemptAmount,
        OS.TotalCapturedAmount,
        OS.TotalRefundedAmount,
        OS.TotalNetPaidAmount,
        OS.OutstandingPaymentAmount,
        OS.AvailableNewPaymentAmount,
        OS.ActivePaymentCount,
        FM.FirstFailureAt,
        FM.LastFailureAt,

        CASE

            WHEN OS.IsCurrencyConsistent = 0
              OR OS.IsFinanciallyConsistent = 0
              OR OS.IsPaymentCommitmentConsistent = 0

                THEN 'DATA_REVIEW_REQUIRED'

            WHEN OS.OrderStatus IN
            (
                'CANCELLED',
                'RETURNED'
            )
                THEN 'CLOSED_ORDER'

            WHEN OS.IsFullyCollected = 1
                THEN 'FULLY_COLLECTED'

            WHEN OS.TotalCapturedAmount > 0
                THEN 'PARTIALLY_COLLECTED'

            WHEN OS.ActivePaymentCount > 0
                THEN 'AWAITING_COLLECTION'

            ELSE 'UNCOLLECTED'

        END AS FinancialExposureStatus

    FROM FailedOrderMetrics AS FM

    INNER JOIN dbo.vw_OrderPaymentSummary AS OS

        ON FM.OrderId = OS.OrderId

        AND FM.CurrencyCode = OS.CurrencyCode
)

SELECT
    OE.*,

    CAST
    (
        SUM(OutstandingPaymentAmount) OVER
        (
            PARTITION BY CurrencyCode
        )

        AS DECIMAL(28,2)

    ) AS TotalAffectedOrderOutstandingAmount,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY OutstandingPaymentAmount DESC

    ) AS FinancialExposureRank,

    CASE

        WHEN FinancialExposureStatus =
             'DATA_REVIEW_REQUIRED'
            THEN 'INVESTIGATE_DATA_INTEGRITY'

        WHEN FinancialExposureStatus = 'CLOSED_ORDER'
            THEN 'NO_NEW_COLLECTION_REQUIRED'

        WHEN FinancialExposureStatus = 'FULLY_COLLECTED'
            THEN 'NO_COLLECTION_ACTION_REQUIRED'

        WHEN ActivePaymentCount > 0
            THEN 'MONITOR_ACTIVE_PAYMENT'

        WHEN OutstandingPaymentAmount > 0
            THEN 'REVIEW_PAYMENT_RETRY_OPTIONS'

        ELSE 'NO_ACTION_REQUIRED'

    END AS RecommendedAction

FROM OrderExposure AS OE

ORDER BY
    CurrencyCode,
    FinancialExposureRank,
    OrderId;

GO