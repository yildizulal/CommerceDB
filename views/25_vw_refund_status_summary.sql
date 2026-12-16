USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- REFUND STATUS SUMMARY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_RefundStatusSummary
AS

--------------------------------------------------
-- 01. SUPPORTED REFUND STATUSES
--------------------------------------------------

WITH RefundStatuses AS
(
    SELECT
        RefundStatus,
        StatusDisplayName,
        StatusCategory,
        DisplayOrder,
        IsActiveStatus,
        IsTerminalStatus

    FROM
    (
        VALUES

        ('PENDING',
         'Pending Refund',
         'AWAITING_PROCESSING',
         1, 1, 0),

        ('APPROVED',
         'Approved Refund',
         'AWAITING_PROCESSING',
         2, 1, 0),

        ('PROCESSING',
         'Processing Refund',
         'IN_PROGRESS',
         3, 1, 0),

        ('COMPLETED',
         'Completed Refund',
         'SUCCESSFUL',
         4, 0, 1),

        ('FAILED',
         'Failed Refund',
         'UNSUCCESSFUL',
         5, 0, 1),

        ('REJECTED',
         'Rejected Refund',
         'CLOSED_WITHOUT_REFUND',
         6, 0, 1),

        ('CANCELLED',
         'Cancelled Refund',
         'CLOSED_WITHOUT_REFUND',
         7, 0, 1)

    ) AS S
    (
        RefundStatus,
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
-- 03. REFUND STATUS AGGREGATION
--------------------------------------------------

RefundMetrics AS
(
    SELECT

        RefundStatus,
        CurrencyCode,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT(DISTINCT PaymentId)
            AS DistinctPaymentCount,

        COUNT(DISTINCT OrderId)
            AS DistinctOrderCount,

        COUNT(DISTINCT CustomerId)
            AS DistinctCustomerCount,

        COUNT(DISTINCT PaymentMethodId)
            AS DistinctPaymentMethodCount,

        COUNT(DISTINCT OriginalTransactionId)
            AS DistinctOriginalTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN IsOnlinePayment = 1
                    THEN 1
            END
        ) AS OnlineRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsOnlinePayment = 0
                    THEN 1
            END
        ) AS OfflineRefundCount,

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
                WHEN IsTerminalRefund = 1
                    THEN 1
            END
        ) AS TerminalRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN HasBeenApproved = 1
                    THEN 1
            END
        ) AS ApprovedLifecycleCount,

        COUNT_BIG
        (
            CASE
                WHEN HasBeenProcessed = 1
                    THEN 1
            END
        ) AS ProcessedLifecycleCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundTransactionStatus = 'SUCCESS'
                    THEN 1
            END
        ) AS SuccessfulRefundTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundTransactionStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedRefundTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundScope =
                     'FULL_ORIGINAL_TRANSACTION_REFUND'
                    THEN 1
            END
        ) AS FullOriginalTransactionRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundScope =
                     'PARTIAL_ORIGINAL_TRANSACTION_REFUND'
                    THEN 1
            END
        ) AS PartialOriginalTransactionRefundCount,

        --------------------------------------------------
        -- FINANCIAL METRICS
        --------------------------------------------------

        SUM(RefundAmount)
            AS TotalRequestedRefundAmount,

        SUM(CompletedRefundAmountImpact)
            AS TotalCompletedRefundAmount,

        SUM(ActiveRefundCommitmentAmount)
            AS TotalActiveRefundAmount,

        SUM(NetCashFlowImpact)
            AS TotalNetCashFlowImpact,

        SUM
        (
            CASE
                WHEN RefundStatus = 'FAILED'
                    THEN RefundAmount
                ELSE 0
            END
        ) AS TotalFailedRefundAmount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'REJECTED'
                    THEN RefundAmount
                ELSE 0
            END
        ) AS TotalRejectedRefundAmount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'CANCELLED'
                    THEN RefundAmount
                ELSE 0
            END
        ) AS TotalCancelledRefundAmount,

        AVG(RefundAmount)
            AS AverageRefundAmount,

        MIN(RefundAmount)
            AS MinimumRefundAmount,

        MAX(RefundAmount)
            AS MaximumRefundAmount,

        AVG(OriginalTransactionRefundPercentage)
            AS AverageOriginalTransactionRefundPercentage,

        AVG(PaymentRefundPercentage)
            AS AveragePaymentRefundPercentage,

        --------------------------------------------------
        -- TIME METRICS
        --------------------------------------------------

        AVG
        (
            CAST(ApprovalDurationSeconds AS DECIMAL(19,2))
        ) AS AverageApprovalDurationSeconds,

        AVG
        (
            CAST(ProcessingWaitDurationSeconds AS DECIMAL(19,2))
        ) AS AverageProcessingWaitDurationSeconds,

        AVG
        (
            CAST(ExecutionDurationSeconds AS DECIMAL(19,2))
        ) AS AverageExecutionDurationSeconds,

        AVG
        (
            CAST(CompletionDurationSeconds AS DECIMAL(19,2))
        ) AS AverageCompletionDurationSeconds,

        AVG
        (
            CAST(ResolutionDurationSeconds AS DECIMAL(19,2))
        ) AS AverageResolutionDurationSeconds,

        AVG
        (
            CAST(ActiveRefundAgeSeconds AS DECIMAL(19,2))
        ) AS AverageActiveRefundAgeSeconds,

        MAX(ActiveRefundAgeSeconds)
            AS MaximumActiveRefundAgeSeconds,

        AVG
        (
            CAST(CurrentStageAgeSeconds AS DECIMAL(19,2))
        ) AS AverageCurrentStageAgeSeconds,

        MAX(CurrentStageAgeSeconds)
            AS MaximumCurrentStageAgeSeconds,

        --------------------------------------------------
        -- DATE METRICS
        --------------------------------------------------

        MIN(RequestedAt)
            AS FirstRefundRequestedAt,

        MAX(RequestedAt)
            AS LastRefundRequestedAt,

        MAX(ApprovedAt)
            AS LastRefundApprovedAt,

        MAX(ProcessingAt)
            AS LastRefundProcessingAt,

        MAX(CompletedAt)
            AS LastRefundCompletedAt,

        MAX(FailedAt)
            AS LastRefundFailedAt,

        MAX(RefundResolvedAt)
            AS LastRefundResolvedAt,

        --------------------------------------------------
        -- INTEGRITY METRICS
        --------------------------------------------------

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
        ) AS InconsistentRefundCount

    FROM dbo.vw_RefundOverview

    GROUP BY
        RefundStatus,
        CurrencyCode
),

