USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPMENT TRACKING HISTORY SEED DATA
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedCount INT;


    --------------------------------------------------
    -- EXPECTED SHIPMENTS
    --------------------------------------------------

    DECLARE @ShipmentSeed TABLE
    (
        ShipmentNumber NVARCHAR(50) PRIMARY KEY,

        ExpectedStatus VARCHAR(25)
            COLLATE Latin1_General_100_BIN2,

        ExpectedEventCount INT
    );


    INSERT INTO @ShipmentSeed
    VALUES

        (N'SHP-0001', 'PENDING', 1),

        (N'SHP-0002', 'PREPARING', 2),

        (N'SHP-0003', 'IN_TRANSIT', 5),

        (N'SHP-0004', 'DELIVERED', 6),

        (N'SHP-0005', 'DELIVERED', 6),

        (N'SHP-0006', 'CANCELLED', 2),

        (N'SHP-0007', 'DELIVERED', 6),

        (N'SHP-0008', 'DELIVERED', 6),

        (N'SHP-0009', 'RETURNED', 8);


    --------------------------------------------------
    -- VALIDATE SHIPMENTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS SS

        LEFT JOIN dbo.Shipments AS S
            WITH (UPDLOCK, HOLDLOCK)

            ON S.ShipmentNumber =
               SS.ShipmentNumber

        WHERE S.ShipmentId IS NULL

           OR S.ShipmentStatus <>
              SS.ExpectedStatus
    )
    BEGIN

        THROW 51001,
            'Shipment is missing or has an unexpected status.',
            1;

    END;


    --------------------------------------------------
    -- PREPARE TRACKING HISTORY
    --------------------------------------------------

    DECLARE @HistorySeed TABLE
    (
        ShipmentId BIGINT NOT NULL,

        EventSequence INT NOT NULL,

        PreviousStatus VARCHAR(25)
            COLLATE Latin1_General_100_BIN2 NULL,

        NewStatus VARCHAR(25)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        EventDescription NVARCHAR(500) NOT NULL,

        Reason NVARCHAR(500) NULL,

        EventAt DATETIME2(0) NOT NULL,

        PRIMARY KEY
        (
            ShipmentId,
            EventSequence
        )
    );


    --------------------------------------------------
    -- GENERATE HISTORICAL STATUS EVENTS
    --------------------------------------------------

    ;WITH ShipmentEvents AS
    (
        SELECT

            S.ShipmentId,

            E.EventSequence,

            E.NewStatus,

            E.EventDescription,

            E.Reason,

            E.EventAt

        FROM dbo.Shipments AS S

        INNER JOIN @ShipmentSeed AS SS
            ON SS.ShipmentNumber =
               S.ShipmentNumber

        CROSS APPLY
        (
            VALUES

            --------------------------------------------------
            -- 01. SHIPMENT CREATED
            --------------------------------------------------

            (
                1,

                'PENDING',

                N'Shipment created successfully.',

                CAST(NULL AS NVARCHAR(500)),

                S.CreatedAt
            ),


            --------------------------------------------------
            -- 02. PREPARING
            --------------------------------------------------

            (
                2,

                'PREPARING',

                N'Shipment is being prepared at the warehouse.',

                NULL,

                S.PreparingAt
            ),


            --------------------------------------------------
            -- 03. READY TO SHIP
            --------------------------------------------------

            (
                3,

                'READY_TO_SHIP',

                N'Shipment is packed and ready for carrier pickup.',

                NULL,

                S.ReadyToShipAt
            ),


            --------------------------------------------------
            -- 04. SHIPPED
            --------------------------------------------------

            (
                4,

                'SHIPPED',

                N'Shipment handed over to the shipping carrier.',

                NULL,

                S.ShippedAt
            ),


            --------------------------------------------------
            -- 05. IN TRANSIT
            --------------------------------------------------

            (
                5,

                'IN_TRANSIT',

                N'Shipment is in transit to its destination.',

                NULL,

                S.InTransitAt
            ),


            --------------------------------------------------
            -- 06. OUT FOR DELIVERY
            --------------------------------------------------

            (
                6,

                'OUT_FOR_DELIVERY',

                N'Shipment is out for final delivery.',

                NULL,

                S.OutForDeliveryAt
            ),


            --------------------------------------------------
            -- 07. DELIVERED
            --------------------------------------------------

            (
                7,

                'DELIVERED',

                N'Shipment delivered successfully to the recipient.',

                NULL,

                S.DeliveredAt
            ),


            --------------------------------------------------
            -- 08. RETURNING
            --------------------------------------------------

            (
                8,

                'RETURNING',

                N'Shipment is being returned to the warehouse.',

                S.ReturnReason,

                S.ReturningAt
            ),


            --------------------------------------------------
            -- 09. RETURNED
            --------------------------------------------------

            (
                9,

                'RETURNED',

                N'Returned shipment received at the warehouse.',

                S.ReturnReason,

                S.ReturnedAt
            ),


            --------------------------------------------------
            -- 10. CANCELLED
            --------------------------------------------------

            (
                10,

                'CANCELLED',

                N'Shipment cancelled before dispatch.',

                S.CancellationReason,

                S.CancelledAt
            )

        ) AS E
        (
            EventSequence,
            NewStatus,
            EventDescription,
            Reason,
            EventAt
        )

        WHERE E.EventAt IS NOT NULL
    )


    INSERT INTO @HistorySeed
    (
        ShipmentId,
        EventSequence,
        PreviousStatus,
        NewStatus,
        EventDescription,
        Reason,
        EventAt
    )

    SELECT

        ShipmentId,

        EventSequence,

        LAG(NewStatus) OVER
        (
            PARTITION BY ShipmentId

            ORDER BY EventSequence
        ),

        NewStatus,

        EventDescription,

        Reason,

        EventAt

    FROM ShipmentEvents;


    --------------------------------------------------
    -- VALIDATE EXPECTED EVENT COUNTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS SS

        INNER JOIN dbo.Shipments AS S
            ON S.ShipmentNumber =
               SS.ShipmentNumber

        LEFT JOIN @HistorySeed AS H
            ON H.ShipmentId = S.ShipmentId

        GROUP BY
            S.ShipmentId,
            SS.ExpectedEventCount

        HAVING COUNT(H.EventSequence) <>
               SS.ExpectedEventCount
    )
    BEGIN

        THROW 51002,
            'Unexpected tracking history event count.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE EVENT CHRONOLOGY
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM
        (
            SELECT

                EventAt,

                LAG(EventAt) OVER
                (
                    PARTITION BY ShipmentId

                    ORDER BY EventSequence
                ) AS PreviousEventAt

            FROM @HistorySeed

        ) AS H

        WHERE H.EventAt < H.PreviousEventAt

           OR H.EventAt > @Now
    )
    BEGIN

        THROW 51003,
            'Invalid shipment event chronology.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE FINAL SHIPMENT STATUS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Shipments AS S

        INNER JOIN @ShipmentSeed AS SS
            ON SS.ShipmentNumber =
               S.ShipmentNumber

        CROSS APPLY
        (
            SELECT TOP (1)

                H.NewStatus

            FROM @HistorySeed AS H

            WHERE H.ShipmentId = S.ShipmentId

            ORDER BY H.EventSequence DESC

        ) AS LastEvent

        WHERE LastEvent.NewStatus <>
              S.ShipmentStatus
    )
    BEGIN

        THROW 51004,
            'Final tracking event does not match shipment status.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE EXISTING HISTORY
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.ShipmentTrackingHistory AS T

        INNER JOIN dbo.Shipments AS S
            ON S.ShipmentId = T.ShipmentId

        INNER JOIN @ShipmentSeed AS SS
            ON SS.ShipmentNumber =
               S.ShipmentNumber

        WHERE T.EventType = 'STATUS_CHANGE'

          AND NOT EXISTS
          (
              SELECT 1

              FROM @HistorySeed AS H

              WHERE H.ShipmentId =
                    T.ShipmentId

                AND H.NewStatus =
                    T.NewStatus

                AND
                (
                    H.PreviousStatus =
                    T.PreviousStatus

                    OR
                    (
                        H.PreviousStatus IS NULL

                        AND T.PreviousStatus IS NULL
                    )
                )

                AND H.EventAt = T.EventAt
          )
    )
    BEGIN

        THROW 51005,
            'Existing tracking history differs from seed data.',
            1;

    END;


    --------------------------------------------------
    -- INSERT TRACKING HISTORY IN SEQUENCE
    --------------------------------------------------

    DECLARE @EventSequence INT = 1;

    SET @InsertedCount = 0;


    WHILE @EventSequence <= 10

    BEGIN

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,
            PreviousStatus,
            NewStatus,
            EventType,
            EventSource,
            Country,
            City,
            District,
            LocationName,
            EventDescription,
            Reason,
            CarrierEventCode,
            ExternalEventId,
            IsCustomerVisible,
            ChangedByUserId,
            EventAt,
            CreatedAt
        )

        SELECT

            H.ShipmentId,

            H.PreviousStatus,

            H.NewStatus,

            'STATUS_CHANGE',

            'SYSTEM',

            NULL,

            NULL,

            NULL,

            NULL,

            H.EventDescription,

            H.Reason,

            NULL,

            NULL,

            1,

            NULL,

            H.EventAt,

            @Now

        FROM @HistorySeed AS H

        WHERE H.EventSequence = @EventSequence

          AND NOT EXISTS
          (
              SELECT 1

              FROM dbo.ShipmentTrackingHistory AS T
                  WITH (UPDLOCK, HOLDLOCK)

              WHERE T.ShipmentId =
                    H.ShipmentId

                AND T.EventType =
                    'STATUS_CHANGE'

                AND T.NewStatus =
                    H.NewStatus

                AND T.EventAt =
                    H.EventAt

                AND
                (
                    T.PreviousStatus =
                    H.PreviousStatus

                    OR
                    (
                        T.PreviousStatus IS NULL

                        AND H.PreviousStatus IS NULL
                    )
                )
          );


        SET @InsertedCount =
            @InsertedCount + @@ROWCOUNT;


        SET @EventSequence =
            @EventSequence + 1;

    END;


    --------------------------------------------------
    -- VALIDATE FINAL HISTORY COUNTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS SS

        INNER JOIN dbo.Shipments AS S
            ON S.ShipmentNumber =
               SS.ShipmentNumber

        LEFT JOIN dbo.ShipmentTrackingHistory AS T

            ON T.ShipmentId = S.ShipmentId

           AND T.EventType = 'STATUS_CHANGE'

        GROUP BY
            S.ShipmentId,
            SS.ExpectedEventCount

        HAVING COUNT(T.ShipmentTrackingHistoryId)
               <> SS.ExpectedEventCount
    )
    BEGIN

        THROW 51006,
            'Final tracking history count is inconsistent.',
            1;

    END;


    --------------------------------------------------
    -- COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;


    --------------------------------------------------
    -- SEED RESULT
    --------------------------------------------------

    SELECT

        @InsertedCount AS InsertedTrackingEventCount,

        (
            SELECT COUNT(*)

            FROM dbo.ShipmentTrackingHistory

        ) AS TotalTrackingEventCount,

        'SUCCESS' AS SeedStatus;


    PRINT 'Shipment tracking history seeded successfully.';


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;

GO