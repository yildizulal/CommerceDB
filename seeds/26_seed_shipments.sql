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
-- SHIPMENTS SEED DATA
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedCount INT;


    --------------------------------------------------
    -- SHIPMENT SEED TABLE
    --------------------------------------------------

    DECLARE @ShipmentSeed TABLE
    (
        ShipmentNumber NVARCHAR(50) PRIMARY KEY,

        OrderNumber NVARCHAR(50) NOT NULL,

        WarehouseId INT NOT NULL,

        CarrierCode VARCHAR(30)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        MethodCode VARCHAR(30)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        ShipmentStatus VARCHAR(25)
            COLLATE Latin1_General_100_BIN2 NOT NULL,

        PackageCount INT NOT NULL,

        PackageWeightKg DECIMAL(10,3) NOT NULL,

        ActualShippingCost DECIMAL(19,2) NULL,

        IsCashOnDelivery BIT NOT NULL
    );


    --------------------------------------------------
    -- SHIPMENT SCENARIOS
    --------------------------------------------------

    INSERT INTO @ShipmentSeed
    VALUES

    (
        N'SHP-0001', N'ORD-0002', 4,
        'BRT', 'IT_STANDARD',
        'PENDING',
        1, 4.500, NULL, 0
    ),

    (
        N'SHP-0002', N'ORD-0003', 1,
        'YURTICI', 'TR_STANDARD',
        'PREPARING',
        1, 2.000, NULL, 0
    ),

    (
        N'SHP-0003', N'ORD-0004', 4,
        'GLS', 'IT_STANDARD',
        'IN_TRANSIT',
        1, 6.500, 457.50, 0
    ),

    (
        N'SHP-0004', N'ORD-0005', 1,
        'YURTICI', 'TR_STANDARD',
        'DELIVERED',
        1, 2.500, 137.50, 1
    ),

    (
        N'SHP-0005', N'ORD-0006', 4,
        'BRT', 'IT_STANDARD',
        'DELIVERED',
        3, 18.500, 990.00, 0
    ),

    (
        N'SHP-0006', N'ORD-0007', 1,
        'ARAS', 'TR_STANDARD',
        'CANCELLED',
        1, 3.000, NULL, 0
    ),

    (
        N'SHP-0007', N'ORD-0008', 4,
        'BRT', 'IT_STANDARD',
        'DELIVERED',
        2, 6.000, 490.00, 0
    ),

    (
        N'SHP-0008', N'ORD-0008', 5,
        'GLS', 'IT_STANDARD',
        'DELIVERED',
        2, 12.500, 667.50, 0
    ),

    (
        N'SHP-0009', N'ORD-0009', 1,
        'YURTICI', 'TR_STANDARD',
        'RETURNED',
        1, 1.200, 118.00, 0
    );


    --------------------------------------------------
    -- VALIDATE ORDER AND WAREHOUSE
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS S

        LEFT JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        LEFT JOIN dbo.Warehouses AS W
            ON W.WarehouseId = S.WarehouseId

        WHERE O.OrderId IS NULL

           OR W.WarehouseId IS NULL

           OR W.IsActive = 0

           OR NOT EXISTS
           (
               SELECT 1

               FROM dbo.OrderItems AS OI

               WHERE OI.OrderId = O.OrderId

                 AND OI.WarehouseId = S.WarehouseId
           )
    )
    BEGIN

        THROW 51001,
            'Invalid order or warehouse in shipment seed.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE SHIPPING METHODS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS S

        INNER JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        LEFT JOIN dbo.ShippingCarriers AS C
            ON C.CarrierCode = S.CarrierCode

        LEFT JOIN dbo.ShippingMethods AS M
            ON M.ShippingCarrierId =
               C.ShippingCarrierId

           AND M.MethodCode = S.MethodCode

        WHERE M.ShippingMethodId IS NULL

           OR C.IsActive = 0

           OR M.IsActive = 0

           OR M.CurrencyCode <>
              O.CurrencyCode COLLATE Latin1_General_100_BIN2

           OR M.ShippingScope NOT IN
              ('DOMESTIC', 'BOTH')

           OR C.SupportsDomesticShipping = 0

           OR
           (
               M.MaximumWeightKg IS NOT NULL

               AND S.PackageWeightKg >
                   M.MaximumWeightKg
           )

           OR
           (
               S.IsCashOnDelivery = 1

               AND
               (
                   M.SupportsCashOnDelivery = 0

                   OR C.SupportsCashOnDelivery = 0
               )
           )
    )
    BEGIN

        THROW 51002,
            'Invalid or incompatible shipping method.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE ORDER STATUS COMPATIBILITY
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS S

        INNER JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        WHERE NOT
        (
            (
                S.ShipmentStatus = 'PENDING'

                AND O.OrderStatus = 'CONFIRMED'
            )

            OR

            (
                S.ShipmentStatus = 'PREPARING'

                AND O.OrderStatus = 'PROCESSING'
            )

            OR

            (
                S.ShipmentStatus = 'IN_TRANSIT'

                AND O.OrderStatus = 'SHIPPED'
            )

            OR

            (
                S.ShipmentStatus = 'DELIVERED'

                AND O.OrderStatus IN
                    ('DELIVERED', 'COMPLETED')
            )

            OR

            (
                S.ShipmentStatus = 'CANCELLED'

                AND O.OrderStatus = 'CANCELLED'
            )

            OR

            (
                S.ShipmentStatus = 'RETURNED'

                AND O.OrderStatus = 'RETURNED'
            )
        )
    )
    BEGIN

        THROW 51003,
            'Shipment status is incompatible with order status.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE SHIPPING ADDRESS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS S

        INNER JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        LEFT JOIN dbo.OrderAddresses AS A
            ON A.OrderId = O.OrderId

           AND A.AddressType = 'SHIPPING'

        WHERE A.OrderAddressId IS NULL
    )
    BEGIN

        THROW 51004,
            'Order shipping address is missing.',
            1;

    END;


    --------------------------------------------------
    -- VALIDATE CASH ON DELIVERY PAYMENT
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ShipmentSeed AS S

        INNER JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        WHERE S.IsCashOnDelivery = 1

          AND NOT EXISTS
          (
              SELECT 1

              FROM dbo.Payments AS P

              INNER JOIN dbo.PaymentMethods AS PM
                  ON PM.PaymentMethodId =
                     P.PaymentMethodId

              WHERE P.OrderId = O.OrderId

                AND PM.PaymentMethodCode =
                    'CASH_ON_DELIVERY'

                AND P.CapturedAmount = O.TotalAmount
          )
    )
    BEGIN

        THROW 51005,
            'Cash on delivery payment is missing.',
            1;

    END;


    --------------------------------------------------
    -- PREPARE SHIPMENT DATA
    --------------------------------------------------

    ;WITH ShipmentData AS
    (
        SELECT

            S.*,

            O.OrderId,

            O.CurrencyCode,

            O.ShippingAmount,

            O.TotalAmount,

            O.OrderDate,

            O.ConfirmedAt,

            O.ProcessingAt,

            O.ShippedAt AS OrderShippedAt,

            O.DeliveredAt AS OrderDeliveredAt,

            O.ReturnedAt AS OrderReturnedAt,

            O.CancelledAt AS OrderCancelledAt,

            O.CancellationReason AS OrderCancellationReason,

            M.ShippingMethodId,

            M.MinimumDeliveryDays,

            M.MaximumDeliveryDays,

            M.RequiresSignature,

            A.RecipientName,

            ROW_NUMBER() OVER
            (
                PARTITION BY O.OrderId

                ORDER BY S.ShipmentNumber

            ) AS ShipmentSequence

        FROM @ShipmentSeed AS S

        INNER JOIN dbo.Orders AS O
            ON O.OrderNumber = S.OrderNumber

        INNER JOIN dbo.ShippingCarriers AS C
            ON C.CarrierCode = S.CarrierCode

        INNER JOIN dbo.ShippingMethods AS M
            ON M.ShippingCarrierId =
               C.ShippingCarrierId

           AND M.MethodCode = S.MethodCode

        INNER JOIN dbo.OrderAddresses AS A
            ON A.OrderId = O.OrderId

           AND A.AddressType = 'SHIPPING'
    )


    --------------------------------------------------
    -- INSERT SHIPMENTS
    --------------------------------------------------

    INSERT INTO dbo.Shipments
    (
        ShipmentNumber,
        OrderId,
        WarehouseId,
        ShippingMethodId,
        ShipmentStatus,
        TrackingNumber,
        ShippingScope,
        CurrencyCode,
        PackageCount,
        PackageWeightKg,
        ShippingCharge,
        ActualShippingCost,
        IsCashOnDelivery,
        CashOnDeliveryAmount,
        RequiresSignature,
        EstimatedDeliveryStartDate,
        EstimatedDeliveryEndDate,
        DeliveredTo,
        CancellationReason,
        ReturnReason,
        Notes,
        CreatedByUserId,
        ShippedByUserId,
        CreatedAt,
        PreparingAt,
        ReadyToShipAt,
        ShippedAt,
        InTransitAt,
        DeliveredAt,
        ReturningAt,
        ReturnedAt,
        CancelledAt,
        UpdatedAt
    )

    SELECT

        S.ShipmentNumber,

        S.OrderId,

        S.WarehouseId,

        S.ShippingMethodId,

        S.ShipmentStatus,


        --------------------------------------------------
        -- DEMO TRACKING NUMBER
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus IN
            (
                'IN_TRANSIT',
                'DELIVERED',
                'RETURNED'
            )

            THEN CONCAT
            (
                N'DEMO-',
                S.CarrierCode,
                N'-',
                S.ShipmentNumber
            )

            ELSE NULL

        END,


        'DOMESTIC',

        S.CurrencyCode,

        S.PackageCount,

        S.PackageWeightKg,


        --------------------------------------------------
        -- SHIPPING CHARGE ALLOCATION
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'CANCELLED'
                THEN 0

            WHEN S.ShipmentSequence = 1
                THEN S.ShippingAmount

            ELSE 0

        END,


        S.ActualShippingCost,

        S.IsCashOnDelivery,


        CASE

            WHEN S.IsCashOnDelivery = 1
                THEN S.TotalAmount

            ELSE 0

        END,


        S.RequiresSignature,


        --------------------------------------------------
        -- ESTIMATED DELIVERY DATES
        --------------------------------------------------

        CASE

            WHEN S.OrderShippedAt IS NOT NULL

            THEN DATEADD
            (
                DAY,
                S.MinimumDeliveryDays,
                CAST(S.OrderShippedAt AS DATE)
            )

            ELSE NULL

        END,


        CASE

            WHEN S.OrderShippedAt IS NOT NULL

            THEN DATEADD
            (
                DAY,
                S.MaximumDeliveryDays,
                CAST(S.OrderShippedAt AS DATE)
            )

            ELSE NULL

        END,


        --------------------------------------------------
        -- DELIVERY RECIPIENT
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus IN
                ('DELIVERED', 'RETURNED')

            THEN S.RecipientName

            ELSE NULL

        END,


        --------------------------------------------------
        -- CANCELLATION REASON
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'CANCELLED'

            THEN COALESCE
            (
                S.OrderCancellationReason,
                N'Order cancelled before shipment.'
            )

            ELSE NULL

        END,


        --------------------------------------------------
        -- RETURN REASON
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'RETURNED'

            THEN N'Customer returned the delivered order.'

            ELSE NULL

        END,


        N'Historical demo shipment. Inventory movements are not repeated.',

        3,


        CASE

            WHEN S.OrderShippedAt IS NOT NULL
                THEN 3

            ELSE NULL

        END,


        --------------------------------------------------
        -- CREATED AT
        --------------------------------------------------

        COALESCE
        (
            S.ConfirmedAt,
            S.OrderDate
        ),


        --------------------------------------------------
        -- PREPARING AT
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus IN
            (
                'PREPARING',
                'IN_TRANSIT',
                'DELIVERED',
                'RETURNED'
            )

            THEN S.ProcessingAt

            ELSE NULL

        END,


        --------------------------------------------------
        -- READY TO SHIP AT
        --------------------------------------------------

        S.OrderShippedAt,


        --------------------------------------------------
        -- SHIPPED AT
        --------------------------------------------------

        S.OrderShippedAt,


        --------------------------------------------------
        -- IN TRANSIT AT
        --------------------------------------------------

        S.OrderShippedAt,


        --------------------------------------------------
        -- DELIVERED AT
        --------------------------------------------------

        S.OrderDeliveredAt,


        --------------------------------------------------
        -- RETURNING AT
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'RETURNED'
                THEN S.OrderReturnedAt

            ELSE NULL

        END,


        --------------------------------------------------
        -- RETURNED AT
        --------------------------------------------------

        S.OrderReturnedAt,


        --------------------------------------------------
        -- CANCELLED AT
        --------------------------------------------------

        S.OrderCancelledAt,


        --------------------------------------------------
        -- UPDATED AT
        --------------------------------------------------

        @Now

    FROM ShipmentData AS S

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.Shipments AS SH
            WITH (UPDLOCK, HOLDLOCK)

        WHERE SH.ShipmentNumber =
              S.ShipmentNumber
    );


    SET @InsertedCount = @@ROWCOUNT;


    --------------------------------------------------
    -- COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;


    SELECT
        @InsertedCount AS InsertedShipmentCount,

        (
            SELECT COUNT(*)
            FROM dbo.Shipments
        ) AS TotalShipmentCount,

        'SUCCESS' AS SeedStatus;


    PRINT 'Shipments seeded successfully.';


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    THROW;

END CATCH;

GO