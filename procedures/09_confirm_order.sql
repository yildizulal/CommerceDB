USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_ConfirmOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_ConfirmOrder

    @OrderId BIGINT,

    @ConfirmedByUserId INT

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

        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @CurrencyCode CHAR(3);
        DECLARE @CustomerUserId INT;
        DECLARE @ChangeSource VARCHAR(20);

        DECLARE @OrderSubtotal DECIMAL(19,2);
        DECLARE @OrderDiscount DECIMAL(19,2);
        DECLARE @OrderTax DECIMAL(19,2);
        DECLARE @OrderShipping DECIMAL(19,2);

        DECLARE @ItemSubtotal DECIMAL(19,2);
        DECLARE @ItemDiscount DECIMAL(19,2);
        DECLARE @ItemTax DECIMAL(19,2);

        DECLARE @ExpectedShipping DECIMAL(19,2);

        DECLARE @ReservedItemCount INT;
        DECLARE @TotalReservedQuantity BIGINT;

        DECLARE @LockResult INT;

        DECLARE @OrderCampaignDiscount DECIMAL(19,2);
        DECLARE @OrderBaseShipping DECIMAL(19,2);
        DECLARE @OrderShippingDiscount DECIMAL(19,2);

        DECLARE @ItemCampaignDiscount DECIMAL(19,2);

        DECLARE @ActiveProductDiscount DECIMAL(19,2);
        DECLARE @ActiveShippingDiscount DECIMAL(19,2);

        DECLARE @ConfirmedDiscountCount BIGINT = 0;
        DECLARE @UsedCouponCount BIGINT = 0;

        --------------------------------------------------
        -- DISCOUNT ENGINE LOCK
        --------------------------------------------------

        IF @OrderId IS NULL OR @OrderId <= 0

           OR @ConfirmedByUserId IS NULL
           OR @ConfirmedByUserId <= 0
        BEGIN
            THROW 52417,
                'Invalid order confirmation parameters.',
                1;
        END;

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN
            THROW 52418,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 02. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus,

            @CurrencyCode = O.CurrencyCode,

            @CustomerUserId = C.UserId,

            @OrderSubtotal = O.Subtotal,

            @OrderDiscount = O.DiscountAmount,

            @OrderTax = O.TaxAmount,

            @OrderShipping = O.ShippingAmount,

            @OrderCampaignDiscount =
                O.CampaignDiscountAmount,

            @OrderBaseShipping =
                O.BaseShippingAmount,

            @OrderShippingDiscount =
                O.ShippingDiscountAmount

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN dbo.Customers AS C
            WITH (HOLDLOCK)
            ON O.CustomerId = C.CustomerId

        WHERE O.OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 52401,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'PENDING'
        BEGIN

            THROW 52402,
                'Only pending orders can be confirmed.',
                1;

        END;

        --------------------------------------------------
        -- 03. CURRENCY VALIDATION
        --------------------------------------------------

        IF @CurrencyCode <> 'TRY'
        BEGIN

            THROW 52403,
                'Order confirmation currently supports TRY only.',
                1;

        END;

        --------------------------------------------------
        -- 04. USER VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @ConfirmedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52404,
                'Confirming user does not exist or is inactive.',
                1;

        END;

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @CustomerUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52405,
                'Order customer is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 05. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @ConfirmedByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @ChangeSource = 'ADMIN';

        END

        ELSE IF @ConfirmedByUserId = @CustomerUserId
        BEGIN

            SET @ChangeSource = 'CUSTOMER';

        END

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @ConfirmedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52406,
                'User is not authorized to confirm this order.',
                1;

        END;

        --------------------------------------------------
        -- 06. STATUS HISTORY VALIDATION
        --------------------------------------------------

        DECLARE @LatestHistoryStatus VARCHAR(20);

        SELECT TOP (1)

            @LatestHistoryStatus = NewStatus

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY
            CreatedAt DESC,
            OrderStatusHistoryId DESC;

        IF @LatestHistoryStatus IS NULL
           OR @LatestHistoryStatus <> 'PENDING'
        BEGIN

            THROW 52407,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07. ADDRESS VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses
                WITH (HOLDLOCK)

            WHERE OrderId = @OrderId

              AND AddressType = 'SHIPPING'
        )

        OR NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses
                WITH (HOLDLOCK)

            WHERE OrderId = @OrderId

              AND AddressType = 'BILLING'
        )
        BEGIN

            THROW 52408,
                'Shipping and billing addresses are required.',
                1;

        END;

        --------------------------------------------------
        -- 08. PREPARE REQUIRED STOCK
        --------------------------------------------------

        DECLARE @RequiredStock TABLE
        (
            ProductId INT NOT NULL,

            WarehouseId INT NOT NULL,

            RequiredQuantity BIGINT NOT NULL,

            PRIMARY KEY (ProductId, WarehouseId)
        );

        INSERT INTO @RequiredStock
        (
            ProductId,
            WarehouseId,
            RequiredQuantity
        )
        SELECT

            ProductId,

            WarehouseId,

            SUM(CAST(Quantity AS BIGINT))

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        GROUP BY
            ProductId,
            WarehouseId;

        IF NOT EXISTS
        (
            SELECT 1
            FROM @RequiredStock
        )
        BEGIN

            THROW 52409,
                'An empty order cannot be confirmed.',
                1;

        END;

        --------------------------------------------------
        -- 09. ORDER ITEM CONSISTENCY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND
              (
                  ReservedQuantity <> 0

                  OR ShippedQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 52410,
                'Order items already contain inventory activity.',
                1;

        END;

        --------------------------------------------------
        -- 10. PRODUCT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Products AS P
                WITH (HOLDLOCK)
                ON RS.ProductId = P.ProductId

            WHERE P.ProductId IS NULL

               OR P.IsActive = 0
        )
        BEGIN

            THROW 52411,
                'Order contains inactive or invalid products.',
                1;

        END;

        --------------------------------------------------
        -- 11. WAREHOUSE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Warehouses AS W
                WITH (HOLDLOCK)
                ON RS.WarehouseId = W.WarehouseId

            WHERE W.WarehouseId IS NULL

               OR W.IsActive = 0
        )
        BEGIN

            THROW 52412,
                'Order contains inactive or invalid warehouses.',
                1;

        END;

        --------------------------------------------------
