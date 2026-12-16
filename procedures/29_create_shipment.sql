USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- CREATE SHIPMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CreateShipment

    @OrderId BIGINT,

    @WarehouseId INT,

    @ShippingMethodId INT,

    @ShipmentNumber NVARCHAR(50),

    @CreatedByUserId INT,

    @ShipmentId BIGINT OUTPUT,

    @PackageCount INT = 1,

    @PackageWeightKg DECIMAL(10,3) = NULL,

    @ShippingCharge DECIMAL(19,2) = 0,

    @IsCashOnDelivery BIT = 0,

    @CashOnDeliveryAmount DECIMAL(19,2) = 0,

    @Notes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;

    SET @ShipmentId = NULL;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- DECLARE VARIABLES
        --------------------------------------------------

        DECLARE

            @Now DATETIME2(0),

            @OrderStatus VARCHAR(20),

            @CurrencyCode CHAR(3),

            @OrderShippingAmount DECIMAL(19,2),

            @OrderTotalAmount DECIMAL(19,2),

            @MethodCurrencyCode CHAR(3),

            @MethodShippingScope VARCHAR(20),

            @ShippingScope VARCHAR(20),

            @WarehouseCountry NVARCHAR(100),

            @DestinationCountry NVARCHAR(100),

            @MaximumWeightKg DECIMAL(10,3),

            @SupportsCashOnDelivery BIT,

            @SupportsDomesticShipping BIT,

            @SupportsInternationalShipping BIT,

            @RequiresSignature BIT,

            @AllocatedShippingCharge DECIMAL(28,2),

            @AllocatedCODAmount DECIMAL(28,2),

            @AvailableCODAmount DECIMAL(28,2);


        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        SET @ShipmentNumber =
            TRIM(@ShipmentNumber);

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        IF @OrderId IS NULL
           OR @OrderId <= 0

           OR @WarehouseId IS NULL
           OR @WarehouseId <= 0

           OR @ShippingMethodId IS NULL
           OR @ShippingMethodId <= 0

           OR @ShipmentNumber IS NULL
           OR LEN(@ShipmentNumber) = 0

           OR @CreatedByUserId IS NULL

        BEGIN

            THROW 51001,
                'Invalid shipment parameters.',
                1;

        END;


        IF @PackageCount IS NULL
           OR @PackageCount <= 0

           OR
           (
               @PackageWeightKg IS NOT NULL
               AND @PackageWeightKg <= 0
           )

        BEGIN

            THROW 51002,
                'Invalid package count or weight.',
                1;

        END;


        IF @ShippingCharge IS NULL
           OR @ShippingCharge < 0

           OR @CashOnDeliveryAmount IS NULL
           OR @CashOnDeliveryAmount < 0

           OR @IsCashOnDelivery IS NULL

        BEGIN

            THROW 51003,
                'Invalid shipment financial parameters.',
                1;

        END;


        IF
        (
            @IsCashOnDelivery = 0

            AND @CashOnDeliveryAmount <> 0
        )

        OR
        (
            @IsCashOnDelivery = 1

            AND @CashOnDeliveryAmount <= 0
        )

        BEGIN

            THROW 51004,
                'Invalid cash on delivery configuration.',
                1;

        END;


        --------------------------------------------------
        -- 02. VALIDATE USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON UR.UserId = U.UserId

            INNER JOIN dbo.Roles AS R
                ON R.RoleId = UR.RoleId

            WHERE U.UserId = @CreatedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51005,
                'User is not authorized to create shipments.',
                1;

        END;


        --------------------------------------------------
        -- 03. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus,

            @CurrencyCode = O.CurrencyCode,

            @OrderShippingAmount = O.ShippingAmount,

            @OrderTotalAmount = O.TotalAmount

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        WHERE O.OrderId = @OrderId;


        IF @OrderStatus IS NULL
        BEGIN

            THROW 51006,
                'Order does not exist.',
                1;

        END;


        IF @OrderStatus NOT IN
        (
            'CONFIRMED',
            'PROCESSING'
        )
        BEGIN

            THROW 51007,
                'Order status does not allow shipment creation.',
                1;

        END;


        --------------------------------------------------
        -- 04. VALIDATE WAREHOUSE
        --------------------------------------------------

        SELECT

            @WarehouseCountry = W.Country

        FROM dbo.Warehouses AS W
            WITH (HOLDLOCK)

        WHERE W.WarehouseId = @WarehouseId

          AND W.IsActive = 1;


        IF @WarehouseCountry IS NULL
        BEGIN

            THROW 51008,
                'Warehouse does not exist or is inactive.',
                1;

        END;


        --------------------------------------------------
        -- 05. VALIDATE AVAILABLE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI
                WITH (UPDLOCK, HOLDLOCK)

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(CAST(SI.Quantity AS BIGINT)),
                        0
                    ) AS AllocatedQuantity

                FROM dbo.ShipmentItems AS SI

                INNER JOIN dbo.Shipments AS S
                    ON S.ShipmentId = SI.ShipmentId

                WHERE SI.OrderItemId = OI.OrderItemId

                  AND S.ShipmentStatus <> 'CANCELLED'

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND OI.WarehouseId = @WarehouseId

              AND OI.ReservedQuantity > 0

              AND OI.Quantity > A.AllocatedQuantity
        )
        BEGIN

            THROW 51009,
                'No available order items for shipment allocation.',
                1;

        END;


        --------------------------------------------------
        -- 06. VALIDATE SHIPPING ADDRESS
        --------------------------------------------------

        SELECT

            @DestinationCountry = A.Country

        FROM dbo.OrderAddresses AS A

        WHERE A.OrderId = @OrderId

          AND A.AddressType = 'SHIPPING';


        IF @DestinationCountry IS NULL
        BEGIN

            THROW 51010,
                'Order shipping address is missing.',
                1;

        END;


        --------------------------------------------------
        -- 07. DETERMINE SHIPPING SCOPE
        --------------------------------------------------

        SET @ShippingScope =

            CASE

                WHEN TRIM(@WarehouseCountry)
                     COLLATE Latin1_General_100_CI_AI

                     =

                     TRIM(@DestinationCountry)
                     COLLATE Latin1_General_100_CI_AI

                THEN 'DOMESTIC'

                ELSE 'INTERNATIONAL'

            END;


        --------------------------------------------------
        -- 08. VALIDATE SHIPPING METHOD AND CARRIER
        --------------------------------------------------

        SELECT

            @MethodCurrencyCode = M.CurrencyCode,

            @MethodShippingScope = M.ShippingScope,

            @MaximumWeightKg = M.MaximumWeightKg,

            @RequiresSignature = M.RequiresSignature,

            @SupportsDomesticShipping =
                C.SupportsDomesticShipping,

            @SupportsInternationalShipping =
                C.SupportsInternationalShipping,

            @SupportsCashOnDelivery =

                CASE

                    WHEN M.SupportsCashOnDelivery = 1

                     AND C.SupportsCashOnDelivery = 1

                    THEN 1

                    ELSE 0

                END

        FROM dbo.ShippingMethods AS M
            WITH (HOLDLOCK)

        INNER JOIN dbo.ShippingCarriers AS C
            WITH (HOLDLOCK)

            ON C.ShippingCarrierId =
               M.ShippingCarrierId

        WHERE M.ShippingMethodId =
              @ShippingMethodId

          AND M.IsActive = 1

          AND C.IsActive = 1;


        IF @MethodCurrencyCode IS NULL
        BEGIN

            THROW 51011,
                'Shipping method or carrier is unavailable.',
                1;

        END;


        IF @MethodCurrencyCode <> @CurrencyCode
        BEGIN

            THROW 51012,
                'Shipping method currency does not match order currency.',
                1;

        END;


        IF @MethodShippingScope <> 'BOTH'

           AND @MethodShippingScope <> @ShippingScope

        BEGIN

            THROW 51013,
                'Shipping method does not support this shipping scope.',
                1;

        END;


        IF
        (
            @ShippingScope = 'DOMESTIC'

            AND @SupportsDomesticShipping = 0
        )

        OR
        (
            @ShippingScope = 'INTERNATIONAL'

            AND @SupportsInternationalShipping = 0
        )

        BEGIN

            THROW 51014,
                'Carrier does not support this shipping scope.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PACKAGE WEIGHT
        --------------------------------------------------

        IF @MaximumWeightKg IS NOT NULL

           AND @PackageWeightKg IS NOT NULL

           AND @PackageWeightKg > @MaximumWeightKg

        BEGIN

            THROW 51015,
                'Shipment exceeds maximum allowed weight.',
                1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE SHIPMENT NUMBER
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Shipments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ShipmentNumber = @ShipmentNumber
        )
        BEGIN

            THROW 51016,
                'Shipment number already exists.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE SHIPPING CHARGE ALLOCATION
        --------------------------------------------------

        SELECT

            @AllocatedShippingCharge =

                COALESCE
                (
                    SUM(ShippingCharge),
                    0
                ),

            @AllocatedCODAmount =

                COALESCE
                (
                    SUM(CashOnDeliveryAmount),
                    0
                )

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND ShipmentStatus <> 'CANCELLED';


        IF @AllocatedShippingCharge + @ShippingCharge

           > @OrderShippingAmount

        BEGIN

            THROW 51017,
                'Total shipment charges exceed order shipping amount.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE CASH ON DELIVERY
        --------------------------------------------------

        IF @IsCashOnDelivery = 1
        BEGIN

            IF @SupportsCashOnDelivery = 0
            BEGIN

                THROW 51018,
                    'Shipping method does not support cash on delivery.',
                    1;

            END;


            SELECT

                @AvailableCODAmount =

                    COALESCE
                    (
                        SUM
                        (
                            CAST
                            (
                                P.PaymentAmount
                                AS DECIMAL(28,2)
                            )

                            -

                            CAST
                            (
                                P.CapturedAmount
                                AS DECIMAL(28,2)
                            )
                        ),
                        0
                    )

            FROM dbo.Payments AS P
                WITH (UPDLOCK, HOLDLOCK)

            INNER JOIN dbo.PaymentMethods AS PM

                ON PM.PaymentMethodId =
                   P.PaymentMethodId

            WHERE P.OrderId = @OrderId

              AND PM.PaymentMethodCode =
                  'CASH_ON_DELIVERY'

              AND PM.IsActive = 1

              AND P.PaymentStatus = 'PENDING'

              AND P.CurrencyCode = @CurrencyCode;


            IF @AllocatedCODAmount + @CashOnDeliveryAmount

               > @AvailableCODAmount

               OR

               @AllocatedCODAmount + @CashOnDeliveryAmount

               > @OrderTotalAmount

            BEGIN

                THROW 51019,
                    'Cash on delivery amount exceeds available payment commitment.',
                    1;

            END;

        END;


        --------------------------------------------------
        -- 13. SET TRANSACTION TIMESTAMP
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        --------------------------------------------------
        -- 14. CREATE SHIPMENT
        --------------------------------------------------

        INSERT INTO dbo.Shipments
        (
            ShipmentNumber,
            OrderId,
            WarehouseId,
            ShippingMethodId,
            ShipmentStatus,
            ShippingScope,
            CurrencyCode,
            PackageCount,
            PackageWeightKg,
            ShippingCharge,
            IsCashOnDelivery,
            CashOnDeliveryAmount,
            RequiresSignature,
            Notes,
            CreatedByUserId,
            CreatedAt
        )

        VALUES
        (
            @ShipmentNumber,
            @OrderId,
            @WarehouseId,
            @ShippingMethodId,
            'PENDING',
            @ShippingScope,
            @CurrencyCode,
            @PackageCount,
            @PackageWeightKg,
            @ShippingCharge,
            @IsCashOnDelivery,
            @CashOnDeliveryAmount,
            @RequiresSignature,
            @Notes,
            @CreatedByUserId,
            @Now
        );


        SET @ShipmentId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 15. CREATE INITIAL TRACKING EVENT
        --------------------------------------------------

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,
            PreviousStatus,
            NewStatus,
            EventType,
            EventSource,
            EventDescription,
            IsCustomerVisible,
            ChangedByUserId,
            EventAt,
            CreatedAt
        )

        VALUES
        (
            @ShipmentId,
            NULL,
            'PENDING',
            'STATUS_CHANGE',
            'WAREHOUSE',
            N'Shipment created successfully.',
            1,
            @CreatedByUserId,
            @Now,
            @Now
        );


        --------------------------------------------------
        -- 16. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 17. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @ShipmentNumber AS ShipmentNumber,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            @ShippingScope AS ShippingScope,

            @CurrencyCode AS CurrencyCode,

            'PENDING' AS ShipmentStatus,

            @Now AS CreatedAt,

            'SUCCESS' AS Result;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;


        SET @ShipmentId = NULL;

        THROW;

    END CATCH;

END;
GO

PRINT 'usp_CreateShipment created successfully.';
GO
