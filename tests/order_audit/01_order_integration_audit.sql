USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- ORDER MANAGEMENT INTEGRATION AUDIT
--------------------------------------------------

DROP TABLE IF EXISTS #OrderAuditResults;

CREATE TABLE #OrderAuditResults
(
    AuditId INT IDENTITY(1,1) PRIMARY KEY,
    AuditCode VARCHAR(20) NOT NULL,
    AuditName NVARCHAR(200) NOT NULL,
    FailedRecords BIGINT NOT NULL
);


--------------------------------------------------
-- ORD-001
-- ORDER NUMBER UNIQUENESS
--------------------------------------------------

INSERT INTO #OrderAuditResults
(
    AuditCode,
    AuditName,
    FailedRecords
)
SELECT

    'ORD-001',
    N'Order Number Uniqueness',
    COUNT_BIG(*)

FROM
(
    SELECT OrderNumber

    FROM dbo.Orders

    GROUP BY OrderNumber

    HAVING COUNT_BIG(*) > 1

) AS Duplicates;


--------------------------------------------------
-- ORD-002
-- ORDER ITEM EXISTENCE
-- Pending orders may be empty
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-002',
    N'Order Item Existence',
    COUNT_BIG(*)

FROM dbo.Orders AS O

WHERE O.OrderStatus NOT IN ('PENDING', 'CANCELLED')

  AND NOT EXISTS
  (
      SELECT 1

      FROM dbo.OrderItems AS OI

      WHERE OI.OrderId = O.OrderId
  );


--------------------------------------------------
-- ORD-003
-- ORDER FINANCIAL INTEGRITY
--------------------------------------------------

;WITH ItemFinancials AS
(
    SELECT

        OrderId,

        SUM(LineSubtotal) AS Subtotal,

        SUM(DiscountAmount) AS DiscountAmount,

        SUM(TaxAmount) AS TaxAmount

    FROM dbo.OrderItems

    GROUP BY OrderId
)

INSERT INTO #OrderAuditResults
SELECT

    'ORD-003',
    N'Order Financial Integrity',
    COUNT_BIG(*)

FROM dbo.Orders AS O

LEFT JOIN ItemFinancials AS F
    ON O.OrderId = F.OrderId

WHERE O.Subtotal <> COALESCE(F.Subtotal, 0)

   OR O.DiscountAmount <>
      COALESCE(F.DiscountAmount, 0)

   OR O.TaxAmount <> COALESCE(F.TaxAmount, 0)

   OR O.TotalAmount <>
      (
          O.Subtotal
          - O.DiscountAmount
          + O.TaxAmount
          + O.ShippingAmount
      );


--------------------------------------------------
-- ORD-004
-- REQUIRED ORDER ADDRESSES
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-004',
    N'Required Order Addresses',
    COUNT_BIG(*)

FROM dbo.Orders AS O

WHERE O.ConfirmedAt IS NOT NULL

  AND
  (
      NOT EXISTS
      (
          SELECT 1

          FROM dbo.OrderAddresses AS OA

          WHERE OA.OrderId = O.OrderId

            AND OA.AddressType = 'SHIPPING'
      )

      OR NOT EXISTS
      (
          SELECT 1

          FROM dbo.OrderAddresses AS OA

          WHERE OA.OrderId = O.OrderId

            AND OA.AddressType = 'BILLING'
      )
  );


--------------------------------------------------
-- ORD-005
-- CURRENT ORDER STATUS HISTORY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-005',
    N'Current Order Status History',
    COUNT_BIG(*)

FROM dbo.Orders AS O

OUTER APPLY
(
    SELECT TOP (1)

        H.NewStatus

    FROM dbo.OrderStatusHistory AS H

    WHERE H.OrderId = O.OrderId

    ORDER BY

        H.CreatedAt DESC,

        H.OrderStatusHistoryId DESC

) AS LatestHistory

WHERE LatestHistory.NewStatus IS NULL

   OR LatestHistory.NewStatus <> O.OrderStatus;


