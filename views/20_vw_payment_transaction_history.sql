USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- PAYMENT TRANSACTION HISTORY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_PaymentTransactionHistory
AS

SELECT

    --------------------------------------------------
    -- 01. TRANSACTION INFORMATION
    --------------------------------------------------

    PT.PaymentTransactionId,

    PT.TransactionNumber,

    PT.TransactionType,

    PT.TransactionStatus,

    PT.CurrencyCode,

    PT.Amount AS TransactionAmount,

    --------------------------------------------------
    -- 02. TRANSACTION CATEGORY
    --------------------------------------------------

    CASE

        WHEN PT.TransactionType = 'AUTHORIZATION'
            THEN 'AUTHORIZATION'

        WHEN PT.TransactionType IN ('CAPTURE', 'SALE')
            THEN 'COLLECTION'

        WHEN PT.TransactionType = 'VOID'
            THEN 'AUTHORIZATION_REVERSAL'

        WHEN PT.TransactionType = 'REFUND'
            THEN 'REFUND'

        ELSE 'UNKNOWN'

    END AS TransactionCategory,

    --------------------------------------------------
    -- 03. TRANSACTION DIRECTION
    --------------------------------------------------

    CASE

        WHEN PT.TransactionStatus <> 'SUCCESS'
            THEN 'NO_MOVEMENT'

        WHEN PT.TransactionType IN ('CAPTURE', 'SALE')
            THEN 'INFLOW'

        WHEN PT.TransactionType = 'REFUND'
            THEN 'OUTFLOW'

        ELSE 'NO_MOVEMENT'

    END AS TransactionDirection,

    --------------------------------------------------
    -- 04. PAYMENT INFORMATION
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
    -- 05. ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,

    O.OrderNumber,

    O.OrderStatus AS CurrentOrderStatus,

    O.CurrencyCode AS OrderCurrencyCode,

    O.TotalAmount AS CurrentOrderTotalAmount,

    O.OrderDate,

    --------------------------------------------------
    -- 06. CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    C.UserId AS CustomerUserId,

    CU.Email AS CustomerEmail,

    --------------------------------------------------
    -- 07. PAYMENT METHOD INFORMATION
    --------------------------------------------------

    PM.PaymentMethodId,

    PM.PaymentMethodCode,

    PM.PaymentMethodName,

    PM.IsOnlinePayment,

    PM.RequiresManualConfirmation,

    PM.IsActive AS IsPaymentMethodActive,

    --------------------------------------------------
    -- 08. PARENT TRANSACTION INFORMATION
    --------------------------------------------------

    PT.ParentTransactionId,

    ParentPT.TransactionNumber
        AS ParentTransactionNumber,

    ParentPT.TransactionType
        AS ParentTransactionType,

    ParentPT.TransactionStatus
        AS ParentTransactionStatus,

    ParentPT.Amount
        AS ParentTransactionAmount,

    ParentPT.CurrencyCode
        AS ParentTransactionCurrencyCode,

    ParentPT.ProviderTransactionId
        AS ParentProviderTransactionId,

    ParentPT.ProcessedAt
        AS ParentTransactionProcessedAt,

    --------------------------------------------------
    -- 09. REFUND INFORMATION
    --------------------------------------------------

    RF.RefundId,

    RF.RefundNumber,

    RF.RefundStatus AS CurrentRefundStatus,

    RF.RefundAmount,

    RF.RefundReasonCode,

    RF.RefundReason,

    RF.RequestedAt AS RefundRequestedAt,

    RF.CompletedAt AS RefundCompletedAt,

    RF.FailedAt AS RefundFailedAt,

    --------------------------------------------------
    -- 10. FINANCIAL IMPACT
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.TransactionType = 'AUTHORIZATION'

             AND PT.TransactionStatus = 'SUCCESS'

                THEN PT.Amount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS AuthorizedAmountImpact,

    CAST
    (
        CASE

            WHEN PT.TransactionType IN ('CAPTURE', 'SALE')

             AND PT.TransactionStatus = 'SUCCESS'

                THEN PT.Amount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS CapturedAmountImpact,

    CAST
    (
        CASE

            WHEN PT.TransactionType = 'REFUND'

             AND PT.TransactionStatus = 'SUCCESS'

                THEN PT.Amount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS RefundedAmountImpact,

    CAST
    (
        CASE

            WHEN PT.TransactionType = 'VOID'

             AND PT.TransactionStatus = 'SUCCESS'

                THEN PT.Amount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS VoidedAmountImpact,

    --------------------------------------------------
    -- 11. NET FINANCIAL IMPACT
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.TransactionStatus <> 'SUCCESS'
                THEN 0

            WHEN PT.TransactionType IN ('CAPTURE', 'SALE')
                THEN PT.Amount

            WHEN PT.TransactionType = 'REFUND'
                THEN -PT.Amount

            ELSE 0

        END

        AS DECIMAL(19,2)

    ) AS NetCashFlowImpact,

    --------------------------------------------------
    -- 12. PAYMENT STATUS TRANSITION
    --------------------------------------------------

    PT.PreviousPaymentStatus,

    PT.NewPaymentStatus,

    CAST
    (
        CASE

            WHEN PT.PreviousPaymentStatus IS NOT NULL

             AND PT.NewPaymentStatus IS NOT NULL

             AND PT.PreviousPaymentStatus <>
                 PT.NewPaymentStatus

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS HasPaymentStatusChanged,

    --------------------------------------------------
    -- 13. TRANSACTION STATUS INDICATORS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN PT.TransactionStatus = 'SUCCESS'
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsSuccessfulTransaction,

    CAST
    (
        CASE
            WHEN PT.TransactionStatus = 'FAILED'
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFailedTransaction,

    CAST
    (
        CASE
            WHEN PT.TransactionStatus = 'CANCELLED'
                THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsCancelledTransaction,

    CAST
    (
        CASE

            WHEN PT.TransactionStatus IN
            (
                'PENDING',
                'PROCESSING'
            )
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsActiveTransaction,

    CAST
    (
        CASE

            WHEN PT.TransactionStatus = 'SUCCESS'

             AND PT.TransactionType IN
             (
                 'CAPTURE',
                 'SALE',
                 'REFUND'
             )
                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS HasFinancialImpact,

    --------------------------------------------------
    -- 14. PROVIDER INFORMATION
    --------------------------------------------------

    PT.ProviderName,

    P.ProviderPaymentId,

    PT.ProviderTransactionId,

    RF.ProviderRefundId,

    PT.IdempotencyKey,

    PT.ResponseCode,

    PT.ResponseMessage,

    PT.FailureReason,

    PT.CancellationReason,

    PT.Notes,

    --------------------------------------------------
    -- 15. ACTOR INFORMATION
    --------------------------------------------------

    PT.ProcessedByUserId,

    AU.Email AS ProcessedByUserEmail,

    CASE

        WHEN PT.ProcessedByUserId IS NULL
            THEN 'NO_USER_RECORDED'

        ELSE 'USER'

    END AS ActorType,

    --------------------------------------------------
    -- 16. CURRENCY INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.CurrencyCode = P.CurrencyCode

             AND P.CurrencyCode = O.CurrencyCode

             AND
             (
                 PT.ParentTransactionId IS NULL

                 OR ParentPT.CurrencyCode =
                    PT.CurrencyCode
             )

             AND
             (
                 RF.RefundId IS NULL

                 OR RF.CurrencyCode =
                    PT.CurrencyCode
             )

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsCurrencyConsistent,

    --------------------------------------------------
    -- 17. PARENT TRANSACTION INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.TransactionType IN
            (
                'AUTHORIZATION',
                'SALE'
            )

             AND PT.ParentTransactionId IS NULL

                THEN 1


            WHEN PT.TransactionType IN
            (
                'CAPTURE',
                'VOID'
            )

             AND ParentPT.TransactionType = 'AUTHORIZATION'

             AND ParentPT.TransactionStatus = 'SUCCESS'

             AND ParentPT.PaymentId = PT.PaymentId

             AND ParentPT.Amount >= PT.Amount

                THEN 1


            WHEN PT.TransactionType = 'REFUND'

             AND ParentPT.TransactionType IN
             (
                 'CAPTURE',
                 'SALE'
             )

             AND ParentPT.TransactionStatus = 'SUCCESS'

             AND ParentPT.PaymentId = PT.PaymentId

             AND ParentPT.Amount >= PT.Amount

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsParentTransactionConsistent,

    --------------------------------------------------
    -- 18. REFUND RELATIONSHIP INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.TransactionType <> 'REFUND'

             AND RF.RefundId IS NULL

                THEN 1


            WHEN PT.TransactionType = 'REFUND'

             AND RF.RefundId IS NOT NULL

             AND RF.PaymentId = PT.PaymentId

             AND RF.OriginalTransactionId =
                 PT.ParentTransactionId

             AND RF.RefundAmount = PT.Amount

             AND RF.CurrencyCode = PT.CurrencyCode

             AND
             (
                 (
                     PT.TransactionStatus = 'SUCCESS'

                     AND RF.RefundStatus = 'COMPLETED'
                 )

                 OR

                 (
                     PT.TransactionStatus = 'FAILED'

                     AND RF.RefundStatus = 'FAILED'
                 )

                 OR

                 (
                     PT.TransactionStatus = 'PROCESSING'

                     AND RF.RefundStatus = 'PROCESSING'
                 )
             )

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsRefundRelationshipConsistent,

    --------------------------------------------------
    -- 19. PROCESSING INTEGRITY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN PT.TransactionStatus IN
            (
                'PENDING',
                'PROCESSING'
            )

             AND PT.ProcessedAt IS NULL

             AND PT.NewPaymentStatus IS NULL

                THEN 1


            WHEN PT.TransactionStatus IN
            (
                'SUCCESS',
                'FAILED',
                'CANCELLED'
            )

             AND PT.ProcessedAt IS NOT NULL

             AND PT.ProcessedAt >= PT.CreatedAt

             AND PT.PreviousPaymentStatus IS NOT NULL

             AND PT.NewPaymentStatus IS NOT NULL

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS IsProcessingStateConsistent,

    --------------------------------------------------
    -- 20. DATE INFORMATION
    --------------------------------------------------

    PT.CreatedAt,

    PT.ProcessedAt,

    PT.UpdatedAt,

    CAST(PT.CreatedAt AS DATE)
        AS TransactionDate,

    YEAR(PT.CreatedAt)
        AS TransactionYear,

    MONTH(PT.CreatedAt)
        AS TransactionMonth,

    DAY(PT.CreatedAt)
        AS TransactionDay,

    DATEPART(HOUR, PT.CreatedAt)
        AS TransactionHour,

    CAST(PT.ProcessedAt AS DATE)
        AS ProcessedDate,

    --------------------------------------------------
    -- 21. PROCESSING TIME METRICS
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        PT.CreatedAt,
        PT.ProcessedAt

    ) AS ProcessingDurationSeconds,

    CASE

        WHEN PT.TransactionStatus IN
        (
            'PENDING',
            'PROCESSING'
        )

            THEN DATEDIFF_BIG
            (
                SECOND,
                PT.CreatedAt,
                SYSUTCDATETIME()
            )

        ELSE NULL

    END AS ActiveTransactionAgeSeconds

--------------------------------------------------
-- 22. TABLE RELATIONSHIPS
--------------------------------------------------

FROM dbo.PaymentTransactions AS PT

INNER JOIN dbo.Payments AS P
    ON PT.PaymentId = P.PaymentId

INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId

INNER JOIN dbo.Customers AS C
    ON O.CustomerId = C.CustomerId

INNER JOIN dbo.Users AS CU
    ON C.UserId = CU.UserId

INNER JOIN dbo.PaymentMethods AS PM
    ON P.PaymentMethodId = PM.PaymentMethodId

LEFT JOIN dbo.PaymentTransactions AS ParentPT
    ON PT.ParentTransactionId =
       ParentPT.PaymentTransactionId

    AND PT.PaymentId = ParentPT.PaymentId

LEFT JOIN dbo.Refunds AS RF
    ON PT.PaymentTransactionId =
       RF.RefundTransactionId

LEFT JOIN dbo.Users AS AU
    ON PT.ProcessedByUserId = AU.UserId;

GO