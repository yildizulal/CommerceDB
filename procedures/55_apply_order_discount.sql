USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_ApplyOrderDiscount
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ApplyOrderDiscount

    @OrderId BIGINT,
    @DiscountId INT,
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

    DECLARE @CustomerId INT;
    DECLARE @CustomerUserId INT;

    DECLARE @OrderStatus VARCHAR(20);
    DECLARE @CurrencyCode CHAR(3);

    DECLARE @PreviousTotalAmount DECIMAL(19,2);

    DECLARE @BaseShippingAmount DECIMAL(19,2);
    DECLARE @CurrentShippingAmount DECIMAL(19,2);

    DECLARE @DiscountCode VARCHAR(50);
    DECLARE @DiscountName NVARCHAR(150);

    DECLARE @DiscountType VARCHAR(20);
    DECLARE @DiscountScope VARCHAR(20);
    DECLARE @ApplicationType VARCHAR(20);

    DECLARE @DiscountValue DECIMAL(19,2);
    DECLARE @DiscountCurrencyCode CHAR(3);

    DECLARE @MinimumOrderAmount DECIMAL(19,2);
    DECLARE @MaximumDiscountAmount DECIMAL(19,2);

    DECLARE @MaximumUsageCount INT;
    DECLARE @MaximumUsagePerCustomer INT;

    DECLARE @StartDate DATETIME2(0);
    DECLARE @EndDate DATETIME2(0);

    DECLARE @IsActive BIT;
    DECLARE @IsStackable BIT;

    DECLARE @TotalUsageCount BIGINT;
    DECLARE @CustomerUsageCount BIGINT;

    DECLARE @OrderNetAmount DECIMAL(19,2);
    DECLARE @EligibleAmount DECIMAL(19,2);

    DECLARE @TotalDiscountAmount DECIMAL(19,2);
    DECLARE @ProductDiscountAmount DECIMAL(19,2) = 0;
    DECLARE @ShippingDiscountAmount DECIMAL(19,2) = 0;

    DECLARE @DiscountCents DECIMAL(19,0);
    DECLARE @EligibleCents DECIMAL(19,0);

    DECLARE @AllocatedAmount DECIMAL(19,2);
    DECLARE @RemainingCents BIGINT;

    DECLARE @OrderDiscountId BIGINT;
    DECLARE @ApplicationOrder INT;

    DECLARE @NewSubtotal DECIMAL(19,2);
    DECLARE @NewBaseDiscountAmount DECIMAL(19,2);
    DECLARE @NewCampaignDiscountAmount DECIMAL(19,2);
    DECLARE @NewTaxAmount DECIMAL(19,2);

    DECLARE @NewShippingDiscountAmount DECIMAL(19,2);

    DECLARE @LockResult INT;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0

           OR @DiscountId IS NULL
           OR @DiscountId <= 0

           OR @AppliedByUserId IS NULL
           OR @AppliedByUserId <= 0

        BEGIN
            THROW 56401,
                'Invalid discount application parameters.',
                1;
        END;

        --------------------------------------------------
        -- 02. ACQUIRE DISCOUNT ENGINE LOCK
        --------------------------------------------------

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN
            THROW 56402,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOCK AND LOAD ORDER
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
            THROW 56403,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CustomerId = @CustomerId;

        --------------------------------------------------
        -- 05. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @AppliedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56404,
                'Applying user does not exist or is inactive.',
                1;
        END;

        IF @CustomerUserId IS NULL
        BEGIN
            THROW 56405,
                'Order customer does not exist.',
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
            THROW 56406,
                'User is not authorized to apply order discounts.',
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
            THROW 56407,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 06. VALIDATE ORDER STATUS
        --------------------------------------------------

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 56408,
                'Discounts can only be applied to pending orders.',
                1;
        END;

        IF @CurrencyCode <> 'TRY'
        BEGIN
            THROW 56409,
                'Current order financial engine supports TRY only.',
                1;
        END;

        --------------------------------------------------
        -- 07. PAYMENT PROTECTION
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
            THROW 56410,
                'Order financials cannot be changed after payment initiation.',
                1;
        END;

        --------------------------------------------------
        -- 08. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId
        )
        BEGIN
            THROW 56411,
                'Order does not contain any items.',
                1;
        END;

        --------------------------------------------------
        -- 09. LOCK AND LOAD CAMPAIGN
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

            @MaximumUsageCount = MaximumUsageCount,
            @MaximumUsagePerCustomer =
                MaximumUsagePerCustomer,

            @StartDate = StartDate,
            @EndDate = EndDate,

            @IsActive = IsActive,
            @IsStackable = IsStackable

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @DiscountCode IS NULL
        BEGIN
            THROW 56412,
                'Discount campaign does not exist.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 10. VALIDATE APPLICATION TYPE
        --------------------------------------------------

        IF @ApplicationType <> 'AUTOMATIC'
        BEGIN
            THROW 56413,
                'Coupon campaigns must use the coupon application procedure.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE CAMPAIGN VALIDITY
        --------------------------------------------------

        IF @IsActive = 0

           OR @StartDate > @Now

           OR
           (
               @EndDate IS NOT NULL

               AND @EndDate <= @Now
           )
        BEGIN
            THROW 56414,
                'Discount campaign is not currently valid.',
                1;
        END;

        IF @CurrencyCode
               COLLATE Latin1_General_100_BIN2
           <>
           @DiscountCurrencyCode
               COLLATE Latin1_General_100_BIN2
        BEGIN
            THROW 56415,
                'Discount currency does not match order currency.',
                1;
        END;

        --------------------------------------------------
        -- 12. PREVENT DUPLICATE APPLICATION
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
            THROW 56416,
                'Discount campaign is already applied.',
                1;
        END;

        --------------------------------------------------
        -- 13. VALIDATE STACKING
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
            THROW 56417,
                'Discount stacking is not allowed.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE TOTAL USAGE LIMIT
        --------------------------------------------------

        SELECT
            @TotalUsageCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE DiscountId = @DiscountId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        IF @MaximumUsageCount IS NOT NULL

           AND @TotalUsageCount >= @MaximumUsageCount

        BEGIN
            THROW 56418,
                'Campaign usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE CUSTOMER USAGE LIMIT
        --------------------------------------------------

        SELECT
            @CustomerUsageCount = COUNT_BIG(*)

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

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @CustomerUsageCount
               >= @MaximumUsagePerCustomer

        BEGIN
            THROW 56419,
                'Customer campaign usage limit has been reached.',
                1;
        END;

        --------------------------------------------------
        -- 16. VALIDATE EXISTING FINANCIAL ALLOCATIONS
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
            THROW 56420,
                'Existing campaign allocations are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 17. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        -- Synchronize baseline for orders without
        -- active shipping discounts.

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
            THROW 56421,
                'Existing shipping discounts are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 18. PREPARE ORDER ITEM DATA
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
            THROW 56422,
                'Invalid remaining order item amount.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE MINIMUM ORDER AMOUNT
        --------------------------------------------------

        SELECT
            @OrderNetAmount =
                ISNULL(SUM(RemainingItemAmount), 0)

        FROM #OrderItemData;

        IF @OrderNetAmount < @MinimumOrderAmount
        BEGIN
            THROW 56423,
                'Minimum order amount has not been reached.',
                1;
        END;

        --------------------------------------------------
        -- 20. CREATE ELIGIBLE ITEM WORK TABLE
        --------------------------------------------------

        CREATE TABLE #EligibleItems
        (
            OrderItemId BIGINT NOT NULL
                PRIMARY KEY,

            EligibleQuantity INT NOT NULL,

            EligibleAmount DECIMAL(19,2) NOT NULL
        );

        --------------------------------------------------
        -- 21. ORDER, PRODUCT AND BRAND ELIGIBILITY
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
        -- 22. CATEGORY ELIGIBILITY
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
        -- 23. CALCULATE ELIGIBLE AMOUNT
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
            THROW 56424,
                'Order has no eligible discount amount.',
                1;
        END;

        --------------------------------------------------
        -- 24. CALCULATE DISCOUNT AMOUNT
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
            THROW 56425,
                'Calculated discount amount is invalid.',
                1;
        END;

        --------------------------------------------------
        -- 25. SEPARATE DISCOUNT TYPES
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
        -- 26. CREATE ALLOCATION WORK TABLE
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
        -- 27. PROPORTIONAL ITEM ALLOCATION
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
            -- 28. CALCULATE ROUNDING DIFFERENCE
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
                THROW 56426,
                    'Invalid rounding difference.',
                    1;
            END;

            --------------------------------------------------
            -- 29. DISTRIBUTE REMAINING CENTS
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
            -- 30. VALIDATE FINAL ALLOCATION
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
                THROW 56427,
                    'Invalid item allocation amount.',
                    1;
            END;

            SELECT
                @AllocatedAmount =
                    ISNULL(SUM(AllocatedDiscountAmount), 0)

            FROM #DiscountAllocations;

            IF @AllocatedAmount <> @ProductDiscountAmount
            BEGIN
                THROW 56428,
                    'Item allocations do not match discount total.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 31. DETERMINE APPLICATION ORDER
        --------------------------------------------------

        SELECT
            @ApplicationOrder =
                ISNULL(MAX(ApplicationOrder), 0) + 1

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 32. CREATE ORDER DISCOUNT SNAPSHOT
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
            NULL,

            @DiscountCode,
            @DiscountName,
            NULL,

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
        -- 33. CREATE ITEM DISCOUNT SNAPSHOTS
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
        -- 34. UPDATE ORDER ITEM CAMPAIGN DISCOUNTS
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
        -- 35. RECALCULATE ORDER FINANCIALS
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
        -- 36. VALIDATE FINANCIAL TOTALS
        --------------------------------------------------

        IF @NewBaseDiscountAmount
           + @NewCampaignDiscountAmount
           > @NewSubtotal

        BEGIN
            THROW 56429,
                'Total product discounts exceed order subtotal.',
                1;
        END;

        IF @NewShippingDiscountAmount
           > @BaseShippingAmount

        BEGIN
            THROW 56430,
                'Shipping discounts exceed base shipping amount.',
                1;
        END;

        --------------------------------------------------
        -- 37. UPDATE ORDER HEADER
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
        -- 38. VALIDATE CAMPAIGN TOTALS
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
            THROW 56431,
                'Order campaign financial totals are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 39. CAPTURE APPLICATION RESULT
        --------------------------------------------------

        SELECT
            OD.OrderDiscountId,
            OD.OrderId,

            O.OrderNumber,
            O.CustomerId,

            OD.DiscountId,
            OD.DiscountCode,
            OD.DiscountName,

            OD.DiscountType,
            OD.DiscountScope,
            OD.ApplicationType,

            OD.DiscountValue,
            OD.CurrencyCode,

            OD.EligibleAmount,

            OD.ProductDiscountAmount,
            OD.ShippingDiscountAmount,
            OD.TotalDiscountAmount,

            OD.DiscountStatus,
            OD.ApplicationOrder,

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

            O.TotalAmount AS NewOrderTotalAmount,

            CAST
            (
                @PreviousTotalAmount - O.TotalAmount

                AS DECIMAL(19,2)

            ) AS OrderTotalReduction,

            @TotalUsageCount + 1
                AS CurrentCampaignUsageCount,

            @CustomerUsageCount + 1
                AS CurrentCustomerUsageCount,

            OD.AppliedByUserId,
            OD.AppliedAt,

            'DISCOUNT_APPLIED'
                AS OperationResult

        INTO #ApplicationResult

        FROM dbo.OrderDiscounts AS OD

        INNER JOIN dbo.Orders AS O
            ON OD.OrderId = O.OrderId

        WHERE OD.OrderDiscountId = @OrderDiscountId;

        --------------------------------------------------
        -- 40. CAPTURE ITEM ALLOCATION RESULT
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

        INTO #ApplicationItemResult

        FROM dbo.OrderDiscountItems AS ODI

        INNER JOIN dbo.OrderItems AS OI

            ON ODI.OrderItemId = OI.OrderItemId

        WHERE ODI.OrderDiscountId = @OrderDiscountId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 41. RETURN APPLICATION RESULTS
        --------------------------------------------------

        SELECT *
        FROM #ApplicationResult;

        SELECT *
        FROM #ApplicationItemResult

        ORDER BY OrderItemId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_ApplyOrderDiscount created successfully.';
GO