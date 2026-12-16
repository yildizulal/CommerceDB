USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- CUSTOMER PAYMENT BEHAVIOR
--------------------------------------------------

--------------------------------------------------
-- 01. CUSTOMER PAYMENT OVERVIEW
--------------------------------------------------

;WITH CustomerPaymentMetrics AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

        COUNT(DISTINCT OrderId)
            AS DistinctOrderCount,

        COUNT(DISTINCT PaymentMethodId)
            AS DistinctPaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'CANCELLED'
                    THEN 1
            END
        ) AS CancelledPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActivePayment = 1
                    THEN 1
            END
        ) AS ActivePaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsOnlinePayment = 1
                    THEN 1
            END
        ) AS OnlinePaymentCount,

        CAST
        (
            SUM(PaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalPaymentAttemptAmount,

        CAST
        (
            SUM(CapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(RefundedAmount)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount,

        CAST
        (
            SUM(NetPaidAmount)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount,

        CAST
        (
            AVG
            (
                CASE
                    WHEN CapturedAmount > 0
                        THEN CapturedAmount
                END
            )

            AS DECIMAL(19,2)

        ) AS AverageSuccessfulPaymentAmount,

        MIN(CreatedAt) AS FirstPaymentAt,

        MAX(CreatedAt) AS LastPaymentAt

    FROM dbo.vw_PaymentOverview

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
)

SELECT
    CM.*,

    CAST
    (
        SuccessfulPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentCollectionRatePercentage,

    CAST
    (
        FailedPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentFailureRatePercentage,

    CAST
    (
        OnlinePaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS OnlinePaymentPreferencePercentage,

    CAST
    (
        TotalRefundedAmount * 100.0
        / NULLIF(TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountRatePercentage

FROM CustomerPaymentMetrics AS CM

ORDER BY
    CurrencyCode,
    TotalNetPaidAmount DESC,
    CustomerId;


--------------------------------------------------
-- 02. CUSTOMER PAYMENT METHOD PREFERENCES
--------------------------------------------------

;WITH MethodPreferences AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,

        COUNT_BIG(*) AS PaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulPaymentCount,

        CAST
        (
            SUM(CapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(NetPaidAmount)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount

    FROM dbo.vw_PaymentOverview

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName
),

PreferenceRanking AS
(
    SELECT
        MP.*,

        SUM(PaymentCount) OVER
        (
            PARTITION BY
                CustomerId,
                CurrencyCode

        ) AS CustomerTotalPaymentCount,

        DENSE_RANK() OVER
        (
            PARTITION BY
                CustomerId,
                CurrencyCode

            ORDER BY PaymentCount DESC

        ) AS PreferenceRank,

        ROW_NUMBER() OVER
        (
            PARTITION BY
                CustomerId,
                CurrencyCode

            ORDER BY
                PaymentCount DESC,
                SuccessfulPaymentCount DESC,
                TotalCapturedAmount DESC,
                PaymentMethodId

        ) AS PreferencePosition

    FROM MethodPreferences AS MP
)

SELECT
    PR.*,

    CAST
    (
        PaymentCount * 100.0
        / NULLIF(CustomerTotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS MethodPreferencePercentage,

    CASE

        WHEN PreferencePosition = 1
            THEN 'PRIMARY_PAYMENT_METHOD'

        ELSE 'ALTERNATIVE_PAYMENT_METHOD'

    END AS PreferenceClassification

FROM PreferenceRanking AS PR

ORDER BY
    CurrencyCode,
    CustomerId,
    PreferencePosition;


--------------------------------------------------
-- 03. CUSTOMER NET COLLECTION CONTRIBUTION
--------------------------------------------------

;WITH CustomerContribution AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

        COUNT
        (
            DISTINCT CASE
                WHEN CapturedAmount > 0
                    THEN OrderId
            END
        ) AS CollectedOrderCount,

        CAST
        (
            SUM(CapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(RefundedAmount)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount,

        CAST
        (
            SUM(NetPaidAmount)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount

    FROM dbo.vw_PaymentOverview

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
),

ContributionRanking AS
(
    SELECT
        CC.*,

        SUM(TotalNetPaidAmount) OVER
        (
            PARTITION BY CurrencyCode

        ) AS CompanyNetPaidAmount,

        SUM(TotalNetPaidAmount) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                TotalNetPaidAmount DESC,
                CustomerId

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW

        ) AS CumulativeNetPaidAmount,

        DENSE_RANK() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY TotalNetPaidAmount DESC

        ) AS CustomerContributionRank

    FROM CustomerContribution AS CC
)

SELECT
    CR.*,

    CAST
    (
        TotalNetPaidAmount * 100.0

        / NULLIF
          (
              CAST(CompanyNetPaidAmount AS DECIMAL(28,2)),
              0
          )

        AS DECIMAL(10,2)

    ) AS CompanyNetCollectionSharePercentage,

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

    ) AS CumulativeContributionPercentage

FROM ContributionRanking AS CR

ORDER BY
    CurrencyCode,
    CustomerContributionRank,
    CustomerId;


--------------------------------------------------
-- 04. CUSTOMER REFUND BEHAVIOR
--------------------------------------------------

;WITH CustomerPaymentTotals AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulPaymentCount,

        CAST
        (
            SUM(CapturedAmount)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            SUM(RefundedAmount)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount

    FROM dbo.vw_PaymentOverview

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
),

CustomerRefundMetrics AS
(
    SELECT
        CustomerId,
        CurrencyCode,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT(DISTINCT OrderId)
            AS OrdersWithRefundRequests,

        COUNT(DISTINCT PaymentId)
            AS PaymentsWithRefundRequests,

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

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS TotalRequestedRefundAmount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        MAX(RequestedAt) AS LastRefundRequestedAt

    FROM dbo.vw_RefundOverview

    GROUP BY
        CustomerId,
        CurrencyCode
)

SELECT
    CP.CustomerId,
    CP.CustomerEmail,
    CP.CurrencyCode,
    CP.TotalPaymentCount,
    CP.SuccessfulPaymentCount,
    CP.TotalCapturedAmount,
    CP.TotalRefundedAmount,

    ISNULL(CR.TotalRefundCount, 0)
        AS TotalRefundCount,

    ISNULL(CR.OrdersWithRefundRequests, 0)
        AS OrdersWithRefundRequests,

    ISNULL(CR.PaymentsWithRefundRequests, 0)
        AS PaymentsWithRefundRequests,

    ISNULL(CR.CompletedRefundCount, 0)
        AS CompletedRefundCount,

    ISNULL(CR.ActiveRefundCount, 0)
        AS ActiveRefundCount,

    ISNULL(CR.FailedRefundCount, 0)
        AS FailedRefundCount,

    ISNULL(CR.TotalRequestedRefundAmount, 0)
        AS TotalRequestedRefundAmount,

    ISNULL(CR.TotalActiveRefundAmount, 0)
        AS TotalActiveRefundAmount,

    CR.LastRefundRequestedAt,

    CAST
    (
        CP.TotalRefundedAmount * 100.0
        / NULLIF(CP.TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountRatePercentage,

    CASE

        WHEN ISNULL(CR.TotalRefundCount, 0) = 0
            THEN 'NO_REFUND_HISTORY'

        WHEN ISNULL(CR.ActiveRefundCount, 0) > 0
            THEN 'ACTIVE_REFUND_REQUESTS'

        WHEN CP.TotalRefundedAmount > 0
            THEN 'COMPLETED_REFUND_HISTORY'

        ELSE 'RESOLVED_REFUND_REQUESTS'

    END AS CustomerRefundClassification

FROM CustomerPaymentTotals AS CP

LEFT JOIN CustomerRefundMetrics AS CR

    ON CP.CustomerId = CR.CustomerId

    AND CP.CurrencyCode = CR.CurrencyCode

ORDER BY
    CP.CurrencyCode,
    CP.TotalRefundedAmount DESC,
    CP.CustomerId;


--------------------------------------------------
-- 05. CUSTOMER PAYMENT BEHAVIOR SEGMENTATION
--------------------------------------------------

;WITH CustomerBehavior AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

        COUNT(DISTINCT OrderId)
            AS DistinctOrderCount,

        COUNT(DISTINCT PaymentMethodId)
            AS DistinctPaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsOnlinePayment = 1
                    THEN 1
            END
        ) AS OnlinePaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActivePayment = 1
                    THEN 1
            END
        ) AS ActivePaymentCount

    FROM dbo.vw_PaymentOverview

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
)

SELECT
    CB.*,

    CASE

        WHEN TotalPaymentCount < 10
            THEN 'LIMITED_PAYMENT_HISTORY'

        ELSE 'ESTABLISHED_PAYMENT_HISTORY'

    END AS PaymentHistorySegment,

    CASE

        WHEN OnlinePaymentCount = TotalPaymentCount
            THEN 'ONLINE_ONLY'

        WHEN OnlinePaymentCount = 0
            THEN 'OFFLINE_ONLY'

        WHEN OnlinePaymentCount * 100.0
             / NULLIF(TotalPaymentCount, 0) >= 70
            THEN 'ONLINE_PREFERRED'

        WHEN OnlinePaymentCount * 100.0
             / NULLIF(TotalPaymentCount, 0) <= 30
            THEN 'OFFLINE_PREFERRED'

        ELSE 'MIXED_CHANNEL'

    END AS PaymentChannelSegment,

    CASE

        WHEN DistinctPaymentMethodCount = 1
            THEN 'SINGLE_METHOD_USER'

        WHEN DistinctPaymentMethodCount = 2
            THEN 'DUAL_METHOD_USER'

        ELSE 'MULTI_METHOD_USER'

    END AS PaymentMethodSegment,

    CASE

        WHEN SuccessfulPaymentCount = 0
         AND ActivePaymentCount > 0
            THEN 'AWAITING_FIRST_COLLECTION'

        WHEN SuccessfulPaymentCount = 0
            THEN 'NO_SUCCESSFUL_COLLECTION'

        WHEN SuccessfulPaymentCount = 1
            THEN 'SINGLE_SUCCESSFUL_PAYMENT'

        ELSE 'MULTIPLE_SUCCESSFUL_PAYMENTS'

    END AS CollectionBehaviorSegment

FROM CustomerBehavior AS CB

ORDER BY
    CurrencyCode,
    CustomerId;


--------------------------------------------------
-- 06. CUSTOMER PAYMENT OPERATIONAL REVIEW
--------------------------------------------------

;WITH CustomerOrderMetrics AS
(
    SELECT
        CustomerId,
        CustomerEmail,
        CurrencyCode,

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
                WHEN OutstandingPaymentAmount > 0
                    THEN 1
            END
        ) AS OutstandingOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN HasSplitPayment = 1
                    THEN 1
            END
        ) AS SplitPaymentOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN HasPaymentRetryCandidate = 1
                    THEN 1
            END
        ) AS PaymentRetryCandidateOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN RequiresRefundReview = 1
                  OR RequiresPaymentCancellationReview = 1
                    THEN 1
            END
        ) AS ClosedOrderReviewCount,

        COUNT_BIG
        (
            CASE
                WHEN IsCurrencyConsistent = 0
                  OR IsFinanciallyConsistent = 0
                  OR IsPaymentCommitmentConsistent = 0
                    THEN 1
            END
        ) AS InconsistentOrderCount,

        CAST
        (
            SUM(OutstandingPaymentAmount)
            AS DECIMAL(28,2)
        ) AS TotalOutstandingAmount,

        CAST
        (
            SUM(TotalActiveRefundAmount)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        SUM(ActivePaymentCount)
            AS ActivePaymentCount,

        SUM(FailedPaymentCount)
            AS FailedPaymentCount

    FROM dbo.vw_OrderPaymentSummary

    GROUP BY
        CustomerId,
        CustomerEmail,
        CurrencyCode
),

ReviewClassification AS
(
    SELECT
        CO.*,

        CASE

            WHEN InconsistentOrderCount > 0
                THEN 1

            WHEN ClosedOrderReviewCount > 0
                THEN 2

            WHEN TotalOutstandingAmount > 0
             AND ActivePaymentCount = 0
                THEN 2

            WHEN TotalActiveRefundAmount > 0
                THEN 3

            WHEN TotalOutstandingAmount > 0
                THEN 3

            ELSE 4

        END AS ReviewPriorityLevel

    FROM CustomerOrderMetrics AS CO
)

SELECT
    RC.*,

    CASE ReviewPriorityLevel

        WHEN 1 THEN 'CRITICAL'

        WHEN 2 THEN 'HIGH'

        WHEN 3 THEN 'MEDIUM'

        ELSE 'LOW'

    END AS ReviewPriority,

    CASE

        WHEN InconsistentOrderCount > 0
            THEN 'INVESTIGATE_PAYMENT_INTEGRITY'

        WHEN ClosedOrderReviewCount > 0
            THEN 'REVIEW_CLOSED_ORDER_PAYMENTS'

        WHEN TotalOutstandingAmount > 0
         AND ActivePaymentCount = 0
            THEN 'REVIEW_COLLECTION_OPTIONS'

        WHEN TotalActiveRefundAmount > 0
            THEN 'MONITOR_ACTIVE_REFUND_REQUESTS'

        WHEN TotalOutstandingAmount > 0
            THEN 'MONITOR_PENDING_COLLECTIONS'

        ELSE 'NO_IMMEDIATE_ACTION_REQUIRED'

    END AS RecommendedAction,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY
            ReviewPriorityLevel,
            TotalOutstandingAmount DESC,
            TotalActiveRefundAmount DESC

    ) AS CustomerReviewRank

FROM ReviewClassification AS RC

ORDER BY
    CurrencyCode,
    CustomerReviewRank,
    CustomerId;

GO