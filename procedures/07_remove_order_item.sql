USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_RemoveOrderItem
-- MODULE: Order Management
-- INTEGRATION: Discount & Coupon Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_RemoveOrderItem

    @OrderId BIGINT,
    @OrderItemId BIGINT,
    @RemovedByUserId INT,
    @Quantity INT = NULL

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

        DECLARE @ExistingQuantity INT;
        DECLARE @RemovedQuantity INT;
        DECLARE @RemainingQuantity INT;

        DECLARE @ReservedQuantity INT;
        DECLARE @ShippedQuantity INT;
        DECLARE @ReturnedQuantity INT;

        DECLARE @UnitPrice DECIMAL(19,2);
        DECLARE @ExistingDiscount DECIMAL(19,2);

        DECLARE @NewDiscount DECIMAL(19,2);
        DECLARE @NewTax DECIMAL(19,2);
        DECLARE @NewLineSubtotal DECIMAL(19,2);

        DECLARE @RemainingItems BIGINT;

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

        IF @Quantity IS NOT NULL
           AND @Quantity <= 0
        BEGIN
            THROW 52201,
                'Quantity must be greater than zero.',
                1;
        END;

        IF @OrderId IS NULL OR @OrderId <= 0

           OR @OrderItemId IS NULL OR @OrderItemId <= 0

           OR @RemovedByUserId IS NULL
           OR @RemovedByUserId <= 0
        BEGIN
            THROW 52210,
                'Invalid order item removal parameters.',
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
            THROW 52211,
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
            THROW 52202,
                'Order was not found.',
                1;
        END;

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 52203,
                'Items can only be removed from pending orders.',
                1;
        END;

        --------------------------------------------------
        -- 05. CURRENCY VALIDATION
        --------------------------------------------------

        IF @CurrencyCode <> 'TRY'
        BEGIN
            THROW 52204,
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

            WHERE UserId = @RemovedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 52205,
                'User does not exist or is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 07. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF @RemovedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R

                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @RemovedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 52206,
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
            THROW 52212,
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
            THROW 52213,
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
            THROW 52214,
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
            THROW 52215,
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
            THROW 52216,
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
            THROW 52217,
                'Order items contain inconsistent campaign allocations.',
                1;
        END;

        --------------------------------------------------
        -- 13. ORDER ITEM VALIDATION
        --------------------------------------------------

        SELECT

            @ExistingQuantity = Quantity,

            @ReservedQuantity = ReservedQuantity,

            @ShippedQuantity = ShippedQuantity,

            @ReturnedQuantity = ReturnedQuantity,

            @UnitPrice = UnitPrice,

            @ExistingDiscount = DiscountAmount

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderItemId = @OrderItemId

          AND OrderId = @OrderId;

        IF @ExistingQuantity IS NULL
        BEGIN
            THROW 52207,
                'Order item was not found in this order.',
                1;
        END;

        --------------------------------------------------
        -- 14. HISTORICAL DISCOUNT PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscountItems
                WITH (HOLDLOCK)

            WHERE OrderItemId = @OrderItemId

              AND OrderId = @OrderId
        )
        BEGIN
            THROW 52218,
                'Order item contains historical discount allocations and cannot be modified.',
                1;
        END;

        --------------------------------------------------
        -- 15. SHIPMENT HISTORY PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems
                WITH (HOLDLOCK)

            WHERE OrderItemId = @OrderItemId

              AND OrderId = @OrderId
        )
        BEGIN
            THROW 52219,
                'Order item contains shipment history and cannot be modified.',
                1;
        END;

        --------------------------------------------------
        -- 16. INVENTORY CONSISTENCY VALIDATION
        --------------------------------------------------

        IF @ReservedQuantity <> 0

           OR @ShippedQuantity <> 0

           OR @ReturnedQuantity <> 0
        BEGIN
            THROW 52208,
                'Order item contains inventory activity.',
                1;
        END;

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
            THROW 52220,
                'Order contains existing fulfillment operations.',
                1;
        END;

        --------------------------------------------------
        -- 17. CALCULATE REMAINING QUANTITY
        --------------------------------------------------

        SET @RemovedQuantity =
            COALESCE(@Quantity, @ExistingQuantity);

        IF @RemovedQuantity > @ExistingQuantity
        BEGIN
            THROW 52209,
                'Removed quantity exceeds existing quantity.',
                1;
        END;

        SET @RemainingQuantity =
            @ExistingQuantity - @RemovedQuantity;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 18. DELETE OR UPDATE ORDER ITEM
        --------------------------------------------------

        IF @RemainingQuantity = 0
        BEGIN

            DELETE FROM dbo.OrderItems

            WHERE OrderItemId = @OrderItemId

              AND OrderId = @OrderId;

            IF @@ROWCOUNT <> 1
            BEGIN
                THROW 52221,
                    'Order item deletion failed.',
                    1;
            END;

            SET @OperationType = 'DELETED';

        END;

        ELSE
        BEGIN

            --------------------------------------------------
            -- PRESERVE EXISTING PRICE SNAPSHOT
            --------------------------------------------------

            SET @NewLineSubtotal =

                CAST
                (
                    CAST(@RemainingQuantity AS DECIMAL(10,0))

                    * @UnitPrice

                    AS DECIMAL(19,2)
                );

            --------------------------------------------------
            -- RECALCULATE BASE PRODUCT DISCOUNT
            --------------------------------------------------

            SET @NewDiscount =

                CAST
                (
                    ROUND
                    (
                        @ExistingDiscount

                        * CAST(@RemainingQuantity AS DECIMAL(10,0))

                        / CAST(@ExistingQuantity AS DECIMAL(10,0)),

                        2
                    )

                    AS DECIMAL(19,2)
                );

            IF @NewDiscount > @NewLineSubtotal
            BEGIN
                THROW 52222,
                    'Recalculated discount exceeds item subtotal.',
                    1;
            END;

            --------------------------------------------------
            -- RECALCULATE TAX AMOUNT
            --------------------------------------------------

            SET @NewTax =

                CAST
                (
                    ROUND
                    (
                        (@NewLineSubtotal - @NewDiscount)

                        * @TaxRate,

                        2
                    )

                    AS DECIMAL(19,2)
                );

            --------------------------------------------------
            -- UPDATE REMAINING ORDER ITEM
            --------------------------------------------------

            UPDATE dbo.OrderItems

            SET

                Quantity = @RemainingQuantity,

                DiscountAmount = @NewDiscount,

                CampaignDiscountAmount = 0,

                TaxAmount = @NewTax,

                UpdatedAt = @Now

            WHERE OrderItemId = @OrderItemId

              AND OrderId = @OrderId;

            IF @@ROWCOUNT <> 1
            BEGIN
                THROW 52223,
                    'Order item update failed.',
                    1;
            END;

            SET @OperationType = 'UPDATED';

        END;

        --------------------------------------------------
        -- 19. RECALCULATE ORDER TOTALS
        --------------------------------------------------

        SELECT

            @RemainingItems = COUNT_BIG(*),

            @Subtotal =
                COALESCE(SUM(LineSubtotal), 0),

            @TotalDiscount =
                COALESCE(SUM(DiscountAmount), 0),

            @TotalTax =
                COALESCE(SUM(TaxAmount), 0)

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 20. CALCULATE BASE SHIPPING AMOUNT
        --------------------------------------------------

        SET @BaseShippingAmount =

            CASE

                WHEN @RemainingItems = 0
                    THEN 0

                WHEN @Subtotal - @TotalDiscount
                     >= @FreeShippingThreshold
                    THEN 0

                ELSE @ShippingFee

            END;

        --------------------------------------------------
        -- 21. UPDATE ORDER HEADER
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
        -- 22. CAPTURE OPERATION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            @OrderItemId AS OrderItemId,

            @ExistingQuantity AS PreviousQuantity,

            @RemovedQuantity AS RemovedQuantity,

            @RemainingQuantity AS RemainingQuantity,

            @RemainingItems AS RemainingOrderItems,

            O.Subtotal,

            O.DiscountAmount,

            O.TaxAmount,

            O.ShippingAmount,

            O.TotalAmount,

            @OperationType AS OperationType,

            'SUCCESS' AS ExecutionStatus,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.TotalCampaignSavings

        INTO #RemoveOrderItemResult

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

        --------------------------------------------------
        -- 23. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 24. RETURN RESULT
        --------------------------------------------------

        SELECT *
        FROM #RemoveOrderItemResult;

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

PRINT 'usp_RemoveOrderItem updated successfully.';
GO