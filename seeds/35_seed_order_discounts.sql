USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SEED: Order Discounts
--------------------------------------------------

SET NOCOUNT ON;
SET XACT_ABORT ON;

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. ACQUIRE DISCOUNT ENGINE LOCK
    --------------------------------------------------

    DECLARE @LockResult INT;

    EXEC @LockResult = sys.sp_getapplock

        @Resource = 'CommerceDB.DiscountEngine',
        @LockMode = 'Exclusive',
        @LockOwner = 'Transaction',
        @LockTimeout = 10000;

    IF @LockResult < 0
    BEGIN
        THROW 57301,
            'Unable to acquire discount engine lock.',
            1;
    END;

    --------------------------------------------------
    -- 02. SEED VARIABLES
    --------------------------------------------------

    DECLARE @CustomerId INT = 1;
    DECLARE @UserId INT = 1;

    DECLARE @ShippingAddressId INT = 1;
    DECLARE @BillingAddressId INT = 3;

    DECLARE @ProductId INT = 2;
    DECLARE @WarehouseId INT;

    DECLARE @OrderId BIGINT;
    DECLARE @OrderDiscountId BIGINT;
    DECLARE @DiscountId INT;

    DECLARE @ScenarioId INT = 1;
    DECLARE @DiscountCode VARCHAR(50);
    DECLARE @ScenarioCode NVARCHAR(100);
    DECLARE @FinalAction VARCHAR(20);

    --------------------------------------------------
    -- 03. DEFINE SEED SCENARIOS
    --------------------------------------------------

    DECLARE @Scenarios TABLE
    (
        ScenarioId INT PRIMARY KEY,
        ScenarioCode NVARCHAR(100),
        DiscountCode VARCHAR(50),
        FinalAction VARCHAR(20)
    );

    INSERT INTO @Scenarios
    (
        ScenarioId,
        ScenarioCode,
        DiscountCode,
        FinalAction
    )
    VALUES
    (
        1,
        N'SEED-DISCOUNT-PRODUCT',
        'SELECTEDPRODUCTS20',
        'KEEP'
    ),
    (
        2,
        N'SEED-DISCOUNT-CATEGORY',
        'ELECTRONICS15',
        'KEEP'
    ),
    (
        3,
        N'SEED-DISCOUNT-BRAND',
        'PREMIUMBRAND10',
        'KEEP'
    ),
    (
        4,
        N'SEED-DISCOUNT-FIXED',
        'ORDER500',
        'CONFIRM'
    ),
    (
        5,
        N'SEED-DISCOUNT-REMOVAL',
        'SELECTEDPRODUCTS20',
        'REMOVE'
    ),
    (
        6,
        N'SEED-DISCOUNT-CANCELLATION',
        'ELECTRONICS15',
        'CANCEL'
    );

    --------------------------------------------------
    -- 04. EXISTING SCENARIOS ARE SKIPPED INSIDE LOOP
    --------------------------------------------------

    --------------------------------------------------
    -- 05. PROCESS SEED SCENARIOS
    --------------------------------------------------

    WHILE @ScenarioId <= 6
    BEGIN

        SET @OrderId = NULL;
        SET @OrderDiscountId = NULL;
        SET @DiscountId = NULL;

        SELECT

            @ScenarioCode = ScenarioCode,

            @DiscountCode = DiscountCode,

            @FinalAction = FinalAction

        FROM @Scenarios

        WHERE ScenarioId = @ScenarioId;

        IF EXISTS (SELECT 1 FROM dbo.Orders WHERE InternalNotes = @ScenarioCode)
        BEGIN
            PRINT CONCAT('Skipping existing scenario: ', @ScenarioCode);
            SET @ScenarioId += 1;
            CONTINUE;
        END;

        PRINT CONCAT('Processing scenario: ', @ScenarioCode);
        SET @WarehouseId = NULL;
        SELECT TOP (1) @WarehouseId = I.WarehouseId
        FROM dbo.Inventory AS I
        INNER JOIN dbo.Warehouses AS W ON W.WarehouseId = I.WarehouseId
        WHERE I.ProductId = @ProductId AND I.AvailableQuantity >= 1
          AND W.IsActive = 1
        ORDER BY I.AvailableQuantity DESC, I.WarehouseId;
        IF @WarehouseId IS NULL
            THROW 57313, 'No available inventory for campaign seed.', 1;

        --------------------------------------------------
        -- 05.1 IDENTIFY CAMPAIGN
        --------------------------------------------------

        SELECT

            @DiscountId = DiscountId

        FROM dbo.Discounts

        WHERE DiscountCode = @DiscountCode

          AND IsActive = 1

          AND ApplicationType = 'AUTOMATIC'

          AND CurrencyCode = 'TRY'

          AND StartDate <= SYSUTCDATETIME()

          AND
          (
              EndDate IS NULL

              OR EndDate >= SYSUTCDATETIME()
          );

        IF @DiscountId IS NULL
        BEGIN
            THROW 57303,
                'Required seed campaign is unavailable.',
                1;
        END;

        --------------------------------------------------
        -- 05.2 CREATE ORDER
        --------------------------------------------------

        EXEC dbo.usp_CreateOrder

            @CustomerId = @CustomerId,

            @CreatedByUserId = @UserId,

            @CurrencyCode = 'TRY',

            @CustomerNotes = N'Discount demonstration order.',

            @InternalNotes = @ScenarioCode;

        --------------------------------------------------
        -- 05.3 IDENTIFY CREATED ORDER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Orders

        WHERE InternalNotes = @ScenarioCode

          AND CustomerId = @CustomerId;

        IF @OrderId IS NULL
        BEGIN
            THROW 57304,
                'Seed order could not be identified.',
                1;
        END;

        --------------------------------------------------
        -- 05.4 ADD ORDER ITEM
        --------------------------------------------------

        EXEC dbo.usp_AddOrderItem

            @OrderId = @OrderId,

            @ProductId = @ProductId,

            @WarehouseId = @WarehouseId,

            @Quantity = 1,

            @AddedByUserId = @UserId;

        --------------------------------------------------
        -- 05.5 SET ORDER ADDRESSES
        --------------------------------------------------

        EXEC dbo.usp_SetOrderAddresses

        @OrderId = @OrderId,

        @ShippingAddressId = @ShippingAddressId,

        @BillingAddressId = @BillingAddressId,

        @UpdatedByUserId = @UserId;

        --------------------------------------------------
        -- 05.6 APPLY CAMPAIGN
        --------------------------------------------------

        EXEC dbo.usp_ApplyOrderDiscount

            @OrderId = @OrderId,

            @DiscountId = @DiscountId,

            @AppliedByUserId = @UserId;

        --------------------------------------------------
        -- 05.7 IDENTIFY APPLIED DISCOUNT
        --------------------------------------------------

        SELECT

            @OrderDiscountId = OrderDiscountId

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND DiscountId = @DiscountId

          AND DiscountStatus = 'APPLIED';

        IF @OrderDiscountId IS NULL
        BEGIN
            THROW 57305,
                'Seed discount could not be identified.',
                1;
        END;

        --------------------------------------------------
        -- 05.8 EXECUTE FINAL SCENARIO ACTION
        --------------------------------------------------

        IF @FinalAction = 'CONFIRM'
        BEGIN

            EXEC dbo.usp_ConfirmOrder

                @OrderId = @OrderId,

                @ConfirmedByUserId = @UserId;

        END;

        ELSE IF @FinalAction = 'REMOVE'
        BEGIN

            EXEC dbo.usp_RemoveOrderDiscount

                @OrderDiscountId = @OrderDiscountId,

                @RemovedByUserId = @UserId,

                @ReleaseReason =
                    N'Seed demonstration: manual discount removal.';

        END;

        ELSE IF @FinalAction = 'CANCEL'
        BEGIN

            EXEC dbo.usp_CancelOrder

                @OrderId = @OrderId,

                @CancelledByUserId = @UserId,

                @CancellationReason =
                    N'Seed demonstration: order cancellation.';

        END;

        IF NOT EXISTS (
            SELECT 1 FROM dbo.Orders AS O
            INNER JOIN dbo.OrderDiscounts AS OD ON OD.OrderId = O.OrderId
            WHERE O.OrderId = @OrderId AND OD.OrderDiscountId = @OrderDiscountId
              AND EXISTS (SELECT 1 FROM dbo.OrderDiscountItems AS DI
                          WHERE DI.OrderDiscountId = OD.OrderDiscountId)
              AND ((@FinalAction = 'KEEP' AND O.OrderStatus = 'PENDING' AND OD.DiscountStatus = 'APPLIED')
                OR (@FinalAction = 'CONFIRM' AND O.OrderStatus = 'CONFIRMED' AND OD.DiscountStatus = 'CONFIRMED')
                OR (@FinalAction = 'REMOVE' AND O.OrderStatus = 'PENDING' AND OD.DiscountStatus = 'RELEASED' AND OD.ReleaseSource = 'MANUAL_REMOVAL')
                OR (@FinalAction = 'CANCEL' AND O.OrderStatus = 'CANCELLED' AND OD.DiscountStatus = 'RELEASED' AND OD.ReleaseSource = 'ORDER_CANCELLATION'))
        ) THROW 57314, 'Campaign seed final state is inconsistent.', 1;

        SET @ScenarioId += 1;

    END;

    --------------------------------------------------
    -- 06. COMMIT SEED DATA
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Order discount seed scenarios created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT CONCAT('Seed error: ', ERROR_MESSAGE());
    THROW;