-- 12. FINANCIAL CONSISTENCY VALIDATION
--------------------------------------------------

SELECT

    @ItemSubtotal =
        COALESCE(SUM(LineSubtotal), 0),

    @ItemDiscount =
        COALESCE(SUM(DiscountAmount), 0),

    @ItemCampaignDiscount =
        COALESCE(SUM(CampaignDiscountAmount), 0),

    @ItemTax =
        COALESCE(SUM(TaxAmount), 0)

FROM dbo.OrderItems

WHERE OrderId = @OrderId;

--------------------------------------------------
-- 12.1 ACTIVE CAMPAIGN TOTALS
--------------------------------------------------

SELECT

    @ActiveProductDiscount =
        COALESCE(SUM(ProductDiscountAmount), 0),

    @ActiveShippingDiscount =
        COALESCE(SUM(ShippingDiscountAmount), 0)

FROM dbo.OrderDiscounts
    WITH (UPDLOCK, HOLDLOCK)

WHERE OrderId = @OrderId

  AND DiscountStatus = 'APPLIED';

--------------------------------------------------
-- 12.2 DISCOUNT STATUS PROTECTION
--------------------------------------------------

IF EXISTS
(
    SELECT 1

    FROM dbo.OrderDiscounts

    WHERE OrderId = @OrderId

      AND DiscountStatus = 'CONFIRMED'
)
BEGIN
    THROW 52419,
        'Pending order contains confirmed discounts.',
        1;
END;

IF EXISTS
(
    SELECT 1

    FROM dbo.CouponUsages

    WHERE OrderId = @OrderId

      AND UsageStatus = 'USED'
)
BEGIN
    THROW 52420,
        'Pending order contains used coupon records.',
        1;
END;

