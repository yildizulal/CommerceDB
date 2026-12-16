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
-- SEED: Order Lifecycle
-- MODULE: Order Management
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. DECLARE VARIABLES
    --------------------------------------------------

    DECLARE @OrderId BIGINT;

    DECLARE @PhysicalStockBefore BIGINT;
    DECLARE @ReservedStockBefore BIGINT;
    DECLARE @AvailableStockBefore BIGINT;

    DECLARE @MovementCountBefore BIGINT;
    DECLARE @HistoryCountBefore BIGINT;

    DECLARE @ExpectedPhysicalDecrease BIGINT;
    DECLARE @ExpectedReservationIncrease BIGINT;

    --------------------------------------------------
    -- 02. DEFINE EXPECTED ORDER STATUSES
    --------------------------------------------------

    DECLARE @ExpectedOrders TABLE
    (
        OrderNumber NVARCHAR(50) PRIMARY KEY,
        ExpectedStatus VARCHAR(20) NOT NULL
    );

    INSERT INTO @ExpectedOrders
    (
        OrderNumber,
        ExpectedStatus
    )
    VALUES
        (N'ORD-0001', 'PENDING'),
        (N'ORD-0002', 'CONFIRMED'),
        (N'ORD-0003', 'PROCESSING'),
        (N'ORD-0004', 'SHIPPED'),
        (N'ORD-0005', 'DELIVERED'),
        (N'ORD-0006', 'COMPLETED'),
        (N'ORD-0007', 'CANCELLED'),
        (N'ORD-0008', 'COMPLETED'),
        (N'ORD-0009', 'RETURNED'),
        (N'ORD-0010', 'PENDING');

    --------------------------------------------------
    -- 03. VALIDATE SEED ORDERS
    --------------------------------------------------

    IF
    (
        SELECT COUNT(*)

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN @ExpectedOrders AS E
            ON O.OrderNumber = E.OrderNumber
    ) <> 10
    BEGIN

        THROW 53101,
            'Required seed orders were not found.',
            1;

    END;

    --------------------------------------------------
    -- 04. PREVENT DUPLICATE SEED EXECUTION
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @ExpectedOrders AS E
            ON O.OrderNumber = E.OrderNumber

        WHERE O.OrderStatus <> E.ExpectedStatus
    )
    BEGIN

        COMMIT TRANSACTION;

        SELECT
            'ALREADY SEEDED' AS ExecutionStatus,
            N'All seed orders already have their expected statuses.'
                AS Message;

        RETURN;

    END;

    --------------------------------------------------
    -- 05. VALIDATE INITIAL ORDER STATUSES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @ExpectedOrders AS E
            ON O.OrderNumber = E.OrderNumber

        WHERE O.OrderStatus <> 'PENDING'
    )
    BEGIN

        THROW 53102,
            'Seed orders contain unexpected lifecycle statuses.',
            1;

    END;

    --------------------------------------------------
    -- 06. VALIDATE ORDER ITEMS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @ExpectedOrders AS E
            ON O.OrderNumber = E.OrderNumber

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OI.OrderId = O.OrderId
        )
    )
    BEGIN

        THROW 53103,
            'One or more seed orders have no order items.',
            1;

    END;

    --------------------------------------------------
    -- 07. SAVE INVENTORY BASELINE
    --------------------------------------------------

    SELECT

        @PhysicalStockBefore =
            SUM(CAST(StockQuantity AS BIGINT)),

        @ReservedStockBefore =
            SUM(CAST(ReservedQuantity AS BIGINT)),

        @AvailableStockBefore =
            SUM(CAST(AvailableQuantity AS BIGINT))

    FROM dbo.Inventory;

    SELECT
        @MovementCountBefore = COUNT_BIG(*)
    FROM dbo.InventoryMovements;

    SELECT
        @HistoryCountBefore = COUNT_BIG(*)
    FROM dbo.OrderStatusHistory;

    --------------------------------------------------
    -- 08. CALCULATE EXPECTED INVENTORY IMPACT
    --------------------------------------------------

    SELECT

        @ExpectedPhysicalDecrease =
            COALESCE(SUM(CAST(OI.Quantity AS BIGINT)), 0)

    FROM dbo.OrderItems AS OI

    INNER JOIN dbo.Orders AS O
        ON OI.OrderId = O.OrderId

    INNER JOIN @ExpectedOrders AS E
        ON O.OrderNumber = E.OrderNumber

    WHERE E.ExpectedStatus IN
    (
        'SHIPPED',
        'DELIVERED',
        'COMPLETED'
    );

    SELECT

        @ExpectedReservationIncrease =
            COALESCE(SUM(CAST(OI.Quantity AS BIGINT)), 0)

    FROM dbo.OrderItems AS OI

    INNER JOIN dbo.Orders AS O
        ON OI.OrderId = O.OrderId

    INNER JOIN @ExpectedOrders AS E
        ON O.OrderNumber = E.OrderNumber

    WHERE E.ExpectedStatus IN
    (
        'CONFIRMED',
        'PROCESSING'
    );

    --------------------------------------------------
    -- 09. ORD-0001: PENDING
    --------------------------------------------------

    -- No lifecycle changes required.

    --------------------------------------------------
    -- 10. ORD-0002: CONFIRMED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0002';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    --------------------------------------------------
    -- 11. ORD-0003: PROCESSING
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0003';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    --------------------------------------------------
    -- 12. ORD-0004: SHIPPED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0004';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_ShipOrder
        @OrderId = @OrderId,
        @ShippedByUserId = 3;

    --------------------------------------------------
    -- 13. ORD-0005: DELIVERED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0005';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_ShipOrder
        @OrderId = @OrderId,
        @ShippedByUserId = 3;

    EXEC dbo.usp_DeliverOrder
        @OrderId = @OrderId,
        @DeliveredByUserId = 3;

    --------------------------------------------------
    -- 14. ORD-0006: COMPLETED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0006';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_ShipOrder
        @OrderId = @OrderId,
        @ShippedByUserId = 3;

    EXEC dbo.usp_DeliverOrder
        @OrderId = @OrderId,
        @DeliveredByUserId = 3;

    EXEC dbo.usp_CompleteOrder
        @OrderId = @OrderId,
        @CompletedByUserId = 4;

    --------------------------------------------------
    -- 15. ORD-0007: CANCELLED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0007';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_CancelOrder
        @OrderId = @OrderId,
        @CancelledByUserId = 4,
        @CancellationReason =
            N'Customer requested cancellation before shipment.';

    --------------------------------------------------
    -- 16. ORD-0008: COMPLETED (MULTI-WAREHOUSE)
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0008';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_ShipOrder
        @OrderId = @OrderId,
        @ShippedByUserId = 3;

    EXEC dbo.usp_DeliverOrder
        @OrderId = @OrderId,
        @DeliveredByUserId = 3;

    EXEC dbo.usp_CompleteOrder
        @OrderId = @OrderId,
        @CompletedByUserId = 4;

    --------------------------------------------------
    -- 17. ORD-0009: RETURNED
    --------------------------------------------------

    SELECT @OrderId = OrderId
    FROM dbo.Orders
    WHERE OrderNumber = 'ORD-0009';

    EXEC dbo.usp_ConfirmOrder
        @OrderId = @OrderId,
        @ConfirmedByUserId = 1;

    EXEC dbo.usp_ProcessOrder
        @OrderId = @OrderId,
        @ProcessedByUserId = 3;

    EXEC dbo.usp_ShipOrder
        @OrderId = @OrderId,
        @ShippedByUserId = 3;

    EXEC dbo.usp_DeliverOrder
        @OrderId = @OrderId,
        @DeliveredByUserId = 3;

    EXEC dbo.usp_CompleteOrder
        @OrderId = @OrderId,
        @CompletedByUserId = 4;

    EXEC dbo.usp_ReturnOrder
        @OrderId = @OrderId,
        @ReturnedByUserId = 4,
        @ReturnReason =
            N'Customer requested a full product return.';

    --------------------------------------------------
    -- 18. ORD-0010: PENDING
    --------------------------------------------------

    -- No lifecycle changes required.

    --------------------------------------------------
    -- 19. VALIDATE FINAL ORDER STATUSES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @ExpectedOrders AS E
            ON O.OrderNumber = E.OrderNumber

        WHERE O.OrderStatus <> E.ExpectedStatus
    )
    BEGIN

        THROW 53104,
            'Final order statuses do not match expected statuses.',
            1;

    END;

    --------------------------------------------------
    -- 20. VALIDATE FINAL INVENTORY TOTALS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Inventory

        HAVING

            SUM(CAST(StockQuantity AS BIGINT))
                <> @PhysicalStockBefore
                   - @ExpectedPhysicalDecrease

            OR SUM(CAST(ReservedQuantity AS BIGINT))
                <> @ReservedStockBefore
                   + @ExpectedReservationIncrease

            OR SUM(CAST(AvailableQuantity AS BIGINT))
                <> @AvailableStockBefore
                   - @ExpectedPhysicalDecrease
                   - @ExpectedReservationIncrease
    )
    BEGIN

        THROW 53105,
            'Final inventory totals are inconsistent.',
            1;

    END;

    --------------------------------------------------
    -- 21. COMMIT SEED DATA
    --------------------------------------------------

    COMMIT TRANSACTION;

    --------------------------------------------------
    -- 22. RETURN EXECUTION SUMMARY
    --------------------------------------------------

    SELECT

        'SUCCESS' AS ExecutionStatus,

        10 AS TotalSeedOrders,

        @ExpectedPhysicalDecrease
            AS PhysicalStockDecrease,

        @ExpectedReservationIncrease
            AS ReservationIncrease,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.InventoryMovements
        ) - @MovementCountBefore
            AS CreatedInventoryMovements,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.OrderStatusHistory
        ) - @HistoryCountBefore
            AS CreatedStatusHistoryRecords;

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO