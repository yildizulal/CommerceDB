USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- COMMERCE DB
-- PAYMENT INTEGRATION AUDIT
--------------------------------------------------

DROP TABLE IF EXISTS #PaymentAuditResults;

CREATE TABLE #PaymentAuditResults
(
    AuditCode VARCHAR(20) NOT NULL PRIMARY KEY,
    AuditCategory VARCHAR(50) NOT NULL,
    AuditName NVARCHAR(200) NOT NULL,
    FailedRecordCount BIGINT NOT NULL
);


--------------------------------------------------
-- 01. PAYMENT AMOUNT VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-001',
    'PAYMENT',
    'Payment amount validation',
    COUNT_BIG(*)

FROM dbo.Payments

WHERE PaymentAmount <= 0

   OR AuthorizedAmount < 0

   OR CapturedAmount < 0

   OR RefundedAmount < 0

   OR AuthorizedAmount > PaymentAmount

   OR CapturedAmount > PaymentAmount

   OR RefundedAmount > CapturedAmount;


--------------------------------------------------
-- 02. PAYMENT NET AMOUNT VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-002',
    'PAYMENT',
    'Net paid amount calculation',
    COUNT_BIG(*)

FROM dbo.Payments

WHERE NetPaidAmount <>
      CapturedAmount - RefundedAmount;


--------------------------------------------------
-- 03. PAYMENT AND ORDER CURRENCY
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-003',
    'CURRENCY',
    'Payment and order currency consistency',
    COUNT_BIG(*)

FROM dbo.Payments AS P

INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId

WHERE P.CurrencyCode <> O.CurrencyCode;


--------------------------------------------------
-- 04. TRANSACTION CURRENCY CONSISTENCY
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-004',
    'CURRENCY',
    'Transaction and payment currency consistency',
    COUNT_BIG(*)

FROM dbo.PaymentTransactions AS PT

INNER JOIN dbo.Payments AS P
    ON PT.PaymentId = P.PaymentId

WHERE PT.CurrencyCode <> P.CurrencyCode;


--------------------------------------------------
-- 05. REFUND CURRENCY CONSISTENCY
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-005',
    'CURRENCY',
    'Refund and payment currency consistency',
    COUNT_BIG(*)

FROM dbo.Refunds AS R

INNER JOIN dbo.Payments AS P
    ON R.PaymentId = P.PaymentId

WHERE R.CurrencyCode <> P.CurrencyCode;


--------------------------------------------------
-- 06. AUTHORIZATION LEDGER RECONCILIATION
--------------------------------------------------