--------------------------------------------------
-- 12.3 CAMPAIGN FINANCIAL VALIDATION
--------------------------------------------------

IF @ItemCampaignDiscount <> @ActiveProductDiscount

   OR @OrderCampaignDiscount <> @ActiveProductDiscount

   OR @OrderShippingDiscount <> @ActiveShippingDiscount
BEGIN
    THROW 52421,
        'Order campaign financial totals are inconsistent.',
        1;
END;

--------------------------------------------------
-- 12.4 ITEM TAX VALIDATION
--------------------------------------------------

IF EXISTS
(
    SELECT 1

    FROM dbo.OrderItems

    WHERE OrderId = @OrderId

      AND TaxAmount <>
          CAST
          (
              ROUND
              (
                  (
                      LineSubtotal

                      - DiscountAmount

                      - CampaignDiscountAmount
                  )

                  * CAST(0.20 AS DECIMAL(5,4)),

                  2
              )

              AS DECIMAL(19,2)
          )
)
BEGIN
    THROW 52422,
        'Order item tax calculations are inconsistent.',
        1;
END;

--------------------------------------------------
-- 12.5 BASE SHIPPING CALCULATION
--------------------------------------------------

SET @ExpectedShipping =

    CASE

        WHEN @ItemSubtotal - @ItemDiscount
             >= 10000.00

            THEN 0

        ELSE 150.00

    END;

--------------------------------------------------
-- 12.6 SHIPPING FINANCIAL VALIDATION
--------------------------------------------------

IF @OrderBaseShipping <> @ExpectedShipping

   OR @OrderShippingDiscount > @OrderBaseShipping

   OR @OrderShipping <>
      @OrderBaseShipping - @OrderShippingDiscount
BEGIN
    THROW 52423,
        'Order shipping financials are inconsistent.',
        1;
END;

--------------------------------------------------
-- 12.7 ORDER HEADER FINANCIAL VALIDATION
--------------------------------------------------

IF @OrderSubtotal <> @ItemSubtotal

   OR @OrderDiscount <>
      @ItemDiscount + @ItemCampaignDiscount

   OR @OrderTax <> @ItemTax
BEGIN
    THROW 52413,
        'Order financial totals are inconsistent.',
        1;