--------------------------------------------------
-- ORD-006
-- STATUS TRANSITION INTEGRITY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-006',
    N'Status Transition Integrity',
    COUNT_BIG(*)

FROM dbo.vw_OrderStatusHistory

WHERE IsStatusChainConsistent = 0

   OR IsValidTransition = 0

   OR IsActorConsistent = 0

   OR IsReasonConsistent = 0;


--------------------------------------------------
-- ORD-007
-- ORDER TIMESTAMP INTEGRITY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-007',
    N'Order Timestamp Integrity',
    COUNT_BIG(*)

FROM dbo.Orders

WHERE ConfirmedAt < OrderDate

   OR ProcessingAt < ConfirmedAt

   OR ShippedAt < ProcessingAt

   OR DeliveredAt < ShippedAt

   OR CompletedAt < DeliveredAt

   OR CancelledAt < OrderDate

   OR CancelledAt < ConfirmedAt

   OR CancelledAt < ProcessingAt

   OR ReturnedAt < DeliveredAt

   OR ReturnedAt < CompletedAt;


--------------------------------------------------
-- ORD-008
-- ORDER ITEM QUANTITY INTEGRITY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-008',
    N'Order Item Quantity Integrity',
    COUNT_BIG(*)

FROM dbo.OrderItems

WHERE Quantity <= 0

   OR ReservedQuantity < 0

   OR ShippedQuantity < 0

   OR ReturnedQuantity < 0

   OR ReservedQuantity > Quantity

   OR ShippedQuantity > Quantity

   OR ReturnedQuantity > ShippedQuantity

   OR CAST(ReservedQuantity AS BIGINT)
      + ShippedQuantity > Quantity;


--------------------------------------------------
-- ORD-009
-- STATUS AND QUANTITY CONSISTENCY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-009',
    N'Status and Quantity Consistency',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O
    ON OI.OrderId = O.OrderId

WHERE

    (
        O.OrderStatus IN ('PENDING', 'CANCELLED')

        AND
        (
            OI.ReservedQuantity <> 0

            OR OI.ShippedQuantity <> 0

            OR OI.ReturnedQuantity <> 0
        )
    )

    OR

    (
        O.OrderStatus IN ('CONFIRMED', 'PROCESSING')

        AND
        (
            OI.ReservedQuantity <> OI.Quantity

            OR OI.ShippedQuantity <> 0

            OR OI.ReturnedQuantity <> 0
        )
    )

    OR

    (
        O.OrderStatus IN
        (
            'SHIPPED',
            'DELIVERED',
            'COMPLETED'
        )

        AND
        (
            OI.ReservedQuantity <> 0

            OR OI.ShippedQuantity <> OI.Quantity

            OR OI.ReturnedQuantity <> 0
        )
    )

    OR

    (
        O.OrderStatus = 'RETURNED'

        AND
        (
            OI.ReservedQuantity <> 0

            OR OI.ShippedQuantity <> OI.Quantity

            OR OI.ReturnedQuantity <>
               OI.ShippedQuantity
        )
    );


--------------------------------------------------
-- ORD-010
-- INVENTORY RESERVATION RECONCILIATION
-- Includes reservations from all movement sources
--------------------------------------------------

;WITH ReservationLedger AS
(
    SELECT

        InventoryId,

        SUM
        (
            CAST(NewReserved AS BIGINT)
            - PreviousReserved

        ) AS LedgerReservedQuantity

    FROM dbo.InventoryMovements

    GROUP BY InventoryId
)

INSERT INTO #OrderAuditResults
SELECT

    'ORD-010',
    N'Inventory Reservation Reconciliation',
    COUNT_BIG(*)

FROM dbo.Inventory AS I

LEFT JOIN ReservationLedger AS RL
    ON I.InventoryId = RL.InventoryId

WHERE I.ReservedQuantity <>
      COALESCE(RL.LedgerReservedQuantity, 0)

   OR I.ReservedQuantity > I.StockQuantity

   OR I.AvailableQuantity <>
      I.StockQuantity - I.ReservedQuantity;


