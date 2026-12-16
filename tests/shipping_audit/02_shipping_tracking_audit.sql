USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- AUDIT: Shipping Tracking Audit
-- MODULE: Shipping Management
--------------------------------------------------

DECLARE @CurrentDateTime DATETIME2(0) = SYSUTCDATETIME();

DROP TABLE IF EXISTS #ShippingTrackingAudit;
DROP TABLE IF EXISTS #TrackingSequence;

--------------------------------------------------
-- AUDIT RESULT TABLE
--------------------------------------------------

CREATE TABLE #ShippingTrackingAudit
(
    CheckId INT PRIMARY KEY,
    CheckName NVARCHAR(200) NOT NULL,
    Severity VARCHAR(20) NOT NULL,
    FailedRecordCount BIGINT NOT NULL
);

--------------------------------------------------
-- TRACKING EVENT SEQUENCE
--------------------------------------------------

SELECT

    H.*,

    ROW_NUMBER() OVER
    (
        PARTITION BY H.ShipmentId

        ORDER BY
            H.EventAt,
            H.ShipmentTrackingHistoryId

    ) AS EventSequence,

    ROW_NUMBER() OVER
    (
        PARTITION BY H.ShipmentId

        ORDER BY
            H.EventAt DESC,
            H.ShipmentTrackingHistoryId DESC

    ) AS ReverseEventSequence,

    LAG(H.NewStatus) OVER
    (
        PARTITION BY H.ShipmentId

        ORDER BY
            H.EventAt,
            H.ShipmentTrackingHistoryId

    ) AS PreviousEventStatus

INTO #TrackingSequence

FROM dbo.ShipmentTrackingHistory AS H;

--------------------------------------------------
-- 01. TRACKING SHIPMENT REFERENCE
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    1,
    'Tracking Shipment Reference',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory AS H

LEFT JOIN dbo.Shipments AS S
    ON H.ShipmentId = S.ShipmentId

WHERE S.ShipmentId IS NULL;

--------------------------------------------------
-- 02. MISSING TRACKING HISTORY
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    2,
    'Missing Tracking History',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

WHERE NOT EXISTS
(
    SELECT 1

    FROM dbo.ShipmentTrackingHistory AS H

    WHERE H.ShipmentId = S.ShipmentId
);

--------------------------------------------------
-- 03. INITIAL TRACKING EVENT VALIDATION
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    3,
    'Initial Tracking Event Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM #TrackingSequence

WHERE EventSequence = 1

AND
(
    PreviousStatus IS NOT NULL
    OR NewStatus <> 'PENDING'
    OR EventType <> 'STATUS_CHANGE'
);

--------------------------------------------------
-- 04. DUPLICATE INITIAL TRACKING EVENTS
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    4,
    'Duplicate Initial Tracking Events',
    'CRITICAL',
    COUNT_BIG(*)

FROM
(
    SELECT ShipmentId

    FROM dbo.ShipmentTrackingHistory

    WHERE PreviousStatus IS NULL

    GROUP BY ShipmentId

    HAVING COUNT_BIG(*) > 1

) AS D;

--------------------------------------------------
-- 05. TRACKING STATUS CHAIN CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    5,
    'Tracking Status Chain Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM #TrackingSequence

WHERE EventSequence > 1

AND
(
    PreviousStatus IS NULL

    OR PreviousStatus <> PreviousEventStatus
);

--------------------------------------------------
-- 06. CURRENT SHIPMENT STATUS CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    6,
    'Current Shipment Status Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM #TrackingSequence AS H

INNER JOIN dbo.Shipments AS S
    ON H.ShipmentId = S.ShipmentId

WHERE H.ReverseEventSequence = 1

AND H.NewStatus COLLATE Latin1_General_100_BIN2
    <>
    S.ShipmentStatus COLLATE Latin1_General_100_BIN2;

--------------------------------------------------
-- 07. INVALID STATUS TRANSITIONS
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    7,
    'Invalid Shipment Status Transitions',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE EventType = 'STATUS_CHANGE'

