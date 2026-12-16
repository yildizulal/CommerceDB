USE CommerceDB;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS #TransferAuditResults;

CREATE TABLE #TransferAuditResults
(
    AuditId INT IDENTITY(1,1) PRIMARY KEY,

    AuditCode VARCHAR(30) NOT NULL UNIQUE,

    AuditName NVARCHAR(150) NOT NULL,

    Severity VARCHAR(20) NOT NULL,

    ViolationCount BIGINT NOT NULL,

    AuditDescription NVARCHAR(500) NOT NULL,

    CheckedAt DATETIME2 NOT NULL
        DEFAULT SYSUTCDATETIME()
);

GO

--------------------------------------------------
-- AUDIT 01: Transfer Header Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-001',
    'Transfer Header Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer numbers must be valid and unique, and transfer statuses must be supported.'

FROM dbo.StockTransfers AS ST

WHERE LEN(TRIM(ST.TransferNumber)) = 0

   OR ST.Status NOT IN
   (
       'PENDING',
       'APPROVED',
       'IN_TRANSIT',
       'COMPLETED',
       'CANCELLED'
   )

   OR EXISTS
   (
       SELECT 1

       FROM dbo.StockTransfers AS ST2

       WHERE ST2.TransferNumber = ST.TransferNumber

         AND ST2.TransferId <> ST.TransferId
   );

GO

--------------------------------------------------
-- AUDIT 02: Warehouse Relationship Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-002',
    'Warehouse Relationship Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Source and destination warehouses must exist and must be different.'

FROM dbo.StockTransfers AS ST

LEFT JOIN dbo.Warehouses AS SW
    ON ST.SourceWarehouseId = SW.WarehouseId

LEFT JOIN dbo.Warehouses AS DW
    ON ST.DestinationWarehouseId = DW.WarehouseId

WHERE SW.WarehouseId IS NULL

   OR DW.WarehouseId IS NULL

   OR ST.SourceWarehouseId =
      ST.DestinationWarehouseId;

GO

--------------------------------------------------
-- AUDIT 03: Transfer Item Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-003',
    'Transfer Item Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer item quantities and relationships must be valid.'

FROM dbo.StockTransferItems AS STI

LEFT JOIN dbo.StockTransfers AS ST
    ON STI.TransferId = ST.TransferId

LEFT JOIN dbo.Products AS P
    ON STI.ProductId = P.ProductId

WHERE STI.RequestedQuantity <= 0

   OR STI.ShippedQuantity < 0

   OR STI.ReceivedQuantity < 0

   OR STI.ShippedQuantity >
      STI.RequestedQuantity

   OR STI.ReceivedQuantity >
      STI.ShippedQuantity

   OR ST.TransferId IS NULL

   OR P.ProductId IS NULL;

GO

--------------------------------------------------
-- AUDIT 04: Transfer Item Existence
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-004',
    'Transfer Item Existence',
    'HIGH',

    COUNT_BIG(*),

    'Approved, shipped and completed transfers must contain at least one item.'

FROM dbo.StockTransfers AS ST

WHERE ST.Status IN
(
    'APPROVED',
    'IN_TRANSIT',
    'COMPLETED'
)

AND NOT EXISTS
(
    SELECT 1

    FROM dbo.StockTransferItems AS STI

    WHERE STI.TransferId = ST.TransferId
);

GO

--------------------------------------------------
-- AUDIT 05: Lifecycle Timestamp Integrity
--------------------------------------------------

DECLARE @AuditDate DATETIME2 = SYSUTCDATETIME();

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-005',
    'Lifecycle Timestamp Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer timestamps and lifecycle states must follow chronological order.'

FROM dbo.StockTransfers

