USE CommerceDB;
GO

--------------------------------------------------
-- PROCEDURE: usp_AddOrderItem
-- MODULE: Order Management
-- INTEGRATION: Discount & Coupon Management
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AddOrderItem

    @OrderId BIGINT,
    @ProductId INT,
    @WarehouseId INT,
    @Quantity INT,
    @AddedByUserId INT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @Now DATETIME2(0);

        DECLARE @LockResult INT;

        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @CurrencyCode CHAR(3);
        DECLARE @CustomerUserId INT;

        DECLARE @OrderItemId BIGINT;
        DECLARE @InventoryId INT;

        DECLARE @ProductName NVARCHAR(255);
        DECLARE @SKU NVARCHAR(100);

        DECLARE @UnitCost DECIMAL(19,2);
        DECLARE @UnitPrice DECIMAL(19,2);
        DECLARE @EffectivePrice DECIMAL(19,2);

        DECLARE @AvailableQuantity INT;

        DECLARE @ExistingQuantity INT = 0;
        DECLARE @NewQuantity BIGINT;

        DECLARE @DiscountAmount DECIMAL(19,2);
        DECLARE @TaxAmount DECIMAL(19,2);

        DECLARE @Subtotal DECIMAL(19,2);
        DECLARE @TotalDiscount DECIMAL(19,2);
        DECLARE @TotalTax DECIMAL(19,2);

        DECLARE @BaseShippingAmount DECIMAL(19,2);

        DECLARE @TaxRate DECIMAL(5,4) = 0.20;

        DECLARE @ShippingFee DECIMAL(19,2)
            = 150.00;

        DECLARE @FreeShippingThreshold DECIMAL(19,2)
            = 10000.00;

        DECLARE @OperationType VARCHAR(20);

        --------------------------------------------------
        -- 02. INPUT VALIDATION
        --------------------------------------------------

        IF @Quantity IS NULL OR @Quantity <= 0
        BEGIN
            THROW 52101,
                'Quantity must be greater than zero.',
                1;
        END;

        IF @OrderId IS NULL OR @OrderId <= 0

           OR @ProductId IS NULL OR @ProductId <= 0

           OR @WarehouseId IS NULL OR @WarehouseId <= 0

           OR @AddedByUserId IS NULL OR @AddedByUserId <= 0
        BEGIN
            THROW 52113,
                'Invalid order item parameters.',
                1;
        END;

        --------------------------------------------------
        -- 03. ACQUIRE DISCOUNT ENGINE LOCK
        --------------------------------------------------

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN
            THROW 52114,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 04. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus,

            @CurrencyCode = O.CurrencyCode,

            @CustomerUserId = C.UserId

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN dbo.Customers AS C
            WITH (HOLDLOCK)

            ON O.CustomerId = C.CustomerId

        WHERE O.OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN
            THROW 52102,
                'Order was not found.',
                1;
        END;

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 52103,
                'Items can only be added to pending orders.',
                1;
        END;

        --------------------------------------------------
        -- 05. CURRENCY VALIDATION
        --------------------------------------------------

        IF @CurrencyCode <> 'TRY'
        BEGIN
            THROW 52104,
                'Product pricing currently supports TRY only.',
                1;
        END;

        --------------------------------------------------
        -- 06. ACTOR VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @AddedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 52105,
                'User does not exist or is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 07. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF @AddedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R

                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @AddedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 52106,
                'User is not authorized to modify this order.',
                1;
        END;

        --------------------------------------------------
        -- 08. CUSTOMER ACCOUNT VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @CustomerUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 52115,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 09. ACTIVE DISCOUNT PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )
        BEGIN
            THROW 52116,
                'Remove active order discounts before modifying order items.',
                1;
        END;

        --------------------------------------------------
        -- 10. ACTIVE COUPON PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              )
        )
        BEGIN
            THROW 52117,
                'Release active coupon usages before modifying order items.',
                1;
        END;

        --------------------------------------------------
        -- 11. PAYMENT PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND
              (
                  PaymentStatus NOT IN
                  (
                      'FAILED',
                      'CANCELLED'
                  )

                  OR AuthorizedAmount > 0

                  OR CapturedAmount > 0
              )
        )
        BEGIN
            THROW 52118,
                'Order items cannot be modified after payment initiation.',
                1;
        END;

        --------------------------------------------------
        -- 12. CAMPAIGN FINANCIAL VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Orders

            WHERE OrderId = @OrderId

              AND
              (
                  CampaignDiscountAmount <> 0

                  OR ShippingDiscountAmount <> 0
              )
        )
        BEGIN
            THROW 52119,
                'Order contains inconsistent campaign financials.',
                1;
        END;

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND CampaignDiscountAmount <> 0
        )
        BEGIN
            THROW 52120,
                'Order items contain inconsistent campaign allocations.',
                1;
        END;

        --------------------------------------------------
        -- 13. PRODUCT VALIDATION
        --------------------------------------------------

        SELECT

            @ProductName = ProductName,

            @SKU = SKU,

            @UnitCost = CostPrice,

            @UnitPrice = SalePrice,

            @EffectivePrice =
                COALESCE(DiscountPrice, SalePrice)

        FROM dbo.Products
            WITH (HOLDLOCK)

        WHERE ProductId = @ProductId

          AND IsActive = 1;

        IF @ProductName IS NULL
        BEGIN
            THROW 52107,
                'Product does not exist or is inactive.',
                1;
        END;

        IF @UnitCost IS NULL
           OR @UnitPrice IS NULL
           OR @EffectivePrice IS NULL
           OR @UnitCost < 0
           OR @UnitPrice < 0
           OR @EffectivePrice < 0
           OR @EffectivePrice > @UnitPrice
        BEGIN
            THROW 52108,
                'Product pricing information is invalid.',
                1;
        END;

        --------------------------------------------------
        -- 14. WAREHOUSE VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Warehouses
                WITH (HOLDLOCK)

            WHERE WarehouseId = @WarehouseId

              AND IsActive = 1
        )
        BEGIN
            THROW 52109,
                'Warehouse does not exist or is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 15. EXISTING ORDER ITEM VALIDATION
        --------------------------------------------------

        SELECT

            @OrderItemId = OrderItemId,

            @ExistingQuantity = Quantity

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND ProductId = @ProductId

          AND WarehouseId = @WarehouseId;

        --------------------------------------------------
        -- 16. HISTORICAL DISCOUNT PROTECTION
        --------------------------------------------------

        IF @OrderItemId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.OrderDiscountItems
                   WITH (HOLDLOCK)

               WHERE OrderItemId = @OrderItemId

                 AND OrderId = @OrderId
           )
        BEGIN
            THROW 52121,
                'Order item contains historical discount allocations and cannot be modified.',
                1;
        END;

        --------------------------------------------------
        -- 17. FULFILLMENT PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND
              (
                  ReservedQuantity > 0

                  OR ShippedQuantity > 0

                  OR ReturnedQuantity > 0
              )
        )
        BEGIN
            THROW 52122,
                'Order contains existing fulfillment operations.',
                1;
        END;

        --------------------------------------------------
        -- 18. QUANTITY CALCULATION
        --------------------------------------------------

        SET @NewQuantity =

            CAST(@ExistingQuantity AS BIGINT)

            + @Quantity;

        IF @NewQuantity > 2147483647
        BEGIN
            THROW 52110,
                'Order item quantity exceeds the allowed limit.',
                1;
        END;

        --------------------------------------------------
        -- 19. INVENTORY VALIDATION
        --------------------------------------------------

        SELECT

            @InventoryId = InventoryId,

            @AvailableQuantity = AvailableQuantity

        FROM dbo.Inventory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ProductId = @ProductId

          AND WarehouseId = @WarehouseId;

        IF @InventoryId IS NULL
        BEGIN
            THROW 52111,
                'Inventory record was not found.',
                1;
        END;

        IF @AvailableQuantity < @NewQuantity
        BEGIN
            THROW 52112,
                'Insufficient available stock.',
                1;
        END;

        --------------------------------------------------
        -- 20. FINANCIAL CALCULATIONS
        --------------------------------------------------

        SET @DiscountAmount =

            CAST
            (
                CAST(@NewQuantity AS DECIMAL(10,0))

                * (@UnitPrice - @EffectivePrice)

                AS DECIMAL(19,2)
            );

        SET @TaxAmount =

            CAST
            (
                ROUND
                (
                    CAST
                    (
                        @NewQuantity * @EffectivePrice

                        AS DECIMAL(19,2)
                    )

                    * @TaxRate,

                    2
                )

                AS DECIMAL(19,2)
            );

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 21. INSERT OR UPDATE ORDER ITEM
        --------------------------------------------------

        IF @OrderItemId IS NULL
        BEGIN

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
                CampaignDiscountAmount,
                TaxAmount,
                CreatedAt
            )
            VALUES
            (
                @OrderId,
                @ProductId,
                @WarehouseId,
                @ProductName,
                @SKU,
                CAST(@NewQuantity AS INT),
                0,
                0,
                0,
                @UnitCost,
                @UnitPrice,
                @DiscountAmount,
                0,
                @TaxAmount,
                @Now
            );

            SET @OrderItemId =
                CAST(SCOPE_IDENTITY() AS BIGINT);

            SET @OperationType = 'INSERTED';

        END;

        ELSE
        BEGIN

            UPDATE dbo.OrderItems

            SET

                ProductName = @ProductName,

                SKU = @SKU,

                Quantity = CAST(@NewQuantity AS INT),

                UnitCost = @UnitCost,

                UnitPrice = @UnitPrice,

                DiscountAmount = @DiscountAmount,

                CampaignDiscountAmount = 0,

                TaxAmount = @TaxAmount,

                UpdatedAt = @Now

            WHERE OrderItemId = @OrderItemId;

            SET @OperationType = 'UPDATED';

        END;

        --------------------------------------------------
        -- 22. RECALCULATE ORDER TOTALS
        --------------------------------------------------

        SELECT

            @Subtotal =
                COALESCE(SUM(LineSubtotal), 0),

            @TotalDiscount =
                COALESCE(SUM(DiscountAmount), 0),

            @TotalTax =
                COALESCE(SUM(TaxAmount), 0)

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 23. CALCULATE BASE SHIPPING AMOUNT
        --------------------------------------------------

        SET @BaseShippingAmount =

            CASE

                WHEN @Subtotal - @TotalDiscount
                     >= @FreeShippingThreshold

                    THEN 0

                ELSE @ShippingFee

            END;

        --------------------------------------------------
        -- 24. UPDATE ORDER HEADER
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            Subtotal = @Subtotal,

            DiscountAmount = @TotalDiscount,

            CampaignDiscountAmount = 0,

            TaxAmount = @TotalTax,

            BaseShippingAmount = @BaseShippingAmount,

            ShippingDiscountAmount = 0,

            ShippingAmount = @BaseShippingAmount,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 25. CAPTURE OPERATION RESULT
        --------------------------------------------------

        SELECT

            OI.OrderItemId,

            O.OrderId,

            O.OrderNumber,

            OI.ProductId,

            OI.ProductName,

            OI.WarehouseId,

            OI.Quantity,

            OI.UnitPrice,

            OI.LineSubtotal,

            OI.DiscountAmount,

            OI.TaxAmount,

            OI.LineTotal,

            O.TotalAmount AS OrderTotalAmount,

            @OperationType AS OperationType,

            'SUCCESS' AS ExecutionStatus,

            OI.DiscountAmount
                AS BaseProductDiscountAmount,

            OI.CampaignDiscountAmount,

            OI.TotalLineDiscountAmount,

            OI.NetLineAmountAfterCampaign,

            OI.LineTotalAfterCampaign,

            OI.LineGrossProfitAfterCampaign,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings

        INTO #AddOrderItemResult

        FROM dbo.OrderItems AS OI

        INNER JOIN dbo.Orders AS O

            ON OI.OrderId = O.OrderId

        WHERE OI.OrderItemId = @OrderItemId;

        --------------------------------------------------
        -- 26. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 27. RETURN RESULT
        --------------------------------------------------

        SELECT *
        FROM #AddOrderItemResult;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;

        THROW;

    END CATCH;

END;
GO

PRINT 'usp_AddOrderItem updated successfully.';
GO