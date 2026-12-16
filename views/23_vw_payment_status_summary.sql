USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- PAYMENT STATUS SUMMARY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_PaymentStatusSummary
AS

--------------------------------------------------
-- 01. SUPPORTED PAYMENT STATUSES
--------------------------------------------------

WITH PaymentStatuses AS
(
    SELECT
        PaymentStatus,
        StatusDisplayName,
        StatusCategory,
        DisplayOrder,
        IsActiveStatus,
        IsTerminalStatus

    FROM
    (
        VALUES

        ('PENDING',
         'Pending Payment',
         'AWAITING_COLLECTION',
         1, 1, 0),

        ('AUTHORIZED',
         'Authorized Payment',
         'AWAITING_COLLECTION',
         2, 1, 0),

        ('PARTIALLY_CAPTURED',
         'Partially Captured',
         'COLLECTION',
         3, 1, 0),

        ('CAPTURED',
         'Captured Payment',
         'COLLECTION',
         4, 0, 0),

        ('FAILED',
         'Failed Payment',
         'UNSUCCESSFUL',
         5, 0, 1),

        ('CANCELLED',
         'Cancelled Payment',
         'UNSUCCESSFUL',
         6, 0, 1),

        ('PARTIALLY_REFUNDED',
         'Partially Refunded',
         'REFUND',
         7, 0, 0),

        ('REFUNDED',
         'Fully Refunded',
         'REFUND',
         8, 0, 1)

    ) AS S
    (
        PaymentStatus,
        StatusDisplayName,
        StatusCategory,
        DisplayOrder,
        IsActiveStatus,
        IsTerminalStatus
    )
),

--------------------------------------------------
-- 02. SUPPORTED CURRENCIES
--------------------------------------------------

SupportedCurrencies AS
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
-- 03. PAYMENT STATUS AGGREGATION
--------------------------------------------------

