USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

--------------------------------------------------
-- SEED: ORDERS
-- MODULE: ORDER MANAGEMENT
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- CUSTOMER VALIDATION
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Customers
        WHERE CustomerId = 1
          AND UserId = 2
    )
    BEGIN

        THROW 51001,
            'Emma Wilson customer record was not found.',
            1;

    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Customers
        WHERE CustomerId = 2
          AND UserId = 5
    )
    BEGIN

        THROW 51002,
            'James Miller customer record was not found.',
            1;

    END;

    --------------------------------------------------
    -- SEED DATA
    --------------------------------------------------

    DECLARE @OrderSeed TABLE
    (
        OrderNumber NVARCHAR(50) PRIMARY KEY,
        CustomerId INT NOT NULL,
        CreatedByUserId INT NOT NULL,
        CustomerNotes NVARCHAR(1000) NULL,
        InternalNotes NVARCHAR(1000) NULL
    );

    INSERT INTO @OrderSeed
    (
        OrderNumber,
        CustomerId,
        CreatedByUserId,
        CustomerNotes,
        InternalNotes
    )
    VALUES
    (
        'ORD-0001',
        1,
        2,
        N'Please deliver during business hours.',
        N'Electronics order.'
    ),
    (
        'ORD-0002',
        2,
        5,
        N'Please handle the package with care.',
        N'Computer equipment order.'
    ),
    (
        'ORD-0003',
        1,
        2,
        N'Please contact me before delivery.',
        N'Accessories order.'
    ),
    (
        'ORD-0004',
        2,
        5,
        NULL,
        N'Home electronics order.'
    ),
    (
        'ORD-0005',
        1,
        2,
        N'Please deliver to my home address.',
        N'Sports products order.'
    ),
    (
        'ORD-0006',
        2,
        5,
        NULL,
        N'Multiple product order.'
    ),
    (
        'ORD-0007',
        1,
        2,
        NULL,
        N'Order cancellation scenario.'
    ),
    (
        'ORD-0008',
        2,
        5,
        N'Products may arrive in separate packages.',
        N'Multiple warehouse fulfillment scenario.'
    ),
    (
        'ORD-0009',
        1,
        2,
        NULL,
        N'Order return scenario.'
    ),
    (
        'ORD-0010',
        2,
        5,
        N'Please send delivery updates.',
        N'New pending order.'
    );

    --------------------------------------------------
    -- INSERT ORDERS
    --------------------------------------------------

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @InsertedOrders INT;

    INSERT INTO dbo.Orders
    (
        OrderNumber,
        CustomerId,
        OrderStatus,
        CurrencyCode,
        Subtotal,
        DiscountAmount,
        TaxAmount,
        ShippingAmount,
        CustomerNotes,
        InternalNotes,
        CreatedByUserId,
        OrderDate,
        CreatedAt
    )
    SELECT

        S.OrderNumber,

        S.CustomerId,

        'PENDING',

        'TRY',

        0,

        0,

        0,

        0,

        S.CustomerNotes,

        S.InternalNotes,

        S.CreatedByUserId,

        @Now,

        @Now

    FROM @OrderSeed AS S

    WHERE NOT EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        WHERE O.OrderNumber = S.OrderNumber
    );

    SET @InsertedOrders = @@ROWCOUNT;

    --------------------------------------------------
    -- COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    --------------------------------------------------
    -- EXECUTION RESULT
    --------------------------------------------------

    SELECT

        @InsertedOrders AS InsertedOrders,

        (
            SELECT COUNT(*)
            FROM @OrderSeed
        ) AS ExpectedSeedOrders,

        'SUCCESS' AS ExecutionStatus;

    PRINT 'Order seed completed successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;

GO

--------------------------------------------------
-- ORDER SEED VALIDATION
--------------------------------------------------

SELECT

    O.OrderId,
    O.OrderNumber,
    O.CustomerId,
    O.CreatedByUserId,
    O.OrderStatus,
    O.CurrencyCode,
    O.Subtotal,
    O.DiscountAmount,
    O.TaxAmount,
    O.ShippingAmount,
    O.TotalAmount,
    O.OrderDate

FROM dbo.Orders AS O

ORDER BY O.OrderNumber;

GO

--------------------------------------------------
-- CUSTOMER ORDER SUMMARY
--------------------------------------------------

SELECT

    CustomerId,

    COUNT(*) AS TotalOrders,

    SUM(TotalAmount) AS TotalOrderAmount

FROM dbo.Orders

GROUP BY CustomerId, CurrencyCode

ORDER BY CustomerId;

GO

--------------------------------------------------
-- ORDER STATUS SUMMARY
--------------------------------------------------

SELECT

    OrderStatus,

    COUNT(*) AS TotalOrders

FROM dbo.Orders

GROUP BY OrderStatus;

GO

--------------------------------------------------
-- INVENTORY PROTECTION
--------------------------------------------------

SELECT

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalPhysicalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReservedStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailableStock

FROM dbo.Inventory;

GO