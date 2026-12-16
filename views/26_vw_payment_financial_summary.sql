USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- PAYMENT FINANCIAL SUMMARY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_PaymentFinancialSummary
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
-- 02. ORDER FINANCIAL AGGREGATION
--------------------------------------------------

OrderFinancialMetrics AS
(
    SELECT
        CurrencyCode,

        COUNT_BIG(*) AS TotalOrderCount,

        SUM(OrderTotalAmount)
            AS TotalOrderAmount,

        SUM
        (
            CASE
                WHEN OrderStatus NOT IN ('CANCELLED', 'RETURNED')
                    THEN OrderTotalAmount
                ELSE 0
            END
        ) AS TotalNonCancelledNonReturnedOrderAmount,

        SUM
        (
            CASE
                WHEN OrderStatus = 'COMPLETED'
                    THEN OrderTotalAmount
                ELSE 0
            END
        ) AS TotalCompletedOrderAmount,

        SUM
        (
            CASE
                WHEN OrderStatus = 'CANCELLED'
                    THEN OrderTotalAmount
                ELSE 0
            END
        ) AS TotalCancelledOrderAmount,

        SUM
        (
            CASE
                WHEN OrderStatus = 'RETURNED'
                    THEN OrderTotalAmount
                ELSE 0
            END
        ) AS TotalReturnedOrderAmount,

        SUM(OutstandingPaymentAmount)
            AS TotalOutstandingPaymentAmount,

        SUM(AvailableNewPaymentAmount)
            AS TotalAvailableNewPaymentAmount,

        SUM(OverpaymentAmount)
            AS TotalOverpaymentAmount,

        SUM(ExcessPaymentCommitmentAmount)
            AS TotalExcessPaymentCommitmentAmount,

        SUM(ClosedOrderRemainingNetPaidAmount)
            AS TotalClosedOrderRemainingNetPaidAmount,

        SUM(TotalCapturedAmount)
            AS OrderReportedCapturedAmount,

        SUM(TotalRefundedAmount)
            AS OrderReportedRefundedAmount,

        SUM(TotalNetPaidAmount)
            AS OrderReportedNetPaidAmount,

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
                WHEN RequiresRefundReview = 1
                    THEN 1
            END
        ) AS OrdersRequiringRefundReview,

        COUNT_BIG
        (
            CASE
                WHEN RequiresPaymentCancellationReview = 1
                    THEN 1
            END
        ) AS OrdersRequiringCancellationReview,

        COUNT_BIG
        (
            CASE
                WHEN IsCurrencyConsistent = 0
                  OR IsFinanciallyConsistent = 0
                  OR IsPaymentCommitmentConsistent = 0
                    THEN 1
            END
        ) AS InconsistentOrderCount

    FROM dbo.vw_OrderPaymentSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 03. PAYMENT FINANCIAL AGGREGATION
--------------------------------------------------

PaymentFinancialMetrics AS
(
    SELECT
        CurrencyCode,

        COUNT_BIG(*) AS TotalPaymentCount,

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

        SUM(AvailableRefundBalance)
            AS TotalAvailableRefundBalance,

        SUM
        (
            CASE
                WHEN PaymentStatus = 'PENDING'
                    THEN PaymentAmount
                ELSE 0
            END
        ) AS TotalPendingPaymentAmount,

        SUM
        (
            CASE
                WHEN PaymentStatus = 'FAILED'
                    THEN PaymentAmount
                ELSE 0
            END
        ) AS TotalFailedPaymentAttemptAmount,

        SUM
        (
            CASE
                WHEN PaymentStatus = 'CANCELLED'
                    THEN PaymentAmount
                ELSE 0
            END
        ) AS TotalCancelledPaymentAttemptAmount,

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
                WHEN RefundedAmount > 0
                    THEN 1
            END
        ) AS RefundedPaymentCount,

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

        AVG
        (
            CASE
                WHEN CapturedAmount > 0
                    THEN CapturedAmount
            END
        ) AS AverageCapturedPaymentAmount,

        MIN(CreatedAt)
            AS FirstPaymentAt,

        MAX(CapturedAt)
            AS LastCaptureAt,

        MAX(LastRefundedAt)
            AS LastRefundAt

    FROM dbo.vw_PaymentOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 04. TRANSACTION FINANCIAL AGGREGATION