--------------------------------------------------
-- 04. REFUND STATUS BASE DATA
--------------------------------------------------

StatusData AS
(
    SELECT

        RS.RefundStatus,
        RS.StatusDisplayName,
        RS.StatusCategory,
        RS.DisplayOrder,

        CAST(RS.IsActiveStatus AS BIT)
            AS IsActiveStatus,

        CAST(RS.IsTerminalStatus AS BIT)
            AS IsTerminalStatus,

        SC.CurrencyCode,

        --------------------------------------------------
        -- REFUND COUNTS
        --------------------------------------------------

        ISNULL(RM.TotalRefundCount, 0)
            AS TotalRefundCount,

        ISNULL(RM.DistinctPaymentCount, 0)
            AS DistinctPaymentCount,

        ISNULL(RM.DistinctOrderCount, 0)
            AS DistinctOrderCount,

        ISNULL(RM.DistinctCustomerCount, 0)
            AS DistinctCustomerCount,

        ISNULL(RM.DistinctPaymentMethodCount, 0)
            AS DistinctPaymentMethodCount,

        ISNULL(RM.DistinctOriginalTransactionCount, 0)
            AS DistinctOriginalTransactionCount,

        ISNULL(RM.OnlineRefundCount, 0)
            AS OnlineRefundCount,

        ISNULL(RM.OfflineRefundCount, 0)
            AS OfflineRefundCount,

        ISNULL(RM.ActiveRefundCount, 0)
            AS ActiveRefundCount,

        ISNULL(RM.TerminalRefundCount, 0)
            AS TerminalRefundCount,

        ISNULL(RM.ApprovedLifecycleCount, 0)
            AS ApprovedLifecycleCount,

        ISNULL(RM.ProcessedLifecycleCount, 0)
            AS ProcessedLifecycleCount,

        ISNULL(RM.SuccessfulRefundTransactionCount, 0)
            AS SuccessfulRefundTransactionCount,

        ISNULL(RM.FailedRefundTransactionCount, 0)
            AS FailedRefundTransactionCount,

        ISNULL(RM.FullOriginalTransactionRefundCount, 0)
            AS FullOriginalTransactionRefundCount,

        ISNULL(RM.PartialOriginalTransactionRefundCount, 0)
            AS PartialOriginalTransactionRefundCount,

        --------------------------------------------------
        -- FINANCIAL AMOUNTS
        --------------------------------------------------

        CAST
        (
            ISNULL(RM.TotalRequestedRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRequestedRefundAmount,

        CAST
        (
            ISNULL(RM.TotalCompletedRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCompletedRefundAmount,

        CAST
        (
            ISNULL(RM.TotalActiveRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalActiveRefundAmount,

        CAST
        (
            ISNULL(RM.TotalNetCashFlowImpact, 0)
            AS DECIMAL(28,2)
        ) AS TotalNetCashFlowImpact,

        CAST
        (
            ISNULL(RM.TotalFailedRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalFailedRefundAmount,

        CAST
        (
            ISNULL(RM.TotalRejectedRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalRejectedRefundAmount,

        CAST
        (
            ISNULL(RM.TotalCancelledRefundAmount, 0)
            AS DECIMAL(28,2)
        ) AS TotalCancelledRefundAmount,

        CAST
        (
            RM.AverageRefundAmount
            AS DECIMAL(19,2)
        ) AS AverageRefundAmount,

        RM.MinimumRefundAmount,

        RM.MaximumRefundAmount,

        CAST
        (
            RM.AverageOriginalTransactionRefundPercentage
            AS DECIMAL(28,2)
        ) AS AverageOriginalTransactionRefundPercentage,

        CAST
        (
            RM.AveragePaymentRefundPercentage
            AS DECIMAL(28,2)
        ) AS AveragePaymentRefundPercentage,

        --------------------------------------------------
        -- TIME INFORMATION
        --------------------------------------------------

        CAST
        (
            RM.AverageApprovalDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageApprovalDurationSeconds,

        CAST
        (
            RM.AverageProcessingWaitDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageProcessingWaitDurationSeconds,

        CAST
        (
            RM.AverageExecutionDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageExecutionDurationSeconds,

        CAST
        (
            RM.AverageCompletionDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageCompletionDurationSeconds,

        CAST
        (
            RM.AverageResolutionDurationSeconds
            AS DECIMAL(19,2)
        ) AS AverageResolutionDurationSeconds,

        CAST
        (
            RM.AverageActiveRefundAgeSeconds
            AS DECIMAL(19,2)
        ) AS AverageActiveRefundAgeSeconds,

        RM.MaximumActiveRefundAgeSeconds,

        CAST
        (
            RM.AverageCurrentStageAgeSeconds
            AS DECIMAL(19,2)
        ) AS AverageCurrentStageAgeSeconds,

        RM.MaximumCurrentStageAgeSeconds,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        RM.FirstRefundRequestedAt,
        RM.LastRefundRequestedAt,
        RM.LastRefundApprovedAt,
        RM.LastRefundProcessingAt,
        RM.LastRefundCompletedAt,
        RM.LastRefundFailedAt,
        RM.LastRefundResolvedAt,

        ISNULL(RM.InconsistentRefundCount, 0)
            AS InconsistentRefundCount

    FROM RefundStatuses AS RS

    CROSS JOIN SupportedCurrencies AS SC

    LEFT JOIN RefundMetrics AS RM

        ON RS.RefundStatus = RM.RefundStatus

        AND SC.CurrencyCode = RM.CurrencyCode
),

--------------------------------------------------
-- 05. COMPANY REFUND TOTALS BY CURRENCY
--------------------------------------------------

CurrencyTotals AS
(
    SELECT

        CurrencyCode,

        SUM(TotalRefundCount)
            AS CompanyRefundCount,

        SUM(ActiveRefundCount)
            AS CompanyActiveRefundCount,

        SUM(TerminalRefundCount)
            AS CompanyTerminalRefundCount,

        CAST
        (
            SUM(TotalRequestedRefundAmount)
            AS DECIMAL(28,2)
        ) AS CompanyRequestedRefundAmount,

        CAST
        (
            SUM(TotalCompletedRefundAmount)
            AS DECIMAL(28,2)
        ) AS CompanyCompletedRefundAmount,

        CAST
        (
            SUM(TotalActiveRefundAmount)
            AS DECIMAL(28,2)
        ) AS CompanyActiveRefundAmount

    FROM StatusData

    GROUP BY CurrencyCode
)

--------------------------------------------------
-- 06. REFUND STATUS SUMMARY
--------------------------------------------------

SELECT

    SD.*,

    --------------------------------------------------
    -- REFUND DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        SD.TotalRefundCount * 100.0

        / NULLIF(CT.CompanyRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS RefundStatusSharePercentage,

    CAST
    (
        SD.TotalRequestedRefundAmount * 100.0

        / NULLIF(CT.CompanyRequestedRefundAmount, 0)

        AS DECIMAL(10,2)

    ) AS RequestedRefundAmountSharePercentage,

    CAST
    (
        SD.TotalCompletedRefundAmount * 100.0

        / NULLIF(CT.CompanyCompletedRefundAmount, 0)

        AS DECIMAL(10,2)

    ) AS CompletedRefundAmountSharePercentage,

    CAST
    (
        SD.TotalActiveRefundAmount * 100.0

        / NULLIF(CT.CompanyActiveRefundAmount, 0)

        AS DECIMAL(10,2)

    ) AS ActiveRefundAmountSharePercentage,

    --------------------------------------------------
    -- ACTIVE AND TERMINAL REFUND DISTRIBUTION
    --------------------------------------------------

    CAST
    (
        SD.ActiveRefundCount * 100.0

        / NULLIF(CT.CompanyActiveRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS ActiveRefundSharePercentage,

    CAST
    (
        SD.TerminalRefundCount * 100.0

        / NULLIF(CT.CompanyTerminalRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS TerminalRefundSharePercentage,

    --------------------------------------------------
    -- LIFECYCLE PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SD.ApprovedLifecycleCount * 100.0

        / NULLIF(SD.TotalRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS ApprovalRatePercentage,

    CAST
    (
        SD.ProcessedLifecycleCount * 100.0

        / NULLIF(SD.TotalRefundCount, 0)

        AS DECIMAL(10,2)

    ) AS ProcessingRatePercentage,

    CAST
    (
        SD.TotalCompletedRefundAmount * 100.0

        / NULLIF(SD.TotalRequestedRefundAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountCompletionRatePercentage,

    --------------------------------------------------
    -- STATUS RANKING
    --------------------------------------------------

    CASE

        WHEN SD.TotalRefundCount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY SD.CurrencyCode

                ORDER BY SD.TotalRefundCount DESC
            )

        ELSE NULL

    END AS RefundStatusRank,

    CASE

        WHEN SD.TotalRequestedRefundAmount > 0

            THEN DENSE_RANK() OVER
            (
                PARTITION BY SD.CurrencyCode

                ORDER BY SD.TotalRequestedRefundAmount DESC
            )

        ELSE NULL

    END AS RefundAmountRank,

    --------------------------------------------------
    -- FINANCIAL INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.TotalRequestedRefundAmount =

                 SD.TotalCompletedRefundAmount

                 + SD.TotalActiveRefundAmount

                 + SD.TotalFailedRefundAmount

                 + SD.TotalRejectedRefundAmount

                 + SD.TotalCancelledRefundAmount

             AND SD.TotalNetCashFlowImpact =
                 -SD.TotalCompletedRefundAmount

             AND SD.InconsistentRefundCount = 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsFinanciallyConsistent,

    CAST
    (
        CASE

            WHEN SD.TotalRefundCount =
                 SD.ActiveRefundCount
                 + SD.TerminalRefundCount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsLifecycleConsistent,

    CAST
    (
        CASE
            WHEN SD.TotalRefundCount > 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasRefundHistory,

    --------------------------------------------------
    -- REPORT CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN SD.InconsistentRefundCount > 0
            THEN 'INCONSISTENT'

        WHEN SD.TotalRefundCount = 0
            THEN 'NO_RECORDS'

        WHEN SD.RefundStatus = 'PENDING'
            THEN 'AWAITING_APPROVAL'

        WHEN SD.RefundStatus = 'APPROVED'
            THEN 'AWAITING_EXECUTION'

        WHEN SD.RefundStatus = 'PROCESSING'
            THEN 'EXECUTION_IN_PROGRESS'

        WHEN SD.RefundStatus = 'COMPLETED'
            THEN 'SUCCESSFUL_REFUNDS'

        WHEN SD.RefundStatus = 'FAILED'
            THEN 'FAILED_REFUNDS'

        WHEN SD.RefundStatus = 'REJECTED'
            THEN 'REJECTED_REFUNDS'

        WHEN SD.RefundStatus = 'CANCELLED'
            THEN 'CANCELLED_REFUNDS'

        ELSE 'UNKNOWN'

    END AS StatusReportClassification

FROM StatusData AS SD

INNER JOIN CurrencyTotals AS CT
    ON SD.CurrencyCode = CT.CurrencyCode;

GO