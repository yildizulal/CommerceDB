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
-- SEED: ORDER ITEMS
-- MODULE: ORDER MANAGEMENT
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. SEED CONFIGURATION
    --------------------------------------------------

    DECLARE @TaxRate DECIMAL(5,4) = 0.20;

    DECLARE @ShippingAmount DECIMAL(19,2) = 150.00;

    DECLARE @FreeShippingThreshold DECIMAL(19,2)
        = 10000.00;

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    --------------------------------------------------
    -- 02. ORDER ITEM SEED DATA
    --------------------------------------------------

    DECLARE @OrderItemSeed TABLE
    (
        SeedId INT IDENTITY(1,1) PRIMARY KEY,
        OrderNumber NVARCHAR(50) NOT NULL,
        ProductId INT NOT NULL,
        PreferredWarehouseId INT NOT NULL,
        Quantity INT NOT NULL
    );

    INSERT INTO @OrderItemSeed
    (
        OrderNumber,
        ProductId,
        PreferredWarehouseId,
        Quantity
    )
    VALUES
        ('ORD-0001', 2,  1, 1),
        ('ORD-0001', 18, 1, 1),

        ('ORD-0002', 3,  4, 2),

        ('ORD-0003', 18, 1, 2),

        ('ORD-0004', 5,  4, 1),

        ('ORD-0005', 1,  1, 2),

        ('ORD-0006', 4,  4, 1),
        ('ORD-0006', 18, 4, 2),
        ('ORD-0006', 9,  4, 1),

        ('ORD-0007', 8,  1, 1),

        ('ORD-0008', 6,  4, 2),
        ('ORD-0008', 17, 5, 2),
        ('ORD-0008', 18, 5, 1),

        ('ORD-0009', 2,  1, 1),

        ('ORD-0010', 3,  4, 1),
        ('ORD-0010', 1,  4, 1);

    --------------------------------------------------
    -- 03. ORDER VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @OrderItemSeed AS S

        LEFT JOIN dbo.Orders AS O
            ON S.OrderNumber = O.OrderNumber

        WHERE O.OrderId IS NULL
    )
    BEGIN

        THROW 51101,
            'One or more seed orders were not found.',
            1;

    END;

    --------------------------------------------------
    -- 04. IDENTIFY TARGET ORDERS
    --------------------------------------------------

    DECLARE @TargetOrders TABLE
    (
        OrderId BIGINT PRIMARY KEY
    );

    INSERT INTO @TargetOrders (OrderId)

    SELECT DISTINCT O.OrderId

    FROM dbo.Orders AS O
        WITH (UPDLOCK, HOLDLOCK)

    INNER JOIN @OrderItemSeed AS S
        ON O.OrderNumber = S.OrderNumber;

    --------------------------------------------------
    -- 05. DUPLICATE SEED PROTECTION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderItems AS OI

        INNER JOIN @TargetOrders AS T
            ON OI.OrderId = T.OrderId
    )
    BEGIN

        IF
        (
            SELECT COUNT(*)

            FROM dbo.OrderItems AS OI

            INNER JOIN @TargetOrders AS T
                ON OI.OrderId = T.OrderId
        )
        =
        (
            SELECT COUNT(*)
            FROM @OrderItemSeed
        )
        AND NOT EXISTS
        (
            SELECT
                S.OrderNumber,
                S.ProductId,
                S.Quantity

            FROM @OrderItemSeed AS S

            EXCEPT

            SELECT
                O.OrderNumber,
                OI.ProductId,
                OI.Quantity

            FROM dbo.OrderItems AS OI

            INNER JOIN dbo.Orders AS O
                ON OI.OrderId = O.OrderId

            INNER JOIN @TargetOrders AS T
                ON OI.OrderId = T.OrderId
        )
        BEGIN

            COMMIT TRANSACTION;

            SELECT
                0 AS InsertedOrderItems,
                'ALREADY SEEDED' AS ExecutionStatus;

            RETURN;

        END;

        THROW 51102,
            'Existing order items do not match the seed data.',
            1;

    END;

    --------------------------------------------------
    -- 06. ORDER STATUS VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @TargetOrders AS T
            ON O.OrderId = T.OrderId

        WHERE O.OrderStatus <> 'PENDING'
           OR O.CurrencyCode <> 'TRY'
    )
    BEGIN

        THROW 51103,
            'Seed orders must be pending and use TRY.',
            1;

    END;

    --------------------------------------------------
    -- 07. PRODUCT VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @OrderItemSeed AS S

        LEFT JOIN dbo.Products AS P
            ON S.ProductId = P.ProductId

        WHERE P.ProductId IS NULL
           OR P.IsActive = 0
           OR P.CostPrice IS NULL
           OR P.SalePrice IS NULL
           OR P.CostPrice < 0
           OR P.SalePrice < 0
           OR P.DiscountPrice < 0
           OR P.DiscountPrice > P.SalePrice
    )
    BEGIN

        THROW 51104,
            'One or more seed products are invalid.',
            1;

    END;

    --------------------------------------------------
    -- 08. RESOLVE WAREHOUSE AND PRODUCT SNAPSHOT
    --------------------------------------------------

    DECLARE @ResolvedItems TABLE
    (
        SeedId INT PRIMARY KEY,
        OrderId BIGINT NOT NULL,
        ProductId INT NOT NULL,
        WarehouseId INT NOT NULL,
        ProductName NVARCHAR(255) NOT NULL,
        SKU NVARCHAR(100) NOT NULL,
        Quantity INT NOT NULL,
        UnitCost DECIMAL(19,2) NOT NULL,
        UnitPrice DECIMAL(19,2) NOT NULL,
        EffectivePrice DECIMAL(19,2) NOT NULL
    );

    INSERT INTO @ResolvedItems
    (
        SeedId,
        OrderId,
        ProductId,
        WarehouseId,
        ProductName,
        SKU,
        Quantity,
        UnitCost,
        UnitPrice,
        EffectivePrice
    )
    SELECT

        S.SeedId,

        O.OrderId,

        P.ProductId,

        SelectedWarehouse.WarehouseId,

        P.ProductName,

        P.SKU,

        S.Quantity,

        P.CostPrice,

        P.SalePrice,

        COALESCE(P.DiscountPrice, P.SalePrice)

    FROM @OrderItemSeed AS S

    INNER JOIN dbo.Orders AS O
        ON S.OrderNumber = O.OrderNumber

    INNER JOIN dbo.Products AS P
        ON S.ProductId = P.ProductId

    INNER JOIN dbo.Warehouses AS PreferredWarehouse
        ON S.PreferredWarehouseId =
           PreferredWarehouse.WarehouseId

    CROSS APPLY
    (
        SELECT TOP (1)

            I.WarehouseId

        FROM dbo.Inventory AS I

        INNER JOIN dbo.Warehouses AS W
            ON I.WarehouseId = W.WarehouseId

        WHERE I.ProductId = S.ProductId

          AND W.IsActive = 1

          AND W.Country = PreferredWarehouse.Country

          AND I.AvailableQuantity >= S.Quantity

        ORDER BY

            CASE
                WHEN I.WarehouseId =
                     S.PreferredWarehouseId
                    THEN 0
                ELSE 1
            END,

            I.AvailableQuantity DESC,

            I.WarehouseId

    ) AS SelectedWarehouse;

    --------------------------------------------------
    -- 09. WAREHOUSE RESOLUTION VALIDATION
    --------------------------------------------------

    IF
    (
        SELECT COUNT(*)
        FROM @ResolvedItems
    )
    <>
    (
        SELECT COUNT(*)
        FROM @OrderItemSeed
    )
    BEGIN

        THROW 51105,
            'Suitable warehouse could not be found for all items.',
            1;

    END;

    --------------------------------------------------
    -- 10. INSERT ORDER ITEMS
    --------------------------------------------------

    DECLARE @InsertedOrderItems INT;

    INSERT INTO dbo.OrderItems
    (
        OrderId,
        ProductId,
        WarehouseId,
        ProductName,
        SKU,
        Quantity,
        ReservedQuantity,
        ShippedQuantity,
        ReturnedQuantity,
        UnitCost,
        UnitPrice,
        DiscountAmount,
        TaxAmount,
        CreatedAt
    )
    SELECT

        R.OrderId,

        R.ProductId,

        R.WarehouseId,

        R.ProductName,

        R.SKU,

        R.Quantity,

        0,

        0,

        0,

        R.UnitCost,

        R.UnitPrice,

        CAST
        (
            R.Quantity *
            (R.UnitPrice - R.EffectivePrice)

            AS DECIMAL(19,2)
        ),

        CAST
        (
            ROUND
            (
                R.Quantity *
                R.EffectivePrice *
                @TaxRate,
                2
            )

            AS DECIMAL(19,2)
        ),

        @Now

    FROM @ResolvedItems AS R;

    SET @InsertedOrderItems = @@ROWCOUNT;

    --------------------------------------------------
    -- 11. CALCULATE ORDER TOTALS
    --------------------------------------------------

    ;WITH OrderTotals AS
    (
        SELECT

            OI.OrderId,

            SUM(OI.LineSubtotal) AS Subtotal,

            SUM(OI.DiscountAmount) AS DiscountAmount,

            SUM(OI.TaxAmount) AS TaxAmount

        FROM dbo.OrderItems AS OI

        INNER JOIN @TargetOrders AS T
            ON OI.OrderId = T.OrderId

        GROUP BY OI.OrderId
    )

    UPDATE O

    SET

        O.Subtotal = T.Subtotal,

        O.DiscountAmount = T.DiscountAmount,

        O.TaxAmount = T.TaxAmount,

        O.ShippingAmount =
            CASE

                WHEN
                    T.Subtotal - T.DiscountAmount
                    >= @FreeShippingThreshold

                    THEN 0

                ELSE @ShippingAmount

            END,

        O.UpdatedAt = @Now

    FROM dbo.Orders AS O

    INNER JOIN OrderTotals AS T
        ON O.OrderId = T.OrderId;

    --------------------------------------------------
    -- 12. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    --------------------------------------------------
    -- 13. EXECUTION RESULT
    --------------------------------------------------

    SELECT

        @InsertedOrderItems AS InsertedOrderItems,

        (
            SELECT COUNT(*)
            FROM @TargetOrders
        ) AS UpdatedOrders,

        (
            SELECT SUM(Quantity)
            FROM @ResolvedItems
        ) AS TotalOrderedQuantity,

        'SUCCESS' AS ExecutionStatus;

    PRINT 'Order item seed completed successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;

GO