USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ADVANCED PAYMENT ANALYSIS
-- PAYMENT CASH FLOW ANALYSIS
--------------------------------------------------

--------------------------------------------------
-- 01. COMPANY CASH FLOW OVERVIEW
--------------------------------------------------

SELECT
    CurrencyCode,
    TotalOrderCount,
    TotalPaymentCount,
    TotalTransactionCount,
    SuccessfulTransactionCount,

    TotalAuthorizedAmount,
    LedgerVoidedAmount,

    TotalCapturedAmount AS GrossCashInflow,
    TotalRefundedAmount AS GrossCashOutflow,
    TotalNetPaidAmount AS NetCashFlow,

    LedgerNetCashFlowAmount,
    TotalActiveRefundAmount,
    ProjectedNetPaidAfterActiveRefunds,
    TotalOutstandingPaymentAmount,

    RefundAmountRatePercentage,
    NetCollectionRetentionPercentage,

    CashFlowReconciliationDifference,
    IsNetCashFlowConsistent,
    FinancialHealthStatus

FROM dbo.vw_PaymentFinancialSummary

WHERE TotalPaymentCount > 0
   OR TotalTransactionCount > 0

ORDER BY CurrencyCode;


--------------------------------------------------
-- 02. DAILY CASH FLOW ANALYSIS
--------------------------------------------------

;WITH DailyCashFlow AS
(
    SELECT
        CurrencyCode,

        CAST(ProcessedAt AS DATE)
            AS CashFlowDate,

        COUNT_BIG
        (
            CASE
                WHEN TransactionType IN ('CAPTURE', 'SALE')
                    THEN 1
            END
        ) AS CollectionTransactionCount,

        COUNT_BIG
        (
            CASE
                WHEN TransactionType = 'REFUND'
                    THEN 1
            END
        ) AS RefundTransactionCount,

        CAST
        (
            SUM(CapturedAmountImpact)
            AS DECIMAL(28,2)
        ) AS DailyCashInflow,

        CAST
        (
            SUM(RefundedAmountImpact)
            AS DECIMAL(28,2)
        ) AS DailyCashOutflow,

        CAST
        (
            SUM(NetCashFlowImpact)
            AS DECIMAL(28,2)
        ) AS DailyNetCashFlow

    FROM dbo.vw_PaymentTransactionHistory

    WHERE TransactionStatus = 'SUCCESS'

      AND TransactionType IN
      (
          'CAPTURE',
          'SALE',
          'REFUND'
      )

      AND ProcessedAt IS NOT NULL

    GROUP BY
        CurrencyCode,
        CAST(ProcessedAt AS DATE)
)

SELECT
    DC.*,

    CAST
    (
        SUM(DailyNetCashFlow) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY CashFlowDate

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW
        )

        AS DECIMAL(28,2)

    ) AS CumulativeNetCashFlow,

    CAST
    (
        DailyCashOutflow * 100.0
        / NULLIF(DailyCashInflow, 0)

        AS DECIMAL(19,2)

    ) AS DailyRefundToCollectionPercentage,

    CASE

        WHEN DailyNetCashFlow > 0
            THEN 'POSITIVE_CASH_FLOW'

        WHEN DailyNetCashFlow < 0
            THEN 'NEGATIVE_CASH_FLOW'

        ELSE 'NEUTRAL_CASH_FLOW'

    END AS DailyCashFlowStatus

FROM DailyCashFlow AS DC

ORDER BY
    CurrencyCode,
    CashFlowDate;


--------------------------------------------------
-- 03. MONTHLY CASH FLOW TREND ANALYSIS
--------------------------------------------------

;WITH MonthlyCashFlow AS
(
    SELECT
        CurrencyCode,

        DATEFROMPARTS
        (
            YEAR(ProcessedAt),
            MONTH(ProcessedAt),
            1

        ) AS CashFlowMonth,

        CAST
        (
            SUM(CapturedAmountImpact)
            AS DECIMAL(28,2)
        ) AS MonthlyCashInflow,

        CAST
        (
            SUM(RefundedAmountImpact)
            AS DECIMAL(28,2)
        ) AS MonthlyCashOutflow,

        CAST
        (
            SUM(NetCashFlowImpact)
            AS DECIMAL(28,2)
        ) AS MonthlyNetCashFlow

    FROM dbo.vw_PaymentTransactionHistory

    WHERE TransactionStatus = 'SUCCESS'

      AND TransactionType IN
      (
          'CAPTURE',
          'SALE',
          'REFUND'
      )

      AND ProcessedAt IS NOT NULL

    GROUP BY
        CurrencyCode,

        DATEFROMPARTS
        (
            YEAR(ProcessedAt),
            MONTH(ProcessedAt),
            1
        )
),