WHERE RequestedAt > @AuditDate

   OR ApprovedAt < RequestedAt

   OR ShippedAt < ApprovedAt

   OR CompletedAt < ShippedAt

   OR CancelledAt < RequestedAt

   OR CancelledAt < ApprovedAt

   OR ApprovedAt > @AuditDate

   OR ShippedAt > @AuditDate

   OR CompletedAt > @AuditDate

   OR CancelledAt > @AuditDate

   OR
   (
       ApprovedAt IS NULL
       AND ApprovedByUserId IS NOT NULL
   )

   OR
   (
       ApprovedAt IS NOT NULL
       AND ApprovedByUserId IS NULL
   )

   OR
   (
       CompletedAt IS NULL
       AND CompletedByUserId IS NOT NULL
   )

   OR
   (
       CompletedAt IS NOT NULL
       AND CompletedByUserId IS NULL
   )

   OR
   (
       ShippedAt IS NOT NULL
       AND ApprovedAt IS NULL
   )

   OR
   (
       CompletedAt IS NOT NULL
       AND ShippedAt IS NULL
   )

   OR NOT
   (
       (
           Status = 'PENDING'

           AND ApprovedAt IS NULL
           AND ShippedAt IS NULL
           AND CompletedAt IS NULL
           AND CancelledAt IS NULL
       )

       OR
       (
           Status = 'APPROVED'

           AND ApprovedAt IS NOT NULL
           AND ShippedAt IS NULL
           AND CompletedAt IS NULL
           AND CancelledAt IS NULL
       )

       OR
       (
           Status = 'IN_TRANSIT'

           AND ApprovedAt IS NOT NULL
           AND ShippedAt IS NOT NULL
           AND CompletedAt IS NULL
           AND CancelledAt IS NULL
       )

       OR
       (
           Status = 'COMPLETED'

           AND ApprovedAt IS NOT NULL
           AND ShippedAt IS NOT NULL
           AND CompletedAt IS NOT NULL
           AND CancelledAt IS NULL
       )

       OR
       (
           Status = 'CANCELLED'

           AND CancelledAt IS NOT NULL
           AND ShippedAt IS NULL
           AND CompletedAt IS NULL
       )
   );

GO

--------------------------------------------------
-- AUDIT 06: Status Quantity Consistency
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-006',
    'Status Quantity Consistency',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer item quantities must match the current lifecycle status.'

FROM dbo.StockTransferItems AS STI

INNER JOIN dbo.StockTransfers AS ST
    ON STI.TransferId = ST.TransferId

WHERE
(
    ST.Status IN
    (
        'PENDING',
        'APPROVED',
        'CANCELLED'
    )

    AND
    (
        STI.ShippedQuantity <> 0

        OR STI.ReceivedQuantity <> 0
    )
)

OR
(
    ST.Status = 'IN_TRANSIT'

    AND
    (
        STI.ShippedQuantity <>
        STI.RequestedQuantity

        OR STI.ReceivedQuantity <> 0
    )
)

OR
(
    ST.Status = 'COMPLETED'

    AND
    (
        STI.ShippedQuantity <>
        STI.RequestedQuantity

        OR STI.ReceivedQuantity <>
           STI.ShippedQuantity
    )
);

GO

--------------------------------------------------
-- AUDIT 07: User Reference Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-007',
    'User Reference Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer actors must reference existing users.'

FROM dbo.StockTransfers AS ST

LEFT JOIN dbo.Users AS RU
    ON ST.RequestedByUserId = RU.UserId

LEFT JOIN dbo.Users AS AU
    ON ST.ApprovedByUserId = AU.UserId

LEFT JOIN dbo.Users AS CU
    ON ST.CompletedByUserId = CU.UserId

WHERE RU.UserId IS NULL

   OR
   (
       ST.ApprovedByUserId IS NOT NULL

       AND AU.UserId IS NULL
   )

   OR
   (
       ST.CompletedByUserId IS NOT NULL

       AND CU.UserId IS NULL
   );

GO

--------------------------------------------------
-- TRANSFER LEDGER RECONCILIATION
--------------------------------------------------

DROP TABLE IF EXISTS #TransferLedger;