--------------------------------------------------
-- ORD-011
-- ORDER INVENTORY MOVEMENT RECONCILIATION
--------------------------------------------------

;WITH ExpectedMovements AS
(
    SELECT

        OI.OrderId,

        I.InventoryId,

        SUM(CAST(OI.ReservedQuantity AS BIGINT))
            AS ExpectedReservedQuantity,

        SUM(CAST(OI.ShippedQuantity AS BIGINT))
            AS ExpectedSaleQuantity,

        SUM(CAST(OI.ReturnedQuantity AS BIGINT))
            AS ExpectedReturnQuantity

    FROM dbo.OrderItems AS OI

    INNER JOIN dbo.Inventory AS I

        ON OI.ProductId = I.ProductId

       AND OI.WarehouseId = I.WarehouseId

    GROUP BY

        OI.OrderId,

        I.InventoryId
),

ActualMovements AS
(
    SELECT

        ReferenceId AS OrderId,

        InventoryId,

        SUM
        (
            CAST(NewReserved AS BIGINT)
            - PreviousReserved

        ) AS ActualReservedQuantity,

        SUM
        (
            CASE

                WHEN MovementType = 'SALE'
                    THEN CAST(Quantity AS BIGINT)

                ELSE 0

            END

        ) AS ActualSaleQuantity,

        SUM
        (
            CASE

                WHEN MovementType = 'RETURN'
                    THEN CAST(Quantity AS BIGINT)

                ELSE 0

            END

        ) AS ActualReturnQuantity,

        SUM
        (
            CASE

                WHEN MovementType NOT IN
                (
                    'RESERVATION',
                    'RELEASE',
                    'SALE',
                    'RETURN'
                )
                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS UnexpectedMovements

    FROM dbo.InventoryMovements

    WHERE ReferenceType = 'ORDER'

    GROUP BY

        ReferenceId,

        InventoryId
)

INSERT INTO #OrderAuditResults
SELECT

    'ORD-011',
    N'Order Inventory Movement Reconciliation',
    COUNT_BIG(*)

FROM ExpectedMovements AS E

FULL OUTER JOIN ActualMovements AS A

    ON E.OrderId = A.OrderId

   AND E.InventoryId = A.InventoryId

WHERE E.OrderId IS NULL

   OR COALESCE(E.ExpectedReservedQuantity, 0) <>
      COALESCE(A.ActualReservedQuantity, 0)

   OR COALESCE(E.ExpectedSaleQuantity, 0) <>
      COALESCE(A.ActualSaleQuantity, 0)

   OR COALESCE(E.ExpectedReturnQuantity, 0) <>
      COALESCE(A.ActualReturnQuantity, 0)

   OR COALESCE(A.UnexpectedMovements, 0) > 0;


--------------------------------------------------
-- ORD-012
-- CANCELLATION AND RETURN INTEGRITY
--------------------------------------------------

INSERT INTO #OrderAuditResults
SELECT

    'ORD-012',
    N'Cancellation and Return Integrity',
    COUNT_BIG(*)

FROM dbo.vw_OrderCancellationReturnSummary

WHERE IsInventoryConsistent = 0

   OR IsClosureHistoryConsistent = 0

   OR IsClosureReasonConsistent = 0

   OR NetPhysicalStockChange <> 0

   OR NetReservationChange <> 0;


--------------------------------------------------
-- ORD-013
-- SALES FINANCIAL REPORT RECONCILIATION
--------------------------------------------------

;WITH ExpectedSales AS
(
    SELECT

        O.CurrencyCode,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'
                    THEN OI.LineSubtotal
                         - OI.DiscountAmount

                ELSE 0

            END

        ) AS NetRevenue,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'
                    THEN OI.LineCost

                ELSE 0

            END

        ) AS ProductCost,

        SUM
        (
            CASE

                WHEN O.OrderStatus = 'COMPLETED'
                    THEN OI.LineGrossProfit

                ELSE 0

            END

        ) AS GrossProfit

    FROM dbo.Orders AS O

    LEFT JOIN dbo.OrderItems AS OI
        ON O.OrderId = OI.OrderId

    GROUP BY O.CurrencyCode
)

