USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT REPORTING
-- COMPANY PAYMENT SUMMARY VIEW
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_CompanyPaymentSummary
AS

--------------------------------------------------
-- 01. PAYMENT METHOD CONFIGURATION
--------------------------------------------------

WITH PaymentMethodConfiguration AS
(
    SELECT

        COUNT_BIG(*) AS TotalConfiguredPaymentMethods,

        COUNT_BIG
        (
            CASE WHEN IsActive = 1 THEN 1 END
        ) AS ActivePaymentMethodCount,

        COUNT_BIG
        (
            CASE WHEN IsActive = 0 THEN 1 END
        ) AS InactivePaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                 AND IsOnlinePayment = 1
                    THEN 1
            END
        ) AS ActiveOnlinePaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                 AND RequiresManualConfirmation = 1
                    THEN 1
            END
        ) AS ActiveManualPaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                 AND SupportsRefund = 1
                    THEN 1
            END
        ) AS ActiveRefundSupportedMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActive = 1
                 AND SupportsPartialRefund = 1
                    THEN 1
            END
        ) AS ActivePartialRefundSupportedMethodCount

    FROM dbo.PaymentMethods
),

--------------------------------------------------
-- 02. ORDER PAYMENT METRICS
--------------------------------------------------

OrderPaymentMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG
        (
            CASE WHEN HasPayment = 1 THEN 1 END
        ) AS OrdersWithPaymentCount,

        COUNT_BIG
        (
            CASE WHEN HasPayment = 0 THEN 1 END
        ) AS OrdersWithoutPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'FULLY_PAID'
                    THEN 1
            END
        ) AS FullyPaidOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'PARTIALLY_PAID'
                    THEN 1
            END
        ) AS PartiallyPaidOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'AUTHORIZED'
                    THEN 1
            END
        ) AS AuthorizedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'PAYMENT_PENDING'
                    THEN 1
            END
        ) AS PaymentPendingOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'PAYMENT_FAILED'
                    THEN 1
            END
        ) AS PaymentFailedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'PAYMENT_CANCELLED'
                    THEN 1
            END
        ) AS PaymentCancelledOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'PARTIALLY_REFUNDED'
                    THEN 1
            END
        ) AS PartiallyRefundedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderPaymentStatus = 'FULLY_REFUNDED'
                    THEN 1
            END
        ) AS FullyRefundedOrderCount,

        COUNT_BIG
        (
            CASE WHEN HasSplitPayment = 1 THEN 1 END
        ) AS SplitPaymentOrderCount,

        COUNT_BIG
        (
            CASE WHEN HasMultiplePaymentMethods = 1 THEN 1 END
        ) AS MultiplePaymentMethodOrderCount,

        COUNT_BIG
        (
            CASE WHEN HasPaymentRetryCandidate = 1 THEN 1 END
        ) AS PaymentRetryCandidateOrderCount,

        COUNT_BIG
        (
            CASE WHEN HasActiveRefund = 1 THEN 1 END
        ) AS OrdersWithActiveRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderStatus NOT IN ('CANCELLED', 'RETURNED')
                    THEN 1
            END
        ) AS NonCancelledNonReturnedOrderCount,

        COUNT_BIG
        (
            CASE
                WHEN OrderStatus NOT IN ('CANCELLED', 'RETURNED')
                 AND IsFullyCollected = 1
                    THEN 1
            END
        ) AS FullyCollectedNonClosedOrderCount

    FROM dbo.vw_OrderPaymentSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 03. CUSTOMER PAYMENT METRICS
--------------------------------------------------

CustomerPaymentMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT(DISTINCT CustomerId)
            AS CustomersWithPaymentCount,

        COUNT
        (
            DISTINCT CASE
                WHEN CapturedAmount > 0
                    THEN CustomerId
            END
        ) AS CustomersWithSuccessfulPaymentCount,

        COUNT
        (
            DISTINCT CASE
                WHEN PaymentStatus = 'FAILED'
                    THEN CustomerId
            END
        ) AS CustomersWithFailedPaymentCount,

        COUNT
        (
            DISTINCT CASE
                WHEN RefundedAmount > 0
                    THEN CustomerId
            END
        ) AS CustomersWithCompletedRefundCount,

        COUNT
        (
            DISTINCT CASE
                WHEN HasActiveRefund = 1
                    THEN CustomerId
            END
        ) AS CustomersWithActiveRefundCount,

        COUNT
        (
            DISTINCT CASE
                WHEN IsActivePayment = 1
                    THEN CustomerId
            END
        ) AS CustomersWithActivePaymentCount

    FROM dbo.vw_PaymentOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 04. PAYMENT METHOD USAGE
