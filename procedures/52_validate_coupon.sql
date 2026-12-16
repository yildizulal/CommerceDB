USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_ValidateCoupon
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ValidateCoupon

    @OrderId BIGINT,
    @CouponCode VARCHAR(MAX),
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

    DECLARE @CouponId INT;
    DECLARE @CouponName NVARCHAR(150);

    DECLARE @CouponIsActive BIT;
    DECLARE @CouponStartDate DATETIME2(0);
    DECLARE @CouponEndDate DATETIME2(0);

    DECLARE @CouponMaximumUsageCount INT;
    DECLARE @CouponMaximumUsagePerCustomer INT;

    DECLARE @IsCustomerRestricted BIT;
    DECLARE @IsFirstOrderOnly BIT;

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
    DECLARE @Priority INT;

    DECLARE @CampaignUsageCount BIGINT = 0;
    DECLARE @CampaignCustomerUsageCount BIGINT = 0;

    DECLARE @CouponUsageCount BIGINT = 0;
    DECLARE @CouponCustomerUsageCount BIGINT = 0;

    DECLARE @EligibleItemCount BIGINT = 0;
    DECLARE @EligibleAmount DECIMAL(19,2) = 0;

    DECLARE @IsValid BIT = 1;

    DECLARE @ValidationCode VARCHAR(60) =
        'COUPON_VALID';

    DECLARE @ValidationMessage NVARCHAR(500) =
        N'Coupon is valid for this order.';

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

            THROW 56006,
                'Unable to acquire discount engine lock.',
                1;

        END;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0
        BEGIN
            THROW 56001,
                'Invalid order identifier.',
                1;
        END;

        IF @RequestedByUserId IS NULL
           OR @RequestedByUserId <= 0
        BEGIN
            THROW 56002,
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
            THROW 56003,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers
            WITH (UPDLOCK, HOLDLOCK)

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
            THROW 56004,
                'Requesting user does not exist or is inactive.',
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
            THROW 56005,
                'User is not authorized to validate coupons for this order.',
                1;
        END;

        --------------------------------------------------
        -- 05. NORMALIZE COUPON CODE
        --------------------------------------------------

        SET @CouponCode =
            UPPER
            (
                TRIM(@CouponCode)
                COLLATE Latin1_General_100_CI_AS
            );

        --------------------------------------------------
        -- 06. VALIDATION WORKFLOW
        --------------------------------------------------

        WHILE 1 = 1
        BEGIN

            --------------------------------------------------
            -- VALIDATE ORDER STATUS
            --------------------------------------------------

            IF @OrderStatus <> 'PENDING'
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'INVALID_ORDER_STATUS';

                SET @ValidationMessage =
                    N'Coupons can only be applied to pending orders.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CUSTOMER ACCOUNT
            --------------------------------------------------

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.Users

                WHERE UserId = @CustomerUserId

                  AND IsActive = 1
            )
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CUSTOMER_INACTIVE';

                SET @ValidationMessage =
                    N'Customer account is inactive.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE COUPON CODE FORMAT
            --------------------------------------------------

            IF @CouponCode IS NULL

               OR LEN(@CouponCode) = 0

               OR DATALENGTH(@CouponCode) > 50

               OR @CouponCode
                  COLLATE Latin1_General_100_BIN2
                  LIKE '%[^A-Z0-9_-]%'

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'INVALID_COUPON_CODE';

                SET @ValidationMessage =
                    N'Invalid coupon code format.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE ORDER ITEMS
            --------------------------------------------------

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.OrderItems

                WHERE OrderId = @OrderId
            )
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'EMPTY_ORDER';

                SET @ValidationMessage =
                    N'Order does not contain any items.';

                BREAK;

            END;

            --------------------------------------------------
            -- IDENTIFY COUPON AND CAMPAIGN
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_NOT_FOUND';

                SET @ValidationMessage =
                    N'Coupon does not exist.';

                BREAK;

            END;

            --------------------------------------------------
            -- LOCK AND LOAD CAMPAIGN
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

                @CampaignMaximumUsageCount =
                    MaximumUsageCount,

                @CampaignMaximumUsagePerCustomer =
                    MaximumUsagePerCustomer,

                @CampaignStartDate = StartDate,
                @CampaignEndDate = EndDate,
                @CampaignIsActive = IsActive,

                @IsStackable = IsStackable,
                @Priority = Priority

            FROM dbo.Discounts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE DiscountId = @DiscountId;

            IF @DiscountCode IS NULL
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_NOT_FOUND';

                SET @ValidationMessage =
                    N'Parent discount campaign does not exist.';

                BREAK;

            END;

            --------------------------------------------------
            -- LOCK AND LOAD COUPON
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_CONFIGURATION_CHANGED';

                SET @ValidationMessage =
                    N'Coupon configuration has changed.';

                BREAK;

            END;

            SET @Now = SYSUTCDATETIME();

            --------------------------------------------------
            -- VALIDATE CAMPAIGN APPLICATION TYPE
            --------------------------------------------------

            IF @ApplicationType <> 'COUPON'
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'INVALID_APPLICATION_TYPE';

                SET @ValidationMessage =
                    N'Campaign does not support coupon usage.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CAMPAIGN STATUS
            --------------------------------------------------

            IF @CampaignIsActive = 0
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_INACTIVE';

                SET @ValidationMessage =
                    N'Discount campaign is inactive.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE COUPON STATUS
            --------------------------------------------------

            IF @CouponIsActive = 0
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_INACTIVE';

                SET @ValidationMessage =
                    N'Coupon is inactive.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CAMPAIGN START DATE
            --------------------------------------------------

            IF @CampaignStartDate > @Now
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_NOT_STARTED';

                SET @ValidationMessage =
                    N'Discount campaign has not started yet.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CAMPAIGN EXPIRATION
            --------------------------------------------------

            IF @CampaignEndDate IS NOT NULL

               AND @CampaignEndDate <= @Now

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_EXPIRED';

                SET @ValidationMessage =
                    N'Discount campaign has expired.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE COUPON START DATE
            --------------------------------------------------

            IF @CouponStartDate > @Now
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_NOT_STARTED';

                SET @ValidationMessage =
                    N'Coupon has not started yet.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE COUPON EXPIRATION
            --------------------------------------------------

            IF @CouponEndDate IS NOT NULL

               AND @CouponEndDate <= @Now

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_EXPIRED';

                SET @ValidationMessage =
                    N'Coupon has expired.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CURRENCY
            --------------------------------------------------

            IF @OrderCurrencyCode
                   COLLATE Latin1_General_100_BIN2
               <>
               @DiscountCurrencyCode
                   COLLATE Latin1_General_100_BIN2

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CURRENCY_MISMATCH';

                SET @ValidationMessage =
                    N'Coupon currency does not match order currency.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE CUSTOMER RESTRICTION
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CUSTOMER_NOT_AUTHORIZED';

                SET @ValidationMessage =
                    N'Customer is not authorized to use this coupon.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE FIRST ORDER REQUIREMENT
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'FIRST_ORDER_REQUIRED';

                SET @ValidationMessage =
                    N'Coupon is only available for the first order.';

                BREAK;

            END;

            --------------------------------------------------
            -- PREVENT MULTIPLE FIRST ORDER RESERVATIONS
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'FIRST_ORDER_COUPON_ALREADY_RESERVED';

                SET @ValidationMessage =
                    N'A first-order coupon is reserved for another order.';

                BREAK;

            END;

            --------------------------------------------------
            -- PREVENT DUPLICATE CAMPAIGN APPLICATION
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_ALREADY_APPLIED';

                SET @ValidationMessage =
                    N'This campaign is already applied to the order.';

                BREAK;

            END;

            --------------------------------------------------
            -- PREVENT DUPLICATE COUPON USAGE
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_ALREADY_APPLIED';

                SET @ValidationMessage =
                    N'This coupon is already applied to the order.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE DISCOUNT STACKING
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

                SET @IsValid = 0;

                SET @ValidationCode =
                    'DISCOUNT_STACKING_NOT_ALLOWED';

                SET @ValidationMessage =
                    N'Coupon cannot be combined with existing discounts.';

                BREAK;

            END;

            --------------------------------------------------
            -- CALCULATE CAMPAIGN USAGE
            --------------------------------------------------

            SELECT
                @CampaignUsageCount =
                    COUNT_BIG(*)

            FROM dbo.OrderDiscounts

            WHERE DiscountId = @DiscountId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              );

            --------------------------------------------------
            -- VALIDATE CAMPAIGN USAGE LIMIT
            --------------------------------------------------

            IF @CampaignMaximumUsageCount IS NOT NULL

               AND @CampaignUsageCount
                   >= @CampaignMaximumUsageCount

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_USAGE_LIMIT_REACHED';

                SET @ValidationMessage =
                    N'Campaign usage limit has been reached.';

                BREAK;

            END;

            --------------------------------------------------
            -- CALCULATE CAMPAIGN CUSTOMER USAGE
            --------------------------------------------------

            SELECT
                @CampaignCustomerUsageCount =
                    COUNT_BIG(*)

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

            --------------------------------------------------
            -- VALIDATE CAMPAIGN CUSTOMER LIMIT
            --------------------------------------------------

            IF @CampaignMaximumUsagePerCustomer IS NOT NULL

               AND @CampaignCustomerUsageCount
                   >= @CampaignMaximumUsagePerCustomer

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'CAMPAIGN_CUSTOMER_LIMIT_REACHED';

                SET @ValidationMessage =
                    N'Customer campaign usage limit has been reached.';

                BREAK;

            END;

            --------------------------------------------------
            -- CALCULATE COUPON USAGE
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

            --------------------------------------------------
            -- VALIDATE COUPON USAGE LIMIT
            --------------------------------------------------

            IF @CouponMaximumUsageCount IS NOT NULL

               AND @CouponUsageCount
                   >= @CouponMaximumUsageCount

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_USAGE_LIMIT_REACHED';

                SET @ValidationMessage =
                    N'Coupon usage limit has been reached.';

                BREAK;

            END;

            --------------------------------------------------
            -- CALCULATE CUSTOMER COUPON USAGE
            --------------------------------------------------

            SELECT
                @CouponCustomerUsageCount =
                    COUNT_BIG(*)

            FROM dbo.CouponUsages

            WHERE CouponId = @CouponId

              AND CustomerId = @CustomerId

              AND UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              );

            --------------------------------------------------
            -- VALIDATE CUSTOMER COUPON LIMIT
            --------------------------------------------------

            IF @CouponMaximumUsagePerCustomer IS NOT NULL

               AND @CouponCustomerUsageCount
                   >= @CouponMaximumUsagePerCustomer

            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'COUPON_CUSTOMER_LIMIT_REACHED';

                SET @ValidationMessage =
                    N'Customer coupon usage limit has been reached.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE MINIMUM ORDER AMOUNT
            --------------------------------------------------

            IF @OrderNetAmount < @MinimumOrderAmount
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'MINIMUM_ORDER_AMOUNT_NOT_MET';

                SET @ValidationMessage =
                    N'Order does not meet the minimum purchase amount.';

                BREAK;

            END;

            --------------------------------------------------
            -- ORDER SCOPE ELIGIBILITY
            --------------------------------------------------

            IF @DiscountScope = 'ORDER'
            BEGIN

                SELECT
                    @EligibleItemCount = COUNT_BIG(*)

                FROM dbo.OrderItems

                WHERE OrderId = @OrderId;

                SET @EligibleAmount =
                    @OrderNetAmount;

            END;

            --------------------------------------------------
            -- PRODUCT SCOPE ELIGIBILITY
            --------------------------------------------------

            ELSE IF @DiscountScope = 'PRODUCT'
            BEGIN

                SELECT
                    @EligibleItemCount = COUNT_BIG(*),

                    @EligibleAmount =
                        ISNULL
                        (
                            SUM
                            (
                                OI.LineSubtotal
                                - OI.DiscountAmount
                            ),
                            0
                        )

                FROM dbo.OrderItems AS OI

                WHERE OI.OrderId = @OrderId

                  AND EXISTS
                  (
                      SELECT 1

                      FROM dbo.DiscountProducts AS DP

                      WHERE DP.DiscountId = @DiscountId

                        AND DP.ProductId = OI.ProductId
                  );

            END;

            --------------------------------------------------
            -- CATEGORY SCOPE ELIGIBILITY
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

                SELECT
                    @EligibleItemCount = COUNT_BIG(*),

                    @EligibleAmount =
                        ISNULL
                        (
                            SUM
                            (
                                OI.LineSubtotal
                                - OI.DiscountAmount
                            ),
                            0
                        )

                FROM dbo.OrderItems AS OI

                INNER JOIN dbo.Products AS P
                    ON OI.ProductId = P.ProductId

                WHERE OI.OrderId = @OrderId

                  AND EXISTS
                  (
                      SELECT 1

                      FROM EligibleCategoryTree AS ECT

                      WHERE ECT.CategoryId =
                          P.CategoryId
                  )

                OPTION (MAXRECURSION 32767);

            END;

            --------------------------------------------------
            -- BRAND SCOPE ELIGIBILITY
            --------------------------------------------------

            ELSE IF @DiscountScope = 'BRAND'
            BEGIN

                SELECT
                    @EligibleItemCount = COUNT_BIG(*),

                    @EligibleAmount =
                        ISNULL
                        (
                            SUM
                            (
                                OI.LineSubtotal
                                - OI.DiscountAmount
                            ),
                            0
                        )

                FROM dbo.OrderItems AS OI

                INNER JOIN dbo.Products AS P
                    ON OI.ProductId = P.ProductId

                WHERE OI.OrderId = @OrderId

                  AND EXISTS
                  (
                      SELECT 1

                      FROM dbo.DiscountBrands AS DB

                      WHERE DB.DiscountId = @DiscountId

                        AND DB.BrandId = P.BrandId
                  );

            END;

            --------------------------------------------------
            -- SHIPPING SCOPE ELIGIBILITY
            --------------------------------------------------

            ELSE IF @DiscountScope = 'SHIPPING'
            BEGIN

                SET @EligibleAmount =
                    @ShippingAmount;

            END;

            ELSE
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    'INVALID_DISCOUNT_SCOPE';

                SET @ValidationMessage =
                    N'Unsupported discount scope.';

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATE ELIGIBLE AMOUNT
            --------------------------------------------------

            IF @EligibleAmount <= 0
            BEGIN

                SET @IsValid = 0;

                SET @ValidationCode =
                    CASE

                        WHEN @DiscountScope = 'SHIPPING'
                            THEN 'NO_SHIPPING_CHARGE'

                        ELSE 'NO_ELIGIBLE_ITEMS'

                    END;

                SET @ValidationMessage =
                    CASE

                        WHEN @DiscountScope = 'SHIPPING'
                            THEN N'Order has no eligible shipping charge.'

                        ELSE N'Order does not contain eligible items.'

                    END;

                BREAK;

            END;

            --------------------------------------------------
            -- VALIDATION COMPLETED
            --------------------------------------------------

            BREAK;

        END;

        --------------------------------------------------
        -- 07. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 08. RETURN VALIDATION RESULT
        --------------------------------------------------

        SELECT
            @IsValid AS IsValid,

            @ValidationCode AS ValidationCode,

            @ValidationMessage AS ValidationMessage,

            @OrderId AS OrderId,

            @CustomerId AS CustomerId,

            @OrderStatus AS OrderStatus,

            @OrderCurrencyCode AS OrderCurrencyCode,

            @OrderNetAmount AS OrderNetAmount,

            @ShippingAmount AS ShippingAmount,

            @CouponId AS CouponId,

            @CouponCode AS CouponCode,

            @CouponName AS CouponName,

            @DiscountId AS DiscountId,

            @DiscountCode AS DiscountCode,

            @DiscountName AS DiscountName,

            @DiscountType AS DiscountType,

            @DiscountScope AS DiscountScope,

            @DiscountValue AS DiscountValue,

            @MinimumOrderAmount
                AS MinimumOrderAmount,

            @MaximumDiscountAmount
                AS MaximumDiscountAmount,

            @EligibleItemCount AS EligibleItemCount,

            @EligibleAmount AS EligibleAmount,

            @IsCustomerRestricted
                AS IsCustomerRestricted,

            @IsFirstOrderOnly
                AS IsFirstOrderOnly,

            @IsStackable AS IsStackable,

            @Priority AS Priority,

            @CampaignUsageCount
                AS CampaignUsageCount,

            @CampaignMaximumUsageCount
                AS CampaignMaximumUsageCount,

            @CampaignCustomerUsageCount
                AS CampaignCustomerUsageCount,

            @CampaignMaximumUsagePerCustomer
                AS CampaignMaximumUsagePerCustomer,

            @CouponUsageCount
                AS CouponUsageCount,

            @CouponMaximumUsageCount
                AS CouponMaximumUsageCount,

            @CouponCustomerUsageCount
                AS CouponCustomerUsageCount,

            @CouponMaximumUsagePerCustomer
                AS CouponMaximumUsagePerCustomer,

            @RequestedByUserId
                AS RequestedByUserId,

            COALESCE(@Now, SYSUTCDATETIME())
                AS ValidatedAt;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_ValidateCoupon created successfully.';
GO