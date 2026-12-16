USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- CREATE PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CreatePayment

    @OrderId BIGINT,

    @PaymentMethodId INT,

    @PaymentAmount DECIMAL(19,2),

    @CreatedByUserId INT,

    @ProviderName NVARCHAR(100) = NULL,

    @ProviderPaymentId NVARCHAR(150) = NULL,

    @Notes NVARCHAR(1000) = NULL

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
    -- 01. INPUT VALIDATION
    --------------------------------------------------

    IF @OrderId IS NULL OR @OrderId <= 0
    BEGIN

        THROW 54001,
              'Invalid order identifier.',
              1;

    END;


    IF @PaymentMethodId IS NULL
       OR @PaymentMethodId <= 0
    BEGIN

        THROW 54002,
              'Invalid payment method identifier.',
              1;

    END;


    IF @PaymentAmount IS NULL
       OR @PaymentAmount <= 0
    BEGIN

        THROW 54003,
              'Payment amount must be greater than zero.',
              1;

    END;


    IF @CreatedByUserId IS NULL
       OR @CreatedByUserId <= 0
    BEGIN

        THROW 54004,
              'Invalid user identifier.',
              1;

    END;


    SET @ProviderName =
        NULLIF(TRIM(@ProviderName), N'');

    SET @ProviderPaymentId =
        NULLIF(TRIM(@ProviderPaymentId), N'');

    SET @Notes =
        NULLIF(TRIM(@Notes), N'');


    IF @ProviderPaymentId IS NOT NULL

       AND @ProviderName IS NULL
    BEGIN

        THROW 54005,
              'Provider name is required for provider reference.',
              1;

    END;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @CustomerId INT;

        DECLARE @CustomerUserId INT;

        DECLARE @OrderStatus VARCHAR(20);

        DECLARE @CurrencyCode CHAR(3);

        DECLARE @OrderTotalAmount DECIMAL(19,2);

        DECLARE @PaymentMethodCode VARCHAR(30);

        DECLARE @IsMethodActive BIT;

        DECLARE @IsOnlinePayment BIT;

        DECLARE @IsAdmin BIT = 0;

        DECLARE @IsSalesManager BIT = 0;

        DECLARE @IsOrderOwner BIT = 0;

        DECLARE @TotalCapturedAmount DECIMAL(28,2);

        DECLARE @TotalCommittedAmount DECIMAL(28,2);

        DECLARE @RemainingPayableAmount DECIMAL(28,2);

        DECLARE @PaymentId BIGINT;

        DECLARE @PaymentNumber NVARCHAR(50);

        DECLARE @Now DATETIME2(0);

        DECLARE @LockResult INT;

        DECLARE @OrderSubtotal DECIMAL(19,2);
        DECLARE @OrderDiscountAmount DECIMAL(19,2);
        DECLARE @OrderTaxAmount DECIMAL(19,2);

        DECLARE @BaseProductDiscountAmount DECIMAL(19,2);
        DECLARE @CampaignDiscountAmount DECIMAL(19,2);

        DECLARE @BaseShippingAmount DECIMAL(19,2);
        DECLARE @ShippingDiscountAmount DECIMAL(19,2);
        DECLARE @ShippingAmount DECIMAL(19,2);

        DECLARE @TotalCampaignSavings DECIMAL(19,2);

        DECLARE @ItemSubtotal DECIMAL(28,2);
        DECLARE @ItemBaseDiscount DECIMAL(28,2);
        DECLARE @ItemCampaignDiscount DECIMAL(28,2);
        DECLARE @ItemTaxAmount DECIMAL(28,2);
        DECLARE @ItemTotalAmount DECIMAL(28,2);

        DECLARE @ActiveProductDiscount DECIMAL(28,2);
        DECLARE @ActiveShippingDiscount DECIMAL(28,2);

        DECLARE @ActiveDiscountCount BIGINT = 0;
        DECLARE @ActiveCouponCount BIGINT = 0;


        --------------------------------------------------
        -- 02.1. DISCOUNT ENGINE LOCK
        --------------------------------------------------

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN

            THROW 54019,
                'Unable to acquire discount engine lock.',
                1;

        END;


        --------------------------------------------------
        -- 03. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @CustomerId = O.CustomerId,

            @OrderStatus = O.OrderStatus,

            @CurrencyCode = O.CurrencyCode,

            @OrderTotalAmount = O.TotalAmount,

            @OrderSubtotal = O.Subtotal,

            @OrderDiscountAmount = O.DiscountAmount,

            @OrderTaxAmount = O.TaxAmount,

            @BaseProductDiscountAmount =
                O.BaseProductDiscountAmount,

            @CampaignDiscountAmount =
                O.CampaignDiscountAmount,

            @BaseShippingAmount =
                O.BaseShippingAmount,

            @ShippingDiscountAmount =
                O.ShippingDiscountAmount,

            @ShippingAmount =
                O.ShippingAmount,

            @TotalCampaignSavings =
                O.TotalCampaignSavings

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        WHERE O.OrderId = @OrderId;


        IF @OrderStatus IS NULL
        BEGIN

            THROW 54006,
                  'Order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 04. VALIDATE ORDER STATUS
        --------------------------------------------------

        IF @OrderStatus NOT IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED'
        )
        BEGIN

            THROW 54007,
                  'Order status does not allow new payments.',
                  1;

        END;


        IF @OrderTotalAmount <= 0
        BEGIN

            THROW 54008,
                  'Order total amount must be greater than zero.',
                  1;

        END;


        --------------------------------------------------
        -- 05. VALIDATE ACTIVE USER
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @CreatedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 54009,
                  'User was not found or is inactive.',
                  1;

        END;


        --------------------------------------------------
        -- 06. RESOLVE ORDER OWNER
        --------------------------------------------------

        SELECT

            @CustomerUserId = C.UserId

        FROM dbo.Customers AS C

        WHERE C.CustomerId = @CustomerId;


        IF @CustomerUserId = @CreatedByUserId
        BEGIN

            SET @IsOrderOwner = 1;

        END;


        --------------------------------------------------
        -- 07. ROLE AUTHORIZATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CreatedByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @IsAdmin = 1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CreatedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @IsSalesManager = 1;

        END;


        IF @IsAdmin = 0

           AND @IsSalesManager = 0

           AND @IsOrderOwner = 0
        BEGIN

            THROW 54010,
                  'User is not authorized to create this payment.',
                  1;

        END;


        --------------------------------------------------
        -- 07.1. CUSTOMER ACCOUNT VALIDATION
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

            THROW 54020,
                'Order customer account is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 07.2. ORDER ITEM VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId
        )
        BEGIN

            THROW 54021,
                'Payment cannot be created for an empty order.',
                1;

        END;

        --------------------------------------------------
        -- 07.3. CALCULATE ORDER ITEM FINANCIALS
        --------------------------------------------------

        SELECT

            @ItemSubtotal =
                COALESCE(SUM(LineSubtotal), 0),

            @ItemBaseDiscount =
                COALESCE(SUM(DiscountAmount), 0),

            @ItemCampaignDiscount =
                COALESCE(SUM(CampaignDiscountAmount), 0),

            @ItemTaxAmount =
                COALESCE(SUM(TaxAmount), 0),

            @ItemTotalAmount =
                COALESCE(SUM(LineTotalAfterCampaign), 0)

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 07.4. CALCULATE ACTIVE DISCOUNT TOTALS
        --------------------------------------------------

        SELECT

            @ActiveDiscountCount =
                COUNT_BIG(*),

            @ActiveProductDiscount =
                COALESCE(SUM(ProductDiscountAmount), 0),

            @ActiveShippingDiscount =
                COALESCE(SUM(ShippingDiscountAmount), 0)

        FROM dbo.OrderDiscounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        --------------------------------------------------
        -- 07.5. VALIDATE DISCOUNT STATUS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND
              (
                  (
                      @OrderStatus = 'PENDING'

                      AND DiscountStatus = 'CONFIRMED'
                  )

                  OR

                  (
                      @OrderStatus <> 'PENDING'

                      AND DiscountStatus = 'APPLIED'
                  )
              )
        )
        BEGIN

            THROW 54022,
                'Order and discount statuses are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.6. VALIDATE CAMPAIGN FINANCIAL TOTALS
        --------------------------------------------------

        IF @ItemCampaignDiscount <> @ActiveProductDiscount

           OR @CampaignDiscountAmount <> @ActiveProductDiscount

           OR @ShippingDiscountAmount <> @ActiveShippingDiscount
        BEGIN

            THROW 54023,
                'Campaign discount financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.7. VALIDATE DISCOUNT ALLOCATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(ODI.AllocatedDiscountAmount),
                        0
                    ) AS AllocatedAmount

                FROM dbo.OrderDiscountItems AS ODI

                WHERE ODI.OrderDiscountId =
                      OD.OrderDiscountId

                  AND ODI.OrderId = @OrderId

            ) AS A

            WHERE OD.OrderId = @OrderId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

              AND OD.ProductDiscountAmount
                  <> A.AllocatedAmount
        )
        BEGIN

            THROW 54024,
                'Campaign discount item allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.8. VALIDATE INDIVIDUAL ITEM ALLOCATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM(ODI.AllocatedDiscountAmount),
                        0
                    ) AS AllocatedAmount

                FROM dbo.OrderDiscountItems AS ODI

                INNER JOIN dbo.OrderDiscounts AS OD

                    ON ODI.OrderDiscountId =
                       OD.OrderDiscountId

                   AND ODI.OrderId = OD.OrderId

                WHERE ODI.OrderItemId =
                      OI.OrderItemId

                  AND ODI.OrderId = @OrderId

                  AND OD.DiscountStatus IN
                  (
                      'APPLIED',
                      'CONFIRMED'
                  )

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND OI.CampaignDiscountAmount
                  <> A.AllocatedAmount
        )
        BEGIN

            THROW 54025,
                'Order item campaign allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.9. VALIDATE COUPON USAGE RELATIONSHIPS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            LEFT JOIN dbo.CouponUsages AS CU
                WITH (UPDLOCK, HOLDLOCK)

                ON OD.OrderDiscountId =
                   CU.OrderDiscountId

            WHERE OD.OrderId = @OrderId

              AND OD.ApplicationType = 'COUPON'

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

              AND
              (
                  CU.CouponUsageId IS NULL

                  OR CU.CustomerId <> @CustomerId

                  OR CU.OrderId <> @OrderId

                  OR CU.CouponId <> OD.CouponId

                  OR CU.DiscountId <> OD.DiscountId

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

            THROW 54026,
                'Coupon usage relationships are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.10. VALIDATE UNEXPECTED COUPON USAGES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages AS CU

            LEFT JOIN dbo.OrderDiscounts AS OD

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

                  OR OD.OrderId <> @OrderId

                  OR OD.ApplicationType <> 'COUPON'

                  OR OD.DiscountStatus NOT IN
                  (
                      'APPLIED',
                      'CONFIRMED'
                  )
              )
        )
        BEGIN

            THROW 54027,
                'Order contains unexpected coupon usages.',
                1;

        END;

        SELECT

            @ActiveCouponCount = COUNT_BIG(*)

        FROM dbo.CouponUsages

        WHERE OrderId = @OrderId

          AND UsageStatus IN
          (
              'RESERVED',
              'USED'
          );

        --------------------------------------------------
        -- 07.11. VALIDATE ITEM TAX CALCULATIONS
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

            THROW 54028,
                'Order item tax calculations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.12. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        IF @ShippingDiscountAmount > @BaseShippingAmount

           OR @ShippingAmount <>
              @BaseShippingAmount - @ShippingDiscountAmount
        BEGIN

            THROW 54029,
                'Order shipping financials are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.13. VALIDATE ORDER HEADER FINANCIALS
        --------------------------------------------------

        IF @OrderSubtotal <> @ItemSubtotal

           OR @BaseProductDiscountAmount <> @ItemBaseDiscount

           OR @OrderDiscountAmount <>
              @ItemBaseDiscount + @ItemCampaignDiscount

           OR @OrderTaxAmount <> @ItemTaxAmount
        BEGIN

            THROW 54030,
                'Order header financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07.14. VALIDATE FINAL PAYABLE AMOUNT
        --------------------------------------------------

        IF CAST(@OrderTotalAmount AS DECIMAL(28,2))

           <> @ItemTotalAmount
              + CAST(@ShippingAmount AS DECIMAL(28,2))
        BEGIN

            THROW 54031,
                'Order total does not match campaign-adjusted item totals.',
                1;

        END;

        --------------------------------------------------
        -- 07.15. VALIDATE TOTAL CAMPAIGN SAVINGS
        --------------------------------------------------

        IF @TotalCampaignSavings <>

           @CampaignDiscountAmount
           + @ShippingDiscountAmount
        BEGIN

            THROW 54032,
                'Total campaign savings are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @PaymentMethodCode =
                PaymentMethodCode,

            @IsMethodActive =
                IsActive,

            @IsOnlinePayment =
                IsOnlinePayment

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @PaymentMethodCode IS NULL
        BEGIN

            THROW 54011,
                  'Payment method was not found.',
                  1;

        END;


        IF @IsMethodActive = 0
        BEGIN

            THROW 54012,
                  'Payment method is inactive.',
                  1;

        END;


        IF @PaymentMethodCode = 'STORE_CREDIT'
        BEGIN

            THROW 54013,
                  'Store credit is not implemented.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderPaymentId IS NOT NULL
           )
        BEGIN

            THROW 54014,
                  'Offline payments cannot contain provider references.',
                  1;

        END;


        IF @ProviderPaymentId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.Payments
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderPaymentId =
                     @ProviderPaymentId
           )
        BEGIN

            THROW 54015,
                  'Provider payment reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE EXISTING PAYMENT CURRENCIES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND CurrencyCode <> @CurrencyCode
        )
        BEGIN

            THROW 54016,
                  'Existing payment currency mismatch detected.',
                  1;

        END;


        --------------------------------------------------
        -- 11. CALCULATE PAYMENT COMMITMENTS
        --------------------------------------------------

        SELECT

            @TotalCapturedAmount =

                ISNULL
                (
                    SUM(CapturedAmount),
                    0
                ),

            @TotalCommittedAmount =

                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN PaymentStatus IN
                            (
                                'PENDING',
                                'AUTHORIZED',
                                'PARTIALLY_CAPTURED'
                            )

                                THEN PaymentAmount

                            ELSE CapturedAmount

                        END
                    ),
                    0
                )

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        --------------------------------------------------
        -- 12. CALCULATE REMAINING PAYABLE AMOUNT
        --------------------------------------------------

        SET @RemainingPayableAmount =

            CAST(@OrderTotalAmount AS DECIMAL(28,2))

            - @TotalCommittedAmount;


        IF @RemainingPayableAmount <= 0
        BEGIN

            THROW 54017,
                  'Order amount is already fully allocated.',
                  1;

        END;


        IF @PaymentAmount > @RemainingPayableAmount
        BEGIN

            THROW 54018,
                  'Payment amount exceeds remaining payable amount.',
                  1;

        END;


        --------------------------------------------------
        -- 13. GENERATE PAYMENT NUMBER
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        SET @PaymentNumber =

            CONCAT
            (
                N'PAY-',

                CONVERT(CHAR(8), @Now, 112),

                N'-',

                REPLACE
                (
                    CONVERT(VARCHAR(36), NEWID()),
                    '-',
                    ''
                )
            );


        --------------------------------------------------
        -- 14. CREATE PAYMENT
        --------------------------------------------------

        INSERT INTO dbo.Payments
        (
            PaymentNumber,
            OrderId,
            PaymentMethodId,
            PaymentStatus,
            CurrencyCode,
            PaymentAmount,
            AuthorizedAmount,
            CapturedAmount,
            RefundedAmount,
            ProviderName,
            ProviderPaymentId,
            CreatedByUserId,
            Notes,
            CreatedAt
        )
        VALUES
        (
            @PaymentNumber,
            @OrderId,
            @PaymentMethodId,
            'PENDING',
            @CurrencyCode,
            @PaymentAmount,
            0,
            0,
            0,
            @ProviderName,
            @ProviderPaymentId,
            @CreatedByUserId,
            @Notes,
            @Now
        );


        SET @PaymentId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 15. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 16. RETURN CREATED PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentId AS PaymentId,

            @PaymentNumber AS PaymentNumber,

            @OrderId AS OrderId,

            @PaymentMethodId AS PaymentMethodId,

            @PaymentMethodCode AS PaymentMethodCode,

            'PENDING' AS PaymentStatus,

            @CurrencyCode AS CurrencyCode,

            @OrderTotalAmount AS OrderTotalAmount,

            @PaymentAmount AS PaymentAmount,

            @TotalCapturedAmount
                AS PreviouslyCapturedAmount,

            @TotalCommittedAmount
                AS PreviouslyCommittedAmount,

            @TotalCommittedAmount + @PaymentAmount
                AS TotalCommittedAmount,

            @RemainingPayableAmount - @PaymentAmount
                AS RemainingPayableAmount,

            @Now AS CreatedAt,

            @OrderSubtotal
                AS OrderSubtotal,

            @BaseProductDiscountAmount
                AS BaseProductDiscountAmount,

            @CampaignDiscountAmount
                AS CampaignDiscountAmount,

            @OrderDiscountAmount
                AS TotalProductDiscountAmount,

            @OrderTaxAmount
                AS TaxAmount,

            @BaseShippingAmount
                AS BaseShippingAmount,

            @ShippingDiscountAmount
                AS ShippingDiscountAmount,

            @ShippingAmount
                AS ShippingAmount,

            @TotalCampaignSavings
                AS TotalCampaignSavings,

            @ActiveDiscountCount
                AS ActiveDiscountCount,

            @ActiveCouponCount
                AS ActiveCouponCount,

            CAST(1 AS BIT)
                AS FinancialValidationPassed,

            'SUCCESS'
                AS ExecutionStatus;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_CreatePayment updated successfully.';
GO