;WITH TransferItems AS
(
    SELECT

        TransferId,
        ProductId,

        SUM(CAST(RequestedQuantity AS BIGINT))
            AS RequestedQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS ShippedQuantity,

        SUM(CAST(ReceivedQuantity AS BIGINT))
            AS ReceivedQuantity

    FROM dbo.StockTransferItems

    GROUP BY

        TransferId,
        ProductId
),

TransferMovements AS
(
    SELECT

        IM.ReferenceId AS TransferId,

        I.ProductId,

        SUM
        (
            CASE

                WHEN IM.MovementType = 'RESERVATION'

                    THEN CAST(IM.Quantity AS BIGINT)

                ELSE 0

            END

        ) AS ReservedMovementQuantity,

        SUM
        (
            CASE

                WHEN IM.MovementType = 'RELEASE'

                    THEN CAST(IM.Quantity AS BIGINT)

                ELSE 0

            END

        ) AS ReleasedMovementQuantity,

        SUM
        (
            CASE

                WHEN IM.MovementType = 'TRANSFER_OUT'

                    THEN CAST(IM.Quantity AS BIGINT)

                ELSE 0

            END

        ) AS OutgoingMovementQuantity,

        SUM
        (
            CASE

                WHEN IM.MovementType = 'TRANSFER_IN'

                    THEN CAST(IM.Quantity AS BIGINT)

                ELSE 0

            END

        ) AS IncomingMovementQuantity

    FROM dbo.InventoryMovements AS IM

    INNER JOIN dbo.Inventory AS I
        ON IM.InventoryId = I.InventoryId

    WHERE IM.ReferenceType = 'STOCK_TRANSFER'

    GROUP BY

        IM.ReferenceId,
        I.ProductId
)

SELECT

    ST.TransferId,
    ST.TransferNumber,
    ST.Status,

    ST.SourceWarehouseId,
    ST.DestinationWarehouseId,

    ST.ApprovedAt,

    TI.ProductId,

    TI.RequestedQuantity,
    TI.ShippedQuantity,
    TI.ReceivedQuantity,

    COALESCE(TM.ReservedMovementQuantity, 0)
        AS ReservedMovementQuantity,

    COALESCE(TM.ReleasedMovementQuantity, 0)
        AS ReleasedMovementQuantity,

    COALESCE(TM.OutgoingMovementQuantity, 0)
        AS OutgoingMovementQuantity,

    COALESCE(TM.IncomingMovementQuantity, 0)
        AS IncomingMovementQuantity,

    COALESCE(TM.ReservedMovementQuantity, 0) -

    COALESCE(TM.ReleasedMovementQuantity, 0)

        AS NetReservedQuantity,

    COALESCE(TM.OutgoingMovementQuantity, 0) -

    COALESCE(TM.IncomingMovementQuantity, 0)

        AS LedgerTransitQuantity,

    TI.ShippedQuantity - TI.ReceivedQuantity

        AS ExpectedTransitQuantity

INTO #TransferLedger

FROM TransferItems AS TI

INNER JOIN dbo.StockTransfers AS ST
    ON TI.TransferId = ST.TransferId

LEFT JOIN TransferMovements AS TM

    ON TI.TransferId = TM.TransferId

   AND TI.ProductId = TM.ProductId;

GO

SELECT *

FROM #TransferLedger

ORDER BY

    TransferId,
    ProductId;

GO

--------------------------------------------------
-- AUDIT 08: Reservation Reconciliation
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-008',
    'Reservation Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer reservation movements must match the approval lifecycle.'

FROM #TransferLedger

WHERE NetReservedQuantity < 0

   OR NetReservedQuantity <>

      CASE

          WHEN Status = 'APPROVED'

              THEN RequestedQuantity

          ELSE 0

      END

   OR ReservedMovementQuantity <>

      CASE

          WHEN ApprovedAt IS NOT NULL

              THEN RequestedQuantity

          ELSE 0

      END

   OR ReleasedMovementQuantity <>

      CASE

          WHEN ApprovedAt IS NOT NULL

           AND Status IN
           (
               'IN_TRANSIT',
               'COMPLETED',
               'CANCELLED'
           )

              THEN RequestedQuantity

          ELSE 0

      END;