END;

        --------------------------------------------------
        -- 12.8 LINE TOTAL VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Orders AS O

            CROSS APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(LineTotalAfterCampaign),
                        0
                    ) AS TotalLineAmount

                FROM dbo.OrderItems

                WHERE OrderId = @OrderId

            ) AS A

            WHERE O.OrderId = @OrderId

                AND CAST(O.TotalAmount AS DECIMAL(28,2)) =

                    CAST(A.TotalLineAmount AS DECIMAL(28,2))

                    + CAST(O.ShippingAmount AS DECIMAL(28,2))
        )
        BEGIN
            THROW 52424,
                'Order total does not match campaign-adjusted item totals.',
                1;
        END;

        --------------------------------------------------
        -- 13. DUPLICATE INVENTORY ACTIVITY PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId
        )
        BEGIN

            THROW 52414,
                'Inventory movements already exist for this order.',
                1;

        END;

        --------------------------------------------------
        -- 14. INVENTORY VALIDATION AND LOCKING
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredStock AS RS

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RS.ProductId = I.ProductId

               AND RS.WarehouseId = I.WarehouseId

            WHERE I.InventoryId IS NULL

               OR I.AvailableQuantity < RS.RequiredQuantity
        )
        BEGIN

            THROW 52415,
                'Insufficient available stock for order confirmation.',
                1;

        END;

        --------------------------------------------------
        -- 15. PREPARE INVENTORY CHANGE TRACKING
        --------------------------------------------------

        DECLARE @InventoryChanges TABLE
        (
            InventoryId INT PRIMARY KEY,

            Quantity INT NOT NULL,

            PreviousStock INT NOT NULL,

            NewStock INT NOT NULL,

            PreviousReserved INT NOT NULL,

            NewReserved INT NOT NULL
        );

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 16. RESERVE INVENTORY
        --------------------------------------------------

        UPDATE I

        SET

            I.ReservedQuantity =
                I.ReservedQuantity
                + CAST(RS.RequiredQuantity AS INT),

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            inserted.ReservedQuantity
                - deleted.ReservedQuantity,

            deleted.StockQuantity,

            inserted.StockQuantity,

            deleted.ReservedQuantity,

            inserted.ReservedQuantity

        INTO @InventoryChanges
        (
            InventoryId,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved
        )

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredStock AS RS

            ON I.ProductId = RS.ProductId

           AND I.WarehouseId = RS.WarehouseId;

        --------------------------------------------------
        -- 17. RESERVATION COUNT VALIDATION
        --------------------------------------------------

        IF
        (
            SELECT COUNT(*)
            FROM @InventoryChanges
        )
        <>
        (
            SELECT COUNT(*)
            FROM @RequiredStock
        )
        BEGIN

            THROW 52416,
                'Unexpected inventory reservation count.',
                1;

        END;

        --------------------------------------------------
        -- 18. CREATE INVENTORY MOVEMENTS
        --------------------------------------------------

        INSERT INTO dbo.InventoryMovements
        (
            InventoryId,
            MovementType,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            ReferenceType,
            ReferenceId,
            Description,
            CreatedByUserId,
            CreatedAt
        )
        SELECT

            InventoryId,

            'RESERVATION',

            Quantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            'ORDER',

            @OrderId,

            N'Inventory reserved for confirmed customer order.',

            @ConfirmedByUserId,

            @Now

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 19. UPDATE ORDER ITEM RESERVATIONS
        --------------------------------------------------

        UPDATE dbo.OrderItems

        SET

            ReservedQuantity = Quantity,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        SET @ReservedItemCount = @@ROWCOUNT;

        SELECT

            @TotalReservedQuantity =
                SUM(CAST(Quantity AS BIGINT))

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 20. UPDATE ORDER STATUS
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            OrderStatus = 'CONFIRMED',

            ConfirmedAt = @Now,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 20.1 CONFIRM ORDER DISCOUNTS
        --------------------------------------------------

        EXEC dbo.usp_ConfirmOrderDiscounts

                @OrderId = @OrderId,

                @ConfirmedByUserId = @ConfirmedByUserId,

                @ReturnResults = 0;

        --------------------------------------------------
        -- 20.2 VALIDATE FINAL DISCOUNT STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus = 'APPLIED'
        )
        BEGIN
            THROW 52425,
                'Order contains unconfirmed campaign discounts.',
                1;
        END;

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages

            WHERE OrderId = @OrderId

              AND UsageStatus = 'RESERVED'
        )
        BEGIN
            THROW 52426,
                'Order contains unconfirmed coupon reservations.',
                1;
        END;

        --------------------------------------------------
        -- 20.3 CAPTURE DISCOUNT CONFIRMATION TOTALS
        --------------------------------------------------

        SELECT

            @ConfirmedDiscountCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND DiscountStatus = 'CONFIRMED';

        SELECT

            @UsedCouponCount = COUNT_BIG(*)

        FROM dbo.CouponUsages

        WHERE OrderId = @OrderId

          AND UsageStatus = 'USED';

        --------------------------------------------------
        -- 21. CREATE STATUS HISTORY
        --------------------------------------------------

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
        VALUES
        (
            @OrderId,

            'PENDING',

            'CONFIRMED',

            @ConfirmedByUserId,

            @ChangeSource,

            N'Order confirmed.',

            N'Required inventory successfully reserved.',

            @Now
        );

        --------------------------------------------------
        -- 22. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 23. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            O.OrderStatus,

            O.TotalAmount,

            O.CurrencyCode,

            O.ConfirmedAt,

            @ReservedItemCount
                AS ReservedItemCount,

            @TotalReservedQuantity
                AS TotalReservedQuantity,

            'SUCCESS' AS ExecutionStatus,

            @ConfirmedDiscountCount
                AS ConfirmedDiscountCount,

            @UsedCouponCount
                AS UsedCouponCount,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.DiscountAmount,

            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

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