USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- PAYMENT OPERATIONAL RISK ANALYSIS
--------------------------------------------------

DECLARE @CurrentTime DATETIME2(0) = SYSUTCDATETIME();

DECLARE @PaymentWarningHours INT = 24;
DECLARE @PaymentCriticalHours INT = 168;

DECLARE @RefundWarningHours INT = 24;
DECLARE @RefundCriticalHours INT = 168;


--------------------------------------------------
-- 01. STALE PAYMENT ANALYSIS
--------------------------------------------------

;WITH ActivePayments AS
(
    SELECT
        PaymentId,
        PaymentNumber,
        OrderId,
        OrderNumber,
        OrderStatus,
        CustomerId,
        CustomerEmail,
        PaymentMethodCode,
        PaymentStatus,
        CurrencyCode,
        PaymentAmount,
        AuthorizedAmount,
        CapturedAmount,
        RemainingCaptureAmount,
        RemainingAuthorizedCaptureAmount,
        CreatedAt,
        UpdatedAt,

        COALESCE
        (
            UpdatedAt,
            CreatedAt
        ) AS LastActivityAt,

        DATEDIFF_BIG
        (
            SECOND,
            CreatedAt,
            @CurrentTime
        ) / 3600 AS PaymentAgeHours,

        DATEDIFF_BIG
        (
            SECOND,
            COALESCE(UpdatedAt, CreatedAt),
            @CurrentTime
        ) / 3600 AS InactiveHours

    FROM dbo.vw_PaymentOverview

    WHERE IsActivePayment = 1
),

PaymentRisk AS
(
    SELECT
        AP.*,

        CASE

            WHEN OrderStatus IN ('CANCELLED', 'RETURNED')
                THEN 1

            WHEN InactiveHours >= @PaymentCriticalHours
                THEN 2

            WHEN PaymentStatus = 'PARTIALLY_CAPTURED'
             AND RemainingCaptureAmount > 0
             AND RemainingAuthorizedCaptureAmount = 0
                THEN 2

            WHEN InactiveHours >= @PaymentWarningHours
                THEN 3

            ELSE 4

        END AS RiskLevel

    FROM ActivePayments AS AP
)

SELECT
    PR.*,

    CASE RiskLevel

        WHEN 1 THEN 'CRITICAL'
        WHEN 2 THEN 'HIGH'
        WHEN 3 THEN 'MEDIUM'
        ELSE 'LOW'

    END AS RiskClassification,

    CASE

        WHEN OrderStatus IN ('CANCELLED', 'RETURNED')
            THEN 'REVIEW_CLOSED_ORDER_PAYMENT'

        WHEN PaymentStatus = 'PARTIALLY_CAPTURED'
         AND RemainingCaptureAmount > 0
         AND RemainingAuthorizedCaptureAmount = 0
            THEN 'REVIEW_EXHAUSTED_AUTHORIZATION'

        WHEN InactiveHours >= @PaymentCriticalHours
            THEN 'URGENT_PAYMENT_REVIEW'

        WHEN InactiveHours >= @PaymentWarningHours
            THEN 'REVIEW_PAYMENT_DELAY'

        ELSE 'MONITOR_PAYMENT'

    END AS RecommendedAction

FROM PaymentRisk AS PR

ORDER BY
    RiskLevel,
    CurrencyCode,
    InactiveHours DESC,
    PaymentId;