--------------------------------------------------

TransactionFinancialMetrics AS
(
    SELECT
        CurrencyCode,

        COUNT_BIG(*) AS TotalTransactionCount,

        SUM(AuthorizedAmountImpact)
            AS LedgerAuthorizedAmount,

        SUM(CapturedAmountImpact)
            AS LedgerCapturedAmount,

        SUM(RefundedAmountImpact)
            AS LedgerRefundedAmount,

        SUM(VoidedAmountImpact)
            AS LedgerVoidedAmount,

        SUM(NetCashFlowImpact)
            AS LedgerNetCashFlowAmount,

        COUNT_BIG
        (
            CASE
                WHEN TransactionStatus = 'SUCCESS'
                    THEN 1
            END
        ) AS SuccessfulTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN TransactionStatus = 'FAILED'
                    THEN 1
            END
        ) AS FailedTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN TransactionStatus = 'CANCELLED'
                    THEN 1
            END
        ) AS CancelledTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN TransactionStatus IN ('PENDING', 'PROCESSING')
                    THEN 1
            END
        ) AS ActiveTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN IsCurrencyConsistent = 0
                  OR IsParentTransactionConsistent = 0
                  OR IsRefundRelationshipConsistent = 0
                  OR IsProcessingStateConsistent = 0
                    THEN 1
            END
        ) AS InconsistentTransactionCount,

        MIN(ProcessedAt)
            AS FirstProcessedTransactionAt,

        MAX(ProcessedAt)
            AS LastProcessedTransactionAt

    FROM dbo.vw_PaymentTransactionHistory

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 05. REFUND FINANCIAL AGGREGATION
--------------------------------------------------

RefundFinancialMetrics AS
(
    SELECT
        CurrencyCode,

        SUM(TotalRefundCount)
            AS TotalRefundCount,

        SUM(ActiveRefundCount)
            AS ActiveRefundCount,

        SUM(TerminalRefundCount)
            AS TerminalRefundCount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN TotalRefundCount
                ELSE 0
            END
        ) AS CompletedRefundCount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'FAILED'
                    THEN TotalRefundCount
                ELSE 0
            END
        ) AS FailedRefundCount,

        SUM(TotalRequestedRefundAmount)
            AS TotalRequestedRefundAmount,

        SUM(TotalCompletedRefundAmount)
            AS TotalCompletedRefundAmount,

        SUM(TotalActiveRefundAmount)
            AS TotalActiveRefundAmount,

        SUM(TotalFailedRefundAmount)
            AS TotalFailedRefundAmount,

        SUM(TotalRejectedRefundAmount)
            AS TotalRejectedRefundAmount,

        SUM(TotalCancelledRefundAmount)
            AS TotalCancelledRefundAmount,

        SUM(InconsistentRefundCount)
            AS InconsistentRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsFinanciallyConsistent = 0
                  OR IsLifecycleConsistent = 0
                    THEN 1
            END
        ) AS InconsistentRefundStatusCount

    FROM dbo.vw_RefundStatusSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 06. CENTRAL FINANCIAL DATA
--------------------------------------------------