GO

--------------------------------------------------
-- AUDIT 09: Shipment Reconciliation
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-009',
    'Shipment Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Shipped quantities must match TRANSFER_OUT movement quantities.'

FROM #TransferLedger

WHERE ShippedQuantity <>
      OutgoingMovementQuantity;

GO

--------------------------------------------------
-- AUDIT 10: Receipt Reconciliation
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-010',
    'Receipt Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Received quantities must match TRANSFER_IN movement quantities.'

FROM #TransferLedger

WHERE ReceivedQuantity <>
      IncomingMovementQuantity;

GO

--------------------------------------------------
-- AUDIT 11: Transit Stock Reconciliation
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-011',
    'Transit Stock Reconciliation',
    'CRITICAL',

    COUNT_BIG(*),

    'Transit quantities must match the movement ledger and transfer status.'

FROM #TransferLedger

WHERE LedgerTransitQuantity <>
      ExpectedTransitQuantity

   OR LedgerTransitQuantity < 0

   OR
   (
       Status <> 'IN_TRANSIT'

       AND LedgerTransitQuantity <> 0
   )

   OR
   (
       Status = 'IN_TRANSIT'

       AND LedgerTransitQuantity <= 0
   );

GO

--------------------------------------------------
-- AUDIT 12: Transfer Movement Reference Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-012',
    'Transfer Movement Reference Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Transfer movements must reference valid transfer items and corresponding warehouses.'

FROM dbo.InventoryMovements AS IM

LEFT JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

LEFT JOIN dbo.StockTransfers AS ST

    ON IM.ReferenceId = ST.TransferId

   AND IM.ReferenceType = 'STOCK_TRANSFER'

WHERE
(
    IM.ReferenceType = 'STOCK_TRANSFER'

    OR IM.MovementType IN
    (
        'TRANSFER_OUT',
        'TRANSFER_IN'
    )
)

AND
(
    I.InventoryId IS NULL

    OR ST.TransferId IS NULL

    OR IM.MovementType NOT IN
    (
        'RESERVATION',
        'RELEASE',
        'TRANSFER_OUT',
        'TRANSFER_IN'
    )

    OR NOT EXISTS
    (
        SELECT 1

        FROM dbo.StockTransferItems AS STI

        WHERE STI.TransferId = ST.TransferId

          AND STI.ProductId = I.ProductId
    )

    OR
    (
        IM.MovementType IN
        (
            'RESERVATION',
            'RELEASE',
            'TRANSFER_OUT'
        )

        AND I.WarehouseId <>
            ST.SourceWarehouseId
    )

    OR
    (
        IM.MovementType = 'TRANSFER_IN'

        AND I.WarehouseId <>
            ST.DestinationWarehouseId
    )
);

GO

--------------------------------------------------
-- AUDIT 13: Inventory Reservation Coverage
--------------------------------------------------

;WITH ActiveTransferReservations AS
(
    SELECT

        ProductId,

        SourceWarehouseId AS WarehouseId,

        SUM(RequestedQuantity)
            AS RequiredReservation

    FROM #TransferLedger

    WHERE Status = 'APPROVED'

    GROUP BY

        ProductId,
        SourceWarehouseId
)

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-013',
    'Inventory Reservation Coverage',
    'CRITICAL',

    COUNT_BIG(*),

    'Inventory reservations must cover all approved transfer requirements.'

FROM ActiveTransferReservations AS ATR

LEFT JOIN dbo.Inventory AS I

    ON ATR.ProductId = I.ProductId

   AND ATR.WarehouseId = I.WarehouseId