MonthlyComparison AS
(
    SELECT
        MC.*,

        LAG(CashFlowMonth) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY CashFlowMonth

        ) AS PreviousActivityMonth,

        LAG(MonthlyCashInflow) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY CashFlowMonth

        ) AS PreviousCashInflow,

        LAG(MonthlyNetCashFlow) OVER
        (
            PARTITION BY CurrencyCode
            ORDER BY CashFlowMonth

        ) AS PreviousNetCashFlow

    FROM MonthlyCashFlow AS MC
)

SELECT
    MC.*,

    CASE

        WHEN DATEDIFF
        (
            MONTH,
            PreviousActivityMonth,
            CashFlowMonth
        ) = 1

        THEN CAST
        (
            (MonthlyCashInflow - PreviousCashInflow)
            * 100.0
            / NULLIF(PreviousCashInflow, 0)

            AS DECIMAL(19,2)
        )

    END AS MonthlyCollectionGrowthPercentage,

    CASE

        WHEN DATEDIFF
        (
            MONTH,
            PreviousActivityMonth,
            CashFlowMonth
        ) = 1

        THEN CAST
        (
            MonthlyNetCashFlow - PreviousNetCashFlow

            AS DECIMAL(30,2)
        )

    END AS MonthlyNetCashFlowChange,

    CAST
    (
        SUM(MonthlyNetCashFlow) OVER
        (
            PARTITION BY CurrencyCode

            ORDER BY CashFlowMonth

            ROWS BETWEEN UNBOUNDED PRECEDING
                     AND CURRENT ROW
        )

        AS DECIMAL(28,2)

    ) AS CumulativeNetCashFlow,

    CASE

        WHEN PreviousActivityMonth IS NULL
            THEN 'FIRST_RECORDED_MONTH'

        WHEN DATEDIFF
        (
            MONTH,
            PreviousActivityMonth,
            CashFlowMonth
        ) <> 1
            THEN 'NON_CONSECUTIVE_MONTH'

        WHEN MonthlyNetCashFlow > PreviousNetCashFlow
            THEN 'IMPROVING'

        WHEN MonthlyNetCashFlow < PreviousNetCashFlow
            THEN 'DECLINING'

        ELSE 'STABLE'

    END AS CashFlowTrend

FROM MonthlyComparison AS MC

ORDER BY
    CurrencyCode,
    CashFlowMonth;


--------------------------------------------------
-- 04. CASH FLOW BY PAYMENT METHOD
--------------------------------------------------

;WITH MethodCashFlow AS
(
    SELECT
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName,

        CAST
        (
            SUM(CapturedAmountImpact)
            AS DECIMAL(28,2)
        ) AS GrossCashInflow,

        CAST
        (
            SUM(RefundedAmountImpact)
            AS DECIMAL(28,2)
        ) AS GrossCashOutflow,

        CAST
        (
            SUM(NetCashFlowImpact)
            AS DECIMAL(28,2)
        ) AS NetCashFlow

    FROM dbo.vw_PaymentTransactionHistory

    WHERE TransactionStatus = 'SUCCESS'

      AND TransactionType IN
      (
          'CAPTURE',
          'SALE',
          'REFUND'
      )

    GROUP BY
        CurrencyCode,
        PaymentMethodId,
        PaymentMethodCode,
        PaymentMethodName
)

SELECT
    MC.*,

    CAST
    (
        GrossCashOutflow * 100.0
        / NULLIF(GrossCashInflow, 0)

        AS DECIMAL(19,2)

    ) AS RefundToCollectionPercentage,

    CAST
    (
        NetCashFlow * 100.0
        / NULLIF(GrossCashInflow, 0)

        AS DECIMAL(19,2)

    ) AS NetCashRetentionPercentage,

    CAST
    (
        NetCashFlow * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(NetCashFlow) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(19,2)

    ) AS CompanyCashFlowContributionPercentage,

    DENSE_RANK() OVER
    (
        PARTITION BY CurrencyCode

        ORDER BY NetCashFlow DESC

    ) AS NetCashFlowRank

FROM MethodCashFlow AS MC

ORDER BY
    CurrencyCode,
    NetCashFlowRank,
    PaymentMethodId;


--------------------------------------------------
-- 05. POTENTIAL REFUND CASH OUTFLOW
--------------------------------------------------

;WITH RefundExposure AS
(
    SELECT
        CurrencyCode,
        RefundStatus,

        COUNT_BIG(*) AS ActiveRefundCount,

        CAST
        (
            SUM(ActiveRefundCommitmentAmount)
            AS DECIMAL(28,2)
        ) AS PotentialCashOutflow,

        MAX(ActiveRefundAgeSeconds)
            AS OldestRefundAgeSeconds

    FROM dbo.vw_RefundOverview

    WHERE IsActiveRefund = 1

    GROUP BY
        CurrencyCode,
        RefundStatus
)

