USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- PAYMENT OVERVIEW VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_PaymentOverview
AS

--------------------------------------------------
-- 01. PAYMENT TRANSACTION AGGREGATION
--------------------------------------------------

WITH TransactionMetrics AS
(
    SELECT

        PaymentId,

        COUNT_BIG(*) AS TotalTransactionCount,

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
                WHEN TransactionStatus IN
                (
                    'PENDING',
                    'PROCESSING'
                )
                    THEN 1
            END
        ) AS ActiveTransactionCount,

        SUM
        (
            CASE
                WHEN TransactionType = 'AUTHORIZATION'
                 AND TransactionStatus = 'SUCCESS'
                    THEN Amount
                ELSE 0
            END
        ) AS LedgerAuthorizedAmount,

        SUM
        (
            CASE
                WHEN TransactionType IN ('CAPTURE', 'SALE')
                 AND TransactionStatus = 'SUCCESS'
                    THEN Amount
                ELSE 0
            END
        ) AS LedgerCapturedAmount,

        SUM
        (
            CASE
                WHEN TransactionType = 'REFUND'
                 AND TransactionStatus = 'SUCCESS'
                    THEN Amount
                ELSE 0
            END
        ) AS LedgerRefundedAmount,

        SUM
        (
            CASE
                WHEN TransactionType = 'VOID'
                 AND TransactionStatus = 'SUCCESS'
                    THEN Amount
                ELSE 0
            END
        ) AS LedgerVoidedAmount,

        MIN(CreatedAt) AS FirstTransactionAt,

        MAX(CreatedAt) AS LastTransactionAt,

        MAX(ProcessedAt) AS LastProcessedTransactionAt

    FROM dbo.PaymentTransactions

    GROUP BY PaymentId
),

--------------------------------------------------
-- 02. REFUND AGGREGATION
--------------------------------------------------

RefundMetrics AS
(
    SELECT

        PaymentId,

        COUNT_BIG(*) AS TotalRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'PENDING'
                    THEN 1
            END
        ) AS PendingRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'APPROVED'
                    THEN 1
            END
        ) AS ApprovedRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN RefundStatus = 'PROCESSING'
                    THEN 1
            END
        ) AS ProcessingRefundCount,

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

        SUM
        (
            CASE
                WHEN RefundStatus IN
                (
                    'PENDING',
                    'APPROVED',
                    'PROCESSING'
                )
                    THEN RefundAmount
                ELSE 0
            END
        ) AS ActiveRefundAmount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN RefundAmount
                ELSE 0
            END
        ) AS CompletedRefundAmount,

        MIN(RequestedAt) AS FirstRefundRequestedAt,

        MAX(RequestedAt) AS LastRefundRequestedAt,

        MAX(CompletedAt) AS LastCompletedRefundAt

    FROM dbo.Refunds

    GROUP BY PaymentId
)

