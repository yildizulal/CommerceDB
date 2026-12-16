USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SEED: Coupon Usage Scenarios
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
        THROW 57401,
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

    DECLARE @ProductId INT;
    DECLARE @WarehouseId INT;

    DECLARE @OrderId BIGINT;
    DECLARE @OrderDiscountId BIGINT;
    DECLARE @CouponId INT;

    DECLARE @ScenarioId INT = 1;

    DECLARE @ScenarioCode NVARCHAR(100);
    DECLARE @CouponCode VARCHAR(50);
    DECLARE @FinalAction VARCHAR(20);

    DECLARE @ExpectedUsageStatus VARCHAR(20);
    DECLARE @ExpectedReleaseSource VARCHAR(30);

    --------------------------------------------------
    -- 03. DEFINE COUPON SCENARIOS
    --------------------------------------------------

    DECLARE @Scenarios TABLE
    (
        ScenarioId INT PRIMARY KEY,

        ScenarioCode NVARCHAR(100),

        CouponCode VARCHAR(50),

        ProductId INT,

        FinalAction VARCHAR(20),

        ExpectedUsageStatus VARCHAR(20),

        ExpectedReleaseSource VARCHAR(30) NULL
    );

    INSERT INTO @Scenarios
    VALUES
    (
        1,
        N'SEED-COUPON-ACCESSORY',
        'ACCESSORY10',
        11,
        'KEEP',
        'RESERVED',
        NULL
    ),
    (
        2,
        N'SEED-COUPON-PRODUCT',
        'PRODUCT750',
        1,
        'CONFIRM',
        'USED',
        NULL
    ),
    (
        3,
        N'SEED-COUPON-REMOVAL',
        'BRAND15',
        11,
        'REMOVE',
        'RELEASED',
        'MANUAL_REMOVAL'
    ),
    (
        4,
        N'SEED-COUPON-CANCELLATION',
        'FREESHIP',
        1,
        'CANCEL',
        'RELEASED',
        'ORDER_CANCELLATION'
    ),
    (
        5,
        N'SEED-COUPON-LOYALTY',
        'LOYALTY200',
        1,
        'KEEP',
        'RESERVED',
        NULL
    );

    --------------------------------------------------
    -- 04. PREVENT DUPLICATE SEED EXECUTION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @Scenarios AS S

            ON O.InternalNotes = S.ScenarioCode
    )
    BEGIN
        THROW 57402,
            'Coupon seed data already exists.',
            1;
    END;

    --------------------------------------------------
    -- 05. PROCESS COUPON SCENARIOS
    --------------------------------------------------

    WHILE @ScenarioId <= 5
    BEGIN

        SET @OrderId = NULL;
        SET @OrderDiscountId = NULL;
        SET @CouponId = NULL;
        SET @WarehouseId = NULL;

        SELECT

            @ScenarioCode = ScenarioCode,

            @CouponCode = CouponCode,

            @ProductId = ProductId,

            @FinalAction = FinalAction,

            @ExpectedUsageStatus =
                ExpectedUsageStatus,

            @ExpectedReleaseSource =
                ExpectedReleaseSource

        FROM @Scenarios

        WHERE ScenarioId = @ScenarioId;

        --------------------------------------------------
        -- 05.1 IDENTIFY AVAILABLE COUPON
        --------------------------------------------------

        SELECT

            @CouponId = C.CouponId

        FROM dbo.Coupons AS C

        INNER JOIN dbo.Discounts AS D

            ON C.DiscountId = D.DiscountId

        WHERE C.CouponCode = @CouponCode

          AND C.IsActive = 1

          AND D.IsActive = 1

          AND D.ApplicationType = 'COUPON'

          AND D.CurrencyCode = 'TRY'

          AND C.StartDate <= SYSUTCDATETIME()

          AND D.StartDate <= SYSUTCDATETIME()

          AND
          (
              C.EndDate IS NULL

              OR C.EndDate >= SYSUTCDATETIME()
          )

          AND
          (
              D.EndDate IS NULL

              OR D.EndDate >= SYSUTCDATETIME()
          );

        IF @CouponId IS NULL
        BEGIN
            THROW 57403,
                'Required seed coupon is unavailable.',
                1;
        END;

        --------------------------------------------------
        -- 05.2 IDENTIFY AVAILABLE WAREHOUSE
        --------------------------------------------------

        SELECT TOP (1)

            @WarehouseId = I.WarehouseId

        FROM dbo.Inventory AS I

        INNER JOIN dbo.Warehouses AS W

            ON I.WarehouseId = W.WarehouseId

        INNER JOIN dbo.Products AS P

            ON I.ProductId = P.ProductId

        WHERE I.ProductId = @ProductId

          AND I.AvailableQuantity >= 1

          AND W.IsActive = 1

          AND P.IsActive = 1

        ORDER BY

            I.AvailableQuantity DESC,

            I.WarehouseId;

        IF @WarehouseId IS NULL
        BEGIN
            THROW 57404,
                'No available inventory for coupon seed.',
                1;
        END;

        --------------------------------------------------
        -- 05.3 CREATE ORDER
        --------------------------------------------------

        EXEC dbo.usp_CreateOrder

            @CustomerId = @CustomerId,

            @CreatedByUserId = @UserId,

            @CurrencyCode = 'TRY',

            @CustomerNotes =
                N'Coupon usage demonstration order.',

            @InternalNotes = @ScenarioCode;

        --------------------------------------------------
        -- 05.4 IDENTIFY CREATED ORDER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Orders

        WHERE InternalNotes = @ScenarioCode

          AND CustomerId = @CustomerId;

        IF @OrderId IS NULL
        BEGIN
            THROW 57405,
                'Coupon seed order could not be identified.',
                1;
        END;

        --------------------------------------------------
        -- 05.5 ADD ORDER ITEM
        --------------------------------------------------

        EXEC dbo.usp_AddOrderItem

            @OrderId = @OrderId,

            @ProductId = @ProductId,

            @WarehouseId = @WarehouseId,

            @Quantity = 1,

            @AddedByUserId = @UserId;

        --------------------------------------------------
        -- 05.6 SET ORDER ADDRESSES
        --------------------------------------------------

        EXEC dbo.usp_SetOrderAddresses

            @OrderId = @OrderId,

            @ShippingAddressId = @ShippingAddressId,

            @BillingAddressId = @BillingAddressId,

            @UpdatedByUserId = @UserId;

        --------------------------------------------------
        -- 05.7 APPLY COUPON
        --------------------------------------------------

        EXEC dbo.usp_ApplyCoupon

            @OrderId = @OrderId,

            @CouponCode = @CouponCode,

            @AppliedByUserId = @UserId;

        --------------------------------------------------
        -- 05.8 IDENTIFY APPLIED ORDER DISCOUNT
        --------------------------------------------------

        SELECT

            @OrderDiscountId = OrderDiscountId

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND CouponId = @CouponId

          AND DiscountStatus = 'APPLIED';

        IF @OrderDiscountId IS NULL
        BEGIN
            THROW 57406,
                'Coupon order discount could not be identified.',
                1;
        END;

        --------------------------------------------------
        -- 05.9 EXECUTE FINAL SCENARIO ACTION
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
                    N'Seed demonstration: manual coupon removal.';

        END;

        ELSE IF @FinalAction = 'CANCEL'
        BEGIN

            EXEC dbo.usp_CancelOrder

                @OrderId = @OrderId,

                @CancelledByUserId = @UserId,

                @CancellationReason =
                    N'Seed demonstration: coupon order cancellation.';

        END;

        --------------------------------------------------
        -- 05.10 VALIDATE FINAL COUPON STATE
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages AS CU

            INNER JOIN dbo.OrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            WHERE CU.OrderId = @OrderId

              AND CU.CustomerId = @CustomerId

              AND CU.CouponId = @CouponId

              AND OD.OrderDiscountId =
                  @OrderDiscountId

              AND CU.UsageStatus =
                  @ExpectedUsageStatus

              AND
              (
                  (
                      @ExpectedUsageStatus = 'RESERVED'

                      AND OD.DiscountStatus = 'APPLIED'
                  )

                  OR
                  (
                      @ExpectedUsageStatus = 'USED'

                      AND OD.DiscountStatus = 'CONFIRMED'
                  )

                  OR
                  (
                      @ExpectedUsageStatus = 'RELEASED'

                      AND OD.DiscountStatus = 'RELEASED'
                  )
              )

              AND
              (
                  OD.ReleaseSource =
                      @ExpectedReleaseSource

                  OR
                  (
                      OD.ReleaseSource IS NULL

                      AND @ExpectedReleaseSource IS NULL
                  )
              )
        )
        BEGIN
            THROW 57407,
                'Final coupon usage state is inconsistent.',
                1;
        END;

        SET @ScenarioId += 1;

    END;

    --------------------------------------------------
    -- 06. COMMIT SEED DATA
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Coupon usage seed scenarios created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO

--------------------------------------------------
-- 07. DISPLAY COUPON SEED RESULTS
--------------------------------------------------

SELECT

    O.OrderId,
    O.OrderNumber,
    O.InternalNotes,
    O.CustomerId,
    O.OrderStatus,

    CU.CouponUsageId,

    OD.CouponCode,
    OD.DiscountCode,

    OD.DiscountStatus,
    CU.UsageStatus,
    OD.ReleaseSource,

    OD.ProductDiscountAmount,
    OD.ShippingDiscountAmount,

    O.Subtotal,
    O.BaseProductDiscountAmount,
    O.CampaignDiscountAmount,

    O.TaxAmount,

    O.BaseShippingAmount,
    O.ShippingDiscountAmount,
    O.ShippingAmount,

    O.TotalCampaignSavings,
    O.TotalAmount,

    CU.ReservedAt,
    CU.UsedAt,
    CU.ReleasedAt

FROM dbo.CouponUsages AS CU

INNER JOIN dbo.OrderDiscounts AS OD

    ON CU.OrderDiscountId = OD.OrderDiscountId

INNER JOIN dbo.Orders AS O

    ON CU.OrderId = O.OrderId

WHERE O.InternalNotes LIKE N'SEED-COUPON-%'

ORDER BY O.OrderId;
GO