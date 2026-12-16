USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- AUDIT: Shipping Integrity Audit
-- MODULE: Shipping Management
--------------------------------------------------

DROP TABLE IF EXISTS #ShippingIntegrityAudit;

CREATE TABLE #ShippingIntegrityAudit
(
    CheckId INT PRIMARY KEY,
    CheckName NVARCHAR(200) NOT NULL,
    Severity VARCHAR(20) NOT NULL,
    FailedRecordCount BIGINT NOT NULL
);

--------------------------------------------------
-- 01. SHIPMENT ORDER REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    1,
    'Shipment Order Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments AS S
LEFT JOIN dbo.Orders AS O
    ON S.OrderId = O.OrderId
WHERE O.OrderId IS NULL;

--------------------------------------------------
-- 02. SHIPMENT WAREHOUSE REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    2,
    'Shipment Warehouse Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments AS S
LEFT JOIN dbo.Warehouses AS W
    ON S.WarehouseId = W.WarehouseId
WHERE W.WarehouseId IS NULL;

--------------------------------------------------
-- 03. SHIPPING METHOD REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    3,
    'Shipping Method Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments AS S
LEFT JOIN dbo.ShippingMethods AS M
    ON S.ShippingMethodId = M.ShippingMethodId
WHERE M.ShippingMethodId IS NULL;

--------------------------------------------------
-- 04. SHIPPING CARRIER REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    4,
    'Shipping Carrier Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShippingMethods AS M
LEFT JOIN dbo.ShippingCarriers AS C
    ON M.ShippingCarrierId = C.ShippingCarrierId
WHERE C.ShippingCarrierId IS NULL;

--------------------------------------------------
-- 05. DUPLICATE SHIPMENT NUMBERS
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    5,
    'Duplicate Shipment Numbers',
    'CRITICAL',
    COUNT_BIG(*)
FROM
(
    SELECT ShipmentNumber
    FROM dbo.Shipments
    GROUP BY ShipmentNumber
    HAVING COUNT_BIG(*) > 1
) AS D;

--------------------------------------------------
-- 06. SHIPMENT ITEM REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    6,
    'Shipment Item Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
LEFT JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId
WHERE S.ShipmentId IS NULL;

--------------------------------------------------
-- 07. ORDER ITEM REFERENCE
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    7,
    'Order Item Reference',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
LEFT JOIN dbo.OrderItems AS OI
    ON SI.OrderItemId = OI.OrderItemId
WHERE OI.OrderItemId IS NULL;

--------------------------------------------------
-- 08. SHIPMENT ITEM ORDER CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    8,
    'Shipment Item Order Consistency',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId
INNER JOIN dbo.OrderItems AS OI
    ON SI.OrderItemId = OI.OrderItemId
WHERE SI.OrderId <> S.OrderId
   OR SI.OrderId <> OI.OrderId;

--------------------------------------------------
-- 09. SHIPMENT ITEM WAREHOUSE CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    9,
    'Shipment Item Warehouse Consistency',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId
INNER JOIN dbo.OrderItems AS OI
    ON SI.OrderItemId = OI.OrderItemId
WHERE SI.WarehouseId <> S.WarehouseId
   OR SI.WarehouseId <> OI.WarehouseId;

--------------------------------------------------
-- 10. DUPLICATE SHIPMENT ITEM ALLOCATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    10,
    'Duplicate Shipment Item Allocation',
    'CRITICAL',
    COUNT_BIG(*)
FROM
(
    SELECT
        ShipmentId,
        OrderItemId
    FROM dbo.ShipmentItems
    GROUP BY
        ShipmentId,
        OrderItemId
    HAVING COUNT_BIG(*) > 1
) AS D;

--------------------------------------------------
-- 11. SHIPMENT ITEM QUANTITY VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    11,
    'Shipment Item Quantity Validation',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems
WHERE Quantity <= 0
   OR ShippedQuantity < 0
   OR DeliveredQuantity < 0
   OR ReturnedQuantity < 0
   OR ShippedQuantity > Quantity
   OR DeliveredQuantity > ShippedQuantity
   OR ReturnedQuantity > ShippedQuantity;

--------------------------------------------------
-- 12. ORDER ITEM OVER-ALLOCATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    12,
    'Order Item Over-Allocation',
    'CRITICAL',
    COUNT_BIG(*)
FROM
(
    SELECT
        SI.OrderItemId
    FROM dbo.ShipmentItems AS SI
    INNER JOIN dbo.Shipments AS S
        ON SI.ShipmentId = S.ShipmentId
    INNER JOIN dbo.OrderItems AS OI
        ON SI.OrderItemId = OI.OrderItemId
    WHERE S.ShipmentStatus <> 'CANCELLED'
    GROUP BY
        SI.OrderItemId,
        OI.Quantity
    HAVING SUM(CAST(SI.Quantity AS BIGINT))
           > OI.Quantity
) AS D;

--------------------------------------------------
-- 13. SHIPMENT CURRENCY CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    13,
    'Shipment Currency Consistency',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments AS S
INNER JOIN dbo.Orders AS O
    ON S.OrderId = O.OrderId