;WITH AuthorizationLedger AS
(
    SELECT
        PaymentId,
        SUM(Amount) AS LedgerAuthorizedAmount

    FROM dbo.PaymentTransactions

    WHERE TransactionType = 'AUTHORIZATION'
      AND TransactionStatus = 'SUCCESS'

    GROUP BY PaymentId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-006',
    'TRANSACTION',
    'Authorization ledger reconciliation',
    COUNT_BIG(*)

FROM dbo.Payments AS P

LEFT JOIN AuthorizationLedger AS AL
    ON P.PaymentId = AL.PaymentId

WHERE P.AuthorizedAmount <>
      ISNULL(AL.LedgerAuthorizedAmount, 0);


--------------------------------------------------
-- 07. CAPTURE LEDGER RECONCILIATION
--------------------------------------------------

;WITH CaptureLedger AS
(
    SELECT
        PaymentId,
        SUM(Amount) AS LedgerCapturedAmount

    FROM dbo.PaymentTransactions

    WHERE TransactionType IN ('CAPTURE', 'SALE')
      AND TransactionStatus = 'SUCCESS'

    GROUP BY PaymentId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-007',
    'TRANSACTION',
    'Capture ledger reconciliation',
    COUNT_BIG(*)

FROM dbo.Payments AS P

LEFT JOIN CaptureLedger AS CL
    ON P.PaymentId = CL.PaymentId

WHERE P.CapturedAmount <>
      ISNULL(CL.LedgerCapturedAmount, 0);


--------------------------------------------------
-- 08. REFUND LEDGER RECONCILIATION
--------------------------------------------------

;WITH RefundLedger AS
(
    SELECT
        PaymentId,
        SUM(Amount) AS LedgerRefundedAmount

    FROM dbo.PaymentTransactions

    WHERE TransactionType = 'REFUND'
      AND TransactionStatus = 'SUCCESS'

    GROUP BY PaymentId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-008',
    'TRANSACTION',
    'Refund transaction ledger reconciliation',
    COUNT_BIG(*)

FROM dbo.Payments AS P

LEFT JOIN RefundLedger AS RL
    ON P.PaymentId = RL.PaymentId

WHERE P.RefundedAmount <>
      ISNULL(RL.LedgerRefundedAmount, 0);


--------------------------------------------------
-- 09. COMPLETED REFUND RECONCILIATION
--------------------------------------------------

;WITH CompletedRefunds AS
(
    SELECT
        PaymentId,
        SUM(RefundAmount) AS CompletedRefundAmount

    FROM dbo.Refunds

    WHERE RefundStatus = 'COMPLETED'

    GROUP BY PaymentId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-009',
    'REFUND',
    'Completed refund record reconciliation',
    COUNT_BIG(*)

FROM dbo.Payments AS P

LEFT JOIN CompletedRefunds AS CR
    ON P.PaymentId = CR.PaymentId

WHERE P.RefundedAmount <>
      ISNULL(CR.CompletedRefundAmount, 0);


--------------------------------------------------
-- 10. PAYMENT REFUND CAPACITY
--------------------------------------------------

;WITH RefundCommitments AS
(
    SELECT
        PaymentId,

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS CommittedRefundAmount

    FROM dbo.Refunds

    WHERE RefundStatus IN
    (
        'PENDING',
        'APPROVED',
        'PROCESSING',
        'COMPLETED'
    )

    GROUP BY PaymentId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-010',
    'REFUND',
    'Payment refund capacity validation',
    COUNT_BIG(*)

FROM dbo.Payments AS P

LEFT JOIN RefundCommitments AS RC
    ON P.PaymentId = RC.PaymentId

WHERE ISNULL(RC.CommittedRefundAmount, 0)
      > P.CapturedAmount;


--------------------------------------------------
-- 11. ORIGINAL TRANSACTION REFUND CAPACITY
--------------------------------------------------

;WITH OriginalRefundCommitments AS
(
    SELECT
        PaymentId,
        OriginalTransactionId,

        CAST
        (
            SUM(RefundAmount)
            AS DECIMAL(28,2)
        ) AS CommittedRefundAmount

    FROM dbo.Refunds

    WHERE RefundStatus IN
    (
        'PENDING',
        'APPROVED',
        'PROCESSING',
        'COMPLETED'
    )

    GROUP BY
        PaymentId,
        OriginalTransactionId
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-011',
    'REFUND',
    'Original transaction refund capacity',
    COUNT_BIG(*)

FROM OriginalRefundCommitments AS RC

INNER JOIN dbo.PaymentTransactions AS PT

    ON RC.OriginalTransactionId =
       PT.PaymentTransactionId

    AND RC.PaymentId = PT.PaymentId

WHERE RC.CommittedRefundAmount > PT.Amount;


--------------------------------------------------
-- 12. ORIGINAL REFUND TRANSACTION VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-012',
    'REFUND',
    'Original refund transaction validation',
    COUNT_BIG(*)

FROM dbo.Refunds AS R

LEFT JOIN dbo.PaymentTransactions AS PT

    ON R.OriginalTransactionId =
       PT.PaymentTransactionId

    AND R.PaymentId = PT.PaymentId

WHERE PT.PaymentTransactionId IS NULL

   OR PT.TransactionType NOT IN ('CAPTURE', 'SALE')

   OR PT.TransactionStatus <> 'SUCCESS'

   OR PT.CurrencyCode <> R.CurrencyCode

   OR R.RefundAmount > PT.Amount;


--------------------------------------------------
-- 13. REFUND TRANSACTION RELATIONSHIP
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-013',
    'REFUND',
    'Refund transaction relationship validation',
    COUNT_BIG(*)

FROM dbo.vw_RefundOverview

WHERE IsRefundTransactionConsistent = 0;


--------------------------------------------------
-- 14. TRANSACTION PARENT VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-014',
    'TRANSACTION',
    'Parent transaction relationship validation',
    COUNT_BIG(*)

FROM dbo.vw_PaymentTransactionHistory

WHERE IsParentTransactionConsistent = 0;


--------------------------------------------------
-- 15. TRANSACTION PROCESSING STATE
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-015',
    'TRANSACTION',
    'Transaction processing state validation',
    COUNT_BIG(*)

FROM dbo.vw_PaymentTransactionHistory

WHERE IsProcessingStateConsistent = 0;


--------------------------------------------------
-- 16. DUPLICATE IDEMPOTENCY KEY VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-016',
    'TRANSACTION',
    'Duplicate idempotency key validation',
    COUNT_BIG(*)

FROM
(
    SELECT IdempotencyKey

    FROM dbo.PaymentTransactions

    GROUP BY IdempotencyKey

    HAVING COUNT_BIG(*) > 1

) AS DuplicateKeys;


--------------------------------------------------
-- 17. ORDER OVERPAYMENT VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-017',
    'ORDER',
    'Order overpayment validation',
    COUNT_BIG(*)

FROM dbo.vw_OrderPaymentSummary

WHERE OverpaymentAmount > 0;


--------------------------------------------------
-- 18. ORDER PAYMENT COMMITMENT VALIDATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-018',
    'ORDER',
    'Order payment commitment validation',
    COUNT_BIG(*)

FROM dbo.vw_OrderPaymentSummary

WHERE ExcessPaymentCommitmentAmount > 0

   OR IsPaymentCommitmentConsistent = 0;


--------------------------------------------------
-- 19. CLOSED ORDER ACTIVE PAYMENTS
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-019',
    'ORDER',
    'Closed order active payment validation',
    COUNT_BIG(*)

FROM dbo.vw_OrderPaymentSummary

WHERE OrderStatus IN ('CANCELLED', 'RETURNED')

  AND ActivePaymentCount > 0;


--------------------------------------------------
-- 20. CLOSED ORDER REFUND EXPOSURE
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-020',
    'ORDER',
    'Closed order unresolved refund exposure',
    COUNT_BIG(*)

FROM dbo.vw_OrderPaymentSummary

WHERE OrderStatus IN ('CANCELLED', 'RETURNED')

  AND ClosedOrderRemainingNetPaidAmount > 0;


--------------------------------------------------
-- 21. PAYMENT REPORTING INTEGRITY
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-021',
    'REPORTING',
    'Payment reporting integrity validation',
    COUNT_BIG(*)

FROM dbo.vw_PaymentOverview

WHERE IsOrderCurrencyConsistent = 0

   OR IsTransactionLedgerConsistent = 0

   OR IsRefundLedgerConsistent = 0

   OR IsRefundCapacityConsistent = 0;


--------------------------------------------------
-- 22. REFUND REPORTING INTEGRITY
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-022',
    'REPORTING',
    'Refund reporting integrity validation',
    COUNT_BIG(*)

FROM dbo.vw_RefundOverview

WHERE IsCurrencyConsistent = 0

   OR IsOriginalTransactionConsistent = 0

   OR IsRefundTransactionConsistent = 0

   OR IsOriginalRefundCapacityConsistent = 0

   OR IsPaymentRefundCapacityConsistent = 0

   OR IsRefundLedgerConsistent = 0

   OR IsTransactionLedgerConsistent = 0;


--------------------------------------------------
-- 23. COMPANY FINANCIAL RECONCILIATION
--------------------------------------------------

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-023',
    'FINANCIAL',
    'Company financial reconciliation',
    COUNT_BIG(*)

FROM dbo.vw_PaymentFinancialSummary

WHERE IsTransactionLedgerReconciled = 0

   OR IsRefundLedgerReconciled = 0

   OR IsOrderPaymentReconciled = 0

   OR IsNetCashFlowConsistent = 0;


--------------------------------------------------
-- 24. CASH FLOW PRECISION VALIDATION
--------------------------------------------------

;WITH PaymentCashFlow AS
(
    SELECT
        CurrencyCode,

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

    FROM dbo.Payments

    GROUP BY CurrencyCode
)

INSERT INTO #PaymentAuditResults
SELECT
    'PAY-024',
    'FINANCIAL',
    'Cash flow decimal precision validation',
    COUNT_BIG(*)

FROM PaymentCashFlow

WHERE TotalCapturedAmount - TotalRefundedAmount
      <> TotalNetPaidAmount;


--------------------------------------------------
-- AUDIT RESULT 01: DETAILED RESULTS
--------------------------------------------------

SELECT
    AuditCode,
    AuditCategory,
    AuditName,
    FailedRecordCount,

    CASE

        WHEN FailedRecordCount = 0
            THEN 'PASS'

        ELSE 'FAIL'

    END AS AuditResult

FROM #PaymentAuditResults

ORDER BY AuditCode;


--------------------------------------------------
-- AUDIT RESULT 02: CATEGORY SUMMARY
--------------------------------------------------

SELECT
    AuditCategory,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount = 0 THEN 1
            ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0 THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    CASE

        WHEN MAX(FailedRecordCount) = 0
            THEN 'HEALTHY'

        ELSE 'REVIEW_REQUIRED'

    END AS CategoryStatus

FROM #PaymentAuditResults

GROUP BY AuditCategory

ORDER BY AuditCategory;


--------------------------------------------------
-- AUDIT RESULT 03: FAILED CHECKS
--------------------------------------------------

SELECT
    AuditCode,
    AuditCategory,
    AuditName,
    FailedRecordCount

FROM #PaymentAuditResults

WHERE FailedRecordCount > 0

ORDER BY AuditCode;


--------------------------------------------------
-- AUDIT RESULT 04: FINAL AUDIT SUMMARY
--------------------------------------------------

SELECT
    'CommerceDB Payment Integration Audit'
        AS AuditName,

    SYSUTCDATETIME()
        AS AuditExecutedAt,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount = 0 THEN 1
            ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0 THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    CAST
    (
        SUM
        (
            CASE
                WHEN FailedRecordCount = 0 THEN 1
                ELSE 0
            END
        ) * 100.0 / NULLIF(COUNT(*), 0)

        AS DECIMAL(10,2)

    ) AS SuccessRatePercentage,

    CASE

        WHEN MAX(FailedRecordCount) = 0
            THEN 'HEALTHY'

        ELSE 'REVIEW_REQUIRED'

    END AS OverallAuditStatus

FROM #PaymentAuditResults;


--------------------------------------------------
-- CLEANUP
--------------------------------------------------

DROP TABLE #PaymentAuditResults;

GO