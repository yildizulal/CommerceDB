USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- AUDIT: Shipping Integration Audit
-- MODULE: Shipping Management
--------------------------------------------------

DROP TABLE IF EXISTS #ShippingIntegrationAudit;
DROP TABLE IF EXISTS #OrderShipmentTotals;
DROP TABLE IF EXISTS #OrderItemShipmentTotals;
DROP TABLE IF EXISTS #OrderInventoryMovements;
DROP TABLE IF EXISTS #OrderPaymentTotals;

--------------------------------------------------
-- AUDIT RESULT TABLE
--------------------------------------------------

CREATE TABLE #ShippingIntegrationAudit
(
    CheckId INT PRIMARY KEY,
    CheckCategory VARCHAR(30) NOT NULL,
    CheckName NVARCHAR(200) NOT NULL,
    Severity VARCHAR(20) NOT NULL,
    FailedRecordCount BIGINT NOT NULL
);

--------------------------------------------------
-- ORDER SHIPMENT AGGREGATION
--------------------------------------------------

SELECT

    OrderId,

    COUNT_BIG(*) AS TotalShipments,

    SUM
    (
        CASE
            WHEN ShipmentStatus <> 'CANCELLED'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS NonCancelledShipments,

    SUM(CAST(IsActiveShipment AS BIGINT))
        AS ActiveShipments,

    SUM(CAST(IsCancelled AS BIGINT))
        AS CancelledShipments,

    SUM
    (
        CASE
            WHEN ShippedAt IS NOT NULL
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS DispatchedShipments,

    SUM
    (
        CASE
            WHEN ShipmentStatus = 'DELIVERED'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS DeliveredShipments,

    SUM
    (
        CASE
            WHEN ShipmentStatus = 'RETURNED'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS ReturnedShipments,

    SUM
    (
        CASE
            WHEN ShipmentStatus = 'RETURNING'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS ReturningShipments,

    SUM
    (
        CASE
            WHEN IsCancelled = 0
                THEN ShippingCharge
            ELSE 0
        END
    ) AS TotalShippingCharges,

    SUM
    (
        CASE
            WHEN IsCancelled = 0
                 AND IsCashOnDelivery = 1

                THEN CashOnDeliveryAmount

            ELSE 0
        END
    ) AS TotalCashOnDeliveryAmount

INTO #OrderShipmentTotals

FROM dbo.vw_ShipmentOverview

GROUP BY OrderId;

--------------------------------------------------
-- ORDER ITEM SHIPMENT AGGREGATION
--------------------------------------------------

SELECT

    SI.OrderItemId,

    SUM
    (
        CASE
            WHEN S.ShipmentStatus <> 'CANCELLED'
                THEN CAST(SI.Quantity AS BIGINT)
            ELSE 0
        END
    ) AS AllocatedQuantity,

    SUM(CAST(SI.ShippedQuantity AS BIGINT))
        AS ShippedQuantity,

    SUM(CAST(SI.DeliveredQuantity AS BIGINT))
        AS DeliveredQuantity,

    SUM(CAST(SI.ReturnedQuantity AS BIGINT))
        AS ReturnedQuantity,

    SUM
    (
        CASE
            WHEN S.ShipmentStatus IN
            (
                'PENDING',
                'PREPARING',
                'READY_TO_SHIP'
            )

                THEN CAST
                (
                    SI.Quantity - SI.ShippedQuantity
                    AS BIGINT
                )

            ELSE 0
        END
    ) AS AwaitingDispatchQuantity

INTO #OrderItemShipmentTotals

FROM dbo.ShipmentItems AS SI

INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId

GROUP BY SI.OrderItemId;

--------------------------------------------------
-- ORDER INVENTORY MOVEMENT AGGREGATION
--------------------------------------------------

SELECT

    IM.ReferenceId AS OrderId,

    I.ProductId,
    I.WarehouseId,

    SUM
    (
        CASE
            WHEN IM.MovementType = 'SALE'
                THEN CAST(IM.Quantity AS BIGINT)
            ELSE 0
        END
    ) AS SoldQuantity,

    SUM
    (
        CASE
            WHEN IM.MovementType = 'RETURN'
                THEN CAST(IM.Quantity AS BIGINT)
            ELSE 0
        END
    ) AS ReturnedQuantity,

    SUM
    (
        CASE
            WHEN IM.MovementType = 'RESERVATION'
                THEN CAST(IM.Quantity AS BIGINT)

            WHEN IM.MovementType = 'RELEASE'
                THEN -CAST(IM.Quantity AS BIGINT)

            WHEN IM.MovementType = 'SALE'
                THEN CAST(IM.NewReserved AS BIGINT)
                     - IM.PreviousReserved

            ELSE 0
        END
    ) AS NetReservedQuantity

INTO #OrderInventoryMovements

FROM dbo.InventoryMovements AS IM

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

WHERE IM.ReferenceType = 'ORDER'

GROUP BY

    IM.ReferenceId,
    I.ProductId,
    I.WarehouseId;

--------------------------------------------------
-- ORDER PAYMENT AGGREGATION
--------------------------------------------------

SELECT

    P.OrderId,

    SUM(P.CapturedAmount)
        AS TotalCapturedAmount,

    SUM(P.RefundedAmount)
        AS TotalRefundedAmount,

    SUM
    (
        CAST(P.CapturedAmount AS DECIMAL(28, 2))
        -
        CAST(P.RefundedAmount AS DECIMAL(28, 2))
    ) AS NetPaidAmount,

    SUM
    (
        CASE
            WHEN P.PaymentStatus IN
            (
                'PENDING',
                'AUTHORIZED',
                'PARTIALLY_CAPTURED'
            )
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END
    ) AS ActivePayments

INTO #OrderPaymentTotals

FROM dbo.Payments AS P

GROUP BY P.OrderId;

--------------------------------------------------
-- ORDER INTEGRATION CHECKS
--------------------------------------------------

--------------------------------------------------
-- 01. ORDER ITEM SHIPPED QUANTITY CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    1,
    'ORDER',
    'Order Item Shipped Quantity Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN #OrderShipmentTotals AS OST
    ON OI.OrderId = OST.OrderId

LEFT JOIN #OrderItemShipmentTotals AS ST
    ON OI.OrderItemId = ST.OrderItemId

WHERE OI.ShippedQuantity
      <> COALESCE(ST.ShippedQuantity, 0);

--------------------------------------------------
-- 02. ORDER ITEM RETURNED QUANTITY CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    2,
    'ORDER',
    'Order Item Returned Quantity Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN #OrderShipmentTotals AS OST
    ON OI.OrderId = OST.OrderId

LEFT JOIN #OrderItemShipmentTotals AS ST
    ON OI.OrderItemId = ST.OrderItemId

WHERE OI.ReturnedQuantity
      <> COALESCE(ST.ReturnedQuantity, 0);

--------------------------------------------------
-- 03. ORDER ITEM RESERVATION COVERAGE
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    3,
    'ORDER',
    'Order Item Reservation Coverage',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN #OrderItemShipmentTotals AS ST
    ON OI.OrderItemId = ST.OrderItemId

WHERE ST.AwaitingDispatchQuantity
      > OI.ReservedQuantity;

--------------------------------------------------
-- 04. CANCELLED ORDER ACTIVE SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    4,
    'ORDER',
    'Cancelled Order Active Shipments',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'CANCELLED'
  AND ST.NonCancelledShipments > 0;

--------------------------------------------------
-- 05. CANCELLED ORDER DISPATCHED SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    5,
    'ORDER',
    'Cancelled Order Dispatched Shipments',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'CANCELLED'
  AND ST.DispatchedShipments > 0;

--------------------------------------------------
-- 06. PENDING ORDER ACTIVE SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    6,
    'ORDER',
    'Pending Order Active Shipments',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'PENDING'
  AND ST.NonCancelledShipments > 0;

--------------------------------------------------
-- 07. CONFIRMED ORDER DISPATCH VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    7,
    'ORDER',
    'Confirmed Order Dispatch Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'CONFIRMED'
  AND ST.DispatchedShipments > 0;

--------------------------------------------------
-- 08. SHIPPED ORDER QUANTITY VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    8,
    'ORDER',
    'Shipped Order Quantity Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O
    ON OI.OrderId = O.OrderId

INNER JOIN #OrderShipmentTotals AS OST
    ON O.OrderId = OST.OrderId

WHERE O.OrderStatus IN
(
    'SHIPPED',
    'DELIVERED',
    'COMPLETED'
)

AND OI.ShippedQuantity <> OI.Quantity;

--------------------------------------------------
-- 09. DELIVERED ORDER QUANTITY VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    9,
    'ORDER',
    'Delivered Order Quantity Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O
    ON OI.OrderId = O.OrderId

INNER JOIN #OrderShipmentTotals AS OST
    ON O.OrderId = OST.OrderId

LEFT JOIN #OrderItemShipmentTotals AS ST
    ON OI.OrderItemId = ST.OrderItemId

WHERE O.OrderStatus IN
(
    'DELIVERED',
    'COMPLETED'
)

AND COALESCE(ST.DeliveredQuantity, 0)
    <> OI.Quantity;

--------------------------------------------------
-- 10. COMPLETED ORDER ACTIVE SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    10,
    'ORDER',
    'Completed Order Active Shipments',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'COMPLETED'
  AND ST.ActiveShipments > 0;

--------------------------------------------------
-- 11. FULLY RETURNED ORDER VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    11,
    'ORDER',
    'Fully Returned Order Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O
    ON OI.OrderId = O.OrderId

INNER JOIN #OrderShipmentTotals AS OST
    ON O.OrderId = OST.OrderId

WHERE O.OrderStatus = 'RETURNED'

AND
(
    OI.ReturnedQuantity <> OI.Quantity
    OR OI.ReservedQuantity <> 0
);

--------------------------------------------------
-- 12. PARTIALLY RETURNED ORDER VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    12,
    'ORDER',
    'Partially Returned Order Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM
(
    SELECT O.OrderId

    FROM dbo.Orders AS O

    INNER JOIN dbo.OrderItems AS OI
        ON O.OrderId = OI.OrderId

    WHERE O.OrderStatus = 'PARTIALLY_RETURNED'

    GROUP BY O.OrderId

    HAVING
        SUM(CAST(OI.ReturnedQuantity AS BIGINT)) <= 0

        OR

        SUM(CAST(OI.ReturnedQuantity AS BIGINT))
        >= SUM(CAST(OI.Quantity AS BIGINT))

) AS D;

--------------------------------------------------
-- 13. DELIVERY FAILED ORDER VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    13,
    'ORDER',
    'Delivery Failed Order Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

LEFT JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus = 'DELIVERY_FAILED'

AND
(
    COALESCE(ST.ReturnedShipments, 0) = 0

    OR COALESCE(ST.ActiveShipments, 0) > 0

    OR O.DeliveredAt IS NOT NULL

    OR EXISTS
    (
        SELECT 1

        FROM dbo.OrderItems AS OI

        WHERE OI.OrderId = O.OrderId

        AND
        (
            OI.ReservedQuantity > 0

            OR OI.ReturnedQuantity
               <> OI.ShippedQuantity
        )
    )
);

--------------------------------------------------
-- 14. UNSYNCHRONIZED ORDER RETURN STATUS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    14,
    'ORDER',
    'Unsynchronized Order Return Status',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.Orders AS O

WHERE O.OrderStatus IN
(
    'PROCESSING',
    'SHIPPED',
    'DELIVERED',
    'COMPLETED'
)

AND EXISTS
(
    SELECT 1

    FROM dbo.OrderItems AS OI

    WHERE OI.OrderId = O.OrderId
      AND OI.ReturnedQuantity > 0
);

--------------------------------------------------
-- 15. TERMINAL ORDER RESERVED QUANTITY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    15,
    'ORDER',
    'Terminal Order Reserved Quantity',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O
    ON OI.OrderId = O.OrderId

WHERE O.OrderStatus IN
(
    'CANCELLED',
    'DELIVERED',
    'COMPLETED',
    'RETURNED',
    'PARTIALLY_RETURNED',
    'DELIVERY_FAILED'
)

AND OI.ReservedQuantity > 0;

--------------------------------------------------
-- INVENTORY INTEGRATION CHECKS
--------------------------------------------------

--------------------------------------------------
-- 16. SHIPMENT SALE MOVEMENT CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    16,
    'INVENTORY',
    'Shipment Sale Movement Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN #OrderShipmentTotals AS OST
    ON OI.OrderId = OST.OrderId

LEFT JOIN #OrderInventoryMovements AS IM

    ON OI.OrderId = IM.OrderId

    AND OI.ProductId = IM.ProductId

    AND OI.WarehouseId = IM.WarehouseId

WHERE OI.ShippedQuantity
      <> COALESCE(IM.SoldQuantity, 0);

--------------------------------------------------
-- 17. SHIPMENT RETURN MOVEMENT CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    17,
    'INVENTORY',
    'Shipment Return Movement Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

INNER JOIN #OrderShipmentTotals AS OST
    ON OI.OrderId = OST.OrderId

LEFT JOIN #OrderInventoryMovements AS IM

    ON OI.OrderId = IM.OrderId

    AND OI.ProductId = IM.ProductId

    AND OI.WarehouseId = IM.WarehouseId

WHERE OI.ReturnedQuantity
      <> COALESCE(IM.ReturnedQuantity, 0);

--------------------------------------------------
-- 18. ORDER RESERVATION MOVEMENT CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    18,
    'INVENTORY',
    'Order Reservation Movement Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

LEFT JOIN #OrderInventoryMovements AS IM

    ON OI.OrderId = IM.OrderId

    AND OI.ProductId = IM.ProductId

    AND OI.WarehouseId = IM.WarehouseId

WHERE OI.ReservedQuantity
      <> COALESCE(IM.NetReservedQuantity, 0);

--------------------------------------------------
-- 19. MISSING ORDER ITEM INVENTORY RECORD
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    19,
    'INVENTORY',
    'Missing Order Item Inventory Record',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.OrderItems AS OI

LEFT JOIN dbo.Inventory AS I

    ON OI.ProductId = I.ProductId

    AND OI.WarehouseId = I.WarehouseId

WHERE I.InventoryId IS NULL;

--------------------------------------------------
-- 20. ORDER RESERVATION INVENTORY COVERAGE
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    20,
    'INVENTORY',
    'Order Reservation Inventory Coverage',
    'CRITICAL',
    COUNT_BIG(*)

FROM
(
    SELECT

        ProductId,
        WarehouseId,

        SUM(CAST(ReservedQuantity AS BIGINT))
            AS TotalOrderReservedQuantity

    FROM dbo.OrderItems

    GROUP BY
        ProductId,
        WarehouseId

) AS R

INNER JOIN dbo.Inventory AS I

    ON R.ProductId = I.ProductId

    AND R.WarehouseId = I.WarehouseId

WHERE R.TotalOrderReservedQuantity
      > I.ReservedQuantity;

--------------------------------------------------
-- 21. ORPHAN ORDER INVENTORY MOVEMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    21,
    'INVENTORY',
    'Orphan Order Inventory Movements',
    'CRITICAL',
    COUNT_BIG(*)

FROM #OrderInventoryMovements AS IM

LEFT JOIN dbo.OrderItems AS OI

    ON IM.OrderId = OI.OrderId

    AND IM.ProductId = OI.ProductId

    AND IM.WarehouseId = OI.WarehouseId

WHERE OI.OrderItemId IS NULL

AND
(
    IM.SoldQuantity <> 0

    OR IM.ReturnedQuantity <> 0

    OR IM.NetReservedQuantity <> 0
);

--------------------------------------------------
-- 22. INACTIVE WAREHOUSE ACTIVE SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    22,
    'INVENTORY',
    'Inactive Warehouse Active Shipments',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.vw_ShipmentOverview AS S

INNER JOIN dbo.Warehouses AS W
    ON S.WarehouseId = W.WarehouseId

WHERE W.IsActive = 0
  AND S.IsActiveShipment = 1;

--------------------------------------------------
-- FINANCIAL INTEGRATION CHECKS
--------------------------------------------------

--------------------------------------------------
-- 23. ORDER SHIPPING CHARGE OVER-ALLOCATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    23,
    'FINANCIAL',
    'Order Shipping Charge Over-Allocation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE ST.TotalShippingCharges
      > O.ShippingAmount;

--------------------------------------------------
-- 24. COMPLETED ORDER SHIPPING CHARGE DIFFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    24,
    'FINANCIAL',
    'Completed Order Shipping Charge Difference',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE O.OrderStatus IN
(
    'DELIVERED',
    'COMPLETED'
)

AND ST.TotalShippingCharges
    <> O.ShippingAmount;

--------------------------------------------------
-- 25. ORDER CASH ON DELIVERY OVER-ALLOCATION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    25,
    'FINANCIAL',
    'Order Cash On Delivery Over-Allocation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE ST.TotalCashOnDeliveryAmount
      > O.TotalAmount;

--------------------------------------------------
-- 26. DISPATCHED SHIPMENT MISSING COST
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    26,
    'FINANCIAL',
    'Dispatched Shipment Missing Cost',
    'MEDIUM',
    COUNT_BIG(*)

FROM dbo.Shipments

WHERE ShippedAt IS NOT NULL
  AND ActualShippingCost IS NULL;

--------------------------------------------------
-- PAYMENT INTEGRATION CHECKS
--------------------------------------------------

--------------------------------------------------
-- 27. SHIPMENT PAYMENT CURRENCY CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    27,
    'PAYMENT',
    'Shipment Payment Currency Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Payments AS P

INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId

INNER JOIN #OrderShipmentTotals AS ST
    ON O.OrderId = ST.OrderId

WHERE P.CurrencyCode COLLATE Latin1_General_100_BIN2
      <>
      O.CurrencyCode COLLATE Latin1_General_100_BIN2;

--------------------------------------------------
-- 28. CANCELLED ORDER OUTSTANDING PAYMENT
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    28,
    'PAYMENT',
    'Cancelled Order Outstanding Payment',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderPaymentTotals AS P
    ON O.OrderId = P.OrderId

WHERE O.OrderStatus = 'CANCELLED'

AND
(
    P.NetPaidAmount > 0

    OR P.ActivePayments > 0
);

--------------------------------------------------
-- 29. FULL RETURN REFUND REVIEW
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    29,
    'PAYMENT',
    'Full Return Refund Review',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderPaymentTotals AS P
    ON O.OrderId = P.OrderId

WHERE O.OrderStatus IN
(
    'RETURNED',
    'DELIVERY_FAILED'
)

AND
(
    P.NetPaidAmount > 0

    OR P.ActivePayments > 0
);

--------------------------------------------------
-- 30. PARTIAL RETURN REFUND REVIEW
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    30,
    'PAYMENT',
    'Partial Return Refund Review',
    'MEDIUM',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderPaymentTotals AS P
    ON O.OrderId = P.OrderId

WHERE O.OrderStatus = 'PARTIALLY_RETURNED'
  AND P.NetPaidAmount > 0;

--------------------------------------------------
-- 31. PREMATURE CASH ON DELIVERY COLLECTION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    31,
    'PAYMENT',
    'Premature Cash On Delivery Collection',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Payments AS P

INNER JOIN dbo.PaymentMethods AS PM
    ON P.PaymentMethodId = PM.PaymentMethodId

INNER JOIN dbo.Orders AS O
    ON P.OrderId = O.OrderId

WHERE PM.PaymentMethodCode = 'CASH_ON_DELIVERY'
  AND P.CapturedAmount > 0
  AND O.DeliveredAt IS NULL;

--------------------------------------------------
-- 32. ORDER PAYMENT OVER-COLLECTION
--------------------------------------------------

INSERT INTO #ShippingIntegrationAudit
SELECT
    32,
    'PAYMENT',
    'Order Payment Over-Collection',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Orders AS O

INNER JOIN #OrderPaymentTotals AS P
    ON O.OrderId = P.OrderId

WHERE P.TotalCapturedAmount > O.TotalAmount;

--------------------------------------------------
-- DETAILED AUDIT RESULTS
--------------------------------------------------

SELECT

    CheckId,
    CheckCategory,
    CheckName,
    Severity,
    FailedRecordCount,

    CASE

        WHEN FailedRecordCount = 0
            THEN 'PASS'

        WHEN CheckId IN (28, 29, 30)
            THEN 'REVIEW'

        ELSE 'FAIL'

    END AS AuditResult

FROM #ShippingIntegrationAudit

ORDER BY CheckId;

--------------------------------------------------
-- CATEGORY SUMMARY
--------------------------------------------------

SELECT

    CheckCategory,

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
            WHEN FailedRecordCount > 0
                 AND CheckId NOT IN (28, 29, 30)
                THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0
                 AND CheckId IN (28, 29, 30)
                THEN 1
            ELSE 0
        END
    ) AS ReviewChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings

FROM #ShippingIntegrationAudit

GROUP BY CheckCategory

ORDER BY CheckCategory;

--------------------------------------------------
-- OVERALL AUDIT SUMMARY
--------------------------------------------------

SELECT

    'Shipping Integration Audit' AS AuditName,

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
            WHEN FailedRecordCount > 0
                 AND CheckId NOT IN (28, 29, 30)
                THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0
                 AND CheckId IN (28, 29, 30)
                THEN 1
            ELSE 0
        END
    ) AS ReviewChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0
                 AND Severity = 'CRITICAL'
                THEN 1
            ELSE 0
        END
    ) AS CriticalFailedChecks,

    SUM(FailedRecordCount)
        AS TotalDetectedFindings,

    CAST
    (
        SUM
        (
            CASE
                WHEN FailedRecordCount = 0 THEN 1
                ELSE 0
            END
        ) * 100.0

        / NULLIF(COUNT(*), 0)

        AS DECIMAL(5, 2)

    ) AS AuditSuccessRate,

    CASE

        WHEN SUM
        (
            CASE
                WHEN FailedRecordCount > 0
                     AND Severity = 'CRITICAL'
                    THEN 1
                ELSE 0
            END
        ) > 0

            THEN 'CRITICAL_ISSUES_DETECTED'

        WHEN SUM(FailedRecordCount) > 0
            THEN 'REVIEW_REQUIRED'

        ELSE 'HEALTHY'

    END AS OverallAuditStatus,

    SYSUTCDATETIME() AS AuditGeneratedAt

FROM #ShippingIntegrationAudit;

--------------------------------------------------
-- CLEANUP
--------------------------------------------------

DROP TABLE #OrderPaymentTotals;
DROP TABLE #OrderInventoryMovements;
DROP TABLE #OrderItemShipmentTotals;
DROP TABLE #OrderShipmentTotals;

--------------------------------------------------
-- CENTRAL AUDIT RESULT EXPORT
--------------------------------------------------

IF OBJECT_ID('tempdb..#ShippingAuditResults') IS NOT NULL
BEGIN

    INSERT INTO #ShippingAuditResults
    (
        AuditModule,
        CheckId,
        CheckCategory,
        CheckName,
        Severity,
        FailedRecordCount,
        AuditResult
    )
    SELECT

        'SHIPPING_INTEGRATION',
        CheckId,
        CheckCategory,
        CheckName,
        Severity,
        FailedRecordCount,

        CASE

            WHEN FailedRecordCount = 0
                THEN 'PASS'

            WHEN CheckId IN (28, 29, 30)
                THEN 'REVIEW'

            ELSE 'FAIL'

        END

    FROM #ShippingIntegrationAudit;

END;

DROP TABLE #ShippingIntegrationAudit;
GO