INSERT INTO #OrderAuditResults
SELECT

    'ORD-013',
    N'Sales Financial Report Reconciliation',
    COUNT_BIG(*)

FROM ExpectedSales AS E

FULL OUTER JOIN dbo.vw_OrderFinancialSummary AS F
    ON E.CurrencyCode = F.CurrencyCode

WHERE E.CurrencyCode IS NULL

   OR F.CurrencyCode IS NULL

   OR COALESCE(E.NetRevenue, 0) <>
      F.CompletedNetProductRevenue

   OR COALESCE(E.ProductCost, 0) <>
      F.CompletedProductCost

   OR COALESCE(E.GrossProfit, 0) <>
      F.CompletedGrossProfit;


--------------------------------------------------
-- ORD-014
-- COMPANY ORDER SUMMARY INTEGRITY
--------------------------------------------------

;WITH ExpectedSummary AS
(
    SELECT

        CurrencyCode,

        COUNT_BIG(*) AS TotalOrders,

        SUM
        (
            CASE

                WHEN OrderStatus = 'COMPLETED'
                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS CompletedOrders

    FROM dbo.Orders

    GROUP BY CurrencyCode
)

INSERT INTO #OrderAuditResults
SELECT

    'ORD-014',
    N'Company Order Summary Integrity',
    COUNT_BIG(*)

FROM ExpectedSummary AS E

FULL OUTER JOIN dbo.vw_CompanyOrderSummary AS S
    ON E.CurrencyCode = S.CurrencyCode

WHERE S.CurrencyCode IS NULL

   OR COALESCE(E.TotalOrders, 0) <> S.TotalOrders

   OR COALESCE(E.CompletedOrders, 0) <>
      S.CompletedOrders

   OR S.IsOrderDataConsistent = 0;


--------------------------------------------------
-- 15. DETAILED AUDIT RESULTS
--------------------------------------------------

SELECT

    AuditId,

    AuditCode,

    AuditName,

    FailedRecords,

    CASE

        WHEN FailedRecords = 0
            THEN 'PASS'

        ELSE 'FAIL'

    END AS AuditResult

FROM #OrderAuditResults

ORDER BY AuditId;


--------------------------------------------------
-- 16. FINAL AUDIT SUMMARY
--------------------------------------------------

SELECT

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE WHEN FailedRecords = 0
            THEN 1 ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE WHEN FailedRecords > 0
            THEN 1 ELSE 0
        END
    ) AS FailedChecks,

    SUM(FailedRecords)
        AS TotalDetectedIssues,

    CAST
    (
        SUM
        (
            CASE WHEN FailedRecords = 0
                THEN 1 ELSE 0
            END
        ) * 100.0

        / NULLIF(COUNT(*), 0)

        AS DECIMAL(5,2)

    ) AS SuccessPercentage,

    CASE

        WHEN COUNT(*) = 14

         AND SUM(FailedRecords) = 0

            THEN 'HEALTHY'

        ELSE 'REQUIRES_ATTENTION'

    END AS OrderManagementHealthStatus,

    SYSUTCDATETIME() AS AuditExecutedAt

FROM #OrderAuditResults;


--------------------------------------------------
-- 17. FINAL ORDER MANAGEMENT SNAPSHOT
--------------------------------------------------

SELECT

    CurrencyCode,

    TotalOrders,

    ActiveOrders,

    CompletedOrders,

    CancelledOrders,

    ReturnedOrders,

    TotalOrderItems,

    TotalOrderedQuantity,

    TotalReservedQuantity,

    TotalShippedQuantity,

    TotalReturnedQuantity,

    NetShippedQuantity,

    CompletedSalesQuantity,

    TotalStatusHistoryRecords,

    IsOrderDataConsistent

FROM dbo.vw_CompanyOrderSummary;


--------------------------------------------------
-- 18. CLEANUP
--------------------------------------------------

DROP TABLE IF EXISTS #OrderAuditResults;

GO