AND NOT
(
    (
        PreviousStatus IS NULL
        AND NewStatus = 'PENDING'
    )

    OR

    (
        PreviousStatus IS NOT NULL

        AND
        (
            (
                PreviousStatus = 'PENDING'
                AND NewStatus IN
                (
                    'PREPARING',
                    'CANCELLED'
                )
            )

            OR

            (
                PreviousStatus = 'PREPARING'
                AND NewStatus IN
                (
                    'READY_TO_SHIP',
                    'CANCELLED'
                )
            )

            OR

            (
                PreviousStatus = 'READY_TO_SHIP'
                AND NewStatus IN
                (
                    'SHIPPED',
                    'CANCELLED'
                )
            )

            OR

            (
                PreviousStatus = 'SHIPPED'
                AND NewStatus IN
                (
                    'IN_TRANSIT',
                    'OUT_FOR_DELIVERY',
                    'DELIVERED',
                    'DELIVERY_FAILED',
                    'RETURNING'
                )
            )

            OR

            (
                PreviousStatus = 'IN_TRANSIT'
                AND NewStatus IN
                (
                    'OUT_FOR_DELIVERY',
                    'DELIVERED',
                    'DELIVERY_FAILED',
                    'RETURNING'
                )
            )

            OR

            (
                PreviousStatus = 'OUT_FOR_DELIVERY'
                AND NewStatus IN
                (
                    'DELIVERED',
                    'DELIVERY_FAILED',
                    'RETURNING'
                )
            )

            OR

            (
                PreviousStatus = 'DELIVERY_FAILED'
                AND NewStatus IN
                (
                    'OUT_FOR_DELIVERY',
                    'RETURNING'
                )
            )

            OR

            (
                PreviousStatus = 'DELIVERED'
                AND NewStatus = 'RETURNING'
            )

            OR

            (
                PreviousStatus = 'RETURNING'
                AND NewStatus = 'RETURNED'
            )
        )
    )
);

--------------------------------------------------
-- 08. NON-STATUS EVENT CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    8,
    'Non-Status Event Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE EventType <> 'STATUS_CHANGE'

AND
(
    PreviousStatus IS NULL
    OR PreviousStatus <> NewStatus
);

--------------------------------------------------
-- 09. TRACKING EVENT DATE VALIDATION
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    9,
    'Tracking Event Date Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory AS H

INNER JOIN dbo.Shipments AS S
    ON H.ShipmentId = S.ShipmentId

WHERE H.EventAt < S.CreatedAt;

--------------------------------------------------
-- 10. FUTURE TRACKING EVENTS
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    10,
    'Future Tracking Events',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE EventAt > @CurrentDateTime;

--------------------------------------------------
-- 11. TRACKING RECORD CREATION DATE
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    11,
    'Tracking Record Creation Date',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE CreatedAt < EventAt;

--------------------------------------------------
-- 12. TRACKING EVENT ACTOR VALIDATION
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    12,
    'Tracking Event Actor Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE EventSource IN
(
    'ADMIN',
    'WAREHOUSE',
    'CUSTOMER'
)

AND ChangedByUserId IS NULL;

--------------------------------------------------
-- 13. TRACKING USER REFERENCE
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    13,
    'Tracking User Reference',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory AS H

LEFT JOIN dbo.Users AS U
    ON H.ChangedByUserId = U.UserId

WHERE H.ChangedByUserId IS NOT NULL
  AND U.UserId IS NULL;

--------------------------------------------------
-- 14. REQUIRED STATUS CHANGE REASON
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    14,
    'Required Status Change Reason',
    'HIGH',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE EventType = 'STATUS_CHANGE'

AND NewStatus IN
(
    'DELIVERY_FAILED',
    'RETURNING',
    'RETURNED',
    'CANCELLED'
)

AND
(
    Reason IS NULL
    OR LEN(TRIM(Reason)) = 0
);