--------------------------------------------------
-- 02. CLOSED ORDER PAYMENT RISK
--------------------------------------------------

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
    TotalRefundedAmount,
    TotalNetPaidAmount,
    TotalActiveRefundAmount,
    ClosedOrderRemainingNetPaidAmount,
    ActivePaymentCount,
    RequiresRefundReview,
    RequiresPaymentCancellationReview,

    CASE

        WHEN IsCurrencyConsistent = 0
          OR IsFinanciallyConsistent = 0
          OR IsPaymentCommitmentConsistent = 0
            THEN 'CRITICAL'

        WHEN ClosedOrderRemainingNetPaidAmount > 0
            THEN 'HIGH'

        WHEN ActivePaymentCount > 0
            THEN 'HIGH'

        WHEN HasActiveRefund = 1
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS RiskClassification,

    CASE

        WHEN IsCurrencyConsistent = 0
          OR IsFinanciallyConsistent = 0
          OR IsPaymentCommitmentConsistent = 0
            THEN 'INVESTIGATE_FINANCIAL_INTEGRITY'

        WHEN RequiresRefundReview = 1
         AND HasActiveRefund = 1
            THEN 'REVIEW_EXISTING_REFUND_REQUESTS'

        WHEN RequiresRefundReview = 1
            THEN 'REVIEW_REFUND_REQUIREMENT'

        WHEN RequiresPaymentCancellationReview = 1
            THEN 'REVIEW_PAYMENT_CANCELLATION'

        ELSE 'NO_IMMEDIATE_ACTION_REQUIRED'

    END AS RecommendedAction

FROM dbo.vw_OrderPaymentSummary

WHERE OrderStatus IN
(
    'CANCELLED',
    'RETURNED'
)

ORDER BY
    CurrencyCode,
    ClosedOrderRemainingNetPaidAmount DESC,
    OrderId;


--------------------------------------------------
-- 03. PAYMENT AMOUNT AND COMMITMENT RISK
--------------------------------------------------

SELECT
    OrderId,
    OrderNumber,
    OrderStatus,
    OrderPaymentStatus,
    CustomerId,
    CurrencyCode,
    OrderTotalAmount,
    TotalPaymentAttemptAmount,
    TotalCommittedPaymentAmount,
    TotalCapturedAmount,
    TotalRefundedAmount,
    TotalNetPaidAmount,
    OverpaymentAmount,
    ExcessPaymentCommitmentAmount,
    OutstandingPaymentAmount,
    AvailableNewPaymentAmount,

    CASE

        WHEN IsCurrencyConsistent = 0
            THEN 'CURRENCY_MISMATCH'

        WHEN OverpaymentAmount > 0
            THEN 'ORDER_OVERPAYMENT'

        WHEN ExcessPaymentCommitmentAmount > 0
            THEN 'EXCESS_PAYMENT_COMMITMENT'

        WHEN IsFinanciallyConsistent = 0
            THEN 'FINANCIAL_INCONSISTENCY'

        WHEN IsPaymentCommitmentConsistent = 0
            THEN 'PAYMENT_COMMITMENT_INCONSISTENCY'

        ELSE 'NO_RISK_DETECTED'

    END AS RiskType,

    'CRITICAL' AS RiskClassification

FROM dbo.vw_OrderPaymentSummary

WHERE OverpaymentAmount > 0

   OR ExcessPaymentCommitmentAmount > 0

   OR IsCurrencyConsistent = 0

   OR IsFinanciallyConsistent = 0

   OR IsPaymentCommitmentConsistent = 0

ORDER BY
    CurrencyCode,
    OverpaymentAmount DESC,
    ExcessPaymentCommitmentAmount DESC,
    OrderId;


--------------------------------------------------
-- 04. ACTIVE REFUND OPERATIONAL RISK
--------------------------------------------------

