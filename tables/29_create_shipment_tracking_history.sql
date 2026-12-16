USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- SHIPMENT TRACKING HISTORY TABLE
--------------------------------------------------

CREATE TABLE dbo.ShipmentTrackingHistory
(
    ShipmentTrackingHistoryId BIGINT
        IDENTITY(1,1) NOT NULL,

    ShipmentId BIGINT NOT NULL,

    PreviousStatus VARCHAR(25)
        COLLATE Latin1_General_100_BIN2 NULL,

    NewStatus VARCHAR(25)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    EventType VARCHAR(30)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    EventSource VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL
        CONSTRAINT DF_ShipmentTrackingHistory_EventSource
        DEFAULT ('SYSTEM'),

    Country NVARCHAR(100) NULL,

    City NVARCHAR(100) NULL,

    District NVARCHAR(100) NULL,

    LocationName NVARCHAR(200) NULL,

    EventDescription NVARCHAR(500) NOT NULL,

    Reason NVARCHAR(500) NULL,

    CarrierEventCode NVARCHAR(100) NULL,

    ExternalEventId NVARCHAR(150) NULL,

    IsCustomerVisible BIT NOT NULL
        CONSTRAINT DF_ShipmentTrackingHistory_CustomerVisible
        DEFAULT (1),

    ChangedByUserId INT NULL,

    EventAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ShipmentTrackingHistory_EventAt
        DEFAULT (SYSUTCDATETIME()),

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_ShipmentTrackingHistory_CreatedAt
        DEFAULT (SYSUTCDATETIME()),


    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CONSTRAINT PK_ShipmentTrackingHistory
        PRIMARY KEY CLUSTERED
        (
            ShipmentTrackingHistoryId
        ),


    --------------------------------------------------
    -- FOREIGN KEYS
    --------------------------------------------------

    CONSTRAINT FK_ShipmentTrackingHistory_Shipments
        FOREIGN KEY (ShipmentId)

        REFERENCES dbo.Shipments
        (
            ShipmentId
        ),

    CONSTRAINT FK_ShipmentTrackingHistory_Users
        FOREIGN KEY (ChangedByUserId)

        REFERENCES dbo.Users
        (
            UserId
        ),


    --------------------------------------------------
    -- PREVIOUS STATUS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_PreviousStatus
        CHECK
        (
            PreviousStatus IS NULL

            OR PreviousStatus IN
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
    -- NEW STATUS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_NewStatus
        CHECK
        (
            NewStatus IN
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
    -- EVENT TYPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_EventType
        CHECK
        (
            EventType IN
            (
                'STATUS_CHANGE',
                'LOCATION_UPDATE',
                'TRACKING_UPDATE',
                'DELIVERY_ATTEMPT',
                'CUSTOMER_NOTIFICATION',
                'INTERNAL_NOTE'
            )
        ),


    --------------------------------------------------
    -- EVENT SOURCE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_EventSource
        CHECK
        (
            EventSource IN
            (
                'SYSTEM',
                'ADMIN',
                'WAREHOUSE',
                'CARRIER',
                'API',
                'CUSTOMER'
            )
        ),


    --------------------------------------------------
    -- EVENT DESCRIPTION VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Description
        CHECK
        (
            LEN(TRIM(EventDescription)) > 0
        ),


    --------------------------------------------------
    -- LOCATION VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Location
        CHECK
        (
            (
                Country IS NULL
                OR LEN(TRIM(Country)) > 0
            )

            AND
            (
                City IS NULL
                OR LEN(TRIM(City)) > 0
            )

            AND
            (
                District IS NULL
                OR LEN(TRIM(District)) > 0
            )

            AND
            (
                LocationName IS NULL
                OR LEN(TRIM(LocationName)) > 0
            )

            AND
            (
                EventType <> 'LOCATION_UPDATE'

                OR Country IS NOT NULL

                OR City IS NOT NULL

                OR LocationName IS NOT NULL
            )
        ),


    --------------------------------------------------
    -- REASON VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Reason
        CHECK
        (
            (
                Reason IS NULL

                OR LEN(TRIM(Reason)) > 0
            )

            AND
            (
                EventType <> 'STATUS_CHANGE'

                OR NewStatus NOT IN
                (
                    'DELIVERY_FAILED',
                    'RETURNING',
                    'RETURNED',
                    'CANCELLED'
                )

                OR Reason IS NOT NULL
            )
        ),


    --------------------------------------------------
    -- EXTERNAL EVENT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_ExternalEvent
        CHECK
        (
            (
                CarrierEventCode IS NULL

                OR LEN(TRIM(CarrierEventCode)) > 0
            )

            AND
            (
                ExternalEventId IS NULL

                OR LEN(TRIM(ExternalEventId)) > 0
            )

            AND
            (
                ExternalEventId IS NULL

                OR EventSource IN ('CARRIER', 'API')
            )
        ),


    --------------------------------------------------
    -- ACTOR VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Actor
        CHECK
        (
            EventSource IN
            (
                'SYSTEM',
                'CARRIER',
                'API'
            )

            OR ChangedByUserId IS NOT NULL
        ),


    --------------------------------------------------
    -- CUSTOMER VISIBILITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Visibility
        CHECK
        (
            EventType <> 'INTERNAL_NOTE'

            OR IsCustomerVisible = 0
        ),


    --------------------------------------------------
    -- EVENT STATUS CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_EventStatus
        CHECK
        (
            (
                EventType = 'STATUS_CHANGE'

                AND
                (
                    (
                        PreviousStatus IS NULL

                        AND NewStatus = 'PENDING'
                    )

                    OR
                    (
                        PreviousStatus IS NOT NULL

                        AND PreviousStatus <> NewStatus
                    )
                )
            )

            OR

            (
                EventType <> 'STATUS_CHANGE'

                AND PreviousStatus IS NOT NULL

                AND PreviousStatus = NewStatus
            )
        ),


    --------------------------------------------------
    -- ALLOWED STATUS TRANSITIONS
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Transition
        CHECK
        (
            EventType <> 'STATUS_CHANGE'

            OR

            (
                PreviousStatus IS NULL

                AND NewStatus = 'PENDING'
            )

            OR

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
        ),


    --------------------------------------------------
    -- EVENT TIMESTAMP VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_ShipmentTrackingHistory_Timestamps
        CHECK
        (
            CreatedAt >= EventAt
        )
);

GO

--------------------------------------------------
-- FILTERED UNIQUE INDEX
-- ONLY ONE INITIAL EVENT PER SHIPMENT
--------------------------------------------------

SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

CREATE UNIQUE NONCLUSTERED INDEX
    UX_ShipmentTrackingHistory_InitialStatus

ON dbo.ShipmentTrackingHistory
(
    ShipmentId
)

WHERE PreviousStatus IS NULL;

GO

PRINT 'ShipmentTrackingHistory table created successfully.';

GO