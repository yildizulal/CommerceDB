USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- REFUND OVERVIEW VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_RefundOverview
AS

--------------------------------------------------
-- 01. ORIGINAL TRANSACTION REFUND AGGREGATION
--------------------------------------------------

WITH OriginalRefundMetrics AS
(
    SELECT
        PaymentId,
        OriginalTransactionId,

        COUNT_BIG(*) AS OriginalTransactionRefundCount,

        SUM
        (
            CASE
                WHEN RefundStatus = 'COMPLETED'
                    THEN RefundAmount
                ELSE 0
            END
        ) AS OriginalCompletedRefundAmount,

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
        ) AS OriginalActiveRefundAmount

    FROM dbo.Refunds

    GROUP BY
        PaymentId,
        OriginalTransactionId
)

--------------------------------------------------
-- 02. REFUND OVERVIEW
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- REFUND INFORMATION
    --------------------------------------------------

    RF.RefundId,
    RF.RefundNumber,
    RF.RefundStatus,
    RF.CurrencyCode,
    RF.RefundAmount,
    RF.RefundReasonCode,
    RF.RefundReason,

    CASE
        WHEN RF.RefundStatus IN ('PENDING', 'APPROVED')
            THEN 'AWAITING_PROCESSING'

        WHEN RF.RefundStatus = 'PROCESSING'
            THEN 'IN_PROGRESS'

        WHEN RF.RefundStatus = 'COMPLETED'
            THEN 'SUCCESSFUL'

        WHEN RF.RefundStatus = 'FAILED'
            THEN 'UNSUCCESSFUL'

        WHEN RF.RefundStatus IN ('REJECTED', 'CANCELLED')
            THEN 'CLOSED_WITHOUT_REFUND'

        ELSE 'UNKNOWN'

    END AS RefundStatusCategory,

    --------------------------------------------------
    -- PAYMENT INFORMATION
    --------------------------------------------------

    P.PaymentId,
    P.PaymentNumber,

    P.PaymentStatus AS CurrentPaymentStatus,

    P.CurrencyCode AS PaymentCurrencyCode,

    P.PaymentAmount,

    P.AuthorizedAmount AS CurrentAuthorizedAmount,

    P.CapturedAmount AS CurrentCapturedAmount,

    P.RefundedAmount AS CurrentRefundedAmount,

    P.NetPaidAmount AS CurrentNetPaidAmount,

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    P.OrderId,
    P.OrderNumber,
    P.OrderStatus AS CurrentOrderStatus,
    P.OrderCurrencyCode,
    P.OrderTotalAmount,
    P.OrderDate,

    --------------------------------------------------
    -- CUSTOMER INFORMATION
    --------------------------------------------------

    P.CustomerId,
    P.CustomerUserId,
    P.CustomerEmail,

    --------------------------------------------------
    -- PAYMENT METHOD INFORMATION
    --------------------------------------------------

    P.PaymentMethodId,
    P.PaymentMethodCode,
    P.PaymentMethodName,
    P.IsOnlinePayment,
    P.SupportsRefund,
    P.SupportsPartialRefund,
    P.IsPaymentMethodActive,

    --------------------------------------------------
    -- ORIGINAL TRANSACTION INFORMATION
    --------------------------------------------------

    RF.OriginalTransactionId,

    OT.TransactionNumber
        AS OriginalTransactionNumber,

    OT.TransactionType
        AS OriginalTransactionType,

    OT.TransactionStatus
        AS OriginalTransactionStatus,

    OT.CurrencyCode
        AS OriginalTransactionCurrencyCode,

    OT.Amount
        AS OriginalTransactionAmount,

    OT.ProviderTransactionId
        AS OriginalProviderTransactionId,

    OT.ProcessedAt
        AS OriginalTransactionProcessedAt,

    --------------------------------------------------
    -- REFUND TRANSACTION INFORMATION
    --------------------------------------------------

    RF.RefundTransactionId,

    RT.TransactionNumber
        AS RefundTransactionNumber,

    RT.TransactionType
        AS RefundTransactionType,

    RT.TransactionStatus
        AS RefundTransactionStatus,

    RT.Amount
        AS RefundTransactionAmount,

    RT.CurrencyCode
        AS RefundTransactionCurrencyCode,

    RT.PreviousPaymentStatus,

    RT.NewPaymentStatus,

    RT.ProcessedAt
        AS RefundTransactionProcessedAt,

    --------------------------------------------------
    -- PAYMENT LEVEL REFUND CAPACITY
    --------------------------------------------------

    P.GrossRefundableBalance,

    P.ActiveRefundAmount
        AS PaymentActiveRefundAmount,

    P.CompletedRefundAmount
        AS PaymentCompletedRefundAmount,

    P.AvailableRefundBalance
        AS PaymentAvailableRefundBalance,

    P.TotalRefundCount
        AS PaymentTotalRefundCount,

    P.CompletedRefundCount
        AS PaymentCompletedRefundCount,

    --------------------------------------------------
    -- ORIGINAL TRANSACTION REFUND CAPACITY
    --------------------------------------------------

    ISNULL(ORM.OriginalTransactionRefundCount, 0)
        AS OriginalTransactionRefundCount,

    ISNULL(ORM.OriginalCompletedRefundAmount, 0)
        AS OriginalCompletedRefundAmount,

    ISNULL(ORM.OriginalActiveRefundAmount, 0)
        AS OriginalActiveRefundAmount,

    CAST
    (
        CAST(OT.Amount AS DECIMAL(28,2))

        - CAST
          (
              ISNULL(ORM.OriginalCompletedRefundAmount, 0)
              AS DECIMAL(28,2)
          )

        - CAST
          (
              ISNULL(ORM.OriginalActiveRefundAmount, 0)
              AS DECIMAL(28,2)
          )

        AS DECIMAL(30,2)

    ) AS OriginalAvailableRefundBalance,

    --------------------------------------------------
    -- REFUND FINANCIAL IMPACT
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN RF.RefundStatus = 'COMPLETED'
             AND RT.TransactionStatus = 'SUCCESS'
                THEN RF.RefundAmount
            ELSE 0
        END

        AS DECIMAL(19,2)

    ) AS CompletedRefundAmountImpact,

    CAST
    (
        CASE
            WHEN RF.RefundStatus = 'COMPLETED'
             AND RT.TransactionStatus = 'SUCCESS'
                THEN -RF.RefundAmount
            ELSE 0
        END

        AS DECIMAL(19,2)

    ) AS NetCashFlowImpact,

    CAST
    (
        CASE
            WHEN RF.RefundStatus IN
            (
                'PENDING',
                'APPROVED',
                'PROCESSING'
            )
                THEN RF.RefundAmount
            ELSE 0
        END

        AS DECIMAL(19,2)

    ) AS ActiveRefundCommitmentAmount,

    --------------------------------------------------
    -- REFUND PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        RF.RefundAmount * 100.0

        / NULLIF(OT.Amount, 0)

        AS DECIMAL(28,2)

    ) AS OriginalTransactionRefundPercentage,

    CAST
    (
        RF.RefundAmount * 100.0

        / NULLIF(P.CapturedAmount, 0)

        AS DECIMAL(28,2)

    ) AS PaymentRefundPercentage,

    CASE
        WHEN RF.RefundAmount = OT.Amount
            THEN 'FULL_ORIGINAL_TRANSACTION_REFUND'

        WHEN RF.RefundAmount < OT.Amount
            THEN 'PARTIAL_ORIGINAL_TRANSACTION_REFUND'

        ELSE 'EXCESS_REFUND_AMOUNT'

    END AS RefundScope,

    --------------------------------------------------
    -- REFUND STATUS INDICATORS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN RF.RefundStatus IN
            (
                'PENDING',
                'APPROVED',
                'PROCESSING'
            )
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsActiveRefund,

    CAST
    (
        CASE
            WHEN RF.ApprovedAt IS NOT NULL
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasBeenApproved,

    CAST
    (
        CASE
            WHEN RF.ProcessingAt IS NOT NULL
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasBeenProcessed,

    CAST
    (
        CASE
            WHEN RF.RefundStatus = 'COMPLETED'
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsCompletedRefund,

    CAST
    (
        CASE
            WHEN RF.RefundStatus = 'FAILED'
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFailedRefund,

    CAST
    (
        CASE
            WHEN RF.RefundStatus IN
            (
                'COMPLETED',
                'FAILED',
                'REJECTED',
                'CANCELLED'
            )
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsTerminalRefund,

    --------------------------------------------------
    -- ACTOR INFORMATION
    --------------------------------------------------

    RF.RequestedByUserId,

    RU.Email AS RequestedByUserEmail,

    RF.ApprovedByUserId,

    AU.Email AS ApprovedByUserEmail,

    RF.ProcessedByUserId,

    PU.Email AS ProcessedByUserEmail,

    RF.RejectedByUserId,

    RJU.Email AS RejectedByUserEmail,

    RF.CancelledByUserId,

    CU.Email AS CancelledByUserEmail,

    RT.ProcessedByUserId
        AS RefundTransactionProcessedByUserId,

    --------------------------------------------------
    -- PROVIDER INFORMATION
    --------------------------------------------------

    RF.ProviderName,

    P.ProviderPaymentId,

    RF.ProviderRefundId,

    RT.ProviderTransactionId
        AS RefundProviderTransactionId,

    RT.IdempotencyKey,

    RT.ResponseCode,

    RT.ResponseMessage,

    RF.FailureReason,

    RF.RejectionReason,

    RF.CancellationReason,

    RF.Notes,

    --------------------------------------------------
    -- CURRENCY INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN RF.CurrencyCode = P.CurrencyCode

             AND RF.CurrencyCode = P.OrderCurrencyCode

             AND RF.CurrencyCode = OT.CurrencyCode

             AND
             (
                 RF.RefundTransactionId IS NULL

                 OR RF.CurrencyCode = RT.CurrencyCode
             )

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsCurrencyConsistent,

    --------------------------------------------------
    -- ORIGINAL TRANSACTION INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN OT.PaymentId = RF.PaymentId

             AND OT.TransactionType IN ('CAPTURE', 'SALE')

             AND OT.TransactionStatus = 'SUCCESS'

             AND RF.RefundAmount <= OT.Amount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsOriginalTransactionConsistent,

    --------------------------------------------------
    -- REFUND TRANSACTION INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN RF.RefundStatus IN
            (
                'PENDING',
                'APPROVED',
                'REJECTED',
                'CANCELLED'
            )

             AND RF.RefundTransactionId IS NULL

                THEN 1

            WHEN RT.PaymentId = RF.PaymentId

             AND RT.TransactionType = 'REFUND'

             AND RT.ParentTransactionId =
                 RF.OriginalTransactionId

             AND RT.Amount = RF.RefundAmount

             AND RT.CurrencyCode = RF.CurrencyCode

             AND
             (
                 (
                     RF.RefundStatus = 'PROCESSING'
                     AND RT.TransactionStatus = 'PROCESSING'
                 )

                 OR

                 (
                     RF.RefundStatus = 'COMPLETED'
                     AND RT.TransactionStatus = 'SUCCESS'
                 )

                 OR

                 (
                     RF.RefundStatus = 'FAILED'
                     AND RT.TransactionStatus = 'FAILED'
                 )
             )

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsRefundTransactionConsistent,

    --------------------------------------------------
    -- ORIGINAL REFUND CAPACITY INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN CAST
                 (
                     ISNULL(ORM.OriginalCompletedRefundAmount, 0)
                     AS DECIMAL(28,2)
                 )

                 + CAST
                   (
                       ISNULL(ORM.OriginalActiveRefundAmount, 0)
                       AS DECIMAL(28,2)
                   )

                 <= OT.Amount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsOriginalRefundCapacityConsistent,

    P.IsRefundCapacityConsistent
        AS IsPaymentRefundCapacityConsistent,

    P.IsRefundLedgerConsistent,

    P.IsTransactionLedgerConsistent,

    --------------------------------------------------
    -- REFUND LIFECYCLE DATES
    --------------------------------------------------

    RF.RequestedAt,

    RF.ApprovedAt,

    RF.ProcessingAt,

    RF.CompletedAt,

    RF.FailedAt,

    RF.RejectedAt,

    RF.CancelledAt,

    RF.CreatedAt,

    RF.UpdatedAt,

    COALESCE
    (
        RF.CompletedAt,
        RF.FailedAt,
        RF.RejectedAt,
        RF.CancelledAt
    ) AS RefundResolvedAt,

    CAST(RF.RequestedAt AS DATE)
        AS RefundRequestedDate,

    CAST(RF.CompletedAt AS DATE)
        AS RefundCompletedDate,

    YEAR(RF.RequestedAt)
        AS RefundYear,

    MONTH(RF.RequestedAt)
        AS RefundMonth,

    DAY(RF.RequestedAt)
        AS RefundDay,

    --------------------------------------------------
    -- REFUND DURATION METRICS
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        RF.RequestedAt,
        RF.ApprovedAt

    ) AS ApprovalDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        RF.ApprovedAt,
        RF.ProcessingAt

    ) AS ProcessingWaitDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        RF.ProcessingAt,
        COALESCE(RF.CompletedAt, RF.FailedAt)

    ) AS ExecutionDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        RF.RequestedAt,
        RF.CompletedAt

    ) AS CompletionDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        RF.RequestedAt,
        COALESCE
        (
            RF.CompletedAt,
            RF.FailedAt,
            RF.RejectedAt,
            RF.CancelledAt
        )

    ) AS ResolutionDurationSeconds,

    CASE

        WHEN RF.RefundStatus IN
        (
            'PENDING',
            'APPROVED',
            'PROCESSING'
        )

            THEN DATEDIFF_BIG
            (
                SECOND,
                RF.RequestedAt,
                SYSUTCDATETIME()
            )

        ELSE NULL

    END AS ActiveRefundAgeSeconds,

    CASE

        WHEN RF.RefundStatus = 'PENDING'

            THEN DATEDIFF_BIG
            (
                SECOND,
                RF.RequestedAt,
                SYSUTCDATETIME()
            )

        WHEN RF.RefundStatus = 'APPROVED'

            THEN DATEDIFF_BIG
            (
                SECOND,
                RF.ApprovedAt,
                SYSUTCDATETIME()
            )

        WHEN RF.RefundStatus = 'PROCESSING'

            THEN DATEDIFF_BIG
            (
                SECOND,
                RF.ProcessingAt,
                SYSUTCDATETIME()
            )

        ELSE NULL

    END AS CurrentStageAgeSeconds

