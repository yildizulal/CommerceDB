USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPMENTS TABLE
--------------------------------------------------

CREATE TABLE dbo.Shipments
(
    ShipmentId BIGINT IDENTITY(1,1) NOT NULL,

    ShipmentNumber NVARCHAR(50) NOT NULL,

    OrderId BIGINT NOT NULL,

    WarehouseId INT NOT NULL,

    ShippingMethodId INT NOT NULL,

    ShipmentStatus VARCHAR(25)
        COLLATE Latin1_General_100_BIN2 NOT NULL
        CONSTRAINT DF_Shipments_Status
        DEFAULT ('PENDING'),

    TrackingNumber NVARCHAR(150) NULL,

    ShippingScope VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CurrencyCode CHAR(3)
        COLLATE Latin1_General_100_BIN2 NOT NULL
        CONSTRAINT DF_Shipments_CurrencyCode
        DEFAULT ('TRY'),

    PackageCount INT NOT NULL
        CONSTRAINT DF_Shipments_PackageCount
        DEFAULT (1),

    PackageWeightKg DECIMAL(10,3) NULL,

    ShippingCharge DECIMAL(19,2) NOT NULL
        CONSTRAINT DF_Shipments_ShippingCharge
        DEFAULT (0),

    ActualShippingCost DECIMAL(19,2) NULL,

    ShippingGrossProfit AS
    (
        CAST
        (
            ShippingCharge - ActualShippingCost
            AS DECIMAL(19,2)
        )
    ) PERSISTED,

    IsCashOnDelivery BIT NOT NULL
        CONSTRAINT DF_Shipments_CashOnDelivery
        DEFAULT (0),

    CashOnDeliveryAmount DECIMAL(19,2) NOT NULL
        CONSTRAINT DF_Shipments_CODAmount
        DEFAULT (0),

    RequiresSignature BIT NOT NULL
        CONSTRAINT DF_Shipments_Signature
        DEFAULT (0),

    EstimatedDeliveryStartDate DATE NULL,

    EstimatedDeliveryEndDate DATE NULL,

    DeliveredTo NVARCHAR(150) NULL,

    DeliveryFailureReason NVARCHAR(500) NULL,

    CancellationReason NVARCHAR(500) NULL,

    ReturnReason NVARCHAR(500) NULL,

    Notes NVARCHAR(1000) NULL,

    CreatedByUserId INT NULL,

    ShippedByUserId INT NULL,

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_Shipments_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    PreparingAt DATETIME2(0) NULL,

    ReadyToShipAt DATETIME2(0) NULL,

    ShippedAt DATETIME2(0) NULL,

    InTransitAt DATETIME2(0) NULL,

    OutForDeliveryAt DATETIME2(0) NULL,

    DeliveredAt DATETIME2(0) NULL,

    DeliveryFailedAt DATETIME2(0) NULL,

    ReturningAt DATETIME2(0) NULL,

    ReturnedAt DATETIME2(0) NULL,

    CancelledAt DATETIME2(0) NULL,

    UpdatedAt DATETIME2(0) NULL,


    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CONSTRAINT PK_Shipments
        PRIMARY KEY CLUSTERED (ShipmentId),


    --------------------------------------------------
    -- FOREIGN KEYS
    --------------------------------------------------

    CONSTRAINT FK_Shipments_Orders
        FOREIGN KEY (OrderId)
        REFERENCES dbo.Orders (OrderId),

    CONSTRAINT FK_Shipments_Warehouses
        FOREIGN KEY (WarehouseId)
        REFERENCES dbo.Warehouses (WarehouseId),

    CONSTRAINT FK_Shipments_ShippingMethods
        FOREIGN KEY (ShippingMethodId)
        REFERENCES dbo.ShippingMethods (ShippingMethodId),

    CONSTRAINT FK_Shipments_CreatedByUser
        FOREIGN KEY (CreatedByUserId)
        REFERENCES dbo.Users (UserId),

    CONSTRAINT FK_Shipments_ShippedByUser
        FOREIGN KEY (ShippedByUserId)
        REFERENCES dbo.Users (UserId),


    --------------------------------------------------
    -- UNIQUE CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT UQ_Shipments_ShipmentNumber
        UNIQUE (ShipmentNumber),

    CONSTRAINT UQ_Shipments_Id_Order_Warehouse
        UNIQUE
        (
            ShipmentId,
            OrderId,
            WarehouseId
        ),


    --------------------------------------------------
    -- SHIPMENT NUMBER VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_ShipmentNumber
        CHECK
        (
            LEN(TRIM(ShipmentNumber)) > 0
        ),


    --------------------------------------------------
    -- SHIPMENT STATUS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_Status
        CHECK
        (
            ShipmentStatus IN
            (
                'PENDING',
                'PREPARING',
                'READY_TO_SHIP',
                'SHIPPED',
                'IN_TRANSIT',
                'OUT_FOR_DELIVERY',
                'DELIVERED',
                'DELIVERY_FAILED',
                'RETURNING',
                'RETURNED',
                'CANCELLED'
            )
        ),


    --------------------------------------------------
    -- TRACKING NUMBER VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_TrackingNumber
        CHECK
        (
            TrackingNumber IS NULL

            OR LEN(TRIM(TrackingNumber)) > 0
        ),


    --------------------------------------------------
    -- SHIPPING SCOPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_ShippingScope
        CHECK
        (
            ShippingScope IN
            (
                'DOMESTIC',
                'INTERNATIONAL'
            )
        ),


    --------------------------------------------------
    -- CURRENCY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_CurrencyCode
        CHECK
        (
            CurrencyCode IN
            (
                'TRY',
                'USD',
                'EUR'
            )
        ),


    --------------------------------------------------
    -- PACKAGE COUNT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_PackageCount
        CHECK
        (
            PackageCount > 0
        ),


    --------------------------------------------------
    -- PACKAGE WEIGHT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_PackageWeight
        CHECK
        (
            PackageWeightKg IS NULL

            OR PackageWeightKg > 0
        ),


    --------------------------------------------------
    -- SHIPPING COST VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_ShippingCosts
        CHECK
        (
            ShippingCharge >= 0

            AND
            (
                ActualShippingCost IS NULL

                OR ActualShippingCost >= 0
            )
        ),


    --------------------------------------------------
    -- CASH ON DELIVERY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_CashOnDelivery
        CHECK
        (
            (
                IsCashOnDelivery = 0

                AND CashOnDeliveryAmount = 0
            )

            OR

            (
                IsCashOnDelivery = 1

                AND CashOnDeliveryAmount > 0
            )
        ),


    --------------------------------------------------
    -- ESTIMATED DELIVERY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_EstimatedDelivery
        CHECK
        (
            (
                EstimatedDeliveryStartDate IS NULL

                AND EstimatedDeliveryEndDate IS NULL
            )

            OR

            (
                EstimatedDeliveryStartDate IS NOT NULL

                AND EstimatedDeliveryEndDate IS NOT NULL

                AND EstimatedDeliveryEndDate >=
                    EstimatedDeliveryStartDate
            )
        ),


    --------------------------------------------------
    -- DELIVERED TO VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_DeliveredTo
        CHECK
        (
            (
                DeliveredAt IS NULL

                AND DeliveredTo IS NULL
            )

            OR

            (
                DeliveredAt IS NOT NULL

                AND
                (
                    DeliveredTo IS NULL

                    OR LEN(TRIM(DeliveredTo)) > 0
                )

                AND
                (
                    RequiresSignature = 0

                    OR DeliveredTo IS NOT NULL
                )
            )
        ),


    --------------------------------------------------
    -- DELIVERY FAILURE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_DeliveryFailure
        CHECK
        (
            (
                DeliveryFailedAt IS NULL

                AND DeliveryFailureReason IS NULL
            )

            OR

            (
                DeliveryFailedAt IS NOT NULL

                AND DeliveryFailureReason IS NOT NULL

                AND LEN(TRIM(DeliveryFailureReason)) > 0

                AND ShippedAt IS NOT NULL

                AND DeliveryFailedAt >= ShippedAt
            )
        ),


    --------------------------------------------------
    -- CANCELLATION VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_Cancellation
        CHECK
        (
            (
                CancelledAt IS NULL

                AND CancellationReason IS NULL
            )

            OR

            (
                CancelledAt IS NOT NULL

                AND CancellationReason IS NOT NULL

                AND LEN(TRIM(CancellationReason)) > 0

                AND CancelledAt >= CreatedAt

                AND ShippedAt IS NULL

                AND
                (
                    PreparingAt IS NULL

                    OR CancelledAt >= PreparingAt
                )

                AND
                (
                    ReadyToShipAt IS NULL

                    OR CancelledAt >= ReadyToShipAt
                )
            )
        ),


    --------------------------------------------------
    -- RETURN VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_Return
        CHECK
        (
            (
                ReturningAt IS NULL

                AND ReturnedAt IS NULL

                AND ReturnReason IS NULL
            )

            OR

            (
                ReturningAt IS NOT NULL

                AND ReturnReason IS NOT NULL

                AND LEN(TRIM(ReturnReason)) > 0

                AND ShippedAt IS NOT NULL

                AND ReturningAt >= ShippedAt

                AND
                (
                    DeliveredAt IS NULL

                    OR ReturningAt >= DeliveredAt
                )

                AND
                (
                    DeliveryFailedAt IS NULL

                    OR ReturningAt >= DeliveryFailedAt
                )

                AND
                (
                    ReturnedAt IS NULL

                    OR ReturnedAt >= ReturningAt
                )
            )
        ),


    --------------------------------------------------
    -- PREPARATION TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_PreparingAt
        CHECK
        (
            PreparingAt IS NULL

            OR PreparingAt >= CreatedAt
        ),


    --------------------------------------------------
    -- READY TO SHIP TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_ReadyToShipAt
        CHECK
        (
            ReadyToShipAt IS NULL

            OR
            (
                PreparingAt IS NOT NULL

                AND ReadyToShipAt >= PreparingAt
            )
        ),


    --------------------------------------------------
    -- SHIPPING TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_ShippedAt
        CHECK
        (
            (
                ShippedAt IS NULL

                AND ShippedByUserId IS NULL
            )

            OR

            (
                ShippedAt IS NOT NULL

                AND ShippedByUserId IS NOT NULL

                AND ReadyToShipAt IS NOT NULL

                AND ShippedAt >= ReadyToShipAt
            )
        ),


    --------------------------------------------------
    -- IN TRANSIT TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_InTransitAt
        CHECK
        (
            InTransitAt IS NULL

            OR
            (
                ShippedAt IS NOT NULL

                AND InTransitAt >= ShippedAt
            )
        ),


    --------------------------------------------------
    -- OUT FOR DELIVERY TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_OutForDeliveryAt
        CHECK
        (
            OutForDeliveryAt IS NULL

            OR
            (
                ShippedAt IS NOT NULL

                AND OutForDeliveryAt >= ShippedAt

                AND
                (
                    InTransitAt IS NULL

                    OR OutForDeliveryAt >= InTransitAt
                )
            )
        ),


    --------------------------------------------------
    -- DELIVERY TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_DeliveredAt
        CHECK
        (
            DeliveredAt IS NULL

            OR
            (
                ShippedAt IS NOT NULL

                AND DeliveredAt >= ShippedAt

                AND
                (
                    InTransitAt IS NULL

                    OR DeliveredAt >= InTransitAt
                )

                AND
                (
                    OutForDeliveryAt IS NULL

                    OR DeliveredAt >= OutForDeliveryAt
                )

                AND
                (
                    DeliveryFailedAt IS NULL

                    OR DeliveredAt >= DeliveryFailedAt
                )
            )
        ),


    --------------------------------------------------
    -- STATUS AND TIMESTAMP CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_Shipments_StatusConsistency
        CHECK
        (
            (
                ShipmentStatus = 'PENDING'

                AND PreparingAt IS NULL
                AND ReadyToShipAt IS NULL
                AND ShippedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'PREPARING'

                AND PreparingAt IS NOT NULL
                AND ReadyToShipAt IS NULL
                AND ShippedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'READY_TO_SHIP'

                AND ReadyToShipAt IS NOT NULL
                AND ShippedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'SHIPPED'

                AND ShippedAt IS NOT NULL
                AND InTransitAt IS NULL
                AND OutForDeliveryAt IS NULL
                AND DeliveredAt IS NULL
                AND DeliveryFailedAt IS NULL
                AND ReturningAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'IN_TRANSIT'

                AND InTransitAt IS NOT NULL
                AND OutForDeliveryAt IS NULL
                AND DeliveredAt IS NULL
                AND DeliveryFailedAt IS NULL
                AND ReturningAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'OUT_FOR_DELIVERY'

                AND OutForDeliveryAt IS NOT NULL
                AND DeliveredAt IS NULL
                AND ReturningAt IS NULL
                AND CancelledAt IS NULL

                AND
                (
                    DeliveryFailedAt IS NULL

                    OR OutForDeliveryAt >= DeliveryFailedAt
                )
            )

            OR

            (
                ShipmentStatus = 'DELIVERED'

                AND DeliveredAt IS NOT NULL
                AND ReturningAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'DELIVERY_FAILED'

                AND DeliveryFailedAt IS NOT NULL
                AND DeliveredAt IS NULL
                AND ReturningAt IS NULL
                AND CancelledAt IS NULL

                AND
                (
                    OutForDeliveryAt IS NULL

                    OR DeliveryFailedAt >= OutForDeliveryAt
                )
            )

            OR

            (
                ShipmentStatus = 'RETURNING'

                AND ReturningAt IS NOT NULL
                AND ReturnedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'RETURNED'

                AND ReturnedAt IS NOT NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                ShipmentStatus = 'CANCELLED'

                AND CancelledAt IS NOT NULL
                AND ShippedAt IS NULL
            )
        ),


    --------------------------------------------------
    -- UPDATED TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Shipments_UpdatedAt
        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'Shipments table created successfully.';

GO