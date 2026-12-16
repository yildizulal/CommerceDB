USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- AUTHORIZE PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_AuthorizePayment

    @PaymentId BIGINT,

    @AuthorizationAmount DECIMAL(19,2),

    @AuthorizedByUserId INT,

    @IdempotencyKey VARCHAR(100),

    @ProviderTransactionId NVARCHAR(150),

    @ResponseCode NVARCHAR(50) = N'00',

    @ResponseMessage NVARCHAR(500) = NULL,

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

    IF @PaymentId IS NULL OR @PaymentId <= 0
    BEGIN

        THROW 54101,
              'Invalid payment identifier.',
              1;

    END;


    IF @AuthorizationAmount IS NULL
       OR @AuthorizationAmount <= 0
    BEGIN

        THROW 54102,
              'Authorization amount must be greater than zero.',
              1;

    END;


    IF @AuthorizedByUserId IS NULL
       OR @AuthorizedByUserId <= 0
    BEGIN

        THROW 54103,
              'Invalid user identifier.',
              1;

    END;


    IF @IdempotencyKey IS NULL

       OR LEN(@IdempotencyKey) = 0

       OR DATALENGTH(@IdempotencyKey) <>
          LEN(@IdempotencyKey)

       OR @IdempotencyKey
          COLLATE Latin1_General_100_BIN2
          LIKE '%[^A-Za-z0-9_-]%'
    BEGIN

        THROW 54104,
              'Invalid idempotency key.',
              1;

    END;


    SET @ProviderTransactionId =
        NULLIF(TRIM(@ProviderTransactionId), N'');

    SET @ResponseCode =
        NULLIF(TRIM(@ResponseCode), N'');

    SET @ResponseMessage =
        NULLIF(TRIM(@ResponseMessage), N'');

    SET @Notes =
        NULLIF(TRIM(@Notes), N'');


    IF @ProviderTransactionId IS NULL
    BEGIN

        THROW 54105,
              'Provider transaction reference is required.',
              1;

    END;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;

        DECLARE @OrderStatus VARCHAR(20);

        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @OrderTotalAmount DECIMAL(19,2);

        DECLARE @PaymentNumber NVARCHAR(50);

        DECLARE @PaymentStatus VARCHAR(25);

        DECLARE @PaymentAmount DECIMAL(19,2);

        DECLARE @AuthorizedAmount DECIMAL(19,2);

        DECLARE @CapturedAmount DECIMAL(19,2);

        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @CurrencyCode CHAR(3);

        DECLARE @PaymentMethodId INT;

        DECLARE @PaymentMethodCode VARCHAR(30);

        DECLARE @IsMethodActive BIT;

        DECLARE @IsOnlinePayment BIT;

        DECLARE @ProviderName NVARCHAR(100);

        DECLARE @ProviderPaymentId NVARCHAR(150);

        DECLARE @TransactionNumber NVARCHAR(50);

        DECLARE @PaymentTransactionId BIGINT;

        DECLARE @ExistingTransactionId BIGINT;

        DECLARE @TotalCommittedAmount DECIMAL(38,2);

        DECLARE @Now DATETIME2(0);

        DECLARE @LockResult INT;

        DECLARE @CustomerId INT;

        DECLARE @OrderSubtotal DECIMAL(19,2);
        DECLARE @OrderDiscountAmount DECIMAL(19,2);
        DECLARE @OrderTaxAmount DECIMAL(19,2);

        DECLARE @CampaignDiscountAmount DECIMAL(19,2);

        DECLARE @BaseShippingAmount DECIMAL(19,2);
        DECLARE @ShippingDiscountAmount DECIMAL(19,2);
        DECLARE @ShippingAmount DECIMAL(19,2);

        DECLARE @ItemSubtotal DECIMAL(28,2);
        DECLARE @ItemBaseDiscount DECIMAL(28,2);
        DECLARE @ItemCampaignDiscount DECIMAL(28,2);
        DECLARE @ItemTaxAmount DECIMAL(28,2);
        DECLARE @ItemTotalAmount DECIMAL(28,2);

        DECLARE @ActiveProductDiscount DECIMAL(28,2);
        DECLARE @ActiveShippingDiscount DECIMAL(28,2);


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

            THROW 54124,
                'Unable to acquire discount engine lock.',
                1;

        END;


        --------------------------------------------------
        -- 03. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @AuthorizedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54106,
                  'User is not authorized to approve payments.',
                  1;

        END;


        --------------------------------------------------
        -- 04. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 54107,
                  'Payment was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 05. LOCK ORDER
        --------------------------------------------------

        SELECT

            @CustomerId = CustomerId,

            @OrderStatus = OrderStatus,

            @OrderCurrencyCode = CurrencyCode,

            @OrderTotalAmount = TotalAmount,

            @OrderSubtotal = Subtotal,

            @OrderDiscountAmount = DiscountAmount,

            @OrderTaxAmount = TaxAmount,

            @CampaignDiscountAmount =
                CampaignDiscountAmount,

            @BaseShippingAmount =
                BaseShippingAmount,

            @ShippingDiscountAmount =
                ShippingDiscountAmount,

            @ShippingAmount =
                ShippingAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL
        BEGIN

            THROW 54108,
                  'Related order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 06. LOCK PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentNumber = PaymentNumber,

            @PaymentStatus = PaymentStatus,

            @PaymentAmount = PaymentAmount,

            @AuthorizedAmount = AuthorizedAmount,

            @CapturedAmount = CapturedAmount,

            @RefundedAmount = RefundedAmount,

            @CurrencyCode = CurrencyCode,

            @PaymentMethodId = PaymentMethodId,

            @ProviderName = ProviderName,

            @ProviderPaymentId = ProviderPaymentId

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OrderId = @OrderId;


        IF @PaymentStatus IS NULL
        BEGIN

            THROW 54109,
                  'Payment relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 07. IDEMPOTENCY CONTROL
        --------------------------------------------------

        SELECT

            @ExistingTransactionId =
                PaymentTransactionId

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE IdempotencyKey =
              @IdempotencyKey
              COLLATE Latin1_General_100_BIN2;


        IF @ExistingTransactionId IS NOT NULL
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions

                WHERE PaymentTransactionId =
                      @ExistingTransactionId

                  AND PaymentId = @PaymentId

                  AND TransactionType = 'AUTHORIZATION'

                  AND TransactionStatus = 'SUCCESS'

                  AND Amount = @AuthorizationAmount

                  AND CurrencyCode = @CurrencyCode

                  AND ProviderName = @ProviderName

                  AND ProviderTransactionId =
                      @ProviderTransactionId

                  AND ProcessedByUserId =
                      @AuthorizedByUserId
            )
            BEGIN

                THROW 54110,
                      'Idempotency key belongs to a different request.',
                      1;

            END;


            COMMIT TRANSACTION;


            SELECT

                PT.PaymentTransactionId,

                PT.TransactionNumber,

                PT.PaymentId,

                PT.TransactionType,

                PT.TransactionStatus,

                PT.Amount AS AuthorizationAmount,

                PT.CurrencyCode,

                PT.NewPaymentStatus
                    AS ResultingPaymentStatus,

                PT.ProcessedAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.PaymentTransactions AS PT

            WHERE PT.PaymentTransactionId =
                  @ExistingTransactionId;


            RETURN;

        END;


        --------------------------------------------------
        -- 08. VALIDATE ORDER STATUS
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

            THROW 54111,
                  'Order status does not allow authorization.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus <> 'PENDING'
        BEGIN

            THROW 54112,
                  'Only pending payments can be authorized.',
                  1;

        END;


        IF @AuthorizedAmount <> 0

           OR @CapturedAmount <> 0

           OR @RefundedAmount <> 0
        BEGIN

            THROW 54113,
                  'Payment financial state is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE AUTHORIZATION AMOUNT
        --------------------------------------------------

        IF @AuthorizationAmount > @PaymentAmount
        BEGIN

            THROW 54114,
                  'Authorization amount exceeds payment amount.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54115,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE PAYMENT METHOD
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

            THROW 54116,
                  'Payment method was not found.',
                  1;

        END;


        IF @IsMethodActive = 0
        BEGIN

            THROW 54117,
                  'Payment method is inactive.',
                  1;

        END;


        IF @PaymentMethodCode <> 'CREDIT_CARD'

           OR @IsOnlinePayment = 0
        BEGIN

            THROW 54118,
                  'Payment method does not support authorization.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @ProviderName IS NULL

           OR @ProviderPaymentId IS NULL
        BEGIN

            THROW 54119,
                  'Payment provider information is incomplete.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ProviderName = @ProviderName

              AND ProviderTransactionId =
                  @ProviderTransactionId
        )
        BEGIN

            THROW 54120,
                  'Provider transaction reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE TRANSACTION HISTORY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionStatus IN
              (
                  'PENDING',
                  'PROCESSING',
                  'SUCCESS'
              )
        )
        BEGIN

            THROW 54121,
                  'Payment already contains an active or successful transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE ORDER PAYMENT COMMITMENTS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND CurrencyCode <> @OrderCurrencyCode
        )
        BEGIN

            THROW 54122,
                  'Order contains inconsistent payment currencies.',
                  1;

        END;


        SELECT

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


        IF @TotalCommittedAmount > @OrderTotalAmount
        BEGIN

            THROW 54123,
                  'Order payment commitments exceed order total.',
                  1;

        END;


        --------------------------------------------------
        -- 15.1. VALIDATE ORDER TOTAL
        --------------------------------------------------

        IF @OrderTotalAmount <= 0
        BEGIN

            THROW 54125,
                'Order total amount must be greater than zero.',
                1;

        END;

        --------------------------------------------------
        -- 15.2. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId
        )
        BEGIN

            THROW 54126,
                'Payment cannot be authorized for an empty order.',
                1;

        END;

        --------------------------------------------------
        -- 15.3. CALCULATE ITEM FINANCIALS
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
        -- 15.4. VALIDATE DISCOUNT STATUS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts
                WITH (UPDLOCK, HOLDLOCK)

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

            THROW 54127,
                'Order and campaign statuses are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.5. CALCULATE ACTIVE DISCOUNT TOTALS
        --------------------------------------------------

        SELECT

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
        -- 15.6. VALIDATE CAMPAIGN FINANCIAL TOTALS
        --------------------------------------------------

        IF @ItemCampaignDiscount <> @ActiveProductDiscount

           OR @CampaignDiscountAmount <> @ActiveProductDiscount

           OR @ShippingDiscountAmount <> @ActiveShippingDiscount
        BEGIN

            THROW 54128,
                'Campaign financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.7. VALIDATE DISCOUNT ALLOCATIONS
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

            THROW 54129,
                'Campaign discount allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.8. VALIDATE INDIVIDUAL ITEM ALLOCATIONS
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

            THROW 54130,
                'Order item campaign allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.9. VALIDATE COUPON USAGES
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

            THROW 54131,
                'Coupon usage records are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.10. VALIDATE UNEXPECTED COUPON USAGES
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

            THROW 54132,
                'Order contains unexpected coupon usages.',
                1;

        END;

        --------------------------------------------------
        -- 15.11. VALIDATE ITEM TAX CALCULATIONS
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

            THROW 54133,
                'Order item tax calculations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.12. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        IF @ShippingDiscountAmount > @BaseShippingAmount

           OR @ShippingAmount <>
              @BaseShippingAmount - @ShippingDiscountAmount
        BEGIN

            THROW 54134,
                'Order shipping financials are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.13. VALIDATE ORDER HEADER FINANCIALS
        --------------------------------------------------

        IF @OrderSubtotal <> @ItemSubtotal

           OR @OrderDiscountAmount <>
              @ItemBaseDiscount + @ItemCampaignDiscount

           OR @OrderTaxAmount <> @ItemTaxAmount
        BEGIN

            THROW 54135,
                'Order header financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 15.14. VALIDATE FINAL ORDER TOTAL
        --------------------------------------------------

        IF CAST(@OrderTotalAmount AS DECIMAL(28,2))

           <> @ItemTotalAmount
              + CAST(@ShippingAmount AS DECIMAL(28,2))
        BEGIN

            THROW 54136,
                'Order total does not match campaign-adjusted item totals.',
                1;

        END;


        --------------------------------------------------
        -- 16. GENERATE TRANSACTION NUMBER
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        SET @TransactionNumber =

            CONCAT
            (
                N'TXN-',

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
        -- 17. INSERT AUTHORIZATION TRANSACTION
        --------------------------------------------------

        INSERT INTO dbo.PaymentTransactions
        (
            TransactionNumber,
            PaymentId,
            ParentTransactionId,
            TransactionType,
            TransactionStatus,
            CurrencyCode,
            Amount,
            ProviderName,
            ProviderTransactionId,
            IdempotencyKey,
            ResponseCode,
            ResponseMessage,
            PreviousPaymentStatus,
            NewPaymentStatus,
            ProcessedByUserId,
            Notes,
            ProcessedAt,
            CreatedAt
        )
        VALUES
        (
            @TransactionNumber,
            @PaymentId,
            NULL,
            'AUTHORIZATION',
            'SUCCESS',
            @CurrencyCode,
            @AuthorizationAmount,
            @ProviderName,
            @ProviderTransactionId,
            @IdempotencyKey,
            @ResponseCode,
            @ResponseMessage,
            'PENDING',
            'AUTHORIZED',
            @AuthorizedByUserId,
            @Notes,
            @Now,
            @Now
        );


        SET @PaymentTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 18. UPDATE PAYMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus = 'AUTHORIZED',

            AuthorizedAmount = @AuthorizationAmount,

            AuthorizedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        --------------------------------------------------
        -- 19. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 20. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @PaymentTransactionId
                AS PaymentTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            @PaymentId
                AS PaymentId,

            'AUTHORIZATION'
                AS TransactionType,

            'SUCCESS'
                AS TransactionStatus,

            @AuthorizationAmount
                AS AuthorizationAmount,

            @CurrencyCode
                AS CurrencyCode,

            'AUTHORIZED'
                AS ResultingPaymentStatus,

            @Now
                AS ProcessedAt,

            'SUCCESS'
                AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_AuthorizePayment updated successfully.';
GO