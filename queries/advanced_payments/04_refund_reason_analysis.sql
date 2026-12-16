USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- REFUND REASON ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. REFUND REASON PERFORMANCE
--------------------------------------------------

;WITH RefundReasonMetrics AS
(
    SELECT
        CurrencyCode,
        RefundReasonCode,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT(DISTINCT PaymentId)
            AS AffectedPaymentCount,

        COUNT(DISTINCT OrderId)
            AS AffectedOrderCount,

        COUNT(DISTINCT CustomerId)
            AS AffectedCustomerCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN 1
            END
        ) AS CompletedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'REJECTED'
                    THEN 1
            END
        ) AS RejectedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'CANCELLED'
                    THEN 1
            END
        ) AS CancelledRefundCount,

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS TotalRequestedRefundAmount,

        CAST
        (
            SUM(CompletedRefundAmountImpact)
            AS DECIMAL(28,2)
        ) AS TotalCompletedRefundAmount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        CAST
        (
            AVG(RefundAmount)
            AS DECIMAL(19,2)
        ) AS AverageRefundAmount,

        MIN(RequestedAt) AS FirstRefundRequestedAt,

        MAX(RequestedAt) AS LastRefundRequestedAt

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        RefundReasonCode
)

SELECT
    RM.*,

    CAST
    (
        TotalRefundCount * 100.0

        / NULLIF
          (
              SUM(TotalRefundCount) OVER
              (
                  PARTITION BY CurrencyCode
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundReasonSharePercentage,

    CAST
    (
        CompletedRefundCount * 100.0
        / NULLIF(TotalRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS RefundCompletionPercentage,

    CAST
    (
        CompletedRefundCount * 100.0

        / NULLIF
          (
              CompletedRefundCount + FailedRefundCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundExecutionSuccessPercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode
        ORDER BY TotalRefundCount DESC

    ) AS RefundReasonRank,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode
        ORDER BY TotalCompletedRefundAmount DESC

    ) AS FinancialImpactRank

FROM RefundReasonMetrics AS RM

ORDER BY
    CurrencyCode,
    RefundReasonRank,
    RefundReasonCode;


--------------------------------------------------
-- 02. REFUND REASON FINANCIAL IMPACT
--------------------------------------------------

;WITH FinancialImpact AS
(
    SELECT
        CurrencyCode,
        RefundReasonCode,

        CAST
        (
            SUM(CompletedRefundAmountImpact)
            AS DECIMAL(28,2)
        ) AS CompletedRefundAmount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS ActiveRefundAmount,

        CAST
        (
            SUM(NetCashFlowImpact)
            AS DECIMAL(28,2)
        ) AS NetCashFlowImpact

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        RefundReasonCode
),

FinancialExposure AS
(
    SELECT
        FI.*,

        CAST
        (
            CompletedRefundAmount
            + ActiveRefundAmount

            AS DECIMAL(30,2)

        ) AS PotentialTotalRefundAmount

    FROM FinancialImpact AS FI
)

SELECT
    FE.*,

    CAST
    (
        CompletedRefundAmount * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(CompletedRefundAmount) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS CompletedRefundAmountSharePercentage,

    CAST
    (
        ActiveRefundAmount * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(ActiveRefundAmount) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS ActiveRefundAmountSharePercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY PotentialTotalRefundAmount DESC

    ) AS FinancialExposureRank

FROM FinancialExposure AS FE

ORDER BY
    CurrencyCode,
    FinancialExposureRank,
    RefundReasonCode;


--------------------------------------------------
-- 03. REFUND REASONS BY PAYMENT METHOD
--------------------------------------------------

;WITH MethodRefundMetrics AS
(
    SELECT
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,
        RefundReasonCode,

        COUNT_BIG(*) AS RefundCount,

        COUNT(DISTINCT PaymentId)
            AS AffectedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN 1
            END
        ) AS CompletedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundCount,

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS TotalRequestedRefundAmount,

        CAST
        (
            SUM(CompletedRefundAmountImpact)
            AS DECIMAL(28,2)
        ) AS TotalCompletedRefundAmount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,
        RefundReasonCode
)

SELECT
    MR.*,

    CAST
    (
        RefundCount * 100.0

        / NULLIF
          (
              SUM(RefundCount) OVER
              (
                  PARTITION BY
                      CurrencyCode,
                      PaymentMethodId
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS MethodRefundReasonSharePercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY
            CurrencyCode,
            PaymentMethodId

        ORDER BY RefundCount DESC

    ) AS MethodRefundReasonRank

FROM MethodRefundMetrics AS MR

ORDER BY
    CurrencyCode,
    PaymentMethodId,
    MethodRefundReasonRank,
    RefundReasonCode;


--------------------------------------------------
-- 04. REFUND REASON RESOLUTION PERFORMANCE
--------------------------------------------------

;WITH ResolutionMetrics AS
(
    SELECT
        CurrencyCode,
        RefundReasonCode,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsTerminalRefund = 1
                    THEN 1
            END
        ) AS ResolvedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundCount,

        CAST
        (
            AVG
            (
                CAST
                (
                    ApprovalDurationSeconds
                    AS DECIMAL(19,2)
                )
            )

            AS DECIMAL(19,2)

        ) AS AverageApprovalDurationSeconds,

        CAST
        (
            AVG
            (
                CAST
                (
                    ExecutionDurationSeconds
                    AS DECIMAL(19,2)
                )
            )

            AS DECIMAL(19,2)

        ) AS AverageExecutionDurationSeconds,

        CAST
        (
            AVG
            (
                CAST
                (
                    ResolutionDurationSeconds
                    AS DECIMAL(19,2)
                )
            )

            AS DECIMAL(19,2)

        ) AS AverageResolutionDurationSeconds,

        MAX(ResolutionDurationSeconds)
            AS MaximumResolutionDurationSeconds,

        MAX(ActiveRefundAgeSeconds)
            AS OldestActiveRefundAgeSeconds,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                 AND ActiveRefundAgeSeconds >= 86400
                    THEN 1
            END
        ) AS ActiveRefundsOlderThan24Hours,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                 AND ActiveRefundAgeSeconds >= 604800
                    THEN 1
            END
        ) AS ActiveRefundsOlderThan7Days

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        RefundReasonCode
)

SELECT
    RM.*,

    CAST
    (
        ResolvedRefundCount * 100.0
        / NULLIF(TotalRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS ResolutionRatePercentage,

    CAST
    (
        AverageResolutionDurationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS AverageResolutionDurationHours,

    CASE

        WHEN ActiveRefundsOlderThan7Days > 0
            THEN 'LONG_PENDING_REFUND_REVIEW'

        WHEN ActiveRefundsOlderThan24Hours > 0
            THEN 'DELAY_REVIEW_REQUIRED'

        WHEN ActiveRefundCount > 0
            THEN 'ACTIVE_REFUNDS_PRESENT'

        ELSE 'ALL_REQUESTS_RESOLVED'

    END AS ResolutionPerformanceStatus

FROM ResolutionMetrics AS RM

ORDER BY
    CurrencyCode,
    ActiveRefundsOlderThan7Days DESC,
    ActiveRefundCount DESC,
    RefundReasonCode;


--------------------------------------------------
-- 05. FULL VS PARTIAL REFUND ANALYSIS
--------------------------------------------------

;WITH RefundScopeMetrics AS
(
    SELECT
        CurrencyCode,
        RefundReasonCode,
        RefundScope,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN 1
            END
        ) AS CompletedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundCount,

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS TotalRequestedRefundAmount,

        CAST
        (
            SUM(CompletedRefundAmountImpact)
            AS DECIMAL(28,2)
        ) AS TotalCompletedRefundAmount,

        CAST
        (
            AVG(OriginalTransactionRefundPercentage)
            AS DECIMAL(19,2)
        ) AS AverageOriginalRefundPercentage

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        RefundReasonCode,
        RefundScope
)

SELECT
    RS.*,

    CAST
    (
        TotalRefundCount * 100.0

        / NULLIF
          (
              SUM(TotalRefundCount) OVER
              (
                  PARTITION BY
                      CurrencyCode,
                      RefundReasonCode
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundScopeSharePercentage

FROM RefundScopeMetrics AS RS

ORDER BY
    CurrencyCode,
    RefundReasonCode,
    TotalRefundCount DESC;


--------------------------------------------------
-- 06. REFUND REASON BUSINESS RECOMMENDATIONS
--------------------------------------------------

;WITH BusinessMetrics AS
(
    SELECT
        CurrencyCode,
        RefundReasonCode,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                 AND ActiveRefundAgeSeconds >= 604800
                    THEN 1
            END
        ) AS LongPendingRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsCurrencyConsistent = 0

                  OR IsOriginalTransactionConsistent = 0

                  OR IsRefundTransactionConsistent = 0

                  OR IsOriginalRefundCapacityConsistent = 0

                  OR IsPaymentRefundCapacityConsistent = 0

                  OR IsRefundLedgerConsistent = 0

                  OR IsTransactionLedgerConsistent = 0

                    THEN 1
            END
        ) AS InconsistentRefundCount,

        CAST
        (
            SUM(CompletedRefundAmountImpact)
            AS DECIMAL(28,2)
        ) AS TotalCompletedRefundAmount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount

    FROM dbo.vw_RefundOverview

    GROUP BY
        CurrencyCode,
        RefundReasonCode
),

BusinessClassification AS
(
    SELECT
        BM.*,

        CASE

            WHEN InconsistentRefundCount > 0
                THEN 1

            WHEN LongPendingRefundCount > 0
                THEN 2

            WHEN FailedRefundCount > 0
                THEN 2

            WHEN RefundReasonCode IN
            (
                'DUPLICATE_PAYMENT',
                'OVERPAYMENT',
                'DAMAGED_PRODUCT',
                'WRONG_PRODUCT'
            )
                THEN 2

            WHEN ActiveRefundCount > 0
                THEN 3

            ELSE 4

        END AS ReviewPriorityLevel

    FROM BusinessMetrics AS BM
)

SELECT
    BC.*,

    CASE ReviewPriorityLevel

        WHEN 1 THEN 'CRITICAL'

        WHEN 2 THEN 'HIGH'

        WHEN 3 THEN 'MEDIUM'

        ELSE 'LOW'

    END AS ReviewPriority,

    CASE

        WHEN InconsistentRefundCount > 0
            THEN 'INVESTIGATE_REFUND_INTEGRITY'

        WHEN LongPendingRefundCount > 0
            THEN 'REVIEW_LONG_PENDING_REFUNDS'

        WHEN FailedRefundCount > 0
            THEN 'INVESTIGATE_REFUND_EXECUTION_FAILURE'

        WHEN RefundReasonCode = 'ORDER_CANCELLED'
            THEN 'REVIEW_ORDER_CANCELLATION_PROCESS'

        WHEN RefundReasonCode = 'PRODUCT_RETURN'
            THEN 'ANALYZE_PRODUCT_RETURN_PATTERNS'

        WHEN RefundReasonCode = 'DAMAGED_PRODUCT'
            THEN 'REVIEW_PACKAGING_AND_QUALITY_CONTROL'

        WHEN RefundReasonCode = 'WRONG_PRODUCT'
            THEN 'REVIEW_WAREHOUSE_PICKING_ACCURACY'

        WHEN RefundReasonCode = 'DUPLICATE_PAYMENT'
            THEN 'REVIEW_PAYMENT_IDEMPOTENCY'

        WHEN RefundReasonCode = 'OVERPAYMENT'
            THEN 'REVIEW_PAYMENT_AMOUNT_VALIDATION'

        WHEN RefundReasonCode = 'PRICE_ADJUSTMENT'
            THEN 'REVIEW_PRICING_AND_DISCOUNT_POLICIES'

        WHEN RefundReasonCode = 'CUSTOMER_REQUEST'
            THEN 'REVIEW_CUSTOMER_REFUND_REQUESTS'

        ELSE 'REVIEW_REFUND_REASON_DETAILS'

    END AS RecommendedAction,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY
            ReviewPriorityLevel,
            TotalActiveRefundAmount DESC,
            TotalCompletedRefundAmount DESC

    ) AS BusinessReviewRank

FROM BusinessClassification AS BC

ORDER BY
    CurrencyCode,
    BusinessReviewRank,
    RefundReasonCode;

GO