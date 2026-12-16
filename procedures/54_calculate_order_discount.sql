USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_CalculateOrderDiscount
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CalculateOrderDiscount

    @OrderId BIGINT,
    @DiscountId INT,
    @RequestedByUserId INT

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
    DECLARE @OrderCurrencyCode CHAR(3);

    DECLARE @OrderNetAmount DECIMAL(19,2);
    DECLARE @ShippingAmount DECIMAL(19,2);

    DECLARE @DiscountCode VARCHAR(50);
    DECLARE @DiscountName NVARCHAR(150);

    DECLARE @DiscountType VARCHAR(20);
    DECLARE @DiscountScope VARCHAR(20);
    DECLARE @ApplicationType VARCHAR(20);

    DECLARE @DiscountValue DECIMAL(19,2);
    DECLARE @DiscountCurrencyCode CHAR(3);

    DECLARE @MinimumOrderAmount DECIMAL(19,2);
    DECLARE @MaximumDiscountAmount DECIMAL(19,2);

    DECLARE @DiscountIsActive BIT;
    DECLARE @IsStackable BIT;
    DECLARE @Priority INT;

    DECLARE @StartDate DATETIME2(0);
    DECLARE @EndDate DATETIME2(0);

    DECLARE @EligibleItemCount BIGINT = 0;
    DECLARE @EligibleQuantity BIGINT = 0;

    DECLARE @EligibleAmount DECIMAL(19,2) = 0;

    DECLARE @PreliminaryDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @TotalDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @ProductDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @ShippingDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @AllocatedDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @RemainingCents BIGINT = 0;

    DECLARE @DiscountCents DECIMAL(19,0);
    DECLARE @EligibleCents DECIMAL(19,0);

    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 00. ACQUIRE DISCOUNT ENGINE LOCK
        --------------------------------------------------

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN

            THROW 56227,
                'Unable to acquire discount engine lock.',
                1;

        END;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0
        BEGIN
            THROW 56201,
                'Invalid order identifier.',
                1;
        END;

        IF @DiscountId IS NULL
           OR @DiscountId <= 0
        BEGIN
            THROW 56202,
                'Invalid discount identifier.',
                1;
        END;

        IF @RequestedByUserId IS NULL
           OR @RequestedByUserId <= 0
        BEGIN
            THROW 56203,
                'Invalid requesting user.',
                1;
        END;

        --------------------------------------------------
        -- 02. LOCK AND LOAD ORDER
        --------------------------------------------------

        SELECT
            @CustomerId = CustomerId,
            @OrderStatus = OrderStatus,
            @OrderCurrencyCode = CurrencyCode,

            @OrderNetAmount =
                Subtotal - DiscountAmount,

            @ShippingAmount = ShippingAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @CustomerId IS NULL
        BEGIN
            THROW 56204,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers

        WHERE CustomerId = @CustomerId;

        --------------------------------------------------
        -- 04. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @RequestedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56205,
                'Requesting user does not exist or is inactive.',
                1;
        END;

        IF @CustomerUserId IS NULL
        BEGIN
            THROW 56206,
                'Order customer does not exist.',
                1;
        END;

        IF @RequestedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @RequestedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56207,
                'User is not authorized to calculate order discounts.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE CUSTOMER ACCOUNT
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @CustomerUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56208,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 06. VALIDATE ORDER STATUS
        --------------------------------------------------

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 56209,
                'Discounts can only be calculated for pending orders.',
                1;
        END;

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId
        )
        BEGIN
            THROW 56210,
                'Order does not contain any items.',
                1;
        END;

        --------------------------------------------------
        -- 07. LOCK AND LOAD DISCOUNT
        --------------------------------------------------

        SELECT
            @DiscountCode = DiscountCode,
            @DiscountName = DiscountName,

            @DiscountType = DiscountType,
            @DiscountScope = DiscountScope,
            @ApplicationType = ApplicationType,

            @DiscountValue = DiscountValue,
            @DiscountCurrencyCode = CurrencyCode,

            @MinimumOrderAmount =
                MinimumOrderAmount,

            @MaximumDiscountAmount =
                MaximumDiscountAmount,

            @DiscountIsActive = IsActive,
            @IsStackable = IsStackable,
            @Priority = Priority,

            @StartDate = StartDate,
            @EndDate = EndDate

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @DiscountCode IS NULL
        BEGIN
            THROW 56211,
                'Discount campaign does not exist.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 08. VALIDATE CAMPAIGN STATUS
        --------------------------------------------------

        IF @DiscountIsActive = 0
        BEGIN
            THROW 56212,
                'Discount campaign is inactive.',
                1;
        END;

        IF @StartDate > @Now
        BEGIN
            THROW 56213,
                'Discount campaign has not started yet.',
                1;
        END;

        IF @EndDate IS NOT NULL

           AND @EndDate <= @Now

        BEGIN
            THROW 56214,
                'Discount campaign has expired.',
                1;
        END;

        --------------------------------------------------
        -- 09. VALIDATE CURRENCY
        --------------------------------------------------

        IF @OrderCurrencyCode
               COLLATE Latin1_General_100_BIN2
           <>
           @DiscountCurrencyCode
               COLLATE Latin1_General_100_BIN2

        BEGIN
            THROW 56215,
                'Discount currency does not match order currency.',
                1;
        END;

        --------------------------------------------------
        -- 10. PREVENT DUPLICATE CAMPAIGN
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
            THROW 56216,
                'Discount campaign is already applied to this order.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE STACKING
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
            THROW 56217,
                'Discount cannot be combined with existing campaigns.',
                1;
        END;

        --------------------------------------------------
        -- 12. LOAD EXISTING ITEM ALLOCATIONS
        --------------------------------------------------

        SELECT
            ODI.OrderItemId,

            CAST
            (
                SUM(ODI.AllocatedDiscountAmount)

                AS DECIMAL(19,2)

            ) AS ExistingCampaignDiscountAmount

        INTO #ExistingItemAllocations

        FROM dbo.OrderDiscountItems AS ODI

        INNER JOIN dbo.OrderDiscounts AS OD

            ON ODI.OrderDiscountId =
                OD.OrderDiscountId

            AND ODI.OrderId = OD.OrderId

        WHERE ODI.OrderId = @OrderId

          AND OD.DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          )

        GROUP BY
            ODI.OrderItemId;

        --------------------------------------------------
        -- 13. PREPARE ORDER ITEM DATA
        --------------------------------------------------

        SELECT
            OI.OrderItemId,
            OI.ProductId,
            OI.ProductName,
            OI.SKU,
            OI.Quantity,

            P.CategoryId,
            P.BrandId,

            OI.UnitPrice,
            OI.LineSubtotal,

            OI.DiscountAmount
                AS BaseProductDiscountAmount,

            ISNULL
            (
                EIA.ExistingCampaignDiscountAmount,
                0

            ) AS ExistingCampaignDiscountAmount,

            CAST
            (
                OI.LineSubtotal

                - OI.DiscountAmount

                - ISNULL
                  (
                      EIA.ExistingCampaignDiscountAmount,
                      0
                  )

                AS DECIMAL(19,2)

            ) AS RemainingItemAmount

        INTO #OrderItemData

        FROM dbo.OrderItems AS OI

        INNER JOIN dbo.Products AS P

            ON OI.ProductId = P.ProductId

        LEFT JOIN #ExistingItemAllocations AS EIA

            ON OI.OrderItemId = EIA.OrderItemId

        WHERE OI.OrderId = @OrderId;

        --------------------------------------------------
        -- 14. VALIDATE EXISTING ALLOCATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #OrderItemData

            WHERE RemainingItemAmount < 0
        )
        BEGIN
            THROW 56218,
                'Existing discounts exceed an order item amount.',
                1;
        END;

        --------------------------------------------------
        -- 15. CALCULATE REMAINING ORDER AMOUNT
        --------------------------------------------------

        SELECT
            @OrderNetAmount =
                ISNULL
                (
                    SUM(RemainingItemAmount),
                    0
                )

        FROM #OrderItemData;

        --------------------------------------------------
        -- 16. VALIDATE MINIMUM ORDER AMOUNT
        --------------------------------------------------

        IF @OrderNetAmount < @MinimumOrderAmount
        BEGIN
            THROW 56219,
                'Order does not meet the minimum purchase amount.',
                1;
        END;

        --------------------------------------------------
        -- 17. CREATE ELIGIBLE ITEM WORK TABLE
        --------------------------------------------------

        CREATE TABLE #EligibleItems
        (
            OrderItemId BIGINT NOT NULL
                PRIMARY KEY,

            EligibleQuantity INT NOT NULL,

            EligibleAmount DECIMAL(19,2) NOT NULL
        );

        --------------------------------------------------
        -- 18. ORDER SCOPE ELIGIBILITY
        --------------------------------------------------

        IF @DiscountScope = 'ORDER'
        BEGIN

            INSERT INTO #EligibleItems
            (
                OrderItemId,
                EligibleQuantity,
                EligibleAmount
            )

            SELECT
                OrderItemId,
                Quantity,
                RemainingItemAmount

            FROM #OrderItemData

            WHERE RemainingItemAmount > 0;

        END;

        --------------------------------------------------
        -- 19. PRODUCT SCOPE ELIGIBILITY
        --------------------------------------------------

        ELSE IF @DiscountScope = 'PRODUCT'
        BEGIN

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

                  FROM dbo.DiscountProducts AS DP

                  WHERE DP.DiscountId = @DiscountId

                    AND DP.ProductId = OI.ProductId
              );

        END;

        --------------------------------------------------
        -- 20. CATEGORY SCOPE ELIGIBILITY
        --------------------------------------------------

        ELSE IF @DiscountScope = 'CATEGORY'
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

                  WHERE ECT.CategoryId =
                      OI.CategoryId
              )

            OPTION (MAXRECURSION 32767);

        END;

        --------------------------------------------------
        -- 21. BRAND SCOPE ELIGIBILITY
        --------------------------------------------------

        ELSE IF @DiscountScope = 'BRAND'
        BEGIN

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

                  FROM dbo.DiscountBrands AS DB

                  WHERE DB.DiscountId = @DiscountId

                    AND DB.BrandId = OI.BrandId
              );

        END;

        ELSE IF @DiscountScope <> 'SHIPPING'
        BEGIN
            THROW 56220,
                'Unsupported discount scope.',
                1;
        END;

        --------------------------------------------------
        -- 22. CALCULATE ELIGIBLE AMOUNT
        --------------------------------------------------

        IF @DiscountScope = 'SHIPPING'
        BEGIN

            SET @EligibleAmount = @ShippingAmount;

        END;

        ELSE
        BEGIN

            SELECT
                @EligibleItemCount = COUNT_BIG(*),

                @EligibleQuantity =
                    ISNULL
                    (
                        SUM
                        (
                            CONVERT
                            (
                                BIGINT,
                                EligibleQuantity
                            )
                        ),
                        0
                    ),

                @EligibleAmount =
                    ISNULL
                    (
                        SUM(EligibleAmount),
                        0
                    )

            FROM #EligibleItems;

        END;

        IF @EligibleAmount <= 0
        BEGIN
            THROW 56221,
                'Order does not contain an eligible discount amount.',
                1;
        END;

        --------------------------------------------------
        -- 23. CALCULATE PRELIMINARY DISCOUNT
        --------------------------------------------------

        IF @DiscountType = 'PERCENTAGE'
        BEGIN

            SET @PreliminaryDiscountAmount =
                ROUND
                (
                    @EligibleAmount
                    *
                    CAST(@DiscountValue AS DECIMAL(5,2))
                    *
                    CAST(0.01 AS DECIMAL(3,2)),

                    2
                );

        END;

        ELSE IF @DiscountType = 'FIXED_AMOUNT'
        BEGIN

            SET @PreliminaryDiscountAmount =
                @DiscountValue;

        END;

        ELSE IF @DiscountType = 'FREE_SHIPPING'
        BEGIN

            SET @PreliminaryDiscountAmount =
                @EligibleAmount;

        END;

        ELSE
        BEGIN
            THROW 56222,
                'Unsupported discount type.',
                1;
        END;

        --------------------------------------------------
        -- 24. APPLY MAXIMUM DISCOUNT CAP
        --------------------------------------------------

        SET @TotalDiscountAmount =
            @PreliminaryDiscountAmount;

        IF @MaximumDiscountAmount IS NOT NULL

           AND @TotalDiscountAmount
               > @MaximumDiscountAmount

        BEGIN

            SET @TotalDiscountAmount =
                @MaximumDiscountAmount;

        END;

        --------------------------------------------------
        -- 25. PROTECT ELIGIBLE AMOUNT
        --------------------------------------------------

        IF @TotalDiscountAmount > @EligibleAmount
        BEGIN

            SET @TotalDiscountAmount =
                @EligibleAmount;

        END;

        IF @TotalDiscountAmount <= 0
        BEGIN
            THROW 56223,
                'Calculated discount amount must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 26. SEPARATE PRODUCT AND SHIPPING DISCOUNTS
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
        -- 27. CREATE ALLOCATION WORK TABLE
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
        -- 28. PROPORTIONAL DISCOUNT ALLOCATION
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
            -- 29. CALCULATE ROUNDING DIFFERENCE
            --------------------------------------------------

            SELECT
                @AllocatedDiscountAmount =
                    ISNULL
                    (
                        SUM(AllocatedDiscountAmount),
                        0
                    )

            FROM #DiscountAllocations;

            SET @RemainingCents =
                CONVERT
                (
                    BIGINT,

                    (
                        @ProductDiscountAmount
                        - @AllocatedDiscountAmount
                    ) * 100
                );

            IF @RemainingCents < 0
            BEGIN
                THROW 56224,
                    'Invalid discount rounding difference.',
                    1;
            END;

            --------------------------------------------------
            -- 30. DISTRIBUTE REMAINING CENTS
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

                SET
                    AllocatedDiscountAmount =
                        DA.AllocatedDiscountAmount
                        + 0.01

                FROM #DiscountAllocations AS DA

                INNER JOIN RankedAllocations AS RA

                    ON DA.OrderItemId =
                        RA.OrderItemId

                WHERE RA.AllocationRank
                      <= @RemainingCents;

            END;

            --------------------------------------------------
            -- 31. VALIDATE ITEM ALLOCATIONS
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
                THROW 56225,
                    'Invalid item discount allocation.',
                    1;
            END;

            --------------------------------------------------
            -- 32. VALIDATE TOTAL ALLOCATION
            --------------------------------------------------

            SELECT
                @AllocatedDiscountAmount =
                    ISNULL
                    (
                        SUM(AllocatedDiscountAmount),
                        0
                    )

            FROM #DiscountAllocations;

            IF @AllocatedDiscountAmount
               <> @ProductDiscountAmount

            BEGIN
                THROW 56226,
                    'Allocated discounts do not match the calculated discount total.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 33. CAPTURE ITEM ALLOCATION RESULT
        --------------------------------------------------

        SELECT
            @OrderId AS OrderId,
            @DiscountId AS DiscountId,

            OI.OrderItemId,
            OI.ProductId,
            OI.ProductName,
            OI.SKU,

            DA.EligibleQuantity,

            OI.UnitPrice,
            OI.LineSubtotal,

            OI.BaseProductDiscountAmount,

            OI.ExistingCampaignDiscountAmount,

            DA.EligibleAmount,

            DA.AllocatedDiscountAmount,

            CAST
            (
                DA.EligibleAmount
                - DA.AllocatedDiscountAmount

                AS DECIMAL(19,2)

            ) AS NetEligibleAmount

        INTO #DiscountItemResult

        FROM #DiscountAllocations AS DA

        INNER JOIN #OrderItemData AS OI

            ON DA.OrderItemId = OI.OrderItemId

        WHERE DA.AllocatedDiscountAmount > 0;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 34. RETURN DISCOUNT SUMMARY
        --------------------------------------------------

        SELECT
            @OrderId AS OrderId,
            @CustomerId AS CustomerId,

            @DiscountId AS DiscountId,
            @DiscountCode AS DiscountCode,
            @DiscountName AS DiscountName,

            @DiscountType AS DiscountType,
            @DiscountScope AS DiscountScope,
            @ApplicationType AS ApplicationType,

            @DiscountValue AS DiscountValue,

            @DiscountCurrencyCode AS CurrencyCode,

            @MinimumOrderAmount
                AS MinimumOrderAmount,

            @MaximumDiscountAmount
                AS MaximumDiscountAmount,

            @OrderNetAmount AS OrderNetAmount,

            @ShippingAmount AS ShippingAmount,

            @EligibleItemCount AS EligibleItemCount,

            @EligibleQuantity AS EligibleQuantity,

            @EligibleAmount AS EligibleAmount,

            @PreliminaryDiscountAmount
                AS PreliminaryDiscountAmount,

            @ProductDiscountAmount
                AS ProductDiscountAmount,

            @ShippingDiscountAmount
                AS ShippingDiscountAmount,

            @TotalDiscountAmount
                AS TotalDiscountAmount,

            @AllocatedDiscountAmount
                AS AllocatedDiscountAmount,

            CAST
            (
                @OrderNetAmount
                - @ProductDiscountAmount

                AS DECIMAL(19,2)

            ) AS RemainingOrderNetAmount,

            CAST
            (
                @ShippingAmount
                - @ShippingDiscountAmount

                AS DECIMAL(19,2)

            ) AS RemainingShippingAmount,

            @Priority AS Priority,

            @IsStackable AS IsStackable,

            @RequestedByUserId
                AS RequestedByUserId,

            @Now AS CalculatedAt,

            'DISCOUNT_CALCULATED'
                AS OperationResult;

        --------------------------------------------------
        -- 35. RETURN ITEM ALLOCATION DETAILS
        --------------------------------------------------

        SELECT *

        FROM #DiscountItemResult

        ORDER BY
            OrderItemId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_CalculateOrderDiscount created successfully.';
GO