--------------------------------------------------

PaymentMethodMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG
        (
            CASE
                WHEN TotalPaymentCount > 0
                    THEN 1
            END
        ) AS UsedPaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN TotalCapturedAmount > 0
                    THEN 1
            END
        ) AS SuccessfulPaymentMethodCount,

        COUNT_BIG
        (
            CASE
                WHEN FailedPaymentCount > 0
                    THEN 1
            END
        ) AS PaymentMethodsWithFailureCount,

        COUNT_BIG
        (
            CASE
                WHEN IsPaymentMethodActive = 0
                 AND TotalPaymentCount > 0
                    THEN 1
            END
        ) AS InactiveMethodsWithHistoryCount,

        SUM
        (
            CASE
                WHEN IsOnlinePayment = 1
                    THEN TotalPaymentCount
                ELSE 0
            END
        ) AS OnlinePaymentCount,

        SUM
        (
            CASE
                WHEN IsOnlinePayment = 0
                    THEN TotalPaymentCount
                ELSE 0
            END
        ) AS OfflinePaymentCount,

        SUM
        (
            CASE
                WHEN IsOnlinePayment = 1
                    THEN TotalCapturedAmount
                ELSE 0
            END
        ) AS OnlineCapturedAmount,

        SUM
        (
            CASE
                WHEN IsOnlinePayment = 0
                    THEN TotalCapturedAmount
                ELSE 0
            END
        ) AS OfflineCapturedAmount,

        SUM
        (
            CASE
                WHEN RequiresManualConfirmation = 1
                    THEN TotalPaymentCount
                ELSE 0
            END
        ) AS ManualConfirmationPaymentCount

    FROM dbo.vw_PaymentMethodSummary

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 05. TOP PAYMENT METHOD RANKINGS
--------------------------------------------------

RankedPaymentMethods AS
(
    SELECT

        CurrencyCode,

        PaymentMethodId,

        PaymentMethodCode,

        PaymentMethodName,

        TotalPaymentCount,

        TotalCapturedAmount,

        TotalNetPaidAmount,

        PaymentUsagePercentage,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                TotalPaymentCount DESC,
                PaymentMethodId
        ) AS UsagePosition,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                TotalCapturedAmount DESC,
                PaymentMethodId
        ) AS CapturePosition,

        ROW_NUMBER() OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY
                TotalNetPaidAmount DESC,
                PaymentMethodId
        ) AS NetPaymentPosition

    FROM dbo.vw_PaymentMethodSummary

    WHERE TotalPaymentCount > 0
),

--------------------------------------------------
-- 06. REFUND OPERATIONAL METRICS
--------------------------------------------------

RefundOperationalMetrics AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG
        (
            CASE WHEN RefundStatus = 'PENDING' THEN 1 END
        ) AS PendingRefundCount,

        COUNT_BIG
        (
            CASE WHEN RefundStatus = 'APPROVED' THEN 1 END
        ) AS ApprovedRefundCount,

        COUNT_BIG
        (
            CASE WHEN RefundStatus = 'PROCESSING' THEN 1 END
        ) AS ProcessingRefundCount,

        COUNT_BIG
        (
            CASE WHEN RefundStatus = 'REJECTED' THEN 1 END
        ) AS RejectedRefundCount,

        COUNT_BIG
        (
            CASE WHEN RefundStatus = 'CANCELLED' THEN 1 END
        ) AS CancelledRefundCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                 AND ActiveRefundAgeSeconds >= 86400
                    THEN 1
            END
        ) AS ActiveRefundsOlderThan24Hours,

        COUNT_BIG
        (
            CASE
                WHEN IsActiveRefund = 1
                 AND ActiveRefundAgeSeconds >= 604800
                    THEN 1
            END
        ) AS ActiveRefundsOlderThan7Days,

        AVG
        (
            CAST
            (
                ApprovalDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageRefundApprovalDurationSeconds,

        AVG
        (
            CAST
            (
                CompletionDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageRefundCompletionDurationSeconds,

        AVG
        (
            CAST
            (
                ResolutionDurationSeconds
                AS DECIMAL(19,2)
            )
        ) AS AverageRefundResolutionDurationSeconds,

        MAX(ActiveRefundAgeSeconds)
            AS OldestActiveRefundAgeSeconds

    FROM dbo.vw_RefundOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 07. PAYMENT OPERATIONAL METRICS
--------------------------------------------------

PaymentOperationalMetrics AS
(
    SELECT

        CurrencyCode,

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
        ) AS FullyRefundedPaymentCount,

        COUNT_BIG
        (
            CASE
                WHEN IsActivePayment = 1

                 AND DATEDIFF_BIG
                 (
                     SECOND,
                     CreatedAt,
                     SYSUTCDATETIME()
                 ) >= 86400

                    THEN 1
            END
        ) AS ActivePaymentsOlderThan24Hours,

        COUNT_BIG
        (
            CASE
                WHEN PaymentStatus = 'PARTIALLY_CAPTURED'
                 AND PaymentMethodCode = 'CREDIT_CARD'
                 AND RemainingCaptureAmount > 0
                 AND RemainingAuthorizedCaptureAmount = 0
                    THEN 1
            END
        ) AS ExhaustedAuthorizationPaymentCount,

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

        MAX(CreatedAt)
            AS LastPaymentCreatedAt

    FROM dbo.vw_PaymentOverview

    GROUP BY CurrencyCode
),

--------------------------------------------------
-- 08. COMPANY PAYMENT DATA
--------------------------------------------------

CompanyData AS
(
    SELECT

        FS.*,

        --------------------------------------------------
        -- PAYMENT METHOD CONFIGURATION
        --------------------------------------------------

        MC.TotalConfiguredPaymentMethods,
        MC.ActivePaymentMethodCount,
        MC.InactivePaymentMethodCount,
        MC.ActiveOnlinePaymentMethodCount,
        MC.ActiveManualPaymentMethodCount,
        MC.ActiveRefundSupportedMethodCount,
        MC.ActivePartialRefundSupportedMethodCount,

        --------------------------------------------------
        -- ORDER PAYMENT METRICS
        --------------------------------------------------

        ISNULL(OM.OrdersWithPaymentCount, 0)
            AS OrdersWithPaymentCount,

        ISNULL(OM.OrdersWithoutPaymentCount, 0)
            AS OrdersWithoutPaymentCount,

        ISNULL(OM.FullyPaidOrderCount, 0)
            AS FullyPaidOrderCount,

        ISNULL(OM.PartiallyPaidOrderCount, 0)
            AS PartiallyPaidOrderCount,

        ISNULL(OM.AuthorizedOrderCount, 0)
            AS AuthorizedOrderCount,

        ISNULL(OM.PaymentPendingOrderCount, 0)
            AS PaymentPendingOrderCount,

        ISNULL(OM.PaymentFailedOrderCount, 0)
            AS PaymentFailedOrderCount,

        ISNULL(OM.PaymentCancelledOrderCount, 0)
            AS PaymentCancelledOrderCount,

        ISNULL(OM.PartiallyRefundedOrderCount, 0)
            AS PartiallyRefundedOrderCount,

        ISNULL(OM.FullyRefundedOrderCount, 0)
            AS FullyRefundedOrderCount,

        ISNULL(OM.SplitPaymentOrderCount, 0)
            AS SplitPaymentOrderCount,

        ISNULL(OM.MultiplePaymentMethodOrderCount, 0)
            AS MultiplePaymentMethodOrderCount,

        ISNULL(OM.PaymentRetryCandidateOrderCount, 0)
            AS PaymentRetryCandidateOrderCount,

        ISNULL(OM.OrdersWithActiveRefundCount, 0)
            AS OrdersWithActiveRefundCount,

        ISNULL(OM.NonCancelledNonReturnedOrderCount, 0)
            AS NonCancelledNonReturnedOrderCount,

        ISNULL(OM.FullyCollectedNonClosedOrderCount, 0)
            AS FullyCollectedNonClosedOrderCount,

        --------------------------------------------------
        -- CUSTOMER METRICS
        --------------------------------------------------

        ISNULL(CM.CustomersWithPaymentCount, 0)
            AS CustomersWithPaymentCount,

        ISNULL(CM.CustomersWithSuccessfulPaymentCount, 0)
            AS CustomersWithSuccessfulPaymentCount,

        ISNULL(CM.CustomersWithFailedPaymentCount, 0)
            AS CustomersWithFailedPaymentCount,

        ISNULL(CM.CustomersWithCompletedRefundCount, 0)
            AS CustomersWithCompletedRefundCount,

        ISNULL(CM.CustomersWithActiveRefundCount, 0)
            AS CustomersWithActiveRefundCount,

        ISNULL(CM.CustomersWithActivePaymentCount, 0)
            AS CustomersWithActivePaymentCount,

        --------------------------------------------------
        -- PAYMENT METHOD USAGE
        --------------------------------------------------

        ISNULL(PM.UsedPaymentMethodCount, 0)
            AS UsedPaymentMethodCount,

        ISNULL(PM.SuccessfulPaymentMethodCount, 0)
            AS SuccessfulPaymentMethodCount,

        ISNULL(PM.PaymentMethodsWithFailureCount, 0)
            AS PaymentMethodsWithFailureCount,

        ISNULL(PM.InactiveMethodsWithHistoryCount, 0)
            AS InactiveMethodsWithHistoryCount,

        ISNULL(PM.OnlinePaymentCount, 0)
            AS OnlinePaymentCount,

        ISNULL(PM.OfflinePaymentCount, 0)
            AS OfflinePaymentCount,

        CAST
        (
            ISNULL(PM.OnlineCapturedAmount, 0)
            AS DECIMAL(28,2)
        ) AS OnlineCapturedAmount,

        CAST
        (
            ISNULL(PM.OfflineCapturedAmount, 0)
            AS DECIMAL(28,2)
        ) AS OfflineCapturedAmount,

        ISNULL(PM.ManualConfirmationPaymentCount, 0)
            AS ManualConfirmationPaymentCount,

        --------------------------------------------------
        -- TOP PAYMENT METHODS
        --------------------------------------------------

        UM.PaymentMethodCode
            AS MostUsedPaymentMethodCode,

        UM.PaymentMethodName
            AS MostUsedPaymentMethodName,

        UM.TotalPaymentCount
            AS MostUsedPaymentMethodCount,

        UM.PaymentUsagePercentage
            AS MostUsedPaymentMethodSharePercentage,

        CASE
            WHEN HM.TotalCapturedAmount > 0
                THEN HM.PaymentMethodName
        END AS HighestCapturePaymentMethodName,

        HM.TotalCapturedAmount
            AS HighestMethodCapturedAmount,

        CASE
            WHEN NM.TotalNetPaidAmount > 0
                THEN NM.PaymentMethodName
        END AS HighestNetPaymentMethodName,

        NM.TotalNetPaidAmount
            AS HighestMethodNetPaidAmount,

        --------------------------------------------------
        -- REFUND OPERATIONS
        --------------------------------------------------

        ISNULL(RM.PendingRefundCount, 0)
            AS PendingRefundCount,

        ISNULL(RM.ApprovedRefundCount, 0)
            AS ApprovedRefundCount,

        ISNULL(RM.ProcessingRefundCount, 0)
            AS ProcessingRefundCount,

        ISNULL(RM.RejectedRefundCount, 0)
            AS RejectedRefundCount,

        ISNULL(RM.CancelledRefundCount, 0)
            AS CancelledRefundCount,

        ISNULL(RM.ActiveRefundsOlderThan24Hours, 0)
            AS ActiveRefundsOlderThan24Hours,

        ISNULL(RM.ActiveRefundsOlderThan7Days, 0)
            AS ActiveRefundsOlderThan7Days,

        RM.AverageRefundApprovalDurationSeconds,

        RM.AverageRefundCompletionDurationSeconds,

        RM.AverageRefundResolutionDurationSeconds,

        RM.OldestActiveRefundAgeSeconds,

        --------------------------------------------------
        -- PAYMENT OPERATIONS
        --------------------------------------------------

        ISNULL(PO.PendingPaymentCount, 0)
            AS PendingPaymentCount,

        ISNULL(PO.AuthorizedPaymentCount, 0)
            AS AuthorizedPaymentCount,

        ISNULL(PO.PartiallyCapturedPaymentCount, 0)
            AS PartiallyCapturedPaymentCount,

        ISNULL(PO.CapturedPaymentCount, 0)
            AS CapturedPaymentCount,

        ISNULL(PO.PartiallyRefundedPaymentCount, 0)
            AS PartiallyRefundedPaymentCount,

        ISNULL(PO.FullyRefundedPaymentCount, 0)
            AS FullyRefundedPaymentCount,

        ISNULL(PO.ActivePaymentsOlderThan24Hours, 0)
            AS ActivePaymentsOlderThan24Hours,

        ISNULL(PO.ExhaustedAuthorizationPaymentCount, 0)
            AS ExhaustedAuthorizationPaymentCount,

        PO.AverageAuthorizationDurationSeconds,

        PO.AverageCaptureDurationSeconds,

        PO.LastPaymentCreatedAt

    FROM dbo.vw_PaymentFinancialSummary AS FS

    CROSS JOIN PaymentMethodConfiguration AS MC

    LEFT JOIN OrderPaymentMetrics AS OM
        ON FS.CurrencyCode = OM.CurrencyCode

    LEFT JOIN CustomerPaymentMetrics AS CM
        ON FS.CurrencyCode = CM.CurrencyCode

    LEFT JOIN PaymentMethodMetrics AS PM
        ON FS.CurrencyCode = PM.CurrencyCode

    LEFT JOIN RankedPaymentMethods AS UM
        ON FS.CurrencyCode = UM.CurrencyCode
        AND UM.UsagePosition = 1

    LEFT JOIN RankedPaymentMethods AS HM
        ON FS.CurrencyCode = HM.CurrencyCode
        AND HM.CapturePosition = 1

    LEFT JOIN RankedPaymentMethods AS NM
        ON FS.CurrencyCode = NM.CurrencyCode
        AND NM.NetPaymentPosition = 1

    LEFT JOIN RefundOperationalMetrics AS RM
        ON FS.CurrencyCode = RM.CurrencyCode

    LEFT JOIN PaymentOperationalMetrics AS PO
        ON FS.CurrencyCode = PO.CurrencyCode
),

--------------------------------------------------
-- 09. COMPANY PERFORMANCE AND INTEGRITY
--------------------------------------------------

CompanyPerformance AS
(
    SELECT

        CD.*,

        CAST
        (
            OrdersWithPaymentCount * 100.0
            / NULLIF(TotalOrderCount, 0)

            AS DECIMAL(10,2)

        ) AS OrderPaymentAdoptionPercentage,

        CAST
        (
            FullyCollectedNonClosedOrderCount * 100.0
            / NULLIF(NonCancelledNonReturnedOrderCount, 0)

            AS DECIMAL(10,2)

        ) AS NonClosedOrderCollectionRatePercentage,

        CAST
        (
            SplitPaymentOrderCount * 100.0
            / NULLIF(OrdersWithPaymentCount, 0)

            AS DECIMAL(10,2)

        ) AS SplitPaymentRatePercentage,

        CAST
        (
            OnlinePaymentCount * 100.0
            / NULLIF(TotalPaymentCount, 0)

            AS DECIMAL(10,2)

        ) AS OnlinePaymentUsagePercentage,

        CAST
        (
            OnlineCapturedAmount * 100.0
            / NULLIF(TotalCapturedAmount, 0)

            AS DECIMAL(10,2)

        ) AS OnlineCollectionSharePercentage,

        CAST
        (
            CustomersWithSuccessfulPaymentCount * 100.0
            / NULLIF(CustomersWithPaymentCount, 0)

            AS DECIMAL(10,2)

        ) AS CustomerPaymentSuccessPercentage,

        CAST
        (
            CompletedRefundCount * 100.0
            / NULLIF(TotalRefundCount, 0)

            AS DECIMAL(10,2)

        ) AS OverallRefundCompletionPercentage,

        CAST
        (
            ActiveRefundCount * 100.0
            / NULLIF(TotalRefundCount, 0)

            AS DECIMAL(10,2)

        ) AS ActiveRefundRatePercentage,

        CAST
        (
            CASE

                WHEN TotalPaymentCount =

                     PendingPaymentCount
                     + AuthorizedPaymentCount
                     + PartiallyCapturedPaymentCount
                     + CapturedPaymentCount
                     + FailedPaymentCount
                     + CancelledPaymentCount
                     + PartiallyRefundedPaymentCount
                     + FullyRefundedPaymentCount

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS IsPaymentDistributionConsistent,

        CAST
        (
            CASE

                WHEN TotalRefundCount =

                     PendingRefundCount
                     + ApprovedRefundCount
                     + ProcessingRefundCount
                     + CompletedRefundCount
                     + FailedRefundCount
                     + RejectedRefundCount
                     + CancelledRefundCount

                 AND ActiveRefundCount =

                     PendingRefundCount
                     + ApprovedRefundCount
                     + ProcessingRefundCount

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS IsRefundDistributionConsistent,

        CAST
        (
            CASE

                WHEN TotalPaymentCount =
                     OnlinePaymentCount + OfflinePaymentCount

                 AND TotalCapturedAmount =
                     OnlineCapturedAmount + OfflineCapturedAmount

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS IsPaymentMethodDistributionConsistent,

        CAST
        (
            CASE

                WHEN TotalOrderCount =
                     OrdersWithPaymentCount
                     + OrdersWithoutPaymentCount

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS IsOrderDistributionConsistent

    FROM CompanyData AS CD
)

--------------------------------------------------
-- 10. FINAL COMPANY PAYMENT SUMMARY
--------------------------------------------------

SELECT

    CP.*,

    --------------------------------------------------
    -- COMPANY INTEGRITY INDICATOR
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN IsTransactionLedgerReconciled = 1

             AND IsRefundLedgerReconciled = 1

             AND IsOrderPaymentReconciled = 1

             AND IsNetCashFlowConsistent = 1

             AND IsPaymentDistributionConsistent = 1

             AND IsRefundDistributionConsistent = 1

             AND IsPaymentMethodDistributionConsistent = 1

             AND IsOrderDistributionConsistent = 1

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsCompanyPaymentSystemConsistent,

    --------------------------------------------------
    -- OPERATIONAL REVIEW INDICATOR
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN OrdersRequiringRefundReview > 0

              OR OrdersRequiringCancellationReview > 0

              OR ActivePaymentsOlderThan24Hours > 0

              OR ActiveRefundsOlderThan24Hours > 0

              OR ExhaustedAuthorizationPaymentCount > 0

              OR TotalOverpaymentAmount > 0

              OR TotalExcessPaymentCommitmentAmount > 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS RequiresOperationalReview,

    --------------------------------------------------
    -- COMPANY PAYMENT HEALTH
    --------------------------------------------------

    CASE

        WHEN FinancialHealthStatus = 'INCONSISTENT'

          OR IsTransactionLedgerReconciled = 0

          OR IsRefundLedgerReconciled = 0

          OR IsOrderPaymentReconciled = 0

          OR IsNetCashFlowConsistent = 0

          OR IsPaymentDistributionConsistent = 0

          OR IsRefundDistributionConsistent = 0

          OR IsPaymentMethodDistributionConsistent = 0

          OR IsOrderDistributionConsistent = 0

            THEN 'CRITICAL_INCONSISTENCY'

        WHEN TotalOverpaymentAmount > 0

          OR TotalExcessPaymentCommitmentAmount > 0

            THEN 'FINANCIAL_REVIEW_REQUIRED'

        WHEN OrdersRequiringRefundReview > 0

          OR OrdersRequiringCancellationReview > 0

            THEN 'CLOSED_ORDER_REVIEW_REQUIRED'

        WHEN FinancialHealthStatus = 'NO_FINANCIAL_ACTIVITY'

            THEN 'NO_ACTIVITY'

        WHEN ActivePaymentMethodCount = 0

            THEN 'NO_ACTIVE_PAYMENT_METHOD'

        WHEN ExhaustedAuthorizationPaymentCount > 0

            THEN 'AUTHORIZATION_REVIEW_REQUIRED'

        WHEN ActiveRefundsOlderThan7Days > 0

            THEN 'LONG_PENDING_REFUND_REVIEW'

        WHEN ActivePaymentsOlderThan24Hours > 0

          OR ActiveRefundsOlderThan24Hours > 0

            THEN 'OPERATIONAL_REVIEW_REQUIRED'

        WHEN ActiveRefundCount > 0

            THEN 'HEALTHY_WITH_ACTIVE_REFUNDS'

        WHEN ActivePaymentCount > 0

          OR TotalOutstandingPaymentAmount > 0

            THEN 'HEALTHY_WITH_ACTIVE_PAYMENTS'

        ELSE 'HEALTHY'

    END AS CompanyPaymentHealthStatus,

    SYSUTCDATETIME() AS ReportGeneratedAt

FROM CompanyPerformance AS CP;

GO