--------------------------------------------------
-- 03. PAYMENT OVERVIEW
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- PAYMENT INFORMATION
    --------------------------------------------------

    P.PaymentId,

    P.PaymentNumber,

    P.PaymentStatus,

    P.CurrencyCode,

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,

    O.OrderNumber,

    O.OrderStatus,

    O.CurrencyCode AS OrderCurrencyCode,

    O.TotalAmount AS OrderTotalAmount,

    O.OrderDate,

    --------------------------------------------------
    -- CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    C.UserId AS CustomerUserId,

    CU.Email AS CustomerEmail,

    --------------------------------------------------
    -- PAYMENT METHOD INFORMATION
    --------------------------------------------------

    PM.PaymentMethodId,

    PM.PaymentMethodCode,

    PM.PaymentMethodName,

    PM.IsOnlinePayment,

    PM.RequiresManualConfirmation,

    PM.SupportsRefund,

    PM.SupportsPartialRefund,

    PM.IsActive AS IsPaymentMethodActive,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    P.PaymentAmount,

    P.AuthorizedAmount,

    P.CapturedAmount,

    P.RefundedAmount,

    P.NetPaidAmount,

    P.RemainingCaptureAmount,

    --------------------------------------------------
    -- CAPTURE CAPACITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN P.PaymentStatus IN
            (
                'FAILED',
                'CANCELLED',
                'PARTIALLY_REFUNDED',
                'REFUNDED'
            )
                THEN 0

            WHEN PM.PaymentMethodCode = 'CREDIT_CARD'
             AND P.PaymentStatus IN
             (
                 'AUTHORIZED',
                 'PARTIALLY_CAPTURED'
             )
                THEN P.AuthorizedAmount - P.CapturedAmount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS RemainingAuthorizedCaptureAmount,

    CAST
    (
        CASE

            WHEN P.PaymentStatus IN
            (
                'PENDING',
                'AUTHORIZED',
                'PARTIALLY_CAPTURED'
            )
                THEN P.PaymentAmount

            ELSE P.CapturedAmount

        END

        AS DECIMAL(19,2)

    ) AS CommittedPaymentAmount,

    --------------------------------------------------
    -- REFUND CAPACITY
    --------------------------------------------------

    P.CapturedAmount - P.RefundedAmount
        AS GrossRefundableBalance,

    ISNULL(RM.ActiveRefundAmount, 0)
        AS ActiveRefundAmount,

    ISNULL(RM.CompletedRefundAmount, 0)
        AS CompletedRefundAmount,

    CAST
    (
        CAST(P.CapturedAmount AS DECIMAL(28,2))

        - CAST(P.RefundedAmount AS DECIMAL(28,2))

        - CAST
          (
              ISNULL(RM.ActiveRefundAmount, 0)
              AS DECIMAL(28,2)
          )

        AS DECIMAL(30,2)

    ) AS AvailableRefundBalance,

    --------------------------------------------------
    -- FINANCIAL PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        P.CapturedAmount * 100.0

        / NULLIF(P.PaymentAmount, 0)

        AS DECIMAL(10,2)

    ) AS CaptureRatePercentage,

    CAST
    (
        P.RefundedAmount * 100.0

        / NULLIF(P.CapturedAmount, 0)

        AS DECIMAL(10,2)

    ) AS RefundRatePercentage,

    CAST
    (
        P.NetPaidAmount * 100.0

        / NULLIF(P.PaymentAmount, 0)

        AS DECIMAL(10,2)

    ) AS NetPaymentRatePercentage,

    CAST
    (
        CASE
            WHEN P.CurrencyCode = O.CurrencyCode

                THEN P.CapturedAmount * 100.0
                     / NULLIF(O.TotalAmount, 0)

            ELSE NULL
        END

        AS DECIMAL(28,2)

    ) AS OrderCaptureContributionPercentage,

    --------------------------------------------------
    -- TRANSACTION METRICS
    --------------------------------------------------

    ISNULL(TM.TotalTransactionCount, 0)
        AS TotalTransactionCount,

    ISNULL(TM.SuccessfulTransactionCount, 0)
        AS SuccessfulTransactionCount,

    ISNULL(TM.FailedTransactionCount, 0)
        AS FailedTransactionCount,

    ISNULL(TM.CancelledTransactionCount, 0)
        AS CancelledTransactionCount,

    ISNULL(TM.ActiveTransactionCount, 0)
        AS ActiveTransactionCount,

    --------------------------------------------------
    -- TRANSACTION LEDGER
    --------------------------------------------------

    ISNULL(TM.LedgerAuthorizedAmount, 0)
        AS LedgerAuthorizedAmount,

    ISNULL(TM.LedgerCapturedAmount, 0)
        AS LedgerCapturedAmount,

    ISNULL(TM.LedgerRefundedAmount, 0)
        AS LedgerRefundedAmount,

    ISNULL(TM.LedgerVoidedAmount, 0)
        AS LedgerVoidedAmount,

    --------------------------------------------------
    -- REFUND METRICS
    --------------------------------------------------

    ISNULL(RM.TotalRefundCount, 0)
        AS TotalRefundCount,

    ISNULL(RM.PendingRefundCount, 0)
        AS PendingRefundCount,

    ISNULL(RM.ApprovedRefundCount, 0)
        AS ApprovedRefundCount,

    ISNULL(RM.ProcessingRefundCount, 0)
        AS ProcessingRefundCount,

    ISNULL(RM.CompletedRefundCount, 0)
        AS CompletedRefundCount,

    ISNULL(RM.FailedRefundCount, 0)
        AS FailedRefundCount,

    ISNULL(RM.RejectedRefundCount, 0)
        AS RejectedRefundCount,

    ISNULL(RM.CancelledRefundCount, 0)
        AS CancelledRefundCount,

    --------------------------------------------------
    -- PAYMENT STATUS INDICATORS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN P.PaymentStatus IN
            (
                'PENDING',
                'AUTHORIZED',
                'PARTIALLY_CAPTURED'
            )
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsActivePayment,

    CAST
    (
        CASE
            WHEN P.CapturedAmount = P.PaymentAmount
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFullyCaptured,

    CAST
    (
        CASE
            WHEN P.RefundedAmount > 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasCompletedRefund,

    CAST
    (
        CASE
            WHEN P.CapturedAmount > 0
             AND P.RefundedAmount = P.CapturedAmount
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFullyRefunded,

    CAST
    (
        CASE
            WHEN ISNULL(RM.ActiveRefundAmount, 0) > 0
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasActiveRefund,

    --------------------------------------------------
    -- FINANCIAL INTEGRITY INDICATORS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN P.CurrencyCode = O.CurrencyCode
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsOrderCurrencyConsistent,

    CAST
    (
        CASE

            WHEN P.AuthorizedAmount =
                 ISNULL(TM.LedgerAuthorizedAmount, 0)

             AND P.CapturedAmount =
                 ISNULL(TM.LedgerCapturedAmount, 0)

             AND P.RefundedAmount =
                 ISNULL(TM.LedgerRefundedAmount, 0)

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsTransactionLedgerConsistent,

    CAST
    (
        CASE

            WHEN P.RefundedAmount =
                 ISNULL(RM.CompletedRefundAmount, 0)

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsRefundLedgerConsistent,

    CAST
    (
        CASE

            WHEN ISNULL(RM.ActiveRefundAmount, 0)
                 <= P.CapturedAmount - P.RefundedAmount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsRefundCapacityConsistent,

    --------------------------------------------------
    -- PROVIDER INFORMATION
    --------------------------------------------------

    P.ProviderName,

    P.ProviderPaymentId,

    P.FailureReason,

    P.CancellationReason,

    --------------------------------------------------
    -- ACTOR INFORMATION
    --------------------------------------------------

    P.CreatedByUserId,

    AU.Email AS CreatedByUserEmail,

    --------------------------------------------------
    -- DATE INFORMATION
    --------------------------------------------------

    P.AuthorizedAt,

    P.CapturedAt,

    P.FailedAt,

    P.CancelledAt,

    P.LastRefundedAt,

    P.CreatedAt,

    P.UpdatedAt,

    TM.FirstTransactionAt,

    TM.LastTransactionAt,

    TM.LastProcessedTransactionAt,

    RM.FirstRefundRequestedAt,

    RM.LastRefundRequestedAt,

    RM.LastCompletedRefundAt,

    CAST(P.CreatedAt AS DATE)
        AS PaymentDate,

    YEAR(P.CreatedAt)
        AS PaymentYear,

    MONTH(P.CreatedAt)
        AS PaymentMonth,

    DAY(P.CreatedAt)
        AS PaymentDay,

    --------------------------------------------------
    -- PROCESSING TIME METRICS
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        P.CreatedAt,
        P.AuthorizedAt

    ) AS AuthorizationDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        P.CreatedAt,
        P.CapturedAt

    ) AS CaptureDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        P.CreatedAt,
        P.FailedAt

    ) AS FailureDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        P.CreatedAt,
        P.CancelledAt

    ) AS CancellationDurationSeconds

--------------------------------------------------
-- 04. TABLE RELATIONSHIPS
--------------------------------------------------

FROM dbo.Payments AS P

INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId

INNER JOIN dbo.Customers AS C
    ON O.CustomerId = C.CustomerId

INNER JOIN dbo.Users AS CU
    ON C.UserId = CU.UserId

INNER JOIN dbo.PaymentMethods AS PM
    ON P.PaymentMethodId = PM.PaymentMethodId

LEFT JOIN dbo.Users AS AU
    ON P.CreatedByUserId = AU.UserId

LEFT JOIN TransactionMetrics AS TM
    ON P.PaymentId = TM.PaymentId

LEFT JOIN RefundMetrics AS RM
    ON P.PaymentId = RM.PaymentId;

GO