SELECT
    RE.*,

    CAST
    (
        PotentialCashOutflow * 100.0

        / NULLIF
          (
              CAST
              (
                  SUM(PotentialCashOutflow) OVER
                  (
                      PARTITION BY CurrencyCode
                  )

                  AS DECIMAL(28,2)
              ),
              0
          )

        AS DECIMAL(10,2)

    ) AS RefundExposureSharePercentage,

    CASE RefundStatus

        WHEN 'PROCESSING'
            THEN 'EXECUTION_IN_PROGRESS'

        WHEN 'APPROVED'
            THEN 'APPROVED_PENDING_EXECUTION'

        WHEN 'PENDING'
            THEN 'AWAITING_APPROVAL'

        ELSE 'REVIEW_REQUIRED'

    END AS CashOutflowStage

FROM RefundExposure AS RE

ORDER BY
    CurrencyCode,

    CASE RefundStatus

        WHEN 'PROCESSING' THEN 1

        WHEN 'APPROVED' THEN 2

        WHEN 'PENDING' THEN 3

        ELSE 4

    END;


--------------------------------------------------
-- 06. CASH FLOW SCENARIO ANALYSIS
--------------------------------------------------

;WITH CashFlowScenarios AS
(
    SELECT
        CurrencyCode,

        CAST
        (
            TotalNetPaidAmount
            AS DECIMAL(28,2)
        ) AS CurrentNetCashFlow,

        CAST
        (
            TotalActiveRefundAmount
            AS DECIMAL(28,2)
        ) AS PotentialRefundOutflow,

        CAST
        (
            TotalOutstandingPaymentAmount
            AS DECIMAL(28,2)
        ) AS PotentialCollectionInflow,

        IsTransactionLedgerReconciled,
        IsRefundLedgerReconciled,
        IsOrderPaymentReconciled,
        IsNetCashFlowConsistent

    FROM dbo.vw_PaymentFinancialSummary

    WHERE TotalOrderCount > 0
       OR TotalPaymentCount > 0
)

SELECT
    CS.CurrencyCode,
    SC.ScenarioName,
    CS.CurrentNetCashFlow,
    SC.AssumedAdditionalInflow,
    SC.AssumedAdditionalOutflow,

    CAST
    (
        CS.CurrentNetCashFlow
        + SC.AssumedAdditionalInflow
        - SC.AssumedAdditionalOutflow

        AS DECIMAL(30,2)

    ) AS ScenarioNetCashFlow,

    CASE

        WHEN CS.IsTransactionLedgerReconciled = 0

          OR CS.IsRefundLedgerReconciled = 0

          OR CS.IsOrderPaymentReconciled = 0

          OR CS.IsNetCashFlowConsistent = 0

            THEN 'DATA_REVIEW_REQUIRED'

        ELSE 'RECONCILED_BASE_DATA'

    END AS ScenarioDataStatus

FROM CashFlowScenarios AS CS

CROSS APPLY
(
    VALUES

    (
        1,
        'CURRENT_POSITION',
        CAST(0 AS DECIMAL(28,2)),
        CAST(0 AS DECIMAL(28,2))
    ),

    (
        2,
        'ALL_ACTIVE_REFUNDS_COMPLETED',
        CAST(0 AS DECIMAL(28,2)),
        CS.PotentialRefundOutflow
    ),

    (
        3,
        'ALL_OUTSTANDING_PAYMENTS_COLLECTED',
        CS.PotentialCollectionInflow,
        CAST(0 AS DECIMAL(28,2))
    ),

    (
        4,
        'ALL_COLLECTIONS_AND_REFUNDS_COMPLETED',
        CS.PotentialCollectionInflow,
        CS.PotentialRefundOutflow
    )

) AS SC
(
    ScenarioOrder,
    ScenarioName,
    AssumedAdditionalInflow,
    AssumedAdditionalOutflow
)

ORDER BY
    CS.CurrencyCode,
    SC.ScenarioOrder;


--------------------------------------------------
-- 07. CASH FLOW RECONCILIATION
--------------------------------------------------

SELECT
    CurrencyCode,

    TotalCapturedAmount AS PaymentRecordedInflow,

    LedgerCapturedAmount AS TransactionRecordedInflow,

    CaptureReconciliationDifference,

    TotalRefundedAmount AS PaymentRecordedOutflow,

    LedgerRefundedAmount AS TransactionRecordedOutflow,

    TotalCompletedRefundAmount AS RefundRecordedOutflow,

    RefundReconciliationDifference,

    RefundRecordReconciliationDifference,

    TotalNetPaidAmount AS PaymentRecordedNetCashFlow,

    LedgerNetCashFlowAmount AS TransactionNetCashFlow,

    CashFlowReconciliationDifference,

    CASE

        WHEN IsTransactionLedgerReconciled = 1

         AND IsRefundLedgerReconciled = 1

         AND IsOrderPaymentReconciled = 1

         AND IsNetCashFlowConsistent = 1

            THEN 'RECONCILED'

        ELSE 'RECONCILIATION_REQUIRED'

    END AS CashFlowReconciliationStatus

FROM dbo.vw_PaymentFinancialSummary

ORDER BY CurrencyCode;

GO