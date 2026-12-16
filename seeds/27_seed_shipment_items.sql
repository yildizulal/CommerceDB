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
-- SHIPMENT ITEMS SEED DATA
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedCount INT;


    --------------------------------------------------
    -- EXPECTED SHIPMENT NUMBERS
    --------------------------------------------------

    DECLARE @ShipmentSeed TABLE
    (
        ShipmentNumber NVARCHAR(50) PRIMARY KEY
    );

    INSERT INTO @ShipmentSeed
    VALUES
        (N'SHP-0001'),
        (N'SHP-0002'),
        (N'SHP-0003'),
        (N'SHP-0004'),
        (N'SHP-0005'),
        (N'SHP-0006'),
        (N'SHP-0007'),
        (N'SHP-0008'),
        (N'SHP-0009');


    --------------------------------------------------
    -- VALIDATE SHIPMENT EXISTENCE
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
    )
    BEGIN

        THROW 51001,
            'One or more seed shipments do not exist.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE ORDER ITEM AVAILABILITY
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Shipments AS S

        INNER JOIN @ShipmentSeed AS SS
            ON SS.ShipmentNumber =
               S.ShipmentNumber

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            WHERE OI.OrderId = S.OrderId

              AND OI.WarehouseId = S.WarehouseId
        )
    )
    BEGIN

        THROW 51002,
            'Shipment has no matching order items.',
            1;

    END;


    --------------------------------------------------
    -- PREPARE SHIPMENT ITEM DATA
    --------------------------------------------------

    DECLARE @ItemSeed TABLE
    (
        ShipmentId BIGINT NOT NULL,

        OrderItemId BIGINT NOT NULL,

        OrderId BIGINT NOT NULL,

        WarehouseId INT NOT NULL,

        Quantity INT NOT NULL,

        ShippedQuantity INT NOT NULL,

        DeliveredQuantity INT NOT NULL,

        ReturnedQuantity INT NOT NULL,

        CreatedAt DATETIME2(0) NOT NULL,

        PRIMARY KEY
        (
            ShipmentId,
            OrderItemId
        )
    );


    INSERT INTO @ItemSeed
    (
        ShipmentId,
        OrderItemId,
        OrderId,
        WarehouseId,
        Quantity,
        ShippedQuantity,
        DeliveredQuantity,
        ReturnedQuantity,
        CreatedAt
    )

    SELECT

        S.ShipmentId,

        OI.OrderItemId,

        S.OrderId,

        S.WarehouseId,

        OI.Quantity,


        --------------------------------------------------
        -- SHIPPED QUANTITY
        --------------------------------------------------

        CASE

            WHEN S.ShippedAt IS NOT NULL

                THEN OI.ShippedQuantity

            ELSE 0

        END,


        --------------------------------------------------
        -- DELIVERED QUANTITY
        --------------------------------------------------

        CASE

            WHEN S.DeliveredAt IS NOT NULL

                THEN OI.ShippedQuantity

            ELSE 0

        END,


        --------------------------------------------------
        -- RETURNED QUANTITY
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'RETURNED'

                THEN OI.ReturnedQuantity

            ELSE 0

        END,


        S.CreatedAt

    FROM dbo.Shipments AS S

    INNER JOIN @ShipmentSeed AS SS
        ON SS.ShipmentNumber =
           S.ShipmentNumber

    INNER JOIN dbo.OrderItems AS OI
        WITH (UPDLOCK, HOLDLOCK)

        ON OI.OrderId = S.OrderId

       AND OI.WarehouseId = S.WarehouseId;


    --------------------------------------------------
    -- VALIDATE EXPECTED SEED DATA
    --------------------------------------------------

    IF
    (
        SELECT COUNT(*)
        FROM @ItemSeed
    ) <> 12

    OR
    (
        SELECT SUM(CAST(Quantity AS BIGINT))
        FROM @ItemSeed
    ) <> 18

    BEGIN

        THROW 51003,
            'Unexpected shipment item count or quantity.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE SHIPMENT QUANTITIES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ItemSeed AS I

        INNER JOIN dbo.Shipments AS S
            ON S.ShipmentId = I.ShipmentId

        WHERE

            (
                S.ShippedAt IS NOT NULL

                AND I.ShippedQuantity <> I.Quantity
            )

            OR

            (
                S.ShipmentStatus = 'RETURNED'

                AND I.ReturnedQuantity <>
                    I.ShippedQuantity
            )

            OR

            (
                S.ShippedAt IS NULL

                AND
                (
                    I.ShippedQuantity <> 0

                    OR I.DeliveredQuantity <> 0

                    OR I.ReturnedQuantity <> 0
                )
            )
    )
    BEGIN

        THROW 51004,
            'Shipment quantities are inconsistent.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE EXISTING SEED RECORDS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ItemSeed AS I

        INNER JOIN dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

            ON SI.ShipmentId = I.ShipmentId

           AND SI.OrderItemId = I.OrderItemId

        WHERE SI.Quantity <> I.Quantity

           OR SI.ShippedQuantity <>
              I.ShippedQuantity

           OR SI.DeliveredQuantity <>
              I.DeliveredQuantity

           OR SI.ReturnedQuantity <>
              I.ReturnedQuantity
    )
    BEGIN

        THROW 51005,
            'Existing shipment items differ from seed data.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE TOTAL ORDER ITEM ALLOCATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderItems AS OI

        INNER JOIN
        (
            SELECT DISTINCT OrderItemId
            FROM @ItemSeed
        ) AS T

            ON T.OrderItemId = OI.OrderItemId

        OUTER APPLY
        (
            SELECT

                COALESCE
                (
                    SUM(CAST(SI.Quantity AS BIGINT)),
                    0
                ) AS ExistingQuantity

            FROM dbo.ShipmentItems AS SI
                WITH (UPDLOCK, HOLDLOCK)

            INNER JOIN dbo.Shipments AS S
                ON S.ShipmentId = SI.ShipmentId

            WHERE SI.OrderItemId = OI.OrderItemId

              AND S.ShipmentStatus <> 'CANCELLED'

        ) AS E

        OUTER APPLY
        (
            SELECT

                COALESCE
                (
                    SUM(CAST(I.Quantity AS BIGINT)),
                    0
                ) AS NewQuantity

            FROM @ItemSeed AS I

            INNER JOIN dbo.Shipments AS S
                ON S.ShipmentId = I.ShipmentId

            WHERE I.OrderItemId = OI.OrderItemId

              AND S.ShipmentStatus <> 'CANCELLED'

              AND NOT EXISTS
              (
                  SELECT 1

                  FROM dbo.ShipmentItems AS SI

                  WHERE SI.ShipmentId =
                        I.ShipmentId

                    AND SI.OrderItemId =
                        I.OrderItemId
              )

        ) AS N

        WHERE E.ExistingQuantity + N.NewQuantity
              > OI.Quantity
    )
    BEGIN

        THROW 51006,
            'Shipment allocation exceeds ordered quantity.',
            1;

    END;


    --------------------------------------------------
    -- INSERT MISSING SHIPMENT ITEMS
    --------------------------------------------------

    INSERT INTO dbo.ShipmentItems
    (
        ShipmentId,
        OrderItemId,
        OrderId,
        WarehouseId,
        Quantity,
        ShippedQuantity,
        DeliveredQuantity,
        ReturnedQuantity,
        UnitWeightKg,
        Notes,
        CreatedAt,
        UpdatedAt
    )

    SELECT

        I.ShipmentId,

        I.OrderItemId,

        I.OrderId,

        I.WarehouseId,

        I.Quantity,

        I.ShippedQuantity,

        I.DeliveredQuantity,

        I.ReturnedQuantity,

        NULL AS UnitWeightKg,

        N'Historical shipment item linked to existing order data.',

        I.CreatedAt,

        @Now

    FROM @ItemSeed AS I

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.ShipmentItems AS SI
            WITH (UPDLOCK, HOLDLOCK)

        WHERE SI.ShipmentId = I.ShipmentId

          AND SI.OrderItemId = I.OrderItemId
    );


    SET @InsertedCount = @@ROWCOUNT;


    --------------------------------------------------
    -- COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;


    --------------------------------------------------
    -- SEED RESULT
    --------------------------------------------------

    SELECT

        @InsertedCount AS InsertedShipmentItemCount,

        (
            SELECT COUNT(*)
            FROM dbo.ShipmentItems
        ) AS TotalShipmentItemCount,

        'SUCCESS' AS SeedStatus;


    PRINT 'Shipment items seeded successfully.';


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    THROW;

END CATCH;

GO