FinancialData AS
(
    SELECT
        SC.CurrencyCode,

        --------------------------------------------------
        -- ORDER FINANCIALS
        --------------------------------------------------

        ISNULL(OM.TotalOrderCount, 0)
            AS TotalOrderCount,

        CAST(ISNULL(OM.TotalOrderAmount, 0)
            AS DECIMAL(28,2))
            AS TotalOrderAmount,

        CAST(ISNULL(OM.TotalNonCancelledNonReturnedOrderAmount, 0)
            AS DECIMAL(28,2))
            AS TotalNonCancelledNonReturnedOrderAmount,

        CAST(ISNULL(OM.TotalCompletedOrderAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCompletedOrderAmount,

        CAST(ISNULL(OM.TotalCancelledOrderAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCancelledOrderAmount,

        CAST(ISNULL(OM.TotalReturnedOrderAmount, 0)
            AS DECIMAL(28,2))
            AS TotalReturnedOrderAmount,

        CAST(ISNULL(OM.TotalOutstandingPaymentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalOutstandingPaymentAmount,

        CAST(ISNULL(OM.TotalAvailableNewPaymentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalAvailableNewPaymentAmount,

        CAST(ISNULL(OM.TotalOverpaymentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalOverpaymentAmount,

        CAST(ISNULL(OM.TotalExcessPaymentCommitmentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalExcessPaymentCommitmentAmount,

        CAST(ISNULL(OM.TotalClosedOrderRemainingNetPaidAmount, 0)
            AS DECIMAL(28,2))
            AS TotalClosedOrderRemainingNetPaidAmount,

        CAST(ISNULL(OM.OrderReportedCapturedAmount, 0)
            AS DECIMAL(28,2))
            AS OrderReportedCapturedAmount,

        CAST(ISNULL(OM.OrderReportedRefundedAmount, 0)
            AS DECIMAL(28,2))
            AS OrderReportedRefundedAmount,

        CAST(ISNULL(OM.OrderReportedNetPaidAmount, 0)
            AS DECIMAL(28,2))
            AS OrderReportedNetPaidAmount,

        ISNULL(OM.FullyCollectedOrderCount, 0)
            AS FullyCollectedOrderCount,

        ISNULL(OM.OutstandingOrderCount, 0)
            AS OutstandingOrderCount,

        ISNULL(OM.OrdersRequiringRefundReview, 0)
            AS OrdersRequiringRefundReview,

        ISNULL(OM.OrdersRequiringCancellationReview, 0)
            AS OrdersRequiringCancellationReview,

        --------------------------------------------------
        -- PAYMENT FINANCIALS
        --------------------------------------------------

        ISNULL(PM.TotalPaymentCount, 0)
            AS TotalPaymentCount,

        CAST(ISNULL(PM.TotalPaymentAttemptAmount, 0)
            AS DECIMAL(28,2))
            AS TotalPaymentAttemptAmount,

        CAST(ISNULL(PM.TotalAuthorizedAmount, 0)
            AS DECIMAL(28,2))
            AS TotalAuthorizedAmount,

        CAST(ISNULL(PM.TotalCapturedAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCapturedAmount,

        CAST(ISNULL(PM.TotalRefundedAmount, 0)
            AS DECIMAL(28,2))
            AS TotalRefundedAmount,

        CAST(ISNULL(PM.TotalNetPaidAmount, 0)
            AS DECIMAL(28,2))
            AS TotalNetPaidAmount,

        CAST(ISNULL(PM.TotalCommittedPaymentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCommittedPaymentAmount,

        CAST(ISNULL(PM.TotalRemainingCaptureAmount, 0)
            AS DECIMAL(28,2))
            AS TotalRemainingCaptureAmount,

        CAST(ISNULL(PM.TotalRemainingAuthorizedCaptureAmount, 0)
            AS DECIMAL(28,2))
            AS TotalRemainingAuthorizedCaptureAmount,

        CAST(ISNULL(PM.TotalAvailableRefundBalance, 0)
            AS DECIMAL(28,2))
            AS TotalAvailableRefundBalance,

        CAST(ISNULL(PM.TotalPendingPaymentAmount, 0)
            AS DECIMAL(28,2))
            AS TotalPendingPaymentAmount,

        CAST(ISNULL(PM.TotalFailedPaymentAttemptAmount, 0)
            AS DECIMAL(28,2))
            AS TotalFailedPaymentAttemptAmount,

        CAST(ISNULL(PM.TotalCancelledPaymentAttemptAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCancelledPaymentAttemptAmount,

        ISNULL(PM.SuccessfulCollectionPaymentCount, 0)
            AS SuccessfulCollectionPaymentCount,

        ISNULL(PM.FullyCapturedPaymentCount, 0)
            AS FullyCapturedPaymentCount,

        ISNULL(PM.FailedPaymentCount, 0)
            AS FailedPaymentCount,

        ISNULL(PM.CancelledPaymentCount, 0)
            AS CancelledPaymentCount,

        ISNULL(PM.ActivePaymentCount, 0)
            AS ActivePaymentCount,

        ISNULL(PM.RefundedPaymentCount, 0)
            AS RefundedPaymentCount,

        CAST(PM.AverageCapturedPaymentAmount
            AS DECIMAL(19,2))
            AS AverageCapturedPaymentAmount,

        --------------------------------------------------
        -- TRANSACTION LEDGER
        --------------------------------------------------

        ISNULL(TM.TotalTransactionCount, 0)
            AS TotalTransactionCount,

        CAST(ISNULL(TM.LedgerAuthorizedAmount, 0)
            AS DECIMAL(28,2))
            AS LedgerAuthorizedAmount,

        CAST(ISNULL(TM.LedgerCapturedAmount, 0)
            AS DECIMAL(28,2))
            AS LedgerCapturedAmount,

        CAST(ISNULL(TM.LedgerRefundedAmount, 0)
            AS DECIMAL(28,2))
            AS LedgerRefundedAmount,

        CAST(ISNULL(TM.LedgerVoidedAmount, 0)
            AS DECIMAL(28,2))
            AS LedgerVoidedAmount,

        CAST(ISNULL(TM.LedgerNetCashFlowAmount, 0)
            AS DECIMAL(28,2))
            AS LedgerNetCashFlowAmount,

        ISNULL(TM.SuccessfulTransactionCount, 0)
            AS SuccessfulTransactionCount,

        ISNULL(TM.FailedTransactionCount, 0)
            AS FailedTransactionCount,

        ISNULL(TM.CancelledTransactionCount, 0)
            AS CancelledTransactionCount,

        ISNULL(TM.ActiveTransactionCount, 0)
            AS ActiveTransactionCount,

        --------------------------------------------------
        -- REFUND FINANCIALS
        --------------------------------------------------

        ISNULL(RM.TotalRefundCount, 0)
            AS TotalRefundCount,

        ISNULL(RM.ActiveRefundCount, 0)
            AS ActiveRefundCount,

        ISNULL(RM.TerminalRefundCount, 0)
            AS TerminalRefundCount,

        ISNULL(RM.CompletedRefundCount, 0)
            AS CompletedRefundCount,

        ISNULL(RM.FailedRefundCount, 0)
            AS FailedRefundCount,

        CAST(ISNULL(RM.TotalRequestedRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalRequestedRefundAmount,

        CAST(ISNULL(RM.TotalCompletedRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCompletedRefundAmount,

        CAST(ISNULL(RM.TotalActiveRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalActiveRefundAmount,

        CAST(ISNULL(RM.TotalFailedRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalFailedRefundAmount,

        CAST(ISNULL(RM.TotalRejectedRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalRejectedRefundAmount,

        CAST(ISNULL(RM.TotalCancelledRefundAmount, 0)
            AS DECIMAL(28,2))
            AS TotalCancelledRefundAmount,

        --------------------------------------------------
        -- INTEGRITY COUNTS
        --------------------------------------------------

        ISNULL(OM.InconsistentOrderCount, 0)
            AS InconsistentOrderCount,

        ISNULL(PM.InconsistentPaymentCount, 0)
            AS InconsistentPaymentCount,

        ISNULL(TM.InconsistentTransactionCount, 0)
            AS InconsistentTransactionCount,

        ISNULL(RM.InconsistentRefundCount, 0)
            AS InconsistentRefundCount,

        ISNULL(RM.InconsistentRefundStatusCount, 0)
            AS InconsistentRefundStatusCount,

        --------------------------------------------------
        -- DATE INFORMATION
        --------------------------------------------------

        PM.FirstPaymentAt,
        PM.LastCaptureAt,
        PM.LastRefundAt,

        TM.FirstProcessedTransactionAt,
        TM.LastProcessedTransactionAt

    FROM SupportedCurrencies AS SC

    LEFT JOIN OrderFinancialMetrics AS OM
        ON SC.CurrencyCode = OM.CurrencyCode

    LEFT JOIN PaymentFinancialMetrics AS PM
        ON SC.CurrencyCode = PM.CurrencyCode

    LEFT JOIN TransactionFinancialMetrics AS TM
        ON SC.CurrencyCode = TM.CurrencyCode

    LEFT JOIN RefundFinancialMetrics AS RM
        ON SC.CurrencyCode = RM.CurrencyCode
),

--------------------------------------------------
-- 07. FINANCIAL RECONCILIATION
--------------------------------------------------

FinancialReconciliation AS
(
    SELECT
        FD.*,

        CAST
        (
            TotalCapturedAmount - TotalRefundedAmount
            AS DECIMAL(30,2)
        ) AS CalculatedNetPaidAmount,

        CAST
        (
            TotalNetPaidAmount - TotalActiveRefundAmount
            AS DECIMAL(30,2)
        ) AS ProjectedNetPaidAfterActiveRefunds,

        CAST
        (
            TotalAuthorizedAmount - LedgerAuthorizedAmount
            AS DECIMAL(30,2)
        ) AS AuthorizationReconciliationDifference,

        CAST
        (
            TotalCapturedAmount - LedgerCapturedAmount
            AS DECIMAL(30,2)
        ) AS CaptureReconciliationDifference,

        CAST
        (
            TotalRefundedAmount - LedgerRefundedAmount
            AS DECIMAL(30,2)
        ) AS RefundReconciliationDifference,

        CAST
        (
            TotalNetPaidAmount - LedgerNetCashFlowAmount
            AS DECIMAL(30,2)
        ) AS CashFlowReconciliationDifference,

        CAST
        (
            TotalRefundedAmount - TotalCompletedRefundAmount
            AS DECIMAL(30,2)
        ) AS RefundRecordReconciliationDifference,

        CAST
        (
            TotalCapturedAmount - OrderReportedCapturedAmount
            AS DECIMAL(30,2)
        ) AS OrderCaptureReconciliationDifference,

        CAST
        (
            TotalRefundedAmount - OrderReportedRefundedAmount
            AS DECIMAL(30,2)
        ) AS OrderRefundReconciliationDifference,

        CAST
        (
            TotalNetPaidAmount - OrderReportedNetPaidAmount
            AS DECIMAL(30,2)
        ) AS OrderNetPaymentReconciliationDifference

    FROM FinancialData AS FD
)

--------------------------------------------------
-- 08. FINAL FINANCIAL SUMMARY
--------------------------------------------------

SELECT

    FR.*,

    --------------------------------------------------
    -- PAYMENT PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SuccessfulCollectionPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentCollectionRatePercentage,

    CAST
    (
        FullyCapturedPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS FullCaptureRatePercentage,

    CAST
    (
        FailedPaymentCount * 100.0
        / NULLIF(TotalPaymentCount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentFailureRatePercentage,

    CAST
    (
        TotalCapturedAmount * 100.0
        / NULLIF(TotalPaymentAttemptAmount, 0)

        AS DECIMAL(10,2)

    ) AS PaymentAttemptCaptureRatePercentage,

    --------------------------------------------------
    -- REFUND PERFORMANCE
    --------------------------------------------------

    CAST
    (
        TotalRefundedAmount * 100.0
        / NULLIF(TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundAmountRatePercentage,

    CAST
    (
        TotalNetPaidAmount * 100.0
        / NULLIF(TotalCapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetCollectionRetentionPercentage,

    CAST
    (
        CompletedRefundCount * 100.0
        / NULLIF
          (
              CompletedRefundCount + FailedRefundCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundExecutionSuccessRatePercentage,

    --------------------------------------------------
    -- TRANSACTION PERFORMANCE
    --------------------------------------------------

    CAST
    (
        SuccessfulTransactionCount * 100.0
        / NULLIF
          (
              SuccessfulTransactionCount
              + FailedTransactionCount,
              0
          )

        AS DECIMAL(10,2)

    ) AS TransactionSuccessRatePercentage,

    --------------------------------------------------
    -- FINANCIAL INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN AuthorizationReconciliationDifference = 0
             AND CaptureReconciliationDifference = 0
             AND RefundReconciliationDifference = 0
             AND CashFlowReconciliationDifference = 0
             AND InconsistentTransactionCount = 0
             AND InconsistentPaymentCount = 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsTransactionLedgerReconciled,

    CAST
    (
        CASE
            WHEN RefundRecordReconciliationDifference = 0
             AND TotalRequestedRefundAmount =
                 TotalCompletedRefundAmount
                 + TotalActiveRefundAmount
                 + TotalFailedRefundAmount
                 + TotalRejectedRefundAmount
                 + TotalCancelledRefundAmount
             AND InconsistentRefundCount = 0
             AND InconsistentRefundStatusCount = 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsRefundLedgerReconciled,

    CAST
    (
        CASE
            WHEN OrderCaptureReconciliationDifference = 0
             AND OrderRefundReconciliationDifference = 0
             AND OrderNetPaymentReconciliationDifference = 0
             AND InconsistentOrderCount = 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsOrderPaymentReconciled,

    CAST
    (
        CASE
            WHEN CalculatedNetPaidAmount = TotalNetPaidAmount
             AND TotalActiveRefundAmount <= TotalNetPaidAmount
             AND TotalAvailableRefundBalance =
                 ProjectedNetPaidAfterActiveRefunds
             AND InconsistentPaymentCount = 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsNetCashFlowConsistent,

    --------------------------------------------------
    -- FINANCIAL HEALTH CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN InconsistentOrderCount > 0
          OR InconsistentPaymentCount > 0
          OR InconsistentTransactionCount > 0
          OR InconsistentRefundCount > 0
          OR InconsistentRefundStatusCount > 0

          OR AuthorizationReconciliationDifference <> 0
          OR CaptureReconciliationDifference <> 0
          OR RefundReconciliationDifference <> 0
          OR CashFlowReconciliationDifference <> 0
          OR RefundRecordReconciliationDifference <> 0
          OR OrderCaptureReconciliationDifference <> 0
          OR OrderRefundReconciliationDifference <> 0
          OR OrderNetPaymentReconciliationDifference <> 0

          OR CalculatedNetPaidAmount <> TotalNetPaidAmount
          OR TotalActiveRefundAmount > TotalNetPaidAmount
          OR TotalAvailableRefundBalance <>
             ProjectedNetPaidAfterActiveRefunds

            THEN 'INCONSISTENT'

        WHEN TotalOverpaymentAmount > 0
          OR TotalExcessPaymentCommitmentAmount > 0

            THEN 'PAYMENT_REVIEW_REQUIRED'

        WHEN OrdersRequiringRefundReview > 0
          OR OrdersRequiringCancellationReview > 0

            THEN 'CLOSED_ORDER_REVIEW_REQUIRED'

        WHEN TotalOrderCount = 0
         AND TotalPaymentCount = 0
         AND TotalTransactionCount = 0
         AND TotalRefundCount = 0

            THEN 'NO_FINANCIAL_ACTIVITY'

        WHEN TotalActiveRefundAmount > 0

            THEN 'HEALTHY_WITH_PENDING_REFUNDS'

        WHEN TotalOutstandingPaymentAmount > 0

            THEN 'HEALTHY_WITH_OUTSTANDING_PAYMENTS'

        ELSE 'HEALTHY'

    END AS FinancialHealthStatus

FROM FinancialReconciliation AS FR;

GO