PaymentMetrics AS
(
    SELECT

        PaymentStatus,

        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

        COUNT(DISTINCT OrderId)
            AS DistinctOrderCount,

        COUNT(DISTINCT CustomerId)
            AS DistinctCustomerCount,

        COUNT(DISTINCT PaymentMethodId)
            AS DistinctPaymentMethodCount,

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
                WHEN IsOnlinePayment = 0
                    THEN 1
            END
        ) AS OfflinePaymentCount,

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
        -- FINANCIAL METRICS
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

        SUM(LedgerVoidedAmount)
            AS TotalVoidedAmount,

        SUM(ActiveRefundAmount)
            AS TotalActiveRefundAmount,

        SUM(AvailableRefundBalance)
            AS TotalAvailableRefundBalance,

        AVG(PaymentAmount)
            AS AveragePaymentAmount,

        AVG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN CapturedAmount
            END
        ) AS AverageCapturedAmount,

        MIN(PaymentAmount)
            AS MinimumPaymentAmount,

        MAX(PaymentAmount)
            AS MaximumPaymentAmount,

        --------------------------------------------------
        -- UNSUCCESSFUL PAYMENT METRICS
        --------------------------------------------------

        SUM
        (
            CASE
                WHEN PaymentStatus = 'FAILED'
                    THEN PaymentAmount
                ELSE 0
            END
        ) AS FailedPaymentAttemptAmount,

        SUM
        (
            CASE
                WHEN PaymentStatus = 'CANCELLED'
                    THEN PaymentAmount
                ELSE 0
            END
        ) AS CancelledPaymentAttemptAmount,

        --------------------------------------------------
        -- TRANSACTION METRICS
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
        -- REFUND METRICS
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
        -- INTEGRITY METRICS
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
        -- DATE METRICS
        --------------------------------------------------

        MIN(CreatedAt)
            AS FirstPaymentAt,

        MAX(CreatedAt)
            AS LastPaymentAt,

        MAX(CapturedAt)
            AS LastCaptureAt,

        MAX(LastRefundedAt)
            AS LastRefundAt,

        MAX(FailedAt)
            AS LastFailureAt,

        MAX(CancelledAt)
            AS LastCancellationAt,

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
        ) AS AverageFailureDurationSeconds,

        AVG
        (
            CAST
            (
                CancellationDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageCancellationDurationSeconds

    FROM dbo.vw_PaymentOverview

    GROUP BY
        PaymentStatus,
        CurrencyCode
),

--------------------------------------------------
-- 04. STATUS BASE DATA
--------------------------------------------------

StatusData AS
(
    SELECT

        PS.PaymentStatus,

        PS.StatusDisplayName,

        PS.StatusCategory,

        PS.DisplayOrder,

        CAST(PS.IsActiveStatus AS BIT)
            AS IsActiveStatus,

        CAST(PS.IsTerminalStatus AS BIT)
            AS IsTerminalStatus,

        SC.CurrencyCode,

        --------------------------------------------------
        -- PAYMENT COUNTS
        --------------------------------------------------

        ISNULL(PM.TotalPaymentCount, 0)
            AS TotalPaymentCount,

        ISNULL(PM.DistinctOrderCount, 0)
            AS DistinctOrderCount,

        ISNULL(PM.DistinctCustomerCount, 0)
            AS DistinctCustomerCount,

        ISNULL(PM.DistinctPaymentMethodCount, 0)
            AS DistinctPaymentMethodCount,

        ISNULL(PM.OnlinePaymentCount, 0)
            AS OnlinePaymentCount,

        ISNULL(PM.OfflinePaymentCount, 0)
            AS OfflinePaymentCount,

        ISNULL(PM.SuccessfulCollectionPaymentCount, 0)
            AS SuccessfulCollectionPaymentCount,

        ISNULL(PM.FullyCapturedPaymentCount, 0)
            AS FullyCapturedPaymentCount,

        ISNULL(PM.PaymentsWithRefundCount, 0)
            AS PaymentsWithRefundCount,

        ISNULL(PM.PaymentsWithActiveRefundCount, 0)
            AS PaymentsWithActiveRefundCount,

        --------------------------------------------------
        -- FINANCIAL AMOUNTS
        --------------------------------------------------

        CAST
        (
            ISNULL(PM.TotalPaymentAttemptAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalPaymentAttemptAmount,

        CAST
        (
            ISNULL(PM.TotalAuthorizedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalAuthorizedAmount,

        CAST
        (
            ISNULL(PM.TotalCapturedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCapturedAmount,

        CAST
        (
            ISNULL(PM.TotalRefundedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRefundedAmount,

        CAST
        (
            ISNULL(PM.TotalNetPaidAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalNetPaidAmount,

        CAST
        (
            ISNULL(PM.TotalCommittedPaymentAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCommittedPaymentAmount,

        CAST
        (
            ISNULL(PM.TotalRemainingCaptureAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRemainingCaptureAmount,

        CAST
        (
            ISNULL(PM.TotalRemainingAuthorizedCaptureAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRemainingAuthorizedCaptureAmount,

        CAST
        (
            ISNULL(PM.TotalVoidedAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalVoidedAmount,

        CAST
        (
            ISNULL(PM.TotalActiveRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        CAST
        (
            ISNULL(PM.TotalAvailableRefundBalance, 0)
            AS DECIMAL(28,2)
        ) AS TotalAvailableRefundBalance,

        CAST
        (
            PM.AveragePaymentAmount
            AS DECIMAL(19,2)
        ) AS AveragePaymentAmount,

        CAST
        (
            PM.AverageCapturedAmount
            AS DECIMAL(19,2)
        ) AS AverageCapturedAmount,

        PM.MinimumPaymentAmount,

        PM.MaximumPaymentAmount,

        CAST
        (
            ISNULL(PM.FailedPaymentAttemptAmount, 0)
            AS DECIMAL(28,2)
        ) AS FailedPaymentAttemptAmount,

        CAST
        (
            ISNULL(PM.CancelledPaymentAttemptAmount, 0)
            AS DECIMAL(28,2)
        ) AS CancelledPaymentAttemptAmount,

        --------------------------------------------------
        -- TRANSACTION COUNTS
        --------------------------------------------------

        ISNULL(PM.TotalTransactionCount, 0)
            AS TotalTransactionCount,

        ISNULL(PM.SuccessfulTransactionCount, 0)
            AS SuccessfulTransactionCount,

        ISNULL(PM.FailedTransactionCount, 0)
            AS FailedTransactionCount,

        ISNULL(PM.CancelledTransactionCount, 0)
            AS CancelledTransactionCount,

        ISNULL(PM.ActiveTransactionCount, 0)
            AS ActiveTransactionCount,

        --------------------------------------------------
        -- REFUND COUNTS
        --------------------------------------------------

        ISNULL(PM.TotalRefundCount, 0)
            AS TotalRefundCount,

        ISNULL(PM.PendingRefundCount, 0)
            AS PendingRefundCount,

        ISNULL(PM.ApprovedRefundCount, 0)
            AS ApprovedRefundCount,

        ISNULL(PM.ProcessingRefundCount, 0)
            AS ProcessingRefundCount,

        ISNULL(PM.CompletedRefundCount, 0)
            AS CompletedRefundCount,

        ISNULL(PM.FailedRefundCount, 0)
            AS FailedRefundCount,

        ISNULL(PM.RejectedRefundCount, 0)
            AS RejectedRefundCount,

        ISNULL(PM.CancelledRefundCount, 0)
            AS CancelledRefundCount,

        ISNULL(PM.InconsistentPaymentCount, 0)
            AS InconsistentPaymentCount,

        --------------------------------------------------
        -- DATE AND DURATION METRICS
        --------------------------------------------------

        PM.FirstPaymentAt,

        PM.LastPaymentAt,

        PM.LastCaptureAt,

        PM.LastRefundAt,

        PM.LastFailureAt,

        PM.LastCancellationAt,

        CAST
        (
            PM.AverageAuthorizationDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageAuthorizationDurationSeconds,

        CAST
        (
            PM.AverageCaptureDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageCaptureDurationSeconds,

        CAST
        (
            PM.AverageFailureDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageFailureDurationSeconds,

        CAST
        (
            PM.AverageCancellationDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageCancellationDurationSeconds

    FROM PaymentStatuses AS PS

    CROSS JOIN SupportedCurrencies AS SC

    LEFT JOIN PaymentMetrics AS PM

        ON PS.PaymentStatus = PM.PaymentStatus

        AND SC.CurrencyCode = PM.CurrencyCode
),

--------------------------------------------------
-- 05. COMPANY TOTALS BY CURRENCY
--------------------------------------------------

CurrencyTotals AS
(
    SELECT

        CurrencyCode,

        SUM(TotalPaymentCount)
            AS CompanyPaymentCount,

        CAST
        (
            SUM(TotalPaymentAttemptAmount)
            AS DECIMAL(28,2)
        ) AS CompanyPaymentAttemptAmount,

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

    FROM StatusData

    GROUP BY CurrencyCode
)

--------------------------------------------------
-- 06. PAYMENT STATUS SUMMARY
--------------------------------------------------

SELECT

    SD.*,

    --------------------------------------------------
    -- PAYMENT DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        SD.TotalPaymentCount * 100.0

        / NULLIF(CT.CompanyPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentStatusSharePercentage,

    CAST
    (
        SD.TotalPaymentAttemptAmount * 100.0

        / NULLIF(CT.CompanyPaymentAttemptAmount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentAttemptAmountSharePercentage,

    CAST
    (
        SD.TotalCapturedAmount * 100.0

        / NULLIF(CT.CompanyCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS CapturedAmountSharePercentage,

    CAST
    (
        SD.TotalRefundedAmount * 100.0

        / NULLIF(CT.CompanyRefundedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundedAmountSharePercentage,

    CAST
    (
        SD.TotalNetPaidAmount * 100.0

        / NULLIF(CT.CompanyNetPaidAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetPaidAmountSharePercentage,

    --------------------------------------------------
    -- COLLECTION PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SD.SuccessfulCollectionPaymentCount * 100.0

        / NULLIF(SD.TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS CollectionRatePercentage,

    CAST
    (
        SD.TotalCapturedAmount * 100.0

        / NULLIF(SD.TotalPaymentAttemptAmount, 0)

        AS DECIMAL(10,2)

    ) AS CaptureRatePercentage,

    CAST
    (
        SD.TotalRefundedAmount * 100.0

        / NULLIF(SD.TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundRatePercentage,

    CAST
    (
        SD.TotalNetPaidAmount * 100.0

        / NULLIF(SD.TotalPaymentAttemptAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetPaymentRatePercentage,

    --------------------------------------------------
    -- TRANSACTION PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SD.SuccessfulTransactionCount * 100.0

        / NULLIF
          (
              SD.SuccessfulTransactionCount
              + SD.FailedTransactionCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS TransactionSuccessRatePercentage,

    CAST
    (
        SD.FailedTransactionCount * 100.0

        / NULLIF
          (
              SD.SuccessfulTransactionCount
              + SD.FailedTransactionCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS TransactionFailureRatePercentage,

    --------------------------------------------------
    -- REFUND PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SD.CompletedRefundCount * 100.0

        / NULLIF
          (
              SD.CompletedRefundCount
              + SD.FailedRefundCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundExecutionSuccessRatePercentage,

    --------------------------------------------------
    -- STATUS RANKING
    --------------------------------------------------

    CASE

        WHEN SD.TotalPaymentCount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY SD.CurrencyCode

                ORDER BY SD.TotalPaymentCount DESC
            )

        ELSE NULL

    END AS PaymentStatusRank,

    --------------------------------------------------
    -- FINANCIAL INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.TotalCapturedAmount
                 - SD.TotalRefundedAmount
                 = SD.TotalNetPaidAmount

             AND SD.InconsistentPaymentCount = 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsFinanciallyConsistent,

    CAST
    (
        CASE

            WHEN SD.TotalPaymentCount > 0
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS HasPaymentHistory,

    --------------------------------------------------
    -- REPORT CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN SD.InconsistentPaymentCount > 0
            THEN 'INCONSISTENT'

        WHEN SD.TotalPaymentCount = 0
            THEN 'NO_RECORDS'

        WHEN SD.IsActiveStatus = 1
            THEN 'ACTIVE_PAYMENTS'

        WHEN SD.PaymentStatus = 'CAPTURED'
            THEN 'SUCCESSFUL_COLLECTION'

        WHEN SD.PaymentStatus = 'FAILED'
            THEN 'FAILED_PAYMENTS'

        WHEN SD.PaymentStatus = 'CANCELLED'
            THEN 'CANCELLED_PAYMENTS'

        WHEN SD.PaymentStatus = 'PARTIALLY_REFUNDED'
            THEN 'PARTIAL_REFUNDS'

        WHEN SD.PaymentStatus = 'REFUNDED'
            THEN 'FULL_REFUNDS'

        ELSE 'UNKNOWN'

    END AS StatusReportClassification

FROM StatusData AS SD

INNER JOIN CurrencyTotals AS CT
    ON SD.CurrencyCode = CT.CurrencyCode;

GO