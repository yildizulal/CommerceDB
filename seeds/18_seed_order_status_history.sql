USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;

--------------------------------------------------
-- SEED: ORDER STATUS HISTORY
-- MODULE: ORDER MANAGEMENT
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. TARGET SEED ORDERS
    --------------------------------------------------

    DECLARE @OrderSeed TABLE
    (
        OrderNumber NVARCHAR(50) PRIMARY KEY
    );

    INSERT INTO @OrderSeed (OrderNumber)
    VALUES
        ('ORD-0001'),
        ('ORD-0002'),
        ('ORD-0003'),
        ('ORD-0004'),
        ('ORD-0005'),
        ('ORD-0006'),
        ('ORD-0007'),
        ('ORD-0008'),
        ('ORD-0009'),
        ('ORD-0010');

    --------------------------------------------------
    -- 02. RESOLVE TARGET ORDERS
    --------------------------------------------------

    DECLARE @TargetOrders TABLE
    (
        OrderId BIGINT PRIMARY KEY,
        CustomerId INT NOT NULL,
        OrderStatus VARCHAR(20) NOT NULL,
        CreatedByUserId INT NULL,
        OrderDate DATETIME2(0) NOT NULL
    );

    INSERT INTO @TargetOrders
    (
        OrderId,
        CustomerId,
        OrderStatus,
        CreatedByUserId,
        OrderDate
    )
    SELECT

        O.OrderId,

        O.CustomerId,

        O.OrderStatus,

        O.CreatedByUserId,

        O.OrderDate

    FROM dbo.Orders AS O
        WITH (UPDLOCK, HOLDLOCK)

    INNER JOIN @OrderSeed AS S
        ON O.OrderNumber = S.OrderNumber;

    --------------------------------------------------
    -- 03. ORDER EXISTENCE VALIDATION
    --------------------------------------------------

    IF
    (
        SELECT COUNT(*)
        FROM @TargetOrders
    )
    <>
    (
        SELECT COUNT(*)
        FROM @OrderSeed
    )
    BEGIN

        THROW 51301,
            'One or more seed orders were not found.',
            1;

    END;

    --------------------------------------------------
    -- 04. DUPLICATE SEED PROTECTION
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM @TargetOrders AS T

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderStatusHistory AS H

            WHERE H.OrderId = T.OrderId

              AND H.PreviousStatus IS NULL

              AND H.NewStatus = 'PENDING'
        )
    )
    BEGIN

        COMMIT TRANSACTION;

        SELECT

            0 AS InsertedStatusHistory,

            'ALREADY SEEDED' AS ExecutionStatus;

        RETURN;

    END;

    --------------------------------------------------
    -- 05. EXISTING HISTORY VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderStatusHistory AS H

        INNER JOIN @TargetOrders AS T
            ON H.OrderId = T.OrderId
    )
    BEGIN

        THROW 51302,
            'Partial order status history already exists.',
            1;

    END;

    --------------------------------------------------
    -- 06. ORDER STATUS VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @TargetOrders

        WHERE OrderStatus <> 'PENDING'
    )
    BEGIN

        THROW 51303,
            'Initial history requires pending orders.',
            1;

    END;

    --------------------------------------------------
    -- 07. CUSTOMER ACTOR VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @TargetOrders AS T

        INNER JOIN dbo.Customers AS C
            ON T.CustomerId = C.CustomerId

        WHERE T.CreatedByUserId IS NULL

           OR T.CreatedByUserId <> C.UserId
    )
    BEGIN

        THROW 51304,
            'Invalid customer actor for order creation.',
            1;

    END;

    --------------------------------------------------
    -- 08. ORDER ITEM VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @TargetOrders AS T

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            WHERE OI.OrderId = T.OrderId
        )
    )
    BEGIN

        THROW 51305,
            'One or more orders have no order items.',
            1;

    END;

    --------------------------------------------------
    -- 09. ORDER ADDRESS VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @TargetOrders AS T

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses AS OA

            WHERE OA.OrderId = T.OrderId

              AND OA.AddressType = 'SHIPPING'
        )

        OR NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses AS OA

            WHERE OA.OrderId = T.OrderId

              AND OA.AddressType = 'BILLING'
        )
    )
    BEGIN

        THROW 51306,
            'Required order addresses are missing.',
            1;

    END;

    --------------------------------------------------
    -- 10. INSERT INITIAL STATUS HISTORY
    --------------------------------------------------

    DECLARE @InsertedStatusHistory INT;

    INSERT INTO dbo.OrderStatusHistory
    (
        OrderId,
        PreviousStatus,
        NewStatus,
        ChangedByUserId,
        ChangeSource,
        Reason,
        Notes,
        CreatedAt
    )
    SELECT

        T.OrderId,

        NULL,

        'PENDING',

        T.CreatedByUserId,

        'CUSTOMER',

        N'Order created.',

        N'Initial order status.',

        T.OrderDate

    FROM @TargetOrders AS T;

    SET @InsertedStatusHistory = @@ROWCOUNT;

    --------------------------------------------------
    -- 11. INSERT COUNT VALIDATION
    --------------------------------------------------

    IF @InsertedStatusHistory <>
    (
        SELECT COUNT(*)
        FROM @TargetOrders
    )
    BEGIN

        THROW 51307,
            'Unexpected number of history records.',
            1;

    END;

    --------------------------------------------------
    -- 12. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    --------------------------------------------------
    -- 13. EXECUTION RESULT
    --------------------------------------------------

    SELECT

        @InsertedStatusHistory
            AS InsertedStatusHistory,

        (
            SELECT COUNT(*)
            FROM @TargetOrders
        ) AS TotalSeedOrders,

        'PENDING' AS InitialStatus,

        'SUCCESS' AS ExecutionStatus;

    PRINT 'Order status history seed completed successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;

GO