WHERE I.InventoryId IS NULL

   OR ATR.RequiredReservation >
      I.ReservedQuantity;

GO

--------------------------------------------------
-- AUDIT 14: Cancelled Transfer Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-014',
    'Cancelled Transfer Integrity',
    'CRITICAL',

    COUNT_BIG(*),

    'Cancelled transfers must have a cancellation reason and no outstanding reservations or shipments.'

FROM dbo.StockTransfers AS ST

WHERE
(
    ST.Status = 'CANCELLED'

    AND
    (
        ST.CancelledAt IS NULL

        OR ST.CancellationReason IS NULL

        OR LEN(TRIM(ST.CancellationReason)) = 0

        OR EXISTS
        (
            SELECT 1

            FROM #TransferLedger AS TL

            WHERE TL.TransferId = ST.TransferId

              AND
              (
                  TL.NetReservedQuantity <> 0

                  OR TL.ShippedQuantity <> 0

                  OR TL.ReceivedQuantity <> 0

                  OR TL.OutgoingMovementQuantity <> 0

                  OR TL.IncomingMovementQuantity <> 0
              )
        )
    )
)

OR
(
    ST.Status <> 'CANCELLED'

    AND
    (
        ST.CancelledAt IS NOT NULL

        OR ST.CancellationReason IS NOT NULL
    )
);

GO

--------------------------------------------------
-- AUDIT 15: Active Transfer Warehouse Integrity
--------------------------------------------------

INSERT INTO #TransferAuditResults
(
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,
    AuditDescription
)

SELECT

    'TRF-015',
    'Active Transfer Warehouse Integrity',
    'HIGH',

    COUNT_BIG(*),

    'Active transfers must use operational warehouses.'

FROM dbo.StockTransfers AS ST

INNER JOIN dbo.Warehouses AS SW
    ON ST.SourceWarehouseId = SW.WarehouseId

INNER JOIN dbo.Warehouses AS DW
    ON ST.DestinationWarehouseId = DW.WarehouseId

WHERE ST.Status IN
(
    'PENDING',
    'APPROVED',
    'IN_TRANSIT'
)

AND
(
    SW.IsActive = 0

    OR DW.IsActive = 0
);

GO

--------------------------------------------------
-- TRANSFER RECONCILIATION DETAIL REPORT
--------------------------------------------------

SELECT

    TL.TransferNumber,
    TL.Status,

    P.ProductName,

    SW.WarehouseName AS SourceWarehouse,

    DW.WarehouseName AS DestinationWarehouse,

    TL.RequestedQuantity,

    TL.ReservedMovementQuantity,

    TL.ReleasedMovementQuantity,

    TL.NetReservedQuantity,

    TL.ShippedQuantity,

    TL.OutgoingMovementQuantity,

    TL.ReceivedQuantity,

    TL.IncomingMovementQuantity,

    TL.LedgerTransitQuantity,

    CASE

        WHEN TL.ShippedQuantity =
             TL.OutgoingMovementQuantity

         AND TL.ReceivedQuantity =
             TL.IncomingMovementQuantity

         AND TL.LedgerTransitQuantity =
             TL.ExpectedTransitQuantity

         AND TL.NetReservedQuantity =

             CASE

                 WHEN TL.Status = 'APPROVED'

                     THEN TL.RequestedQuantity

                 ELSE 0

             END

            THEN 'PASS'

        ELSE 'FAIL'

    END AS ReconciliationStatus

FROM #TransferLedger AS TL

INNER JOIN dbo.Products AS P
    ON TL.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS SW
    ON TL.SourceWarehouseId = SW.WarehouseId

INNER JOIN dbo.Warehouses AS DW
    ON TL.DestinationWarehouseId = DW.WarehouseId

ORDER BY

    TL.TransferId,
    TL.ProductId;

GO

--------------------------------------------------
-- COMPANY TRANSFER LEDGER SUMMARY
--------------------------------------------------