--------------------------------------------------
-- 15. DUPLICATE EXTERNAL TRACKING EVENTS
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    15,
    'Duplicate External Tracking Events',
    'HIGH',
    COUNT_BIG(*)

FROM
(
    SELECT

        ShipmentId,
        EventSource,
        ExternalEventId

    FROM dbo.ShipmentTrackingHistory

    WHERE ExternalEventId IS NOT NULL

    GROUP BY

        ShipmentId,
        EventSource,
        ExternalEventId

    HAVING COUNT_BIG(*) > 1

) AS D;

--------------------------------------------------
-- 16. MISSING DISPATCH TRACKING EVENT
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    16,
    'Missing Dispatch Tracking Event',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

WHERE S.ShippedAt IS NOT NULL

AND NOT EXISTS
(
    SELECT 1

    FROM dbo.ShipmentTrackingHistory AS H

    WHERE H.ShipmentId = S.ShipmentId
      AND H.EventType = 'STATUS_CHANGE'
      AND H.NewStatus = 'SHIPPED'
);

--------------------------------------------------
-- 17. MISSING DELIVERY TRACKING EVENT
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    17,
    'Missing Delivery Tracking Event',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

WHERE S.DeliveredAt IS NOT NULL

AND NOT EXISTS
(
    SELECT 1

    FROM dbo.ShipmentTrackingHistory AS H

    WHERE H.ShipmentId = S.ShipmentId
      AND H.EventType = 'STATUS_CHANGE'
      AND H.NewStatus = 'DELIVERED'
);

--------------------------------------------------
-- 18. MISSING RETURN TRACKING EVENT
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    18,
    'Missing Return Tracking Event',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

WHERE
(
    S.ReturningAt IS NOT NULL

    AND NOT EXISTS
    (
        SELECT 1

        FROM dbo.ShipmentTrackingHistory AS H

        WHERE H.ShipmentId = S.ShipmentId
          AND H.EventType = 'STATUS_CHANGE'
          AND H.NewStatus = 'RETURNING'
    )
)

OR

(
    S.ReturnedAt IS NOT NULL

    AND NOT EXISTS
    (
        SELECT 1

        FROM dbo.ShipmentTrackingHistory AS H

        WHERE H.ShipmentId = S.ShipmentId
          AND H.EventType = 'STATUS_CHANGE'
          AND H.NewStatus = 'RETURNED'
    )
);

--------------------------------------------------
-- 19. MISSING CANCELLATION TRACKING EVENT
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    19,
    'Missing Cancellation Tracking Event',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

WHERE S.CancelledAt IS NOT NULL

AND NOT EXISTS
(
    SELECT 1

    FROM dbo.ShipmentTrackingHistory AS H

    WHERE H.ShipmentId = S.ShipmentId
      AND H.EventType = 'STATUS_CHANGE'
      AND H.NewStatus = 'CANCELLED'
);

--------------------------------------------------
-- 20. TERMINAL STATUS TRANSITION VALIDATION
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    20,
    'Terminal Status Transition Validation',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory

WHERE PreviousStatus IN
(
    'RETURNED',
    'CANCELLED'
)

AND EventType = 'STATUS_CHANGE';

--------------------------------------------------
-- 21. LIFECYCLE TIMESTAMP CONSISTENCY
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    21,
    'Lifecycle Timestamp Consistency',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.Shipments AS S

CROSS APPLY
(
    VALUES

        ('PENDING', S.CreatedAt),
        ('PREPARING', S.PreparingAt),
        ('READY_TO_SHIP', S.ReadyToShipAt),
        ('SHIPPED', S.ShippedAt),
        ('IN_TRANSIT', S.InTransitAt),
        ('OUT_FOR_DELIVERY', S.OutForDeliveryAt),
        ('DELIVERED', S.DeliveredAt),
        ('DELIVERY_FAILED', S.DeliveryFailedAt),
        ('RETURNING', S.ReturningAt),
        ('RETURNED', S.ReturnedAt),
        ('CANCELLED', S.CancelledAt)

) AS L(StatusCode, LifecycleDate)