;WITH ActiveRefundRisk AS
(
    SELECT
        RefundId,
        RefundNumber,
        RefundStatus,
        RefundReasonCode,
        PaymentNumber,
        OrderNumber,
        CurrentOrderStatus,
        CustomerId,
        CustomerEmail,
        PaymentMethodCode,
        CurrencyCode,
        RefundAmount,
        RequestedAt,
        ApprovedAt,
        ProcessingAt,

        ActiveRefundAgeSeconds / 3600
            AS RefundAgeHours,

        CurrentStageAgeSeconds / 3600
            AS CurrentStageAgeHours,

        CASE

            WHEN IsCurrencyConsistent = 0

              OR IsOriginalTransactionConsistent = 0

              OR IsRefundTransactionConsistent = 0

              OR IsOriginalRefundCapacityConsistent = 0

              OR IsPaymentRefundCapacityConsistent = 0

              OR IsRefundLedgerConsistent = 0

              OR IsTransactionLedgerConsistent = 0

                THEN 1

            WHEN ActiveRefundAgeSeconds >=
                 CAST(@RefundCriticalHours AS BIGINT) * 3600
                THEN 2

            WHEN CurrentStageAgeSeconds >=
                 CAST(@RefundWarningHours AS BIGINT) * 3600
                THEN 3

            ELSE 4

        END AS RiskLevel

    FROM dbo.vw_RefundOverview

    WHERE IsActiveRefund = 1
)

SELECT
    AR.*,

    CASE RiskLevel

        WHEN 1 THEN 'CRITICAL'
        WHEN 2 THEN 'HIGH'
        WHEN 3 THEN 'MEDIUM'
        ELSE 'LOW'

    END AS RiskClassification,

    CASE

        WHEN RiskLevel = 1
            THEN 'INVESTIGATE_REFUND_INTEGRITY'

        WHEN RiskLevel = 2
            THEN 'URGENT_REFUND_REVIEW'

        WHEN RefundStatus = 'PENDING'
            THEN 'REVIEW_REFUND_APPROVAL'

        WHEN RefundStatus = 'APPROVED'
            THEN 'REVIEW_REFUND_EXECUTION'

        WHEN RefundStatus = 'PROCESSING'
            THEN 'VERIFY_PROVIDER_REFUND_STATUS'

        ELSE 'MONITOR_REFUND'

    END AS RecommendedAction

FROM ActiveRefundRisk AS AR

ORDER BY
    RiskLevel,
    CurrencyCode,
    RefundAgeHours DESC,
    RefundAmount DESC,
    RefundId;


--------------------------------------------------
-- 05. TRANSACTION PROCESSING RISK
--------------------------------------------------

SELECT
    PaymentTransactionId,
    TransactionNumber,
    TransactionType,
    TransactionStatus,
    PaymentNumber,
    OrderNumber,
    CurrentPaymentStatus,
    CurrentOrderStatus,
    RefundNumber,
    CurrencyCode,
    TransactionAmount,
    ProviderName,
    ProviderTransactionId,
    CreatedAt,
    ProcessedAt,

    ActiveTransactionAgeSeconds / 3600
        AS TransactionAgeHours,

    CASE

        WHEN IsCurrencyConsistent = 0

          OR IsParentTransactionConsistent = 0

          OR IsRefundRelationshipConsistent = 0

          OR IsProcessingStateConsistent = 0

            THEN 'CRITICAL'

        WHEN ActiveTransactionAgeSeconds >=
             CAST(@PaymentCriticalHours AS BIGINT) * 3600
            THEN 'HIGH'

        WHEN ActiveTransactionAgeSeconds >=
             CAST(@PaymentWarningHours AS BIGINT) * 3600
            THEN 'MEDIUM'

        ELSE 'LOW'

    END AS RiskClassification,

    CASE

        WHEN IsCurrencyConsistent = 0

          OR IsParentTransactionConsistent = 0

          OR IsRefundRelationshipConsistent = 0

          OR IsProcessingStateConsistent = 0

            THEN 'INVESTIGATE_TRANSACTION_INTEGRITY'

        WHEN TransactionType = 'REFUND'
            THEN 'VERIFY_REFUND_EXECUTION_STATUS'

        WHEN TransactionType = 'AUTHORIZATION'
            THEN 'VERIFY_AUTHORIZATION_STATUS'

        WHEN TransactionType IN ('CAPTURE', 'SALE')
            THEN 'VERIFY_COLLECTION_STATUS'

        WHEN TransactionType = 'VOID'
            THEN 'VERIFY_VOID_STATUS'

        ELSE 'MONITOR_TRANSACTION'

    END AS RecommendedAction

