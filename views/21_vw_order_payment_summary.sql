USE CommerceDB;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_OrderPaymentSummary AS
    WITH PaymentMetrics AS (
    SELECT
    OrderId,
    CurrencyCode,
    COUNT_BIG(*) AS TotalPaymentCount,
    COUNT(DISTINCT PaymentMethodId)
    AS DistinctPaymentMethodCount,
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
    WHEN IsActivePayment = 1
    THEN 1
    END
    ) AS ActivePaymentCount,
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
    SUM(CompletedRefundAmount)
    AS TotalCompletedRefundAmount,
    SUM(AvailableRefundBalance)
    AS TotalAvailableRefundBalance,
    SUM(TotalTransactionCount)
    AS TotalTransactionCount,
    SUM(SuccessfulTransactionCount)
    AS SuccessfulTransactionCount,
    SUM(FailedTransactionCount)
    AS FailedTransactionCount,
    SUM(ActiveTransactionCount)
    AS ActiveTransactionCount,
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
    COUNT_BIG
    (
    CASE
    WHEN IsTransactionLedgerConsistent = 0
    OR IsRefundLedgerConsistent = 0
    OR IsRefundCapacityConsistent = 0
    THEN 1
    END
    ) AS InconsistentPaymentCount,
    MIN(CreatedAt)
    AS FirstPaymentAt,
    MAX(CreatedAt)
    AS LastPaymentAt,
    MAX(CapturedAt)
    AS LastCaptureAt,
    MAX(LastRefundedAt)
    AS LastRefundAt
    FROM dbo.vw_PaymentOverview
    GROUP BY
    OrderId,
    CurrencyCode ),
    CurrencyMetrics AS (
    SELECT
    P.OrderId,
    COUNT_BIG(*) AS CurrencyMismatchCount
    FROM dbo.Payments AS P
    INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId
    WHERE P.CurrencyCode <> O.CurrencyCode
    GROUP BY P.OrderId ),
    OrderFinancialData AS (
    SELECT
    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CurrencyCode,
    O.CustomerId,
    C.UserId AS CustomerUserId,
    U.Email AS CustomerEmail,
    O.Subtotal,
    O.DiscountAmount,
    O.TaxAmount,
    O.ShippingAmount,
    O.TotalAmount AS OrderTotalAmount,
    O.OrderDate,
    O.ConfirmedAt,
    O.ShippedAt,
    O.DeliveredAt,
    O.CompletedAt,
    O.CancelledAt,
    O.ReturnedAt,
    ISNULL(PM.TotalPaymentCount, 0)
    AS TotalPaymentCount,
    ISNULL(PM.DistinctPaymentMethodCount, 0)
    AS DistinctPaymentMethodCount,
    ISNULL(PM.PendingPaymentCount, 0)
    AS PendingPaymentCount,
    ISNULL(PM.AuthorizedPaymentCount, 0)
    AS AuthorizedPaymentCount,
    ISNULL(PM.PartiallyCapturedPaymentCount, 0)
    AS PartiallyCapturedPaymentCount,
    ISNULL(PM.CapturedPaymentCount, 0)
    AS CapturedPaymentCount,
    ISNULL(PM.FailedPaymentCount, 0)
    AS FailedPaymentCount,
    ISNULL(PM.CancelledPaymentCount, 0)
    AS CancelledPaymentCount,
    ISNULL(PM.PartiallyRefundedPaymentCount, 0)
    AS PartiallyRefundedPaymentCount,
    ISNULL(PM.RefundedPaymentCount, 0)
    AS RefundedPaymentCount,
    ISNULL(PM.SuccessfulCollectionPaymentCount, 0)
    AS SuccessfulCollectionPaymentCount,
    ISNULL(PM.ActivePaymentCount, 0)
    AS ActivePaymentCount,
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
    ISNULL(PM.TotalActiveRefundAmount, 0)
    AS DECIMAL(28,2)
    ) AS TotalActiveRefundAmount,
    CAST
    (
    ISNULL(PM.TotalCompletedRefundAmount, 0)
    AS DECIMAL(28,2)
    ) AS TotalCompletedRefundAmount,
    CAST
    (
    ISNULL(PM.TotalAvailableRefundBalance, 0)
    AS DECIMAL(28,2)
    ) AS TotalAvailableRefundBalance,
    ISNULL(PM.TotalTransactionCount, 0)
    AS TotalTransactionCount,
    ISNULL(PM.SuccessfulTransactionCount, 0)
    AS SuccessfulTransactionCount,
    ISNULL(PM.FailedTransactionCount, 0)
    AS FailedTransactionCount,
    ISNULL(PM.ActiveTransactionCount, 0)
    AS ActiveTransactionCount,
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
    ISNULL(CM.CurrencyMismatchCount, 0)
    AS CurrencyMismatchCount,
    PM.FirstPaymentAt,
    PM.LastPaymentAt,
    PM.LastCaptureAt,
    PM.LastRefundAt
    FROM dbo.Orders AS O
    INNER JOIN dbo.Customers AS C
    ON O.CustomerId = C.CustomerId
    INNER JOIN dbo.Users AS U
    ON C.UserId = U.UserId
    LEFT JOIN PaymentMetrics AS PM
    ON O.OrderId = PM.OrderId
    AND O.CurrencyCode = PM.CurrencyCode
    LEFT JOIN CurrencyMetrics AS CM
    ON O.OrderId = CM.OrderId ),
    FinancialBalances AS (
    SELECT
    OFD.*,
    CAST
    (
    CASE
    WHEN OrderStatus IN ('CANCELLED', 'RETURNED', 'DELIVERY_FAILED', 'PARTIALLY_RETURNED') THEN 0
    WHEN OrderTotalAmount > TotalCapturedAmount
    THEN OrderTotalAmount
    - TotalCapturedAmount
    ELSE 0
    END
    AS DECIMAL(30,2)
    ) AS OutstandingPaymentAmount,
    CAST
    (
    CASE
    WHEN OrderStatus IN ('CANCELLED', 'RETURNED', 'DELIVERY_FAILED', 'PARTIALLY_RETURNED') THEN 0
    WHEN OrderTotalAmount >
    TotalCommittedPaymentAmount
    THEN OrderTotalAmount
    - TotalCommittedPaymentAmount
    ELSE 0
    END
    AS DECIMAL(30,2)
    ) AS AvailableNewPaymentAmount,
    CAST
    (
    CASE
    WHEN TotalCapturedAmount > OrderTotalAmount
    THEN TotalCapturedAmount
    - OrderTotalAmount
    ELSE 0
    END
    AS DECIMAL(30,2)
    ) AS OverpaymentAmount,
    CAST
    (
    CASE
    WHEN TotalCommittedPaymentAmount >
    OrderTotalAmount
    THEN TotalCommittedPaymentAmount
    - OrderTotalAmount
    ELSE 0
    END
    AS DECIMAL(30,2)
    ) AS ExcessPaymentCommitmentAmount,
    CAST
    (
    CASE
    WHEN OrderStatus IN ('CANCELLED', 'RETURNED', 'DELIVERY_FAILED')
    THEN TotalNetPaidAmount
    ELSE 0
    END
    AS DECIMAL(28,2)
    ) AS ClosedOrderRemainingNetPaidAmount
    FROM OrderFinancialData AS OFD ), PaymentSummary AS ( SELECT
    FB.*,
    CASE
    WHEN CurrencyMismatchCount > 0
    THEN 'CURRENCY_MISMATCH'
    WHEN InconsistentPaymentCount > 0
    THEN 'INCONSISTENT'
    WHEN TotalCapturedAmount > OrderTotalAmount
    THEN 'OVERPAID'
    WHEN TotalCapturedAmount > 0
    AND TotalRefundedAmount = TotalCapturedAmount
    THEN 'FULLY_REFUNDED'
    WHEN TotalRefundedAmount > 0
    THEN 'PARTIALLY_REFUNDED'
    WHEN OrderTotalAmount = 0
    AND TotalCapturedAmount = 0
    THEN 'NO_PAYMENT_REQUIRED'
    WHEN TotalCapturedAmount = OrderTotalAmount
    THEN 'FULLY_PAID'
    WHEN TotalCapturedAmount > 0
    THEN 'PARTIALLY_PAID'
    WHEN AuthorizedPaymentCount > 0
    THEN 'AUTHORIZED'
    WHEN PendingPaymentCount > 0
    THEN 'PAYMENT_PENDING'
    WHEN TotalPaymentCount = 0
    THEN 'UNPAID'
    WHEN FailedPaymentCount = TotalPaymentCount
    THEN 'PAYMENT_FAILED'
    WHEN CancelledPaymentCount = TotalPaymentCount
    THEN 'PAYMENT_CANCELLED'
    ELSE 'UNPAID'
    END AS OrderPaymentStatus,
    CASE
    WHEN TotalCapturedAmount > 0
    AND TotalRefundedAmount = TotalCapturedAmount
    THEN 'FULLY_REFUNDED'
    WHEN TotalActiveRefundAmount > 0
    THEN 'REFUND_PENDING'
    WHEN TotalRefundedAmount > 0
    THEN 'PARTIALLY_REFUNDED'
    WHEN TotalRefundCount > 0
    THEN 'NO_SUCCESSFUL_REFUND'
    ELSE 'NO_REFUND'
    END AS OrderRefundStatus,
    CAST
    (
    TotalCapturedAmount * 100.0
    / NULLIF(OrderTotalAmount, 0)
    AS DECIMAL(28,2)
    ) AS PaymentCoveragePercentage,
    CAST
    (
    TotalNetPaidAmount * 100.0
    / NULLIF(OrderTotalAmount, 0)
    AS DECIMAL(28,2)
    ) AS NetPaymentCoveragePercentage,
    CAST
    (
    TotalRefundedAmount * 100.0
    / NULLIF(TotalCapturedAmount, 0)
    AS DECIMAL(10,2)
    ) AS RefundRatePercentage,
    CAST
    (
    CASE
    WHEN TotalPaymentCount > 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS HasPayment,
    CAST
    (
    CASE
    WHEN SuccessfulCollectionPaymentCount > 1
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS HasSplitPayment,
    CAST
    (
    CASE
    WHEN DistinctPaymentMethodCount > 1
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS HasMultiplePaymentMethods,
    CAST
    (
    CASE
    WHEN FailedPaymentCount > 0
    AND TotalPaymentCount > 1
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS HasPaymentRetryCandidate,
    CAST
    (
    CASE
    WHEN TotalCapturedAmount >= OrderTotalAmount
    AND OrderTotalAmount > 0
    AND CurrencyMismatchCount = 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS IsFullyCollected,
    CAST
    (
    CASE
    WHEN TotalActiveRefundAmount > 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS HasActiveRefund,
    CAST
    (
    CASE
    WHEN OrderStatus IN ('CANCELLED', 'RETURNED', 'DELIVERY_FAILED')
    AND TotalNetPaidAmount > 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS RequiresRefundReview,
    CAST
    (
    CASE
    WHEN OrderStatus IN ('CANCELLED', 'RETURNED', 'DELIVERY_FAILED')
    AND ActivePaymentCount > 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS RequiresPaymentCancellationReview,
    CAST
    (
    CASE
    WHEN CurrencyMismatchCount = 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS IsCurrencyConsistent,
    CAST
    (
    CASE
    WHEN TotalCapturedAmount - TotalRefundedAmount
    = TotalNetPaidAmount
    AND TotalRefundedAmount =
    TotalCompletedRefundAmount
    AND InconsistentPaymentCount = 0
    AND CurrencyMismatchCount = 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS IsFinanciallyConsistent,
    CAST
    (
    CASE
    WHEN TotalCommittedPaymentAmount
    <= OrderTotalAmount
    AND CurrencyMismatchCount = 0
    THEN 1
    ELSE 0
    END
    AS BIT
    ) AS IsPaymentCommitmentConsistent,
    CAST(OrderDate AS DATE)
    AS OrderCreatedDate,
    YEAR(OrderDate)
    AS OrderYear,
    MONTH(OrderDate)
    AS OrderMonth,
    DATEDIFF_BIG
    (
    SECOND,
    OrderDate,
    FirstPaymentAt
    ) AS FirstPaymentDurationSeconds FROM FinancialBalances AS FB ) SELECT FB.*,

    OV.BaseProductDiscountAmount,

    OV.CampaignDiscountAmount,

    OV.TotalProductDiscountAmount,

    OV.BaseShippingAmount,

    OV.ShippingDiscountAmount,

    OV.TotalCampaignSavings,

    OV.TotalOrderSavings,

    OV.EstimatedReturnedProductAmount,

    OV.IsFinanciallyConsistent AS IsOrderFinanciallyConsistent,

    OV.IsPartiallyReturnedOrder,

    OV.IsDeliveryFailedOrder,

    CAST(CASE WHEN FB.OrderStatus = 'PARTIALLY_RETURNED' THEN 1 ELSE 0 END AS BIT) AS RequiresPartialReturnPaymentReview,

    CAST(CASE WHEN OV.IsFinanciallyConsistent = 1 AND FB.InconsistentPaymentCount = 0 AND FB.CurrencyMismatchCount = 0 AND FB.TotalCapturedAmount - FB.TotalRefundedAmount = FB.TotalNetPaidAmount AND FB.TotalRefundedAmount = FB.TotalCompletedRefundAmount AND FB.TotalCommittedPaymentAmount <= FB.OrderTotalAmount AND FB.TotalCapturedAmount <= FB.OrderTotalAmount THEN 1 ELSE 0 END AS BIT) AS IsIntegratedFinanciallyConsistent
FROM PaymentSummary AS FB
INNER JOIN dbo.vw_OrderOverview AS OV ON FB.OrderId = OV.OrderId;
GO

-- Integration verification
SELECT OrderId, OrderNumber, OrderStatus, CurrencyCode, OrderTotalAmount,
       TotalCampaignSavings, TotalCapturedAmount, TotalRefundedAmount,
       TotalNetPaidAmount, OutstandingPaymentAmount, AvailableNewPaymentAmount,
       RequiresPartialReturnPaymentReview, RequiresRefundReview,
       IsOrderFinanciallyConsistent, IsFinanciallyConsistent,
       IsPaymentCommitmentConsistent, IsIntegratedFinanciallyConsistent,
       CASE WHEN IsIntegratedFinanciallyConsistent = 1 THEN 'PASSED' ELSE 'FAILED' END AS IntegrationStatus
FROM dbo.vw_OrderPaymentSummary
ORDER BY OrderId;
GO