WHERE L.LifecycleDate IS NOT NULL

AND NOT EXISTS
(
    SELECT 1

    FROM dbo.ShipmentTrackingHistory AS H

    WHERE H.ShipmentId = S.ShipmentId

      AND H.EventType = 'STATUS_CHANGE'

      AND H.NewStatus = L.StatusCode

      AND H.EventAt = L.LifecycleDate
);

--------------------------------------------------
-- 22. STATUS CHANGE EVENT WITHOUT LIFECYCLE DATE
--------------------------------------------------

INSERT INTO #ShippingTrackingAudit
SELECT
    22,
    'Status Change Event Without Lifecycle Date',
    'CRITICAL',
    COUNT_BIG(*)

FROM dbo.ShipmentTrackingHistory AS H

INNER JOIN dbo.Shipments AS S
    ON H.ShipmentId = S.ShipmentId

WHERE H.EventType = 'STATUS_CHANGE'

AND
(
    CASE H.NewStatus

        WHEN 'PENDING'
            THEN S.CreatedAt

        WHEN 'PREPARING'
            THEN S.PreparingAt

        WHEN 'READY_TO_SHIP'
            THEN S.ReadyToShipAt

        WHEN 'SHIPPED'
            THEN S.ShippedAt

        WHEN 'IN_TRANSIT'
            THEN S.InTransitAt

        WHEN 'OUT_FOR_DELIVERY'
            THEN S.OutForDeliveryAt

        WHEN 'DELIVERED'
            THEN S.DeliveredAt

        WHEN 'DELIVERY_FAILED'
            THEN S.DeliveryFailedAt

        WHEN 'RETURNING'
            THEN S.ReturningAt

        WHEN 'RETURNED'
            THEN S.ReturnedAt

        WHEN 'CANCELLED'
            THEN S.CancelledAt

    END
) IS NULL;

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

FROM #ShippingTrackingAudit

ORDER BY CheckId;

--------------------------------------------------
-- TRACKING STATISTICS
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalTrackingEvents,

    COUNT(DISTINCT ShipmentId)
        AS TrackedShipments,

    SUM
    (
        CASE
            WHEN EventSequence = 1
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END

    ) AS InitialTrackingEvents,

    SUM
    (
        CASE
            WHEN ReverseEventSequence = 1
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END

    ) AS LatestTrackingEvents,

    SUM
    (
        CASE
            WHEN EventType = 'STATUS_CHANGE'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END

    ) AS StatusChangeEvents,

    SUM
    (
        CASE
            WHEN EventType <> 'STATUS_CHANGE'
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END

    ) AS NonStatusChangeEvents,

    SUM
    (
        CASE
            WHEN IsCustomerVisible = 1
                THEN CAST(1 AS BIGINT)
            ELSE 0
        END

    ) AS CustomerVisibleEvents,

    MIN(EventAt) AS FirstTrackingEventAt,

    MAX(EventAt) AS LatestTrackingEventAt

FROM #TrackingSequence;

--------------------------------------------------
-- AUDIT SUMMARY
--------------------------------------------------

SELECT

    'Shipping Tracking Audit' AS AuditName,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount = 0
                THEN 1
            ELSE 0
        END

    ) AS PassedChecks,

    SUM
    (
        CASE
            WHEN FailedRecordCount > 0
                THEN 1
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
                WHEN FailedRecordCount = 0
                    THEN 1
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

    @CurrentDateTime AS AuditGeneratedAt

FROM #ShippingTrackingAudit;

--------------------------------------------------
-- CLEANUP
--------------------------------------------------

DROP TABLE #TrackingSequence;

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

        'SHIPPING_TRACKING',
        CheckId,
        'TRACKING',
        CheckName,
        Severity,
        FailedRecordCount,

        CASE
            WHEN FailedRecordCount = 0 THEN 'PASS'
            ELSE 'FAIL'
        END

    FROM #ShippingTrackingAudit;

END;

DROP TABLE #ShippingTrackingAudit;
GO