FROM dbo.vw_PaymentTransactionHistory

WHERE IsActiveTransaction = 1

   OR IsCurrencyConsistent = 0

   OR IsParentTransactionConsistent = 0

   OR IsRefundRelationshipConsistent = 0

   OR IsProcessingStateConsistent = 0

ORDER BY
    CurrencyCode,
    ActiveTransactionAgeSeconds DESC,
    PaymentTransactionId;


--------------------------------------------------
-- 06. FINANCIAL INTEGRITY RISK ANALYSIS
--------------------------------------------------

SELECT
    CurrencyCode,
    TotalOrderCount,
    TotalPaymentCount,
    TotalTransactionCount,
    TotalRefundCount,

    InconsistentOrderCount,
    InconsistentPaymentCount,
    InconsistentTransactionCount,
    InconsistentRefundCount,
    InconsistentRefundStatusCount,

    AuthorizationReconciliationDifference,
    CaptureReconciliationDifference,
    RefundReconciliationDifference,
    CashFlowReconciliationDifference,
    RefundRecordReconciliationDifference,

    OrderCaptureReconciliationDifference,
    OrderRefundReconciliationDifference,
    OrderNetPaymentReconciliationDifference,

    IsTransactionLedgerReconciled,
    IsRefundLedgerReconciled,
    IsOrderPaymentReconciled,
    IsNetCashFlowConsistent,

    CASE

        WHEN InconsistentOrderCount > 0

          OR InconsistentPaymentCount > 0

          OR InconsistentTransactionCount > 0

          OR InconsistentRefundCount > 0

          OR InconsistentRefundStatusCount > 0

          OR IsTransactionLedgerReconciled = 0

          OR IsRefundLedgerReconciled = 0

          OR IsOrderPaymentReconciled = 0

          OR IsNetCashFlowConsistent = 0

            THEN 'CRITICAL'

        ELSE 'NO_INTEGRITY_RISK_DETECTED'

    END AS FinancialIntegrityRisk,

    FinancialHealthStatus

FROM dbo.vw_PaymentFinancialSummary

ORDER BY CurrencyCode;


--------------------------------------------------
-- 07. CENTRAL OPERATIONAL RISK REGISTER
--------------------------------------------------