END CATCH;
GO

--------------------------------------------------
-- 07. DISPLAY SEED RESULTS
--------------------------------------------------

SELECT

    O.OrderId,
    O.OrderNumber,
    O.InternalNotes,
    O.OrderStatus,

    OD.DiscountCode,
    OD.DiscountStatus,
    OD.ReleaseSource,

    OD.ProductDiscountAmount,
    OD.ShippingDiscountAmount,

    O.Subtotal,
    O.BaseProductDiscountAmount,
    O.CampaignDiscountAmount,
    O.TaxAmount,
    O.ShippingAmount,
    O.TotalAmount

FROM dbo.Orders AS O

INNER JOIN dbo.OrderDiscounts AS OD

    ON O.OrderId = OD.OrderId

WHERE O.InternalNotes LIKE N'SEED-DISCOUNT-%'

ORDER BY O.OrderId;
GO

--------------------------------------------------
-- 08. FREE SHIPPING SEED SCENARIO
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 08.1 ACQUIRE DISCOUNT ENGINE LOCK
    --------------------------------------------------

    DECLARE @LockResult INT;

    EXEC @LockResult = sys.sp_getapplock

        @Resource = 'CommerceDB.DiscountEngine',
        @LockMode = 'Exclusive',
        @LockOwner = 'Transaction',
        @LockTimeout = 10000;

    IF @LockResult < 0
    BEGIN
        THROW 57306,
            'Unable to acquire discount engine lock.',
            1;
    END;

    --------------------------------------------------
    -- 08.2 SEED VARIABLES
    --------------------------------------------------

    DECLARE @CustomerId INT = 1;
    DECLARE @UserId INT = 1;

    DECLARE @ProductId INT = 1;
    DECLARE @WarehouseId INT;

    DECLARE @DiscountId INT;
    DECLARE @OrderId BIGINT;

    DECLARE @ScenarioCode NVARCHAR(100) =
        N'SEED-DISCOUNT-FREESHIPPING';

    --------------------------------------------------
    -- 08.3 PREVENT DUPLICATE SEED
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders

        WHERE InternalNotes = @ScenarioCode
    )
    BEGIN
        COMMIT TRANSACTION;
        PRINT 'Skipping existing free shipping scenario.';
        RETURN;
    END;

    --------------------------------------------------
    -- 08.4 IDENTIFY AVAILABLE WAREHOUSE
    --------------------------------------------------

    SELECT TOP (1)

        @WarehouseId = I.WarehouseId

    FROM dbo.Inventory AS I

    INNER JOIN dbo.Warehouses AS W

        ON I.WarehouseId = W.WarehouseId

    WHERE I.ProductId = @ProductId

      AND I.AvailableQuantity >= 1

      AND W.IsActive = 1

    ORDER BY

        I.AvailableQuantity DESC,

        I.WarehouseId;

    IF @WarehouseId IS NULL
    BEGIN
        THROW 57308,
            'No available inventory for free shipping seed.',
            1;
    END;

    --------------------------------------------------
    -- 08.5 IDENTIFY FREE SHIPPING CAMPAIGN
    --------------------------------------------------

    SELECT

        @DiscountId = DiscountId

    FROM dbo.Discounts

    WHERE DiscountCode = 'FREESHIPPING'

      AND DiscountType = 'FREE_SHIPPING'

      AND DiscountScope = 'SHIPPING'

      AND ApplicationType = 'AUTOMATIC'

      AND CurrencyCode = 'TRY'

      AND IsActive = 1

      AND StartDate <= SYSUTCDATETIME()

      AND
      (
          EndDate IS NULL

          OR EndDate >= SYSUTCDATETIME()
      );

    IF @DiscountId IS NULL
    BEGIN
        THROW 57309,
            'Free shipping campaign is unavailable.',
            1;
    END;

    --------------------------------------------------
    -- 08.6 CREATE ORDER
    --------------------------------------------------

    EXEC dbo.usp_CreateOrder

        @CustomerId = @CustomerId,

        @CreatedByUserId = @UserId,

        @CurrencyCode = 'TRY',

        @CustomerNotes =
            N'Free shipping campaign demonstration.',

        @InternalNotes = @ScenarioCode;

    SELECT

        @OrderId = OrderId

    FROM dbo.Orders

    WHERE InternalNotes = @ScenarioCode

      AND CustomerId = @CustomerId;

    IF @OrderId IS NULL
    BEGIN
        THROW 57310,
            'Free shipping seed order could not be identified.',
            1;
    END;

    --------------------------------------------------
    -- 08.7 ADD ORDER ITEM
    --------------------------------------------------

    EXEC dbo.usp_AddOrderItem

        @OrderId = @OrderId,

        @ProductId = @ProductId,

        @WarehouseId = @WarehouseId,

        @Quantity = 1,

        @AddedByUserId = @UserId;

    --------------------------------------------------
    -- 08.8 SET ORDER ADDRESSES
    --------------------------------------------------

    EXEC dbo.usp_SetOrderAddresses

        @OrderId = @OrderId,

        @ShippingAddressId = 1,

        @BillingAddressId = 3,

        @UpdatedByUserId = @UserId;

    --------------------------------------------------
    -- 08.9 VALIDATE SHIPPING ELIGIBILITY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN dbo.Discounts AS D

            ON D.DiscountId = @DiscountId

        WHERE O.OrderId = @OrderId

          AND O.Subtotal - O.DiscountAmount
              >= D.MinimumOrderAmount

          AND O.BaseShippingAmount > 0

          AND O.ShippingAmount > 0
    )
    BEGIN
        THROW 57311,
            'Seed order is not eligible for free shipping.',
            1;
    END;

    --------------------------------------------------
    -- 08.10 APPLY FREE SHIPPING CAMPAIGN
    --------------------------------------------------

    EXEC dbo.usp_ApplyOrderDiscount

        @OrderId = @OrderId,

        @DiscountId = @DiscountId,

        @AppliedByUserId = @UserId;

    --------------------------------------------------
    -- 08.11 VALIDATE FINAL SHIPPING FINANCIALS
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM dbo.Orders

        WHERE OrderId = @OrderId

          AND BaseShippingAmount > 0

          AND ShippingDiscountAmount =
              BaseShippingAmount

          AND ShippingAmount = 0

          AND CampaignDiscountAmount = 0
    )
    BEGIN
        THROW 57312,
            'Free shipping financials are inconsistent.',
            1;
    END;

    --------------------------------------------------
    -- 08.12 COMMIT SEED DATA
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Free shipping seed scenario created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT CONCAT('Seed error: ', ERROR_MESSAGE());
    THROW;

END CATCH;
GO

--------------------------------------------------
-- 09. DISPLAY FREE SHIPPING SEED RESULT
--------------------------------------------------

SELECT

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,

    OD.DiscountCode,
    OD.DiscountStatus,

    O.Subtotal,
    O.DiscountAmount,
    O.CampaignDiscountAmount,

    O.TaxAmount,

    O.BaseShippingAmount,
    O.ShippingDiscountAmount,
    O.ShippingAmount,

    O.TotalCampaignSavings,
    O.TotalAmount

FROM dbo.Orders AS O

INNER JOIN dbo.OrderDiscounts AS OD

    ON O.OrderId = OD.OrderId

WHERE O.InternalNotes =
    N'SEED-DISCOUNT-FREESHIPPING';

GO
SELECT 'Orders' AS TableName, COUNT_BIG(*) AS TotalRecords FROM dbo.Orders
UNION ALL SELECT 'OrderDiscounts', COUNT_BIG(*) FROM dbo.OrderDiscounts
UNION ALL SELECT 'OrderDiscountItems', COUNT_BIG(*) FROM dbo.OrderDiscountItems
UNION ALL SELECT 'CouponUsages', COUNT_BIG(*) FROM dbo.CouponUsages;
GO
