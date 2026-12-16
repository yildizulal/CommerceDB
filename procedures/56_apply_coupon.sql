USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_ApplyCoupon
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ApplyCoupon

    @OrderId BIGINT,
    @CouponCode VARCHAR(MAX),
    @AppliedByUserId INT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    --------------------------------------------------
    -- VARIABLES
    --------------------------------------------------

    DECLARE @Now DATETIME2(0);

    DECLARE @LockResult INT;

    DECLARE @CustomerId INT;
    DECLARE @CustomerUserId INT;

    DECLARE @OrderStatus VARCHAR(20);
    DECLARE @CurrencyCode CHAR(3);

    DECLARE @PreviousTotalAmount DECIMAL(19,2);
    DECLARE @BaseShippingAmount DECIMAL(19,2);
    DECLARE @CurrentShippingAmount DECIMAL(19,2);

    DECLARE @CouponId INT;
    DECLARE @CouponName NVARCHAR(150);

    DECLARE @CouponIsActive BIT;
    DECLARE @CouponStartDate DATETIME2(0);
    DECLARE @CouponEndDate DATETIME2(0);

    DECLARE @IsCustomerRestricted BIT;
    DECLARE @IsFirstOrderOnly BIT;

    DECLARE @CouponMaximumUsageCount INT;
    DECLARE @CouponMaximumUsagePerCustomer INT;

    DECLARE @DiscountId INT;
    DECLARE @DiscountCode VARCHAR(50);
    DECLARE @DiscountName NVARCHAR(150);

    DECLARE @DiscountType VARCHAR(20);
    DECLARE @DiscountScope VARCHAR(20);
    DECLARE @ApplicationType VARCHAR(20);

    DECLARE @DiscountValue DECIMAL(19,2);
    DECLARE @DiscountCurrencyCode CHAR(3);

    DECLARE @MinimumOrderAmount DECIMAL(19,2);
    DECLARE @MaximumDiscountAmount DECIMAL(19,2);

    DECLARE @CampaignIsActive BIT;
    DECLARE @CampaignStartDate DATETIME2(0);
    DECLARE @CampaignEndDate DATETIME2(0);

    DECLARE @CampaignMaximumUsageCount INT;
    DECLARE @CampaignMaximumUsagePerCustomer INT;

    DECLARE @IsStackable BIT;

    DECLARE @CampaignUsageCount BIGINT;
    DECLARE @CampaignCustomerUsageCount BIGINT;

    DECLARE @CouponUsageCount BIGINT;
    DECLARE @CouponCustomerUsageCount BIGINT;

    DECLARE @OrderNetAmount DECIMAL(19,2);
    DECLARE @EligibleAmount DECIMAL(19,2);

    DECLARE @TotalDiscountAmount DECIMAL(19,2);

    DECLARE @ProductDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @ShippingDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @DiscountCents DECIMAL(19,0);
    DECLARE @EligibleCents DECIMAL(19,0);

    DECLARE @AllocatedAmount DECIMAL(19,2);
    DECLARE @RemainingCents BIGINT;

    DECLARE @OrderDiscountId BIGINT;
    DECLARE @CouponUsageId BIGINT;

    DECLARE @ApplicationOrder INT;

    DECLARE @NewSubtotal DECIMAL(19,2);
    DECLARE @NewBaseDiscountAmount DECIMAL(19,2);
    DECLARE @NewCampaignDiscountAmount DECIMAL(19,2);
    DECLARE @NewTaxAmount DECIMAL(19,2);
    DECLARE @NewShippingDiscountAmount DECIMAL(19,2);

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0

           OR @AppliedByUserId IS NULL
           OR @AppliedByUserId <= 0

        BEGIN
            THROW 56501,
                'Invalid coupon application parameters.',
                1;
        END;

        --------------------------------------------------
        -- 02. NORMALIZE COUPON CODE
        --------------------------------------------------

        SET @CouponCode =
            UPPER
            (
                TRIM(@CouponCode)
                COLLATE Latin1_General_100_CI_AS
            );

        IF @CouponCode IS NULL

           OR LEN(@CouponCode) = 0

           OR DATALENGTH(@CouponCode) > 50

           OR @CouponCode
              COLLATE Latin1_General_100_BIN2
              LIKE '%[^A-Z0-9_-]%'

        BEGIN
            THROW 56502,
                'Invalid coupon code format.',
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
            THROW 56503,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 04. LOCK AND LOAD ORDER
        --------------------------------------------------

        SELECT
            @CustomerId = CustomerId,
            @OrderStatus = OrderStatus,
            @CurrencyCode = CurrencyCode,

            @PreviousTotalAmount = TotalAmount,

            @BaseShippingAmount = BaseShippingAmount,

            @CurrentShippingAmount = ShippingAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @CustomerId IS NULL
        BEGIN
            THROW 56504,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 05. LOCK AND LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CustomerId = @CustomerId;

        IF @CustomerUserId IS NULL
        BEGIN
            THROW 56505,
                'Order customer does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 06. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @AppliedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56506,
                'Applying user does not exist or is inactive.',
                1;
        END;

        IF @AppliedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @AppliedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56507,
                'User is not authorized to apply coupons.',
                1;
        END;

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @CustomerUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56508,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 07. VALIDATE ORDER STATUS AND CURRENCY
        --------------------------------------------------

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 56509,
                'Coupons can only be applied to pending orders.',
                1;
        END;

        IF @CurrencyCode <> 'TRY'
        BEGIN
            THROW 56510,
                'Current order financial engine supports TRY only.',
                1;
        END;

        --------------------------------------------------
        -- 08. PAYMENT PROTECTION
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
            THROW 56511,
                'Order financials cannot be changed after payment initiation.',
                1;
        END;

        --------------------------------------------------
        -- 09. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId
        )
        BEGIN
            THROW 56512,
                'Order does not contain any items.',
                1;
        END;

        --------------------------------------------------
        -- 10. IDENTIFY COUPON AND CAMPAIGN
        --------------------------------------------------

        SELECT
            @CouponId = CouponId,
            @DiscountId = DiscountId

        FROM dbo.Coupons

        WHERE CouponCode =
            CONVERT(VARCHAR(50), @CouponCode)
            COLLATE Latin1_General_100_BIN2;

        IF @CouponId IS NULL
        BEGIN
            THROW 56513,
                'Coupon does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 11. LOCK AND LOAD CAMPAIGN
        --------------------------------------------------

        SELECT
            @DiscountCode = DiscountCode,
            @DiscountName = DiscountName,

            @DiscountType = DiscountType,
            @DiscountScope = DiscountScope,
            @ApplicationType = ApplicationType,

            @DiscountValue = DiscountValue,
            @DiscountCurrencyCode = CurrencyCode,

            @MinimumOrderAmount = MinimumOrderAmount,
            @MaximumDiscountAmount = MaximumDiscountAmount,

            @CampaignMaximumUsageCount =
                MaximumUsageCount,

            @CampaignMaximumUsagePerCustomer =
                MaximumUsagePerCustomer,

            @CampaignStartDate = StartDate,
            @CampaignEndDate = EndDate,

            @CampaignIsActive = IsActive,
            @IsStackable = IsStackable

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @DiscountCode IS NULL
        BEGIN
            THROW 56514,
                'Parent discount campaign does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 12. LOCK AND LOAD COUPON
        --------------------------------------------------

        SELECT
            @CouponName = CouponName,

            @CouponIsActive = IsActive,

            @CouponStartDate = StartDate,
            @CouponEndDate = EndDate,

            @CouponMaximumUsageCount =
                MaximumUsageCount,

            @CouponMaximumUsagePerCustomer =
                MaximumUsagePerCustomer,

            @IsCustomerRestricted =
                IsCustomerRestricted,

            @IsFirstOrderOnly =
                IsFirstOrderOnly

        FROM dbo.Coupons
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CouponId = @CouponId

          AND DiscountId = @DiscountId

          AND CouponCode =
              CONVERT(VARCHAR(50), @CouponCode)
              COLLATE Latin1_General_100_BIN2;

        IF @CouponName IS NULL
        BEGIN
            THROW 56515,
                'Coupon configuration has changed.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 13. VALIDATE APPLICATION TYPE
        --------------------------------------------------

        IF @ApplicationType <> 'COUPON'
        BEGIN
            THROW 56516,
                'Campaign does not support coupon usage.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE CAMPAIGN VALIDITY
        --------------------------------------------------

        IF @CampaignIsActive = 0

           OR @CampaignStartDate > @Now

           OR
           (
               @CampaignEndDate IS NOT NULL

               AND @CampaignEndDate <= @Now
           )
        BEGIN
            THROW 56517,
                'Discount campaign is not currently valid.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE COUPON VALIDITY
        --------------------------------------------------

        IF @CouponIsActive = 0

           OR @CouponStartDate > @Now

           OR
           (
               @CouponEndDate IS NOT NULL

               AND @CouponEndDate <= @Now
           )
        BEGIN
            THROW 56518,
                'Coupon is not currently valid.',
                1;
        END;

        --------------------------------------------------
        -- 16. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode
               COLLATE Latin1_General_100_BIN2
           <>
           @DiscountCurrencyCode
               COLLATE Latin1_General_100_BIN2

        BEGIN
            THROW 56519,
                'Coupon currency does not match order currency.',
                1;
        END;

        --------------------------------------------------
        -- 17. VALIDATE CUSTOMER RESTRICTION
        --------------------------------------------------

        IF @IsCustomerRestricted = 1

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.CouponCustomers

               WHERE CouponId = @CouponId

                 AND CustomerId = @CustomerId

                 AND IsActive = 1
           )
        BEGIN
            THROW 56520,
                'Customer is not authorized to use this coupon.',
                1;
        END;

        --------------------------------------------------
        -- 18. VALIDATE FIRST ORDER REQUIREMENT
        --------------------------------------------------

        IF @IsFirstOrderOnly = 1

           AND EXISTS
           (
               SELECT 1

               FROM dbo.Orders

               WHERE CustomerId = @CustomerId

                 AND OrderId <> @OrderId

                 AND ConfirmedAt IS NOT NULL

                 AND OrderStatus <> 'CANCELLED'
           )
        BEGIN
            THROW 56521,
                'Coupon is only available for the first order.',
                1;
        END;

        --------------------------------------------------
        -- 19. PREVENT MULTIPLE FIRST ORDER RESERVATIONS
        --------------------------------------------------

        IF @IsFirstOrderOnly = 1

           AND EXISTS
           (
               SELECT 1

               FROM dbo.CouponUsages AS CU

               INNER JOIN dbo.Coupons AS C

                   ON CU.CouponId = C.CouponId

               WHERE CU.CustomerId = @CustomerId

                 AND CU.OrderId <> @OrderId

                 AND CU.UsageStatus = 'RESERVED'

                 AND C.IsFirstOrderOnly = 1
           )
        BEGIN
            THROW 56522,
                'A first-order coupon is reserved for another order.',
                1;
        END;

        --------------------------------------------------
        -- 20. PREVENT DUPLICATE CAMPAIGN APPLICATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountId = @DiscountId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )
        BEGIN
            THROW 56523,
                'Campaign is already applied to this order.',
                1;
        END;

        --------------------------------------------------
        -- 21. PREVENT DUPLICATE COUPON APPLICATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages

            WHERE OrderId = @OrderId

              AND CouponId = @CouponId

              AND UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              )
        )
        BEGIN
            THROW 56524,
                'Coupon is already applied to this order.',
                1;
        END;

        --------------------------------------------------
        -- 22. VALIDATE DISCOUNT STACKING
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            INNER JOIN dbo.Discounts AS D

                ON OD.DiscountId = D.DiscountId

            WHERE OD.OrderId = @OrderId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

              AND
              (
                  @IsStackable = 0

                  OR D.IsStackable = 0
              )
        )
        BEGIN
            THROW 56525,
                'Coupon cannot be combined with existing discounts.',
                1;
        END;

        --------------------------------------------------
        -- 23. VALIDATE CAMPAIGN USAGE LIMIT
        --------------------------------------------------

        SELECT
            @CampaignUsageCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE DiscountId = @DiscountId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        IF @CampaignMaximumUsageCount IS NOT NULL

           AND @CampaignUsageCount
               >= @CampaignMaximumUsageCount

        BEGIN
            THROW 56526,
                'Campaign usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 24. VALIDATE CAMPAIGN CUSTOMER LIMIT
        --------------------------------------------------

        SELECT
            @CampaignCustomerUsageCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts AS OD

        INNER JOIN dbo.Orders AS O

            ON OD.OrderId = O.OrderId

        WHERE OD.DiscountId = @DiscountId

          AND O.CustomerId = @CustomerId

          AND OD.DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        IF @CampaignMaximumUsagePerCustomer IS NOT NULL

           AND @CampaignCustomerUsageCount
               >= @CampaignMaximumUsagePerCustomer

        BEGIN
            THROW 56527,
                'Customer campaign usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 25. VALIDATE COUPON USAGE LIMIT
        --------------------------------------------------

        SELECT
            @CouponUsageCount = COUNT_BIG(*)

        FROM dbo.CouponUsages

        WHERE CouponId = @CouponId

          AND UsageStatus IN
          (
              'RESERVED',
              'USED'
          );

        IF @CouponMaximumUsageCount IS NOT NULL

           AND @CouponUsageCount
               >= @CouponMaximumUsageCount

        BEGIN
            THROW 56528,
                'Coupon usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 26. VALIDATE COUPON CUSTOMER LIMIT
        --------------------------------------------------

        SELECT
            @CouponCustomerUsageCount = COUNT_BIG(*)

        FROM dbo.CouponUsages

        WHERE CouponId = @CouponId

          AND CustomerId = @CustomerId

          AND UsageStatus IN
          (
              'RESERVED',
              'USED'
          );

        IF @CouponMaximumUsagePerCustomer IS NOT NULL

           AND @CouponCustomerUsageCount
               >= @CouponMaximumUsagePerCustomer

        BEGIN
            THROW 56529,
                'Customer coupon usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 27. VALIDATE EXISTING ITEM ALLOCATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            OUTER APPLY
            (
                SELECT

                    SUM(ODI.AllocatedDiscountAmount)
                        AS AllocatedAmount

                FROM dbo.OrderDiscountItems AS ODI

                INNER JOIN dbo.OrderDiscounts AS OD

                    ON ODI.OrderDiscountId =
                       OD.OrderDiscountId

                WHERE ODI.OrderItemId = OI.OrderItemId

                  AND ODI.OrderId = OI.OrderId

                  AND OD.DiscountStatus IN
                  (
                      'APPLIED',
                      'CONFIRMED'
                  )

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND OI.CampaignDiscountAmount
                  <> ISNULL(A.AllocatedAmount, 0)
        )
        BEGIN
            THROW 56530,
                'Existing campaign allocations are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 28. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

              AND ShippingDiscountAmount > 0
        )
        BEGIN

            SET @BaseShippingAmount =
                @CurrentShippingAmount;

        END;

        ELSE IF
        (
            SELECT ISNULL
            (
                SUM(ShippingDiscountAmount),
                0
            )

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )
        <>
        @BaseShippingAmount - @CurrentShippingAmount

        BEGIN
            THROW 56531,
                'Existing shipping discounts are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 29. PREPARE ORDER ITEM DATA
        --------------------------------------------------

        SELECT
            OI.OrderItemId,
            OI.ProductId,

            P.CategoryId,
            P.BrandId,

            OI.Quantity,

            CAST
            (
                OI.LineSubtotal

                - OI.DiscountAmount

                - OI.CampaignDiscountAmount

                AS DECIMAL(19,2)

            ) AS RemainingItemAmount

        INTO #OrderItemData

        FROM dbo.OrderItems AS OI

        INNER JOIN dbo.Products AS P

            ON OI.ProductId = P.ProductId

        WHERE OI.OrderId = @OrderId;

        IF EXISTS
        (
            SELECT 1

            FROM #OrderItemData

            WHERE RemainingItemAmount < 0
        )
        BEGIN
            THROW 56532,
                'Invalid remaining order item amount.',
                1;
        END;

        --------------------------------------------------
        -- 30. VALIDATE MINIMUM ORDER AMOUNT
        --------------------------------------------------

        SELECT
            @OrderNetAmount =
                ISNULL(SUM(RemainingItemAmount), 0)

        FROM #OrderItemData;

        IF @OrderNetAmount < @MinimumOrderAmount
        BEGIN
            THROW 56533,
                'Minimum order amount has not been reached.',
                1;
        END;

        --------------------------------------------------
        -- 31. CREATE ELIGIBLE ITEM WORK TABLE
        --------------------------------------------------

        CREATE TABLE #EligibleItems
        (
            OrderItemId BIGINT NOT NULL
                PRIMARY KEY,

            EligibleQuantity INT NOT NULL,

            EligibleAmount DECIMAL(19,2) NOT NULL
        );

        --------------------------------------------------
        -- 32. ORDER, PRODUCT AND BRAND ELIGIBILITY
        --------------------------------------------------

        INSERT INTO #EligibleItems
        (
            OrderItemId,
            EligibleQuantity,
            EligibleAmount
        )

        SELECT
            OI.OrderItemId,
            OI.Quantity,
            OI.RemainingItemAmount

        FROM #OrderItemData AS OI

        WHERE OI.RemainingItemAmount > 0

          AND
          (
              @DiscountScope = 'ORDER'

              OR
              (
                  @DiscountScope = 'PRODUCT'

                  AND EXISTS
                  (
                      SELECT 1

                      FROM dbo.DiscountProducts AS DP

                      WHERE DP.DiscountId = @DiscountId

                        AND DP.ProductId = OI.ProductId
                  )
              )

              OR
              (
                  @DiscountScope = 'BRAND'

                  AND EXISTS
                  (
                      SELECT 1

                      FROM dbo.DiscountBrands AS DB

                      WHERE DB.DiscountId = @DiscountId

                        AND DB.BrandId = OI.BrandId
                  )
              )
          );

        --------------------------------------------------
        -- 33. CATEGORY ELIGIBILITY
        --------------------------------------------------

        IF @DiscountScope = 'CATEGORY'
        BEGIN

            ;WITH EligibleCategoryTree AS
            (
                SELECT
                    DC.CategoryId,
                    DC.IncludeSubcategories,

                    CAST
                    (
                        '/' +
                        CONVERT(VARCHAR(20), DC.CategoryId)
                        + '/'

                        AS VARCHAR(MAX)

                    ) AS CategoryPath

                FROM dbo.DiscountCategories AS DC

                WHERE DC.DiscountId = @DiscountId

                UNION ALL

                SELECT
                    C.CategoryId,
                    ECT.IncludeSubcategories,

                    CAST
                    (
                        ECT.CategoryPath
                        + CONVERT(VARCHAR(20), C.CategoryId)
                        + '/'

                        AS VARCHAR(MAX)
                    )

                FROM dbo.Categories AS C

                INNER JOIN EligibleCategoryTree AS ECT

                    ON C.ParentCategoryId =
                       ECT.CategoryId

                WHERE ECT.IncludeSubcategories = 1

                  AND CHARINDEX
                  (
                      '/' +
                      CONVERT(VARCHAR(20), C.CategoryId)
                      + '/',

                      ECT.CategoryPath

                  ) = 0
            )

            INSERT INTO #EligibleItems
            (
                OrderItemId,
                EligibleQuantity,
                EligibleAmount
            )

            SELECT
                OI.OrderItemId,
                OI.Quantity,
                OI.RemainingItemAmount

            FROM #OrderItemData AS OI

            WHERE OI.RemainingItemAmount > 0

              AND EXISTS
              (
                  SELECT 1

                  FROM EligibleCategoryTree AS ECT

                  WHERE ECT.CategoryId = OI.CategoryId
              )

            OPTION (MAXRECURSION 32767);

        END;

        --------------------------------------------------
        -- 34. CALCULATE ELIGIBLE AMOUNT
        --------------------------------------------------

        IF @DiscountScope = 'SHIPPING'
        BEGIN

            SET @EligibleAmount =
                @CurrentShippingAmount;

        END;

        ELSE
        BEGIN

            SELECT
                @EligibleAmount =
                    ISNULL(SUM(EligibleAmount), 0)

            FROM #EligibleItems;

        END;

        IF @EligibleAmount <= 0
        BEGIN
            THROW 56534,
                'Order has no eligible coupon amount.',
                1;
        END;

        --------------------------------------------------
        -- 35. CALCULATE DISCOUNT AMOUNT
        --------------------------------------------------

        SET @TotalDiscountAmount =

            CASE

                WHEN @DiscountType = 'PERCENTAGE'

                    THEN ROUND
                    (
                        @EligibleAmount

                        * CAST(@DiscountValue AS DECIMAL(5,2))

                        * CAST(0.01 AS DECIMAL(3,2)),

                        2
                    )

                WHEN @DiscountType = 'FIXED_AMOUNT'

                    THEN @DiscountValue

                WHEN @DiscountType = 'FREE_SHIPPING'

                    THEN @EligibleAmount

                ELSE 0

            END;

        IF @MaximumDiscountAmount IS NOT NULL

           AND @TotalDiscountAmount
               > @MaximumDiscountAmount

        BEGIN

            SET @TotalDiscountAmount =
                @MaximumDiscountAmount;

        END;

        IF @TotalDiscountAmount > @EligibleAmount
        BEGIN

            SET @TotalDiscountAmount =
                @EligibleAmount;

        END;

        IF @TotalDiscountAmount <= 0
        BEGIN
            THROW 56535,
                'Calculated coupon discount is invalid.',
                1;
        END;

        --------------------------------------------------
        -- 36. SEPARATE PRODUCT AND SHIPPING DISCOUNTS
        --------------------------------------------------

        IF @DiscountScope = 'SHIPPING'
        BEGIN

            SET @ShippingDiscountAmount =
                @TotalDiscountAmount;

        END;

        ELSE
        BEGIN

            SET @ProductDiscountAmount =
                @TotalDiscountAmount;

        END;

        --------------------------------------------------
        -- 37. CREATE ALLOCATION WORK TABLE
        --------------------------------------------------

        CREATE TABLE #DiscountAllocations
        (
            OrderItemId BIGINT NOT NULL
                PRIMARY KEY,

            EligibleQuantity INT NOT NULL,

            EligibleAmount DECIMAL(19,2) NOT NULL,

            AllocatedDiscountAmount
                DECIMAL(19,2) NOT NULL,

            RemainderNumerator
                DECIMAL(38,0) NOT NULL
        );

        --------------------------------------------------
        -- 38. PROPORTIONAL ITEM ALLOCATION
        --------------------------------------------------

        IF @ProductDiscountAmount > 0
        BEGIN

            SET @DiscountCents =
                CONVERT
                (
                    DECIMAL(19,0),
                    @ProductDiscountAmount * 100
                );

            SET @EligibleCents =
                CONVERT
                (
                    DECIMAL(19,0),
                    @EligibleAmount * 100
                );

            INSERT INTO #DiscountAllocations
            (
                OrderItemId,
                EligibleQuantity,
                EligibleAmount,
                AllocatedDiscountAmount,
                RemainderNumerator
            )

            SELECT
                EI.OrderItemId,
                EI.EligibleQuantity,
                EI.EligibleAmount,

                CAST
                (
                    CONVERT
                    (
                        DECIMAL(19,0),

                        (
                            N.Numerator
                            - R.RemainderNumerator
                        )
                        / @EligibleCents
                    )

                    * CAST(0.01 AS DECIMAL(3,2))

                    AS DECIMAL(19,2)
                ),

                R.RemainderNumerator

            FROM #EligibleItems AS EI

            CROSS APPLY
            (
                SELECT

                    CONVERT
                    (
                        DECIMAL(19,0),
                        EI.EligibleAmount * 100
                    )
                    * @DiscountCents

                    AS Numerator

            ) AS N

            CROSS APPLY
            (
                SELECT

                    N.Numerator % @EligibleCents

                    AS RemainderNumerator

            ) AS R;

            --------------------------------------------------
            -- 39. CALCULATE ROUNDING DIFFERENCE
            --------------------------------------------------

            SELECT
                @AllocatedAmount =
                    ISNULL(SUM(AllocatedDiscountAmount), 0)

            FROM #DiscountAllocations;

            SET @RemainingCents =
                CONVERT
                (
                    BIGINT,

                    (
                        @ProductDiscountAmount
                        - @AllocatedAmount
                    ) * 100
                );

            IF @RemainingCents < 0
            BEGIN
                THROW 56536,
                    'Invalid rounding difference.',
                    1;
            END;

            --------------------------------------------------
            -- 40. DISTRIBUTE REMAINING CENTS
            --------------------------------------------------

            IF @RemainingCents > 0
            BEGIN

                ;WITH RankedAllocations AS
                (
                    SELECT
                        OrderItemId,

                        ROW_NUMBER() OVER
                        (
                            ORDER BY
                                RemainderNumerator DESC,

                                EligibleAmount DESC,

                                OrderItemId ASC

                        ) AS AllocationRank

                    FROM #DiscountAllocations

                    WHERE AllocatedDiscountAmount
                          < EligibleAmount

                      AND RemainderNumerator > 0
                )

                UPDATE DA

                SET AllocatedDiscountAmount =
                    DA.AllocatedDiscountAmount + 0.01

                FROM #DiscountAllocations AS DA

                INNER JOIN RankedAllocations AS RA

                    ON DA.OrderItemId = RA.OrderItemId

                WHERE RA.AllocationRank <= @RemainingCents;

            END;

            --------------------------------------------------
            -- 41. VALIDATE FINAL ALLOCATION
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #DiscountAllocations

                WHERE AllocatedDiscountAmount < 0

                   OR AllocatedDiscountAmount
                      > EligibleAmount
            )
            BEGIN
                THROW 56537,
                    'Invalid item allocation amount.',
                    1;
            END;

            SELECT
                @AllocatedAmount =
                    ISNULL(SUM(AllocatedDiscountAmount), 0)

            FROM #DiscountAllocations;

            IF @AllocatedAmount <> @ProductDiscountAmount
            BEGIN
                THROW 56538,
                    'Item allocations do not match coupon discount total.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 42. DETERMINE APPLICATION ORDER
        --------------------------------------------------

        SELECT
            @ApplicationOrder =
                ISNULL(MAX(ApplicationOrder), 0) + 1

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 43. CREATE ORDER DISCOUNT SNAPSHOT
        --------------------------------------------------

        INSERT INTO dbo.OrderDiscounts
        (
            OrderId,
            DiscountId,
            CouponId,

            DiscountCode,
            DiscountName,
            CouponCode,

            DiscountType,
            DiscountScope,
            ApplicationType,

            DiscountValue,
            CurrencyCode,

            EligibleAmount,
            ProductDiscountAmount,
            ShippingDiscountAmount,

            DiscountStatus,
            ApplicationOrder,

            AppliedByUserId,
            AppliedAt
        )
        VALUES
        (
            @OrderId,
            @DiscountId,
            @CouponId,

            @DiscountCode,
            @DiscountName,
            CONVERT(VARCHAR(50), @CouponCode),

            @DiscountType,
            @DiscountScope,
            @ApplicationType,

            @DiscountValue,
            @CurrencyCode,

            @EligibleAmount,
            @ProductDiscountAmount,
            @ShippingDiscountAmount,

            'APPLIED',
            @ApplicationOrder,

            @AppliedByUserId,
            @Now
        );

        SET @OrderDiscountId =
            CONVERT(BIGINT, SCOPE_IDENTITY());

        --------------------------------------------------
        -- 44. CREATE ITEM DISCOUNT SNAPSHOTS
        --------------------------------------------------

        INSERT INTO dbo.OrderDiscountItems
        (
            OrderDiscountId,
            OrderId,
            OrderItemId,

            EligibleQuantity,
            EligibleAmount,

            AllocatedDiscountAmount,
            CreatedAt
        )

        SELECT
            @OrderDiscountId,
            @OrderId,
            OrderItemId,

            EligibleQuantity,
            EligibleAmount,

            AllocatedDiscountAmount,
            @Now

        FROM #DiscountAllocations

        WHERE AllocatedDiscountAmount > 0;

        --------------------------------------------------
        -- 45. RESERVE COUPON USAGE
        --------------------------------------------------

        INSERT INTO dbo.CouponUsages
        (
            CouponId,
            DiscountId,
            CustomerId,
            OrderId,
            OrderDiscountId,

            UsageStatus,
            ReservedAt,
            CreatedAt
        )
        VALUES
        (
            @CouponId,
            @DiscountId,
            @CustomerId,
            @OrderId,
            @OrderDiscountId,

            'RESERVED',
            @Now,
            @Now
        );

        SET @CouponUsageId =
            CONVERT(BIGINT, SCOPE_IDENTITY());

        --------------------------------------------------
        -- 46. UPDATE ORDER ITEM FINANCIALS
        --------------------------------------------------

        UPDATE OI

        SET

            CampaignDiscountAmount =
                OI.CampaignDiscountAmount

                + DA.AllocatedDiscountAmount,

            TaxAmount =
                ROUND
                (
                    (
                        OI.LineSubtotal

                        - OI.DiscountAmount

                        - OI.CampaignDiscountAmount

                        - DA.AllocatedDiscountAmount
                    )

                    * CAST(0.20 AS DECIMAL(3,2)),

                    2
                ),

            UpdatedAt = @Now

        FROM dbo.OrderItems AS OI

        INNER JOIN #DiscountAllocations AS DA

            ON OI.OrderItemId = DA.OrderItemId

        WHERE OI.OrderId = @OrderId

          AND DA.AllocatedDiscountAmount > 0;

        --------------------------------------------------
        -- 47. RECALCULATE ORDER FINANCIALS
        --------------------------------------------------

        SELECT

            @NewSubtotal =
                ISNULL(SUM(LineSubtotal), 0),

            @NewBaseDiscountAmount =
                ISNULL(SUM(DiscountAmount), 0),

            @NewCampaignDiscountAmount =
                ISNULL(SUM(CampaignDiscountAmount), 0),

            @NewTaxAmount =
                ISNULL(SUM(TaxAmount), 0)

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;

        SELECT

            @NewShippingDiscountAmount =
                ISNULL(SUM(ShippingDiscountAmount), 0)

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        --------------------------------------------------
        -- 48. VALIDATE FINANCIAL TOTALS
        --------------------------------------------------

        IF @NewBaseDiscountAmount
           + @NewCampaignDiscountAmount
           > @NewSubtotal

        BEGIN
            THROW 56539,
                'Total product discounts exceed order subtotal.',
                1;
        END;

        IF @NewShippingDiscountAmount
           > @BaseShippingAmount

        BEGIN
            THROW 56540,
                'Shipping discounts exceed base shipping amount.',
                1;
        END;

        --------------------------------------------------
        -- 49. UPDATE ORDER HEADER
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            Subtotal = @NewSubtotal,

            DiscountAmount =
                @NewBaseDiscountAmount
                + @NewCampaignDiscountAmount,

            CampaignDiscountAmount =
                @NewCampaignDiscountAmount,

            TaxAmount = @NewTaxAmount,

            BaseShippingAmount =
                @BaseShippingAmount,

            ShippingDiscountAmount =
                @NewShippingDiscountAmount,

            ShippingAmount =
                @BaseShippingAmount
                - @NewShippingDiscountAmount,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 50. VALIDATE CAMPAIGN FINANCIAL TOTALS
        --------------------------------------------------

        IF
        (
            SELECT
                ISNULL(SUM(ProductDiscountAmount), 0)

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )
        <> @NewCampaignDiscountAmount

        BEGIN
            THROW 56541,
                'Order campaign financial totals are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 51. VALIDATE COUPON USAGE RELATIONSHIP
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages AS CU

            INNER JOIN dbo.OrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            INNER JOIN dbo.Orders AS O

                ON CU.OrderId = O.OrderId

            WHERE CU.CouponUsageId = @CouponUsageId

              AND CU.CouponId = OD.CouponId

              AND CU.DiscountId = OD.DiscountId

              AND CU.OrderId = OD.OrderId

              AND CU.CustomerId = O.CustomerId

              AND CU.UsageStatus = 'RESERVED'

              AND OD.DiscountStatus = 'APPLIED'
        )
        BEGIN
            THROW 56542,
                'Coupon usage relationship is inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 52. CAPTURE APPLICATION RESULT
        --------------------------------------------------

        SELECT
            OD.OrderDiscountId,
            CU.CouponUsageId,

            OD.OrderId,
            O.OrderNumber,
            O.CustomerId,

            OD.DiscountId,
            OD.DiscountCode,
            OD.DiscountName,

            OD.CouponId,
            OD.CouponCode,

            @CouponName AS CouponName,

            OD.DiscountType,
            OD.DiscountScope,
            OD.ApplicationType,

            OD.DiscountValue,
            OD.CurrencyCode,

            @IsCustomerRestricted
                AS IsCustomerRestricted,

            @IsFirstOrderOnly
                AS IsFirstOrderOnly,

            OD.EligibleAmount,

            OD.ProductDiscountAmount,
            OD.ShippingDiscountAmount,
            OD.TotalDiscountAmount,

            OD.DiscountStatus,
            OD.ApplicationOrder,

            CU.UsageStatus,

            @PreviousTotalAmount
                AS PreviousOrderTotalAmount,

            O.Subtotal,

            O.BaseProductDiscountAmount,
            O.CampaignDiscountAmount,

            O.DiscountAmount,
            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount
                AS TotalShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings,

            O.TotalAmount
                AS NewOrderTotalAmount,

            CAST
            (
                @PreviousTotalAmount - O.TotalAmount

                AS DECIMAL(19,2)

            ) AS OrderTotalReduction,

            @CampaignUsageCount + 1
                AS CurrentCampaignUsageCount,

            @CampaignCustomerUsageCount + 1
                AS CurrentCampaignCustomerUsageCount,

            @CouponUsageCount + 1
                AS CurrentCouponUsageCount,

            @CouponCustomerUsageCount + 1
                AS CurrentCouponCustomerUsageCount,

            OD.AppliedByUserId,
            OD.AppliedAt,

            CU.ReservedAt,

            'COUPON_APPLIED'
                AS OperationResult

        INTO #CouponApplicationResult

        FROM dbo.OrderDiscounts AS OD

        INNER JOIN dbo.CouponUsages AS CU

            ON OD.OrderDiscountId = CU.OrderDiscountId

        INNER JOIN dbo.Orders AS O

            ON OD.OrderId = O.OrderId

        WHERE OD.OrderDiscountId = @OrderDiscountId

          AND CU.CouponUsageId = @CouponUsageId;

        --------------------------------------------------
        -- 53. CAPTURE ITEM ALLOCATION RESULT
        --------------------------------------------------

        SELECT
            ODI.OrderDiscountItemId,
            ODI.OrderDiscountId,
            ODI.OrderId,
            ODI.OrderItemId,

            OI.ProductId,
            OI.ProductName,
            OI.SKU,

            ODI.EligibleQuantity,
            ODI.EligibleAmount,

            ODI.AllocatedDiscountAmount,
            ODI.NetEligibleAmount,

            OI.CampaignDiscountAmount
                AS TotalItemCampaignDiscountAmount,

            OI.TaxAmount,

            OI.LineTotalAfterCampaign,

            ODI.CreatedAt

        INTO #CouponApplicationItemResult

        FROM dbo.OrderDiscountItems AS ODI

        INNER JOIN dbo.OrderItems AS OI

            ON ODI.OrderItemId = OI.OrderItemId

        WHERE ODI.OrderDiscountId = @OrderDiscountId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 54. RETURN APPLICATION RESULTS
        --------------------------------------------------

        SELECT *
        FROM #CouponApplicationResult;

        SELECT *
        FROM #CouponApplicationItemResult

        ORDER BY OrderItemId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_ApplyCoupon created successfully.';
GO