WHERE S.CurrencyCode COLLATE Latin1_General_100_BIN2
      <>
      O.CurrencyCode COLLATE Latin1_General_100_BIN2;

--------------------------------------------------
-- 14. SHIPPING FINANCIAL VALUE VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    14,
    'Shipping Financial Value Validation',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments
WHERE ShippingCharge < 0
   OR ActualShippingCost < 0
   OR CashOnDeliveryAmount < 0;

--------------------------------------------------
-- 15. CASH ON DELIVERY CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    15,
    'Cash On Delivery Consistency',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments
WHERE
    (
        IsCashOnDelivery = 0
        AND COALESCE(CashOnDeliveryAmount, 0) <> 0
    )
    OR
    (
        IsCashOnDelivery = 1
        AND COALESCE(CashOnDeliveryAmount, 0) <= 0
    );

--------------------------------------------------
-- 16. DELIVERY ESTIMATE DATE VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    16,
    'Delivery Estimate Date Validation',
    'HIGH',
    COUNT_BIG(*)
FROM dbo.Shipments
WHERE EstimatedDeliveryStartDate
      > EstimatedDeliveryEndDate;

--------------------------------------------------
-- 17. SHIPMENT DATE CHRONOLOGY
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    17,
    'Shipment Date Chronology',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments
WHERE PreparingAt < CreatedAt
   OR ReadyToShipAt < PreparingAt
   OR ShippedAt < ReadyToShipAt
   OR ShippedAt < CreatedAt
   OR InTransitAt < ShippedAt
   OR OutForDeliveryAt < ShippedAt
   OR DeliveredAt < ShippedAt
   OR DeliveryFailedAt < ShippedAt
   OR ReturningAt < ShippedAt
   OR ReturningAt < DeliveredAt
   OR ReturningAt < DeliveryFailedAt
   OR ReturnedAt < ReturningAt
   OR CancelledAt < CreatedAt;

--------------------------------------------------
-- 18. CANCELLED SHIPMENT QUANTITY VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    18,
    'Cancelled Shipment Quantity Validation',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId
WHERE S.ShipmentStatus = 'CANCELLED'
  AND
  (
      SI.ShippedQuantity > 0
      OR SI.DeliveredQuantity > 0
      OR SI.ReturnedQuantity > 0
  );

--------------------------------------------------
-- 19. SHIPMENT LIFECYCLE QUANTITY VALIDATION
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    19,
    'Shipment Lifecycle Quantity Validation',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.ShipmentItems AS SI
INNER JOIN dbo.Shipments AS S
    ON SI.ShipmentId = S.ShipmentId
WHERE

    (
        S.ShipmentStatus IN
        (
            'PENDING',
            'PREPARING',
            'READY_TO_SHIP'
        )
        AND
        (
            SI.ShippedQuantity <> 0
            OR SI.DeliveredQuantity <> 0
            OR SI.ReturnedQuantity <> 0
        )
    )

    OR

    (
        S.ShippedAt IS NOT NULL
        AND SI.ShippedQuantity <> SI.Quantity
    )

    OR

    (
        S.DeliveredAt IS NOT NULL
        AND SI.DeliveredQuantity <> SI.ShippedQuantity
    )

    OR

    (
        S.ShipmentStatus = 'RETURNED'
        AND SI.ReturnedQuantity <> SI.ShippedQuantity
    )

    OR

    (
        S.ShipmentStatus <> 'RETURNED'
        AND SI.ReturnedQuantity > 0
    );

--------------------------------------------------
-- 20. EMPTY PROCESSED SHIPMENTS
--------------------------------------------------

INSERT INTO #ShippingIntegrityAudit
SELECT
    20,
    'Empty Processed Shipments',
    'CRITICAL',
    COUNT_BIG(*)
FROM dbo.Shipments AS S
WHERE S.ShipmentStatus NOT IN
(
    'PENDING',
    'CANCELLED'
)
AND NOT EXISTS
(
    SELECT 1
    FROM dbo.ShipmentItems AS SI
    WHERE SI.ShipmentId = S.ShipmentId
);

--------------------------------------------------
-- DETAILED AUDIT RESULTS
--------------------------------------------------

SELECT

    CheckId,
    CheckName,
    Severity,
    FailedRecordCount,

    CASE
        WHEN FailedRecordCount = 0
            THEN 'PASS'
        ELSE 'FAIL'
    END AS AuditResult

FROM #ShippingIntegrityAudit

ORDER BY CheckId;

--------------------------------------------------
-- AUDIT SUMMARY
--------------------------------------------------

SELECT

    'Shipping Integrity Audit' AS AuditName,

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
        AS TotalDetectedViolations,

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

FROM #ShippingIntegrityAudit;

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

        'SHIPPING_INTEGRITY',
        CheckId,
        'INTEGRITY',
        CheckName,
        Severity,
        FailedRecordCount,

        CASE
            WHEN FailedRecordCount = 0 THEN 'PASS'
            ELSE 'FAIL'
        END

    FROM #ShippingIntegrityAudit;

END;

DROP TABLE #ShippingIntegrityAudit;
GO