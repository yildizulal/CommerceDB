USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: OrderStatusHistory
-- MODULE: Order Management
--------------------------------------------------

IF OBJECT_ID('dbo.OrderStatusHistory', 'U') IS NULL
BEGIN

    CREATE TABLE dbo.OrderStatusHistory
    (
        OrderStatusHistoryId BIGINT IDENTITY(1,1) NOT NULL,

        OrderId BIGINT NOT NULL,

        --------------------------------------------------
        -- STATUS INFORMATION
        --------------------------------------------------

        PreviousStatus VARCHAR(20) NULL,

        NewStatus VARCHAR(20) NOT NULL,

        --------------------------------------------------
        -- CHANGE INFORMATION
        --------------------------------------------------

        ChangedByUserId INT NULL,

        ChangeSource VARCHAR(20) NOT NULL
            CONSTRAINT DF_OrderStatusHistory_ChangeSource
            DEFAULT ('SYSTEM'),

        Reason NVARCHAR(500) NULL,

        Notes NVARCHAR(1000) NULL,

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_OrderStatusHistory_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        CONSTRAINT PK_OrderStatusHistory
            PRIMARY KEY CLUSTERED (OrderStatusHistoryId),

        --------------------------------------------------
        -- FOREIGN KEYS
        --------------------------------------------------

        CONSTRAINT FK_OrderStatusHistory_Orders
            FOREIGN KEY (OrderId)
            REFERENCES dbo.Orders(OrderId),

        CONSTRAINT FK_OrderStatusHistory_Users
            FOREIGN KEY (ChangedByUserId)
            REFERENCES dbo.Users(UserId),

        --------------------------------------------------
        -- STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_PreviousStatus
            CHECK
            (
                PreviousStatus IS NULL

                OR PreviousStatus IN
                (
                    'PENDING',
                    'CONFIRMED',
                    'PROCESSING',
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED',
                    'CANCELLED',
                    'RETURNED'
                )
            ),

        CONSTRAINT CK_OrderStatusHistory_NewStatus
            CHECK
            (
                NewStatus IN
                (
                    'PENDING',
                    'CONFIRMED',
                    'PROCESSING',
                    'SHIPPED',
                    'DELIVERED',
                    'COMPLETED',
                    'CANCELLED',
                    'RETURNED'
                )
            ),

        --------------------------------------------------
        -- STATUS CHANGE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_DifferentStatuses
            CHECK
            (
                PreviousStatus IS NULL

                OR PreviousStatus <> NewStatus
            ),

        --------------------------------------------------
        -- INITIAL STATUS VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_InitialStatus
            CHECK
            (
                (
                    PreviousStatus IS NULL
                    AND NewStatus = 'PENDING'
                )

                OR

                (
                    PreviousStatus IS NOT NULL
                    AND NewStatus <> 'PENDING'
                )
            ),

        --------------------------------------------------
        -- VALID STATUS TRANSITIONS
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_ValidTransition
            CHECK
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
                                'CONFIRMED',
                                'CANCELLED'
                            )
                        )

                        OR

                        (
                            PreviousStatus = 'CONFIRMED'
                            AND NewStatus IN
                            (
                                'PROCESSING',
                                'CANCELLED'
                            )
                        )

                        OR

                        (
                            PreviousStatus = 'PROCESSING'
                            AND NewStatus IN
                            (
                                'SHIPPED',
                                'CANCELLED'
                            )
                        )

                        OR

                        (
                            PreviousStatus = 'SHIPPED'
                            AND NewStatus = 'DELIVERED'
                        )

                        OR

                        (
                            PreviousStatus = 'DELIVERED'
                            AND NewStatus IN
                            (
                                'COMPLETED',
                                'RETURNED'
                            )
                        )

                        OR

                        (
                            PreviousStatus = 'COMPLETED'
                            AND NewStatus = 'RETURNED'
                        )
                    )
                )
            ),

        --------------------------------------------------
        -- CHANGE SOURCE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_ChangeSource
            CHECK
            (
                ChangeSource IN
                (
                    'SYSTEM',
                    'CUSTOMER',
                    'ADMIN',
                    'STAFF',
                    'API'
                )
            ),

        CONSTRAINT CK_OrderStatusHistory_Actor
            CHECK
            (
                ChangeSource IN ('SYSTEM', 'API')

                OR ChangedByUserId IS NOT NULL
            ),

        --------------------------------------------------
        -- REASON VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderStatusHistory_Reason
            CHECK
            (
                (
                    Reason IS NULL
                    OR LEN(TRIM(Reason)) > 0
                )

                AND

                (
                    NewStatus NOT IN
                    (
                        'CANCELLED',
                        'RETURNED'
                    )

                    OR Reason IS NOT NULL
                )
            )
    );

    PRINT 'OrderStatusHistory table created successfully.';

END
ELSE
BEGIN

    PRINT 'OrderStatusHistory table already exists.';

END;

GO

--------------------------------------------------
-- PREVENT DUPLICATE INITIAL STATUS RECORDS
--------------------------------------------------

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.OrderStatusHistory')
      AND name = 'UX_OrderStatusHistory_InitialStatus'
)
BEGIN

    CREATE UNIQUE NONCLUSTERED INDEX
        UX_OrderStatusHistory_InitialStatus

    ON dbo.OrderStatusHistory (OrderId)

    WHERE PreviousStatus IS NULL;

END;

GO

--------------------------------------------------
-- ORDER STATUS HISTORY TABLE VALIDATION
--------------------------------------------------

SELECT

    OBJECT_ID('dbo.OrderStatusHistory', 'U')
        AS TableObjectId,

    CASE
        WHEN OBJECT_ID('dbo.OrderStatusHistory', 'U')
             IS NOT NULL
            THEN 'PASS'
        ELSE 'FAIL'
    END AS TableCreationTest;

GO

EXEC sp_help 'dbo.OrderStatusHistory';

GO

--------------------------------------------------
-- CHECK CONSTRAINT VALIDATION
--------------------------------------------------

SELECT

    name AS ConstraintName,

    is_disabled AS IsDisabled,

    is_not_trusted AS IsNotTrusted,

    definition AS ConstraintDefinition

FROM sys.check_constraints

WHERE parent_object_id =
    OBJECT_ID('dbo.OrderStatusHistory');

GO

--------------------------------------------------
-- INDEX VALIDATION
--------------------------------------------------

SELECT

    name AS IndexName,

    type_desc AS IndexType,

    is_unique AS IsUnique,

    has_filter AS HasFilter,

    filter_definition AS FilterDefinition

FROM sys.indexes

WHERE object_id =
    OBJECT_ID('dbo.OrderStatusHistory');

GO

SELECT COUNT_BIG(*) AS TotalOrderStatusHistory

FROM dbo.OrderStatusHistory;

GO