;WITH RiskRegister AS
(
    --------------------------------------------------
    -- PAYMENT INTEGRITY RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'PAYMENT' AS EntityType,
        PaymentId AS EntityId,
        PaymentNumber AS EntityNumber,
        OrderNumber,
        'PAYMENT_INTEGRITY_RISK' AS RiskType,
        1 AS RiskLevel,

        CAST(PaymentAmount AS DECIMAL(28,2))
            AS RelatedAmount,

        CreatedAt AS ReferenceDate,

        'INVESTIGATE_PAYMENT_INTEGRITY'
            AS RecommendedAction

    FROM dbo.vw_PaymentOverview

    WHERE IsOrderCurrencyConsistent = 0

       OR IsTransactionLedgerConsistent = 0

       OR IsRefundLedgerConsistent = 0

       OR IsRefundCapacityConsistent = 0


    UNION ALL


    --------------------------------------------------
    -- OVERPAYMENT RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'ORDER',
        OrderId,
        OrderNumber,
        OrderNumber,
        'ORDER_OVERPAYMENT',
        1,
        CAST(OverpaymentAmount AS DECIMAL(28,2)),
        OrderDate,
        'INVESTIGATE_EXCESS_COLLECTION'

    FROM dbo.vw_OrderPaymentSummary

    WHERE OverpaymentAmount > 0


    UNION ALL


    --------------------------------------------------
    -- EXCESS PAYMENT COMMITMENT RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'ORDER',
        OrderId,
        OrderNumber,
        OrderNumber,
        'EXCESS_PAYMENT_COMMITMENT',
        1,
        CAST
        (
            ExcessPaymentCommitmentAmount
            AS DECIMAL(28,2)
        ),
        OrderDate,
        'REVIEW_PAYMENT_COMMITMENTS'

    FROM dbo.vw_OrderPaymentSummary

    WHERE ExcessPaymentCommitmentAmount > 0


    UNION ALL


    --------------------------------------------------
    -- CLOSED ORDER REFUND RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'ORDER',
        OrderId,
        OrderNumber,
        OrderNumber,
        'CLOSED_ORDER_REFUND_REQUIRED',
        2,
        CAST
        (
            ClosedOrderRemainingNetPaidAmount
            AS DECIMAL(28,2)
        ),
        COALESCE(ReturnedAt, CancelledAt, OrderDate),
        'REVIEW_CLOSED_ORDER_REFUND'

    FROM dbo.vw_OrderPaymentSummary

    WHERE RequiresRefundReview = 1


    UNION ALL


    --------------------------------------------------
    -- CLOSED ORDER ACTIVE PAYMENT RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'ORDER',
        OrderId,
        OrderNumber,
        OrderNumber,
        'CLOSED_ORDER_ACTIVE_PAYMENT',
        2,
        CAST
        (
            TotalRemainingCaptureAmount
            AS DECIMAL(28,2)
        ),
        COALESCE(ReturnedAt, CancelledAt, OrderDate),
        'REVIEW_PAYMENT_CANCELLATION'

    FROM dbo.vw_OrderPaymentSummary

    WHERE RequiresPaymentCancellationReview = 1


    UNION ALL


    --------------------------------------------------
    -- LONG PENDING PAYMENT RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'PAYMENT',
        PaymentId,
        PaymentNumber,
        OrderNumber,
        'STALE_ACTIVE_PAYMENT',

        CASE

            WHEN DATEDIFF_BIG
            (
                SECOND,
                COALESCE(UpdatedAt, CreatedAt),
                @CurrentTime
            ) >= CAST(@PaymentCriticalHours AS BIGINT) * 3600
                THEN 2

            ELSE 3

        END,

        CAST(RemainingCaptureAmount AS DECIMAL(28,2)),
        COALESCE(UpdatedAt, CreatedAt),
        'REVIEW_PENDING_PAYMENT'

    FROM dbo.vw_PaymentOverview

    WHERE IsActivePayment = 1

      AND DATEDIFF_BIG
      (
          SECOND,
          COALESCE(UpdatedAt, CreatedAt),
          @CurrentTime
      ) >= CAST(@PaymentWarningHours AS BIGINT) * 3600


    UNION ALL


    --------------------------------------------------
    -- EXHAUSTED AUTHORIZATION RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'PAYMENT',
        PaymentId,
        PaymentNumber,
        OrderNumber,
        'AUTHORIZATION_EXHAUSTED',
        2,
        CAST(RemainingCaptureAmount AS DECIMAL(28,2)),
        COALESCE(CapturedAt, AuthorizedAt, CreatedAt),
        'REVIEW_REMAINING_PAYMENT_CAPACITY'

    FROM dbo.vw_PaymentOverview

    WHERE PaymentStatus = 'PARTIALLY_CAPTURED'

      AND RemainingCaptureAmount > 0

      AND RemainingAuthorizedCaptureAmount = 0


    UNION ALL


    --------------------------------------------------
    -- REFUND INTEGRITY RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'REFUND',
        RefundId,
        RefundNumber,
        OrderNumber,
        'REFUND_INTEGRITY_RISK',
        1,
        CAST(RefundAmount AS DECIMAL(28,2)),
        RequestedAt,
        'INVESTIGATE_REFUND_INTEGRITY'

    FROM dbo.vw_RefundOverview

    WHERE IsCurrencyConsistent = 0

       OR IsOriginalTransactionConsistent = 0

       OR IsRefundTransactionConsistent = 0

       OR IsOriginalRefundCapacityConsistent = 0

       OR IsPaymentRefundCapacityConsistent = 0

       OR IsRefundLedgerConsistent = 0

       OR IsTransactionLedgerConsistent = 0


    UNION ALL


    --------------------------------------------------
    -- LONG PENDING REFUND RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'REFUND',
        RefundId,
        RefundNumber,
        OrderNumber,
        'STALE_ACTIVE_REFUND',

        CASE

            WHEN ActiveRefundAgeSeconds >=
                 CAST(@RefundCriticalHours AS BIGINT) * 3600
                THEN 2

            ELSE 3

        END,

        CAST(RefundAmount AS DECIMAL(28,2)),
        RequestedAt,
        'REVIEW_REFUND_DELAY'

    FROM dbo.vw_RefundOverview

    WHERE IsActiveRefund = 1

      AND
      (
          CurrentStageAgeSeconds >=
              CAST(@RefundWarningHours AS BIGINT) * 3600

          OR ActiveRefundAgeSeconds >=
              CAST(@RefundCriticalHours AS BIGINT) * 3600
      )


    UNION ALL


    --------------------------------------------------
    -- FAILED REFUND REVIEW
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'REFUND',
        RefundId,
        RefundNumber,
        OrderNumber,
        'FAILED_REFUND_EXECUTION',
        2,
        CAST(RefundAmount AS DECIMAL(28,2)),
        FailedAt,
        'VERIFY_FAILURE_AND_REFUND_REQUIREMENT'

    FROM dbo.vw_RefundOverview

    WHERE RefundStatus = 'FAILED'


    UNION ALL


    --------------------------------------------------
    -- TRANSACTION INTEGRITY RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'TRANSACTION',
        PaymentTransactionId,
        TransactionNumber,
        OrderNumber,
        'TRANSACTION_INTEGRITY_RISK',
        1,
        CAST(TransactionAmount AS DECIMAL(28,2)),
        CreatedAt,
        'INVESTIGATE_TRANSACTION_INTEGRITY'

    FROM dbo.vw_PaymentTransactionHistory

    WHERE IsCurrencyConsistent = 0

       OR IsParentTransactionConsistent = 0

       OR IsRefundRelationshipConsistent = 0

       OR IsProcessingStateConsistent = 0


    UNION ALL


    --------------------------------------------------
    -- STALE TRANSACTION RISKS
    --------------------------------------------------

    SELECT
        CurrencyCode,
        'TRANSACTION',
        PaymentTransactionId,
        TransactionNumber,
        OrderNumber,
        'STALE_ACTIVE_TRANSACTION',

        CASE

            WHEN ActiveTransactionAgeSeconds >=
                 CAST(@PaymentCriticalHours AS BIGINT) * 3600
                THEN 2

            ELSE 3

        END,

        CAST(TransactionAmount AS DECIMAL(28,2)),
        CreatedAt,
        'VERIFY_PROVIDER_TRANSACTION_STATUS'

    FROM dbo.vw_PaymentTransactionHistory

    WHERE IsActiveTransaction = 1

      AND ActiveTransactionAgeSeconds >=
          CAST(@PaymentWarningHours AS BIGINT) * 3600
)

SELECT
    RR.*,

    CASE RiskLevel

        WHEN 1 THEN 'CRITICAL'
        WHEN 2 THEN 'HIGH'
        WHEN 3 THEN 'MEDIUM'
        ELSE 'LOW'

    END AS RiskClassification,

    COUNT_BIG(*) OVER
    (
        PARTITION BY CurrencyCode

    ) AS CurrencyRiskCount,

    COUNT_BIG(*) OVER
    (
        PARTITION BY
            CurrencyCode,
            RiskLevel

    ) AS RiskLevelCount,

    ROW_NUMBER() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY
            RiskLevel,
            RelatedAmount DESC,
            ReferenceDate,
            EntityType,
            EntityId,
            RiskType

    ) AS RiskPriorityRank

FROM RiskRegister AS RR

ORDER BY
    CurrencyCode,
    RiskPriorityRank;

GO