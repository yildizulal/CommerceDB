USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- PAYMENT METHOD SUMMARY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_PaymentMethodSummary
AS

--------------------------------------------------
-- 01. SUPPORTED CURRENCIES
--------------------------------------------------

WITH SupportedCurrencies AS
(
    SELECT CurrencyCode

    FROM
    (
        VALUES
            (CAST('TRY' AS CHAR(3))),
            (CAST('USD' AS CHAR(3))),
            (CAST('EUR' AS CHAR(3)))
    ) AS C(CurrencyCode)
),

--------------------------------------------------
-- 02. PAYMENT METHOD AGGREGATION
--------------------------------------------------

PaymentMetrics AS
(
    SELECT

        PaymentMethodId,

        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

        COUNT(DISTINCT OrderId)
            AS DistinctOrderCount,

        COUNT(DISTINCT CustomerId)
            AS DistinctCustomerCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'PENDING'
                    THEN 1
            END
        ) AS PendingPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'AUTHORIZED'
                    THEN 1
            END
        ) AS AuthorizedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'PARTIALLY_CAPTURED'
                    THEN 1
            END
        ) AS PartiallyCapturedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'CAPTURED'
                    THEN 1
            END
        ) AS CapturedPaymentCount,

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
                WHEN PaymentStatus = 'PARTIALLY_REFUNDED'
                    THEN 1
            END
        ) AS PartiallyRefundedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'REFUNDED'
                    THEN 1
            END
        ) AS RefundedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulCollectionPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsFullyCaptured = 1
                    THEN 1
            END
        ) AS FullyCapturedPaymentCount,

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
                WHEN HasCompletedRefund = 1
                    THEN 1
            END
        ) AS PaymentsWithRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN HasActiveRefund = 1
                    THEN 1
            END
        ) AS PaymentsWithActiveRefundCount,

        --------------------------------------------------
        -- FINANCIAL AGGREGATION
        --------------------------------------------------

        SUM(PaymentAmount)
            AS TotalPaymentAttemptAmount,

        SUM(AuthorizedAmount)
            AS TotalAuthorizedAmount,

        SUM(CapturedAmount)
            AS TotalCapturedAmount,

        SUM(RefundedAmount)
            AS TotalRefundedAmount,

        SUM(NetPaidAmount)
            AS TotalNetPaidAmount,

        SUM(CommittedPaymentAmount)
            AS TotalCommittedPaymentAmount,

        SUM(RemainingCaptureAmount)
            AS TotalRemainingCaptureAmount,

        SUM(RemainingAuthorizedCaptureAmount)
            AS TotalRemainingAuthorizedCaptureAmount,

        SUM(ActiveRefundAmount)
            AS TotalActiveRefundAmount,

        SUM(AvailableRefundBalance)
            AS TotalAvailableRefundBalance,

        SUM(LedgerVoidedAmount)
            AS TotalVoidedAmount,

        AVG(PaymentAmount)
            AS AveragePaymentAttemptAmount,

        AVG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN CapturedAmount
            END
        ) AS AverageCapturedPaymentAmount,

        MIN
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN CapturedAmount
            END
        ) AS MinimumCapturedPaymentAmount,

        MAX(CapturedAmount)
            AS MaximumCapturedPaymentAmount,

        --------------------------------------------------
        -- TRANSACTION AGGREGATION
        --------------------------------------------------

        SUM(TotalTransactionCount)
            AS TotalTransactionCount,

        SUM(SuccessfulTransactionCount)
            AS SuccessfulTransactionCount,

        SUM(FailedTransactionCount)
            AS FailedTransactionCount,

        SUM(CancelledTransactionCount)
            AS CancelledTransactionCount,

        SUM(ActiveTransactionCount)
            AS ActiveTransactionCount,

        --------------------------------------------------
        -- REFUND AGGREGATION
        --------------------------------------------------

        SUM(TotalRefundCount)
            AS TotalRefundCount,

        SUM(PendingRefundCount)
            AS PendingRefundCount,

        SUM(ApprovedRefundCount)
            AS ApprovedRefundCount,

        SUM(ProcessingRefundCount)
            AS ProcessingRefundCount,

        SUM(CompletedRefundCount)
            AS CompletedRefundCount,

        SUM(FailedRefundCount)
            AS FailedRefundCount,

        SUM(RejectedRefundCount)
            AS RejectedRefundCount,

        SUM(CancelledRefundCount)
            AS CancelledRefundCount,

        --------------------------------------------------
        -- INTEGRITY AGGREGATION
        --------------------------------------------------

        COUNT_BIG
        (
            CASE

                WHEN IsOrderCurrencyConsistent = 0

                  OR IsTransactionLedgerConsistent = 0

                  OR IsRefundLedgerConsistent = 0

                  OR IsRefundCapacityConsistent = 0

                    THEN 1

            END

        ) AS InconsistentPaymentCount,

        --------------------------------------------------
        -- DATE AND DURATION METRICS
        --------------------------------------------------

        MIN(CreatedAt)
            AS FirstPaymentAt,

        MAX(CreatedAt)
            AS LastPaymentAt,

        MAX(CapturedAt)
            AS LastCaptureAt,

        MAX(LastRefundedAt)
            AS LastRefundAt,

        AVG
        (
            CAST
            (
                AuthorizationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageAuthorizationDurationSeconds,

        AVG
        (
            CAST
            (
                CaptureDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageCaptureDurationSeconds,

        AVG
        (
            CAST
            (
                FailureDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageFailureDurationSeconds

    FROM dbo.vw_PaymentOverview

    GROUP BY

        PaymentMethodId,

        CurrencyCode
),

--------------------------------------------------
-- 03. PAYMENT METHOD BASE DATA
--------------------------------------------------

MethodData AS
(
    SELECT

        PM.PaymentMethodId,

        PM.PaymentMethodCode,

        PM.PaymentMethodName,

        PM.Description,

        SC.CurrencyCode,

        PM.IsOnlinePayment,

        PM.RequiresManualConfirmation,

        PM.SupportsRefund,

        PM.SupportsPartialRefund,

        PM.IsActive AS IsPaymentMethodActive,

        PM.DisplayOrder,

        --------------------------------------------------
        -- PAYMENT COUNTS
        --------------------------------------------------

        ISNULL(M.TotalPaymentCount, 0)
            AS TotalPaymentCount,

        ISNULL(M.DistinctOrderCount, 0)
            AS DistinctOrderCount,

        ISNULL(M.DistinctCustomerCount, 0)
            AS DistinctCustomerCount,

        ISNULL(M.PendingPaymentCount, 0)
            AS PendingPaymentCount,

        ISNULL(M.AuthorizedPaymentCount, 0)
            AS AuthorizedPaymentCount,

        ISNULL(M.PartiallyCapturedPaymentCount, 0)
            AS PartiallyCapturedPaymentCount,

        ISNULL(M.CapturedPaymentCount, 0)
            AS CapturedPaymentCount,

        ISNULL(M.FailedPaymentCount, 0)
            AS FailedPaymentCount,

        ISNULL(M.CancelledPaymentCount, 0)
            AS CancelledPaymentCount,

        ISNULL(M.PartiallyRefundedPaymentCount, 0)
            AS PartiallyRefundedPaymentCount,

        ISNULL(M.RefundedPaymentCount, 0)
            AS RefundedPaymentCount,

        ISNULL(M.SuccessfulCollectionPaymentCount, 0)
            AS SuccessfulCollectionPaymentCount,

        ISNULL(M.FullyCapturedPaymentCount, 0)
            AS FullyCapturedPaymentCount,

        ISNULL(M.ActivePaymentCount, 0)
            AS ActivePaymentCount,

        ISNULL(M.PaymentsWithRefundCount, 0)
            AS PaymentsWithRefundCount,

        ISNULL(M.PaymentsWithActiveRefundCount, 0)
            AS PaymentsWithActiveRefundCount,

        --------------------------------------------------
        -- FINANCIAL AMOUNTS
        --------------------------------------------------

        CAST
        (
            ISNULL(M.TotalPaymentAttemptAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalPaymentAttemptAmount,

        CAST
        (
            ISNULL(M.TotalAuthorizedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalAuthorizedAmount,

        CAST
        (
            ISNULL(M.TotalCapturedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            ISNULL(M.TotalRefundedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount,

        CAST
        (
            ISNULL(M.TotalNetPaidAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount,

        CAST
        (
            ISNULL(M.TotalCommittedPaymentAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCommittedPaymentAmount,

        CAST
        (
            ISNULL(M.TotalRemainingCaptureAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRemainingCaptureAmount,

        CAST
        (
            ISNULL(M.TotalRemainingAuthorizedCaptureAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRemainingAuthorizedCaptureAmount,

        CAST
        (
            ISNULL(M.TotalActiveRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        CAST
        (
            ISNULL(M.TotalAvailableRefundBalance, 0)
            AS DECIMAL(28,2)
        ) AS TotalAvailableRefundBalance,

        CAST
        (
            ISNULL(M.TotalVoidedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalVoidedAmount,

        CAST
        (
            M.AveragePaymentAttemptAmount
            AS DECIMAL(19,2)
        ) AS AveragePaymentAttemptAmount,

        CAST
        (
            M.AverageCapturedPaymentAmount
            AS DECIMAL(19,2)
        ) AS AverageCapturedPaymentAmount,

        M.MinimumCapturedPaymentAmount,

        M.MaximumCapturedPaymentAmount,

        --------------------------------------------------
        -- TRANSACTION COUNTS
        --------------------------------------------------

        ISNULL(M.TotalTransactionCount, 0)
            AS TotalTransactionCount,

        ISNULL(M.SuccessfulTransactionCount, 0)
            AS SuccessfulTransactionCount,

        ISNULL(M.FailedTransactionCount, 0)
            AS FailedTransactionCount,

        ISNULL(M.CancelledTransactionCount, 0)
            AS CancelledTransactionCount,

        ISNULL(M.ActiveTransactionCount, 0)
            AS ActiveTransactionCount,

        --------------------------------------------------
        -- REFUND COUNTS
        --------------------------------------------------

        ISNULL(M.TotalRefundCount, 0)
            AS TotalRefundCount,

        ISNULL(M.PendingRefundCount, 0)
            AS PendingRefundCount,

        ISNULL(M.ApprovedRefundCount, 0)
            AS ApprovedRefundCount,

        ISNULL(M.ProcessingRefundCount, 0)
            AS ProcessingRefundCount,

        ISNULL(M.CompletedRefundCount, 0)
            AS CompletedRefundCount,

        ISNULL(M.FailedRefundCount, 0)
            AS FailedRefundCount,

        ISNULL(M.RejectedRefundCount, 0)
            AS RejectedRefundCount,

        ISNULL(M.CancelledRefundCount, 0)
            AS CancelledRefundCount,

        ISNULL(M.InconsistentPaymentCount, 0)
            AS InconsistentPaymentCount,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        M.FirstPaymentAt,

        M.LastPaymentAt,

        M.LastCaptureAt,

        M.LastRefundAt,

        CAST
        (
            M.AverageAuthorizationDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageAuthorizationDurationSeconds,

        CAST
        (
            M.AverageCaptureDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageCaptureDurationSeconds,

        CAST
        (
            M.AverageFailureDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageFailureDurationSeconds,

        PM.CreatedAt AS PaymentMethodCreatedAt,

        PM.UpdatedAt AS PaymentMethodUpdatedAt

    FROM dbo.PaymentMethods AS PM

    CROSS JOIN SupportedCurrencies AS SC

    LEFT JOIN PaymentMetrics AS M
        ON PM.PaymentMethodId = M.PaymentMethodId

        AND SC.CurrencyCode = M.CurrencyCode
),

--------------------------------------------------
-- 04. COMPANY TOTALS BY CURRENCY
--------------------------------------------------

CurrencyTotals AS
(
    SELECT

        CurrencyCode,

        SUM(TotalPaymentCount)
            AS CompanyPaymentCount,

        SUM(SuccessfulCollectionPaymentCount)
            AS CompanySuccessfulCollectionCount,

        CAST
        (
            SUM(TotalCapturedAmount)
            AS DECIMAL(28,2)
        ) AS CompanyCapturedAmount,

        CAST
        (
            SUM(TotalRefundedAmount)
            AS DECIMAL(28,2)
        ) AS CompanyRefundedAmount,

        CAST
        (
            SUM(TotalNetPaidAmount)
            AS DECIMAL(28,2)
        ) AS CompanyNetPaidAmount

    FROM MethodData

    GROUP BY CurrencyCode
)

--------------------------------------------------
-- 05. PAYMENT METHOD SUMMARY
--------------------------------------------------

SELECT

    MD.*,

    --------------------------------------------------
    -- PAYMENT USAGE METRICS
    --------------------------------------------------

    CAST
    (
        MD.TotalPaymentCount * 100.0

        / NULLIF(CT.CompanyPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentUsagePercentage,

    CAST
    (
        MD.SuccessfulCollectionPaymentCount * 100.0

        / NULLIF(CT.CompanySuccessfulCollectionCount, 0)

        AS DECIMAL(10,2)

    ) AS SuccessfulCollectionSharePercentage,

    CAST
    (
        MD.TotalCapturedAmount * 100.0

        / NULLIF(CT.CompanyCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS CapturedAmountSharePercentage,

    CAST
    (
        MD.TotalNetPaidAmount * 100.0

        / NULLIF(CT.CompanyNetPaidAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetPaidAmountSharePercentage,

    --------------------------------------------------
    -- PAYMENT PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        MD.SuccessfulCollectionPaymentCount * 100.0

        / NULLIF(MD.TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentCollectionRatePercentage,

    CAST
    (
        MD.FullyCapturedPaymentCount * 100.0

        / NULLIF(MD.TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS FullCaptureRatePercentage,

    CAST
    (
        MD.FailedPaymentCount * 100.0

        / NULLIF(MD.TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentFailureRatePercentage,

    CAST
    (
        MD.CancelledPaymentCount * 100.0

        / NULLIF(MD.TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentCancellationRatePercentage,

    CAST
    (
        MD.TotalCapturedAmount * 100.0

        / NULLIF(MD.TotalPaymentAttemptAmount, 0)

        AS DECIMAL(10,2)

    ) AS AttemptAmountCaptureRatePercentage,

    --------------------------------------------------
    -- TRANSACTION PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        MD.SuccessfulTransactionCount * 100.0

        / NULLIF
          (
              MD.SuccessfulTransactionCount
              + MD.FailedTransactionCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS TransactionSuccessRatePercentage,

    CAST
    (
        MD.FailedTransactionCount * 100.0

        / NULLIF
          (
              MD.SuccessfulTransactionCount
              + MD.FailedTransactionCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS TransactionFailureRatePercentage,

    --------------------------------------------------
    -- REFUND PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        MD.TotalRefundedAmount * 100.0

        / NULLIF(MD.TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountRatePercentage,

    CAST
    (
        MD.PaymentsWithRefundCount * 100.0

        / NULLIF(MD.SuccessfulCollectionPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS RefundedPaymentRatePercentage,

    CAST
    (
        MD.CompletedRefundCount * 100.0

        / NULLIF
          (
              MD.CompletedRefundCount
              + MD.FailedRefundCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundExecutionSuccessRatePercentage,

    CAST
    (
        MD.TotalRefundedAmount * 100.0

        / NULLIF(CT.CompanyRefundedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountSharePercentage,

    --------------------------------------------------
    -- PAYMENT METHOD RANKINGS
    --------------------------------------------------

    CASE

        WHEN MD.TotalPaymentCount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY MD.CurrencyCode

                ORDER BY MD.TotalPaymentCount DESC
            )

        ELSE NULL

    END AS UsageRank,

    CASE

        WHEN MD.TotalCapturedAmount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY MD.CurrencyCode

                ORDER BY MD.TotalCapturedAmount DESC
            )

        ELSE NULL

    END AS CapturedAmountRank,

    CASE

        WHEN MD.TotalNetPaidAmount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY MD.CurrencyCode

                ORDER BY MD.TotalNetPaidAmount DESC
            )

        ELSE NULL

    END AS NetPaidAmountRank,

    --------------------------------------------------
    -- PAYMENT METHOD CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN MD.InconsistentPaymentCount > 0
            THEN 'INCONSISTENT'

        WHEN MD.TotalPaymentCount = 0
            THEN 'NO_USAGE'

        WHEN MD.SuccessfulCollectionPaymentCount = 0

         AND MD.ActivePaymentCount > 0

            THEN 'AWAITING_COLLECTION'

        WHEN MD.SuccessfulCollectionPaymentCount = 0

         AND MD.FailedPaymentCount = MD.TotalPaymentCount

            THEN 'ALL_PAYMENTS_FAILED'

        WHEN MD.SuccessfulCollectionPaymentCount = 0

         AND MD.CancelledPaymentCount = MD.TotalPaymentCount

            THEN 'ALL_PAYMENTS_CANCELLED'

        WHEN MD.SuccessfulCollectionPaymentCount = 0
            THEN 'NO_SUCCESSFUL_COLLECTION'

        WHEN MD.FullyCapturedPaymentCount = MD.TotalPaymentCount
            THEN 'ALL_PAYMENTS_FULLY_CAPTURED'

        ELSE 'MIXED_RESULTS'

    END AS PaymentMethodPerformanceStatus,

    --------------------------------------------------
    -- INTEGRITY INDICATORS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN MD.TotalCapturedAmount
                 - MD.TotalRefundedAmount
                 = MD.TotalNetPaidAmount

             AND MD.InconsistentPaymentCount = 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsFinanciallyConsistent,

    CAST
    (
        CASE

            WHEN MD.TotalPaymentCount > 0
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS HasPaymentHistory

FROM MethodData AS MD

INNER JOIN CurrencyTotals AS CT
    ON MD.CurrencyCode = CT.CurrencyCode;

GO