SELECT

    COUNT(DISTINCT TransferId)
        AS TotalTransfers,

    COUNT_BIG(*)
        AS TotalTransferProductRecords,

    SUM(RequestedQuantity)
        AS TotalRequestedQuantity,

    SUM(ReservedMovementQuantity)
        AS TotalReservationMovements,

    SUM(ReleasedMovementQuantity)
        AS TotalReleaseMovements,

    SUM(NetReservedQuantity)
        AS ActiveTransferReservations,

    SUM(ShippedQuantity)
        AS TotalShippedQuantity,

    SUM(OutgoingMovementQuantity)
        AS TotalOutgoingMovements,

    SUM(ReceivedQuantity)
        AS TotalReceivedQuantity,

    SUM(IncomingMovementQuantity)
        AS TotalIncomingMovements,

    SUM(LedgerTransitQuantity)
        AS TotalTransitStock,

    SUM
    (
        CASE

            WHEN Status = 'CANCELLED'

                THEN RequestedQuantity

            ELSE 0

        END

    ) AS TotalCancelledQuantity

FROM #TransferLedger;

GO

--------------------------------------------------
-- CENTRALIZED TRANSFER AUDIT REPORT
--------------------------------------------------

SELECT

    AuditId,
    AuditCode,
    AuditName,
    Severity,
    ViolationCount,

    CASE

        WHEN ViolationCount = 0
            THEN 'PASS'

        WHEN Severity = 'WARNING'
            THEN 'WARNING'

        ELSE 'FAIL'

    END AS AuditStatus,

    AuditDescription,
    CheckedAt

FROM #TransferAuditResults

ORDER BY AuditId;

GO

--------------------------------------------------
-- TRANSFER AUDIT EXECUTIVE SUMMARY
--------------------------------------------------

;WITH AuditSummary AS
(
    SELECT

        COUNT(*) AS TotalAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount = 0

                    THEN 1

            END

        ) AS PassedAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                 AND Severity <> 'WARNING'

                    THEN 1

            END

        ) AS FailedAudits,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                 AND Severity = 'CRITICAL'

                    THEN 1

            END

        ) AS CriticalFailures,

        COUNT
        (
            CASE

                WHEN ViolationCount > 0

                 AND Severity = 'WARNING'

                    THEN 1

            END

        ) AS WarningAudits,

        COALESCE(SUM(ViolationCount), 0)
            AS TotalViolations

    FROM #TransferAuditResults
)

SELECT

    TotalAudits,
    PassedAudits,
    FailedAudits,
    CriticalFailures,
    WarningAudits,
    TotalViolations,

    CAST
    (
        PassedAudits * 100.0

        / NULLIF(TotalAudits, 0)

        AS DECIMAL(19, 2)

    ) AS AuditPassPercentage,

    CASE

        WHEN TotalAudits <> 15

            THEN 'INCOMPLETE_AUDIT'

        WHEN CriticalFailures > 0

            THEN 'CRITICAL'

        WHEN FailedAudits > 0

            THEN 'UNHEALTHY'

        WHEN WarningAudits > 0

            THEN 'HEALTHY_WITH_WARNINGS'

        ELSE 'HEALTHY'

    END AS TransferSystemStatus

FROM AuditSummary;

GO

--------------------------------------------------
-- SYNTHETIC TRANSFER LIFECYCLE TESTS
--------------------------------------------------