--------------------------------------------------
-- 03. TABLE RELATIONSHIPS
--------------------------------------------------

FROM dbo.Refunds AS RF

INNER JOIN dbo.vw_PaymentOverview AS P
    ON RF.PaymentId = P.PaymentId

INNER JOIN dbo.PaymentTransactions AS OT
    ON RF.OriginalTransactionId = OT.PaymentTransactionId
    AND RF.PaymentId = OT.PaymentId

LEFT JOIN dbo.PaymentTransactions AS RT
    ON RF.RefundTransactionId = RT.PaymentTransactionId
    AND RF.PaymentId = RT.PaymentId

LEFT JOIN OriginalRefundMetrics AS ORM
    ON RF.PaymentId = ORM.PaymentId
    AND RF.OriginalTransactionId = ORM.OriginalTransactionId

LEFT JOIN dbo.Users AS RU
    ON RF.RequestedByUserId = RU.UserId

LEFT JOIN dbo.Users AS AU
    ON RF.ApprovedByUserId = AU.UserId

LEFT JOIN dbo.Users AS PU
    ON RF.ProcessedByUserId = PU.UserId

LEFT JOIN dbo.Users AS RJU
    ON RF.RejectedByUserId = RJU.UserId

LEFT JOIN dbo.Users AS CU
    ON RF.CancelledByUserId = CU.UserId;

GO