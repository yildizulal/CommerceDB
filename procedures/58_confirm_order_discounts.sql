USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_ConfirmOrderDiscounts
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ConfirmOrderDiscounts

    @OrderId BIGINT,
    @ConfirmedByUserId INT,
    @ReturnResults BIT = 1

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

    DECLARE @OrderConfirmedAt DATETIME2(0);

    DECLARE @PreviousTotalAmount DECIMAL(19,2);

    DECLARE @OrderCampaignDiscountAmount
        DECIMAL(19,2);

    DECLARE @OrderShippingDiscountAmount
        DECIMAL(19,2);

    DECLARE @BaseShippingAmount DECIMAL(19,2);
    DECLARE @ShippingAmount DECIMAL(19,2);

    DECLARE @BaseOrderNetAmount DECIMAL(19,2);

    DECLARE @AppliedDiscountCount BIGINT = 0;
    DECLARE @ReservedCouponCount BIGINT = 0;

    DECLARE @ConfirmedDiscountCount BIGINT = 0;
    DECLARE @UsedCouponCount BIGINT = 0;

    DECLARE @ActiveDiscountCount BIGINT = 0;

    DECLARE @TotalProductDiscountAmount
        DECIMAL(19,2);

    DECLARE @TotalShippingDiscountAmount
        DECIMAL(19,2);

    DECLARE @OperationResult VARCHAR(50);

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0

           OR @ConfirmedByUserId IS NULL
           OR @ConfirmedByUserId <= 0

        BEGIN
            THROW 56701,
                'Invalid discount confirmation parameters.',
                1;
        END;

        IF @ReturnResults IS NULL
            BEGIN

                THROW 56735,
                    'ReturnResults parameter cannot be NULL.',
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
            THROW 56702,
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

            @OrderConfirmedAt = ConfirmedAt,

            @PreviousTotalAmount = TotalAmount,

            @OrderCampaignDiscountAmount =
                CampaignDiscountAmount,

            @OrderShippingDiscountAmount =
                ShippingDiscountAmount,

            @BaseShippingAmount = BaseShippingAmount,

            @ShippingAmount = ShippingAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @CustomerId IS NULL
        BEGIN
            THROW 56703,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. LOCK AND LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CustomerId = @CustomerId;

        IF @CustomerUserId IS NULL
        BEGIN
            THROW 56704,
                'Order customer does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @ConfirmedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56705,
                'Confirming user does not exist or is inactive.',
                1;
        END;

        IF @ConfirmedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @ConfirmedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56706,
                'User is not authorized to confirm order discounts.',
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
            THROW 56707,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 06. VALIDATE ORDER STATUS
        --------------------------------------------------

        IF @OrderStatus <> 'CONFIRMED'

           OR @OrderConfirmedAt IS NULL

        BEGIN
            THROW 56708,
                'Order must be confirmed before confirming discounts.',
                1;
        END;

        --------------------------------------------------
        -- 07. LOCK ACTIVE CAMPAIGNS
        --------------------------------------------------

        SELECT
            D.*

        INTO #CampaignConfiguration

        FROM dbo.Discounts AS D
            WITH (UPDLOCK, HOLDLOCK)

        WHERE EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            WHERE OD.OrderId = @OrderId

              AND OD.DiscountId = D.DiscountId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        );

        --------------------------------------------------
        -- 08. LOCK ACTIVE COUPONS
        --------------------------------------------------

        SELECT
            C.*

        INTO #CouponConfiguration

        FROM dbo.Coupons AS C
            WITH (UPDLOCK, HOLDLOCK)

        WHERE EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            WHERE OD.OrderId = @OrderId

              AND OD.CouponId = C.CouponId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        );

        --------------------------------------------------
        -- 09. LOAD ACTIVE ORDER DISCOUNTS
        --------------------------------------------------

        SELECT
            OD.*

        INTO #ActiveOrderDiscounts

        FROM dbo.OrderDiscounts AS OD
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OD.OrderId = @OrderId

          AND OD.DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        SELECT

            @ActiveDiscountCount = COUNT_BIG(*),

            @TotalProductDiscountAmount =
                ISNULL(SUM(ProductDiscountAmount), 0),

            @TotalShippingDiscountAmount =
                ISNULL(SUM(ShippingDiscountAmount), 0)

        FROM #ActiveOrderDiscounts;

        SELECT
            @AppliedDiscountCount = COUNT_BIG(*)

        FROM #ActiveOrderDiscounts

        WHERE DiscountStatus = 'APPLIED';

        --------------------------------------------------
        -- 10. VALIDATE DISCOUNT STATE CONSISTENCY
        --------------------------------------------------

        IF @AppliedDiscountCount > 0

           AND EXISTS
           (
               SELECT 1

               FROM #ActiveOrderDiscounts

               WHERE DiscountStatus = 'CONFIRMED'
           )
        BEGIN
            THROW 56709,
                'Order contains mixed applied and confirmed discounts.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE COUPON USAGE RELATIONSHIPS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveOrderDiscounts AS OD

            LEFT JOIN dbo.CouponUsages AS CU

                ON OD.OrderDiscountId =
                   CU.OrderDiscountId

            WHERE OD.ApplicationType = 'COUPON'

              AND
              (
                  CU.CouponUsageId IS NULL

                  OR CU.CouponId <> OD.CouponId

                  OR CU.DiscountId <> OD.DiscountId

                  OR CU.OrderId <> OD.OrderId

                  OR CU.CustomerId <> @CustomerId

                  OR
                  (
                      OD.DiscountStatus = 'APPLIED'

                      AND CU.UsageStatus <> 'RESERVED'
                  )

                  OR
                  (
                      OD.DiscountStatus = 'CONFIRMED'

                      AND CU.UsageStatus <> 'USED'
                  )
              )
        )
        BEGIN
            THROW 56710,
                'Coupon usage relationship is inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 12. VALIDATE UNEXPECTED COUPON USAGES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages AS CU

            LEFT JOIN #ActiveOrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            WHERE CU.OrderId = @OrderId

              AND CU.UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              )

              AND
              (
                  OD.OrderDiscountId IS NULL

                  OR OD.ApplicationType <> 'COUPON'
              )
        )
        BEGIN
            THROW 56711,
                'Order contains unexpected active coupon usages.',
                1;
        END;

        SELECT
            @ReservedCouponCount = COUNT_BIG(*)

        FROM dbo.CouponUsages

        WHERE OrderId = @OrderId

          AND UsageStatus = 'RESERVED';

        --------------------------------------------------
        -- 13. VALIDATE ITEM ALLOCATION TOTALS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveOrderDiscounts AS OD

            OUTER APPLY
            (
                SELECT

                    ISNULL
                    (
                        SUM(AllocatedDiscountAmount),
                        0
                    ) AS AllocatedAmount

                FROM dbo.OrderDiscountItems

                WHERE OrderDiscountId =
                      OD.OrderDiscountId

                  AND OrderId = @OrderId

            ) AS A

            WHERE OD.ProductDiscountAmount
                  <> A.AllocatedAmount
        )
        BEGIN
            THROW 56712,
                'Discount item allocations are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE ORDER ITEM FINANCIALS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            OUTER APPLY
            (
                SELECT

                    ISNULL
                    (
                        SUM(ODI.AllocatedDiscountAmount),
                        0
                    ) AS AllocatedAmount

                FROM dbo.OrderDiscountItems AS ODI

                INNER JOIN #ActiveOrderDiscounts AS OD

                    ON ODI.OrderDiscountId =
                       OD.OrderDiscountId

                WHERE ODI.OrderItemId = OI.OrderItemId

                  AND ODI.OrderId = OI.OrderId

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND
              (
                  OI.CampaignDiscountAmount
                      <> A.AllocatedAmount

                  OR OI.CampaignDiscountAmount
                     > OI.LineSubtotal - OI.DiscountAmount
              )
        )
        BEGIN
            THROW 56713,
                'Order item campaign financials are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE ORDER CAMPAIGN TOTALS
        --------------------------------------------------

        IF @OrderCampaignDiscountAmount
           <> @TotalProductDiscountAmount

           OR @OrderShippingDiscountAmount
              <> @TotalShippingDiscountAmount

        BEGIN
            THROW 56714,
                'Order campaign totals are inconsistent.',
                1;
        END;

        IF @ActiveDiscountCount > 0

           AND @ShippingAmount
               <>
               @BaseShippingAmount
               - @OrderShippingDiscountAmount

        BEGIN
            THROW 56715,
                'Order shipping financials are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 16. VALIDATE ORDER HEADER FINANCIALS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Orders AS O

            CROSS APPLY
            (
                SELECT

                    ISNULL(SUM(LineSubtotal), 0)
                        AS ItemSubtotal,

                    ISNULL(SUM(DiscountAmount), 0)
                        AS BaseDiscountAmount,

                    ISNULL(SUM(CampaignDiscountAmount), 0)
                        AS CampaignDiscountAmount,

                    ISNULL(SUM(TaxAmount), 0)
                        AS ItemTaxAmount

                FROM dbo.OrderItems

                WHERE OrderId = @OrderId

            ) AS A

            WHERE O.OrderId = @OrderId

              AND O.Subtotal = A.ItemSubtotal

              AND O.BaseProductDiscountAmount =
                  A.BaseDiscountAmount

              AND O.CampaignDiscountAmount =
                  A.CampaignDiscountAmount

              AND O.TaxAmount = A.ItemTaxAmount
        )
        BEGIN
            THROW 56716,
                'Order header financials are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 17. DETERMINE OPERATION TYPE
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        IF @ActiveDiscountCount = 0
        BEGIN

            SET @OperationResult =
                'NO_DISCOUNTS_TO_CONFIRM';

        END;

        ELSE IF @AppliedDiscountCount = 0
        BEGIN

            SET @OperationResult =
                'DISCOUNTS_ALREADY_CONFIRMED';

        END;

        ELSE
        BEGIN

            --------------------------------------------------
            -- 18. VALIDATE CURRENCY
            --------------------------------------------------

            IF @CurrencyCode <> 'TRY'
            BEGIN
                THROW 56717,
                    'Current discount engine supports TRY only.',
                    1;
            END;

            --------------------------------------------------
            -- 19. VALIDATE CAMPAIGN CONFIGURATION
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #ActiveOrderDiscounts AS OD

                LEFT JOIN #CampaignConfiguration AS D

                    ON OD.DiscountId = D.DiscountId

                WHERE D.DiscountId IS NULL

                   OR D.IsActive = 0

                   OR D.StartDate > @Now

                   OR
                   (
                       D.EndDate IS NOT NULL

                       AND D.EndDate <= @Now
                   )

                   OR D.CurrencyCode <> OD.CurrencyCode

                   OR OD.CurrencyCode <>
                      @CurrencyCode
                      COLLATE Latin1_General_100_BIN2

                   OR D.DiscountType <> OD.DiscountType

                   OR D.DiscountScope <> OD.DiscountScope

                   OR D.ApplicationType <> OD.ApplicationType

                   OR D.DiscountValue <> OD.DiscountValue
            )
            BEGIN
                THROW 56718,
                    'An applied campaign is no longer valid or has changed.',
                    1;
            END;

            --------------------------------------------------
            -- 20. VALIDATE COUPON CONFIGURATION
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #ActiveOrderDiscounts AS OD

                LEFT JOIN #CouponConfiguration AS C

                    ON OD.CouponId = C.CouponId

                WHERE OD.ApplicationType = 'COUPON'

                  AND
                  (
                      C.CouponId IS NULL

                      OR C.DiscountId <> OD.DiscountId

                      OR C.CouponCode <> OD.CouponCode

                      OR C.IsActive = 0

                      OR C.StartDate > @Now

                      OR
                      (
                          C.EndDate IS NOT NULL

                          AND C.EndDate <= @Now
                      )
                  )
            )
            BEGIN
                THROW 56719,
                    'An applied coupon is no longer valid.',
                    1;
            END;

            --------------------------------------------------
            -- 21. VALIDATE CUSTOMER RESTRICTIONS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #ActiveOrderDiscounts AS OD

                INNER JOIN #CouponConfiguration AS C

                    ON OD.CouponId = C.CouponId

                WHERE C.IsCustomerRestricted = 1

                  AND NOT EXISTS
                  (
                      SELECT 1

                      FROM dbo.CouponCustomers AS CC

                      WHERE CC.CouponId = C.CouponId

                        AND CC.CustomerId = @CustomerId

                        AND CC.IsActive = 1
                  )
            )
            BEGIN
                THROW 56720,
                    'Customer coupon authorization is no longer valid.',
                    1;
            END;

            --------------------------------------------------
            -- 22. VALIDATE FIRST ORDER REQUIREMENT
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #CouponConfiguration

                WHERE IsFirstOrderOnly = 1
            )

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
                THROW 56721,
                    'First-order coupon requirement is no longer satisfied.',
                    1;
            END;

            --------------------------------------------------
            -- 23. VALIDATE FIRST ORDER RESERVATIONS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #CouponConfiguration

                WHERE IsFirstOrderOnly = 1
            )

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
                THROW 56722,
                    'Another first-order coupon reservation exists.',
                    1;
            END;

            --------------------------------------------------
            -- 24. VALIDATE DISCOUNT STACKING
            --------------------------------------------------

            IF @ActiveDiscountCount > 1

               AND EXISTS
               (
                   SELECT 1

                   FROM #CampaignConfiguration

                   WHERE IsStackable = 0
               )
            BEGIN
                THROW 56723,
                    'Current campaigns no longer support stacking.',
                    1;
            END;

            --------------------------------------------------
            -- 25. CALCULATE BASE ORDER NET AMOUNT
            --------------------------------------------------

            SELECT

                @BaseOrderNetAmount =

                    ISNULL
                    (
                        SUM
                        (
                            LineSubtotal - DiscountAmount
                        ),
                        0
                    )

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId;

            --------------------------------------------------
            -- 26. VALIDATE MINIMUM ORDER REQUIREMENTS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #ActiveOrderDiscounts AS OD

                INNER JOIN #CampaignConfiguration AS D

                    ON OD.DiscountId = D.DiscountId

                OUTER APPLY
                (
                    SELECT

                        CAST
                        (
                            ISNULL
                            (
                                SUM(P.ProductDiscountAmount),
                                0
                            )

                            AS DECIMAL(28,2)

                        ) AS PreviousDiscountAmount

                    FROM #ActiveOrderDiscounts AS P

                    WHERE P.ApplicationOrder
                          < OD.ApplicationOrder

                ) AS A

                WHERE @BaseOrderNetAmount
                      - A.PreviousDiscountAmount
                      < D.MinimumOrderAmount
            )
            BEGIN
                THROW 56724,
                    'Campaign minimum order requirement is no longer satisfied.',
                    1;
            END;

            --------------------------------------------------
            -- 27. VALIDATE MAXIMUM DISCOUNT AMOUNTS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #ActiveOrderDiscounts AS OD

                INNER JOIN #CampaignConfiguration AS D

                    ON OD.DiscountId = D.DiscountId

                WHERE D.MaximumDiscountAmount IS NOT NULL

                  AND OD.TotalDiscountAmount
                      > D.MaximumDiscountAmount
            )
            BEGIN
                THROW 56725,
                    'Applied discount exceeds current campaign limit.',
                    1;
            END;

            --------------------------------------------------
            -- 28. VALIDATE PRODUCT AND BRAND SCOPE
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.OrderDiscountItems AS ODI

                INNER JOIN #ActiveOrderDiscounts AS OD

                    ON ODI.OrderDiscountId =
                       OD.OrderDiscountId

                INNER JOIN dbo.OrderItems AS OI

                    ON ODI.OrderItemId = OI.OrderItemId

                INNER JOIN dbo.Products AS P

                    ON OI.ProductId = P.ProductId

                WHERE
                (
                    OD.DiscountScope = 'PRODUCT'

                    AND NOT EXISTS
                    (
                        SELECT 1

                        FROM dbo.DiscountProducts AS DP

                        WHERE DP.DiscountId = OD.DiscountId

                          AND DP.ProductId = P.ProductId
                    )
                )

                OR
                (
                    OD.DiscountScope = 'BRAND'

                    AND NOT EXISTS
                    (
                        SELECT 1

                        FROM dbo.DiscountBrands AS DB

                        WHERE DB.DiscountId = OD.DiscountId

                          AND DB.BrandId = P.BrandId
                    )
                )
            )
            BEGIN
                THROW 56726,
                    'A discounted product is no longer eligible.',
                    1;
            END;

            --------------------------------------------------
            -- 29. VALIDATE CATEGORY SCOPE
            --------------------------------------------------

            ;WITH EligibleCategoryTree AS
            (
                SELECT

                    DC.DiscountId,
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

                INNER JOIN #CampaignConfiguration AS D

                    ON DC.DiscountId = D.DiscountId

                WHERE D.DiscountScope = 'CATEGORY'

                UNION ALL

                SELECT

                    ECT.DiscountId,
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

                    ON C.ParentCategoryId = ECT.CategoryId

                WHERE ECT.IncludeSubcategories = 1

                  AND CHARINDEX
                  (
                      '/' +
                      CONVERT(VARCHAR(20), C.CategoryId)
                      + '/',

                      ECT.CategoryPath

                  ) = 0
            )

            SELECT DISTINCT

                DiscountId,
                CategoryId

            INTO #EligibleCategories

            FROM EligibleCategoryTree

            OPTION (MAXRECURSION 32767);

            IF EXISTS
            (
                SELECT 1

                FROM dbo.OrderDiscountItems AS ODI

                INNER JOIN #ActiveOrderDiscounts AS OD

                    ON ODI.OrderDiscountId =
                       OD.OrderDiscountId

                INNER JOIN dbo.OrderItems AS OI

                    ON ODI.OrderItemId = OI.OrderItemId

                INNER JOIN dbo.Products AS P

                    ON OI.ProductId = P.ProductId

                WHERE OD.DiscountScope = 'CATEGORY'

                  AND NOT EXISTS
                  (
                      SELECT 1

                      FROM #EligibleCategories AS EC

                      WHERE EC.DiscountId = OD.DiscountId

                        AND EC.CategoryId = P.CategoryId
                  )
            )
            BEGIN
                THROW 56727,
                    'A discounted product category is no longer eligible.',
                    1;
            END;

            --------------------------------------------------
            -- 30. VALIDATE CAMPAIGN USAGE LIMITS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #CampaignConfiguration AS D

                CROSS APPLY
                (
                    SELECT

                        COUNT_BIG(*) AS TotalUsageCount,

                        COUNT_BIG
                        (
                            CASE
                                WHEN O.CustomerId = @CustomerId
                                THEN 1
                            END
                        ) AS CustomerUsageCount

                    FROM dbo.OrderDiscounts AS OD

                    INNER JOIN dbo.Orders AS O

                        ON OD.OrderId = O.OrderId

                    WHERE OD.DiscountId = D.DiscountId

                      AND OD.DiscountStatus IN
                      (
                          'APPLIED',
                          'CONFIRMED'
                      )

                ) AS U

                WHERE
                (
                    D.MaximumUsageCount IS NOT NULL

                    AND U.TotalUsageCount
                        > D.MaximumUsageCount
                )

                OR
                (
                    D.MaximumUsagePerCustomer IS NOT NULL

                    AND U.CustomerUsageCount
                        > D.MaximumUsagePerCustomer
                )
            )
            BEGIN
                THROW 56728,
                    'Campaign usage limits are inconsistent.',
                    1;
            END;

            --------------------------------------------------
            -- 31. VALIDATE COUPON USAGE LIMITS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM #CouponConfiguration AS C

                CROSS APPLY
                (
                    SELECT

                        COUNT_BIG(*) AS TotalUsageCount,

                        COUNT_BIG
                        (
                            CASE
                                WHEN CU.CustomerId = @CustomerId
                                THEN 1
                            END
                        ) AS CustomerUsageCount

                    FROM dbo.CouponUsages AS CU

                    WHERE CU.CouponId = C.CouponId

                      AND CU.UsageStatus IN
                      (
                          'RESERVED',
                          'USED'
                      )

                ) AS U

                WHERE
                (
                    C.MaximumUsageCount IS NOT NULL

                    AND U.TotalUsageCount
                        > C.MaximumUsageCount
                )

                OR
                (
                    C.MaximumUsagePerCustomer IS NOT NULL

                    AND U.CustomerUsageCount
                        > C.MaximumUsagePerCustomer
                )
            )
            BEGIN
                THROW 56729,
                    'Coupon usage limits are inconsistent.',
                    1;
            END;

            --------------------------------------------------
            -- 32. VALIDATE CONFIRMATION TIMESTAMPS
            --------------------------------------------------

            IF @Now < @OrderConfirmedAt

               OR EXISTS
               (
                   SELECT 1

                   FROM #ActiveOrderDiscounts

                   WHERE AppliedAt > @Now

                      OR UpdatedAt > @Now
               )

               OR EXISTS
               (
                   SELECT 1

                   FROM dbo.CouponUsages

                   WHERE OrderId = @OrderId

                     AND UsageStatus = 'RESERVED'

                     AND
                     (
                         ReservedAt > @Now

                         OR CreatedAt > @Now

                         OR UpdatedAt > @Now
                     )
               )
            BEGIN
                THROW 56730,
                    'Invalid discount confirmation timestamp.',
                    1;
            END;

            --------------------------------------------------
            -- 33. CONFIRM ORDER DISCOUNTS
            --------------------------------------------------

            UPDATE dbo.OrderDiscounts

            SET

                DiscountStatus = 'CONFIRMED',

                ConfirmedAt = @Now,

                UpdatedAt = @Now

            WHERE OrderId = @OrderId

              AND DiscountStatus = 'APPLIED';

            SET @ConfirmedDiscountCount = ROWCOUNT_BIG();

            IF @ConfirmedDiscountCount
               <> @AppliedDiscountCount

            BEGIN
                THROW 56731,
                    'Order discount confirmation count is inconsistent.',
                    1;
            END;

            --------------------------------------------------
            -- 34. CONFIRM COUPON USAGES
            --------------------------------------------------

            UPDATE CU

            SET

                UsageStatus = 'USED',

                UsedAt = @Now,

                UpdatedAt = @Now

            FROM dbo.CouponUsages AS CU

            INNER JOIN #ActiveOrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            WHERE CU.OrderId = @OrderId

              AND CU.UsageStatus = 'RESERVED'

              AND OD.ApplicationType = 'COUPON';

            SET @UsedCouponCount = ROWCOUNT_BIG();

            IF @UsedCouponCount <> @ReservedCouponCount
            BEGIN
                THROW 56732,
                    'Coupon confirmation count is inconsistent.',
                    1;
            END;

            SET @OperationResult =
                'DISCOUNTS_CONFIRMED';

        END;

        --------------------------------------------------
        -- 35. VALIDATE FINAL DISCOUNT STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus = 'APPLIED'
        )

        OR EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages

            WHERE OrderId = @OrderId

              AND UsageStatus = 'RESERVED'
        )
        BEGIN
            THROW 56733,
                'Order contains unconfirmed discount reservations.',
                1;
        END;

        --------------------------------------------------
        -- 36. VALIDATE FINANCIAL IMMUTABILITY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Orders

            WHERE OrderId = @OrderId

              AND TotalAmount <> @PreviousTotalAmount
        )
        BEGIN
            THROW 56734,
                'Order total cannot change during discount confirmation.',
                1;
        END;

        IF @ReturnResults = 1
        BEGIN

        --------------------------------------------------
        -- 37. CAPTURE CONFIRMATION SUMMARY
        --------------------------------------------------

        SELECT

            O.OrderId,
            O.OrderNumber,
            O.CustomerId,

            O.OrderStatus,
            O.CurrencyCode,

            @ActiveDiscountCount
                AS TotalActiveDiscountCount,

            @ConfirmedDiscountCount
                AS NewlyConfirmedDiscountCount,

            @UsedCouponCount
                AS NewlyUsedCouponCount,

            O.Subtotal,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.DiscountAmount,

            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings,

            O.TotalAmount,

            O.ConfirmedAt AS OrderConfirmedAt,

            @ConfirmedByUserId AS ConfirmedByUserId,

            @Now AS OperationAt,

            @OperationResult AS OperationResult

        INTO #ConfirmationResult

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

        --------------------------------------------------
        -- 38. CAPTURE CONFIRMED DISCOUNT DETAILS
        --------------------------------------------------

        SELECT

            OD.OrderDiscountId,
            OD.OrderId,

            OD.DiscountId,
            OD.DiscountCode,
            OD.DiscountName,

            OD.CouponId,
            OD.CouponCode,

            OD.DiscountType,
            OD.DiscountScope,
            OD.ApplicationType,

            OD.DiscountValue,

            OD.EligibleAmount,

            OD.ProductDiscountAmount,

            OD.ShippingDiscountAmount,

            OD.TotalDiscountAmount,

            OD.DiscountStatus,

            OD.ApplicationOrder,

            CU.CouponUsageId,
            CU.UsageStatus,

            OD.AppliedAt,
            OD.ConfirmedAt,

            CU.ReservedAt,
            CU.UsedAt

        INTO #ConfirmationDetails

        FROM dbo.OrderDiscounts AS OD

        LEFT JOIN dbo.CouponUsages AS CU

            ON OD.OrderDiscountId = CU.OrderDiscountId

        WHERE OD.OrderId = @OrderId

          AND OD.DiscountStatus = 'CONFIRMED';

        END;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 39. RETURN CONFIRMATION RESULTS
        --------------------------------------------------

        IF @ReturnResults = 1
        BEGIN

            SELECT *
            FROM #ConfirmationResult;

            SELECT *
            FROM #ConfirmationDetails
            ORDER BY ApplicationOrder;

        END;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO

PRINT 'usp_ConfirmOrderDiscounts created successfully.';
GO