;WITH TestCases AS
(
    SELECT *

    FROM
    (
        VALUES

        -- Valid scenarios

        (1, 'PENDING',    10,  0,  0,  0, 'PASS'),
        (2, 'APPROVED',   10,  0,  0, 10, 'PASS'),
        (3, 'IN_TRANSIT', 10, 10,  0,  0, 'PASS'),
        (4, 'COMPLETED',  10, 10, 10,  0, 'PASS'),
        (5, 'CANCELLED',  10,  0,  0,  0, 'PASS'),

        -- Invalid scenarios

        (6, 'PENDING',    10,  0,  0, 10, 'FAIL'),
        (7, 'APPROVED',   10,  0,  0,  5, 'FAIL'),
        (8, 'IN_TRANSIT', 10,  5,  0,  0, 'FAIL'),
        (9, 'COMPLETED',  10, 10,  5,  0, 'FAIL'),
        (10,'CANCELLED',  10,  0,  0,  5, 'FAIL'),
        (11,'IN_TRANSIT', 10, 10,  0, 10, 'FAIL'),
        (12,'COMPLETED',  10, 10, 10,  5, 'FAIL'),
        (13,'CANCELLED',  10,  5,  0,  0, 'FAIL'),
        (14,'PENDING',     0,  0,  0,  0, 'FAIL'),
        (15,'APPROVED',   10,  0,  0, -5, 'FAIL')

    ) AS T
    (
        TestId,
        Status,
        RequestedQuantity,
        ShippedQuantity,
        ReceivedQuantity,
        NetReservedQuantity,
        ExpectedStatus
    )
),

ValidationResults AS
(
    SELECT

        TC.*,

        CASE

            WHEN RequestedQuantity <= 0

                THEN 'FAIL'

            WHEN Status = 'PENDING'

             AND ShippedQuantity = 0

             AND ReceivedQuantity = 0

             AND NetReservedQuantity = 0

                THEN 'PASS'

            WHEN Status = 'APPROVED'

             AND ShippedQuantity = 0

             AND ReceivedQuantity = 0

             AND NetReservedQuantity =
                 RequestedQuantity

                THEN 'PASS'

            WHEN Status = 'IN_TRANSIT'

             AND ShippedQuantity =
                 RequestedQuantity

             AND ReceivedQuantity = 0

             AND NetReservedQuantity = 0

                THEN 'PASS'

            WHEN Status = 'COMPLETED'

             AND ShippedQuantity =
                 RequestedQuantity

             AND ReceivedQuantity =
                 ShippedQuantity

             AND NetReservedQuantity = 0

                THEN 'PASS'

            WHEN Status = 'CANCELLED'

             AND ShippedQuantity = 0

             AND ReceivedQuantity = 0

             AND NetReservedQuantity = 0

                THEN 'PASS'

            ELSE 'FAIL'

        END AS ActualStatus

    FROM TestCases AS TC
)

SELECT

    TestId,
    Status,

    RequestedQuantity,
    ShippedQuantity,
    ReceivedQuantity,
    NetReservedQuantity,

    ExpectedStatus,
    ActualStatus,

    CASE

        WHEN ExpectedStatus = ActualStatus

            THEN 'PASS'

        ELSE 'FAIL'

    END AS TestResult

FROM ValidationResults

ORDER BY TestId;

GO

--------------------------------------------------
-- FINAL DATA PROTECTION
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalPhysicalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReservedStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailableStock

FROM dbo.Inventory;

GO

SELECT COUNT_BIG(*) AS TotalInventoryMovements
FROM dbo.InventoryMovements;

GO

SELECT COUNT_BIG(*) AS TotalStockTransfers
FROM dbo.StockTransfers;

GO

SELECT COUNT_BIG(*) AS TotalStockTransferItems
FROM dbo.StockTransferItems;

GO

SELECT

    @@TRANCOUNT AS OpenTransactions,

    XACT_STATE() AS TransactionState;

GO


--------------------------------------------------
-- EXPORT TO CENTRAL AUDIT
--------------------------------------------------

IF OBJECT_ID('tempdb..#CentralAuditResults') IS NOT NULL
BEGIN

    INSERT INTO #CentralAuditResults
    (
        AuditModule,
        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt
    )

    SELECT

        'TRANSFER',

        AuditCode,
        AuditName,
        Severity,
        ViolationCount,
        AuditDescription,
        CheckedAt

    FROM #TransferAuditResults;

END;

GO