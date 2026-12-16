USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- COMPLETE DIRECT PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CompleteDirectPayment

    @PaymentId BIGINT,

    @CompletedByUserId INT,

    @IdempotencyKey VARCHAR(100),

    @ProviderTransactionId NVARCHAR(150) = NULL,

    @ResponseCode NVARCHAR(50) = NULL,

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

        THROW 54301,
              'Invalid payment identifier.',
              1;

    END;


    IF @CompletedByUserId IS NULL
       OR @CompletedByUserId <= 0
    BEGIN

        THROW 54302,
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

        THROW 54303,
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


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @OrderCurrencyCode CHAR(3);
        DECLARE @OrderTotalAmount DECIMAL(19,2);

        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentAmount DECIMAL(19,2);
        DECLARE @AuthorizedAmount DECIMAL(19,2);
        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @CurrencyCode CHAR(3);
        DECLARE @PaymentMethodId INT;
        DECLARE @PaymentMethodCode VARCHAR(30);

        DECLARE @IsOnlinePayment BIT;
        DECLARE @RequiresManualConfirmation BIT;

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @ProviderPaymentId NVARCHAR(150);

        DECLARE @TotalOrderCapturedAmount DECIMAL(28,2);
        DECLARE @TotalCommittedAmount DECIMAL(28,2);

        DECLARE @ExistingTransactionId BIGINT;
        DECLARE @PaymentTransactionId BIGINT;
        DECLARE @TransactionNumber NVARCHAR(50);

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

            THROW 54325,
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

            WHERE U.UserId = @CompletedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54304,
                  'User is not authorized to complete payments.',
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

            THROW 54305,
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

            THROW 54306,
                  'Related order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 06. LOCK PAYMENT
        --------------------------------------------------

        SELECT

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

            THROW 54307,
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

                  AND TransactionType = 'SALE'

                  AND TransactionStatus = 'SUCCESS'

                  AND ParentTransactionId IS NULL

                  AND Amount = @PaymentAmount

                  AND CurrencyCode = @CurrencyCode

                  AND
                  (
                      ProviderName = @ProviderName

                      OR
                      (
                          ProviderName IS NULL
                          AND @ProviderName IS NULL
                      )
                  )

                  AND
                  (
                      ProviderTransactionId =
                          @ProviderTransactionId

                      OR
                      (
                          ProviderTransactionId IS NULL

                          AND @ProviderTransactionId IS NULL
                      )
                  )

                  AND ProcessedByUserId =
                      @CompletedByUserId
            )
            BEGIN

                THROW 54308,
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

                PT.Amount AS CapturedAmount,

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

            THROW 54309,
                  'Order status does not allow direct payment.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus <> 'PENDING'
        BEGIN

            THROW 54310,
                  'Only pending payments can be completed directly.',
                  1;

        END;


        IF @AuthorizedAmount <> 0

           OR @CapturedAmount <> 0

           OR @RefundedAmount <> 0

           OR @PaymentAmount <= 0
        BEGIN

            THROW 54311,
                  'Payment financial state is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54312,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @PaymentMethodCode =
                PaymentMethodCode,

            @IsOnlinePayment =
                IsOnlinePayment,

            @RequiresManualConfirmation =
                RequiresManualConfirmation

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @PaymentMethodCode IS NULL
        BEGIN

            THROW 54313,
                  'Payment method was not found.',
                  1;

        END;


        IF @PaymentMethodCode NOT IN
        (
            'DEBIT_CARD',
            'BANK_TRANSFER',
            'CASH_ON_DELIVERY',
            'DIGITAL_WALLET'
        )
        BEGIN

            THROW 54314,
                  'Payment method does not support direct payment.',
                  1;

        END;


        --------------------------------------------------
        -- 12. CASH ON DELIVERY VALIDATION
        --------------------------------------------------

        IF @PaymentMethodCode = 'CASH_ON_DELIVERY'

           AND @OrderStatus <> 'DELIVERED'
        BEGIN

            THROW 54315,
                  'Cash on delivery requires a delivered order.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE PAYMENT METHOD CONFIGURATION
        --------------------------------------------------

        IF @PaymentMethodCode IN
        (
            'BANK_TRANSFER',
            'CASH_ON_DELIVERY'
        )

        AND
        (
            @RequiresManualConfirmation <> 1

            OR @IsOnlinePayment <> 0
        )
        BEGIN

            THROW 54316,
                  'Invalid manual payment method configuration.',
                  1;

        END;


        IF @PaymentMethodCode IN
        (
            'DEBIT_CARD',
            'DIGITAL_WALLET'
        )

        AND @IsOnlinePayment <> 1
        BEGIN

            THROW 54317,
                  'Invalid online payment method configuration.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @IsOnlinePayment = 1

           AND
           (
               @ProviderName IS NULL

               OR @ProviderPaymentId IS NULL

               OR @ProviderTransactionId IS NULL
           )
        BEGIN

            THROW 54318,
                  'Online payment requires provider references.',
                  1;

        END;


        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderPaymentId IS NOT NULL

               OR @ProviderTransactionId IS NOT NULL
           )
        BEGIN

            THROW 54319,
                  'Offline payments cannot contain provider references.',
                  1;

        END;


        IF @ProviderTransactionId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.PaymentTransactions
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderTransactionId =
                     @ProviderTransactionId
           )
        BEGIN

            THROW 54320,
                  'Provider transaction reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE TRANSACTION HISTORY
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

            THROW 54321,
                  'Payment already contains an active or successful transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE ORDER PAYMENT CURRENCIES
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

            THROW 54322,
                  'Order contains inconsistent payment currencies.',
                  1;

        END;


        --------------------------------------------------
        -- 17. VALIDATE ORDER PAYMENT LIMITS
        --------------------------------------------------

        SELECT

            @TotalOrderCapturedAmount =
                ISNULL(SUM(CapturedAmount), 0),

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


        IF CAST(@PaymentAmount AS DECIMAL(28,2)) >

           CAST(@OrderTotalAmount AS DECIMAL(28,2))

           - @TotalOrderCapturedAmount
        BEGIN

            THROW 54323,
                  'Payment exceeds remaining order amount.',
                  1;

        END;


        IF @TotalCommittedAmount > @OrderTotalAmount
        BEGIN

            THROW 54324,
                  'Order payment commitments exceed order total.',
                  1;

        END;


        --------------------------------------------------
        -- 17.1. VALIDATE ORDER TOTAL
        --------------------------------------------------

        IF @OrderTotalAmount <= 0
        BEGIN

            THROW 54326,
                'Order total amount must be greater than zero.',
                1;

        END;

        --------------------------------------------------
        -- 17.2. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId
        )
        BEGIN

            THROW 54327,
                'Direct payment cannot be completed for an empty order.',
                1;

        END;

        --------------------------------------------------
        -- 17.3. CAMPAIGN CONFIRMATION PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND DiscountStatus = 'APPLIED'
        )
        BEGIN

            THROW 54328,
                'Order discounts must be confirmed before direct payment.',
                1;

        END;

        --------------------------------------------------
        -- 17.4. COUPON CONFIRMATION PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND UsageStatus = 'RESERVED'
        )
        BEGIN

            THROW 54329,
                'Coupon usages must be confirmed before direct payment.',
                1;

        END;

        --------------------------------------------------
        -- 17.5. PENDING ORDER DISCOUNT PROTECTION
        --------------------------------------------------

        IF @OrderStatus = 'PENDING'

           AND
           (
               EXISTS
               (
                   SELECT 1

                   FROM dbo.OrderDiscounts

                   WHERE OrderId = @OrderId

                     AND DiscountStatus = 'CONFIRMED'
               )

               OR EXISTS
               (
                   SELECT 1

                   FROM dbo.CouponUsages

                   WHERE OrderId = @OrderId

                     AND UsageStatus = 'USED'
               )
           )
        BEGIN

            THROW 54330,
                'Pending order contains invalid confirmed discount records.',
                1;

        END;

        --------------------------------------------------
        -- 17.6. CALCULATE ORDER ITEM FINANCIALS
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
        -- 17.7. CALCULATE CONFIRMED DISCOUNT TOTALS
        --------------------------------------------------

        SELECT

            @ActiveProductDiscount =
                COALESCE(SUM(ProductDiscountAmount), 0),

            @ActiveShippingDiscount =
                COALESCE(SUM(ShippingDiscountAmount), 0)

        FROM dbo.OrderDiscounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND DiscountStatus = 'CONFIRMED';

        --------------------------------------------------
        -- 17.8. VALIDATE CAMPAIGN FINANCIAL TOTALS
        --------------------------------------------------

        IF @ItemCampaignDiscount <> @ActiveProductDiscount

           OR @CampaignDiscountAmount <> @ActiveProductDiscount

           OR @ShippingDiscountAmount <> @ActiveShippingDiscount
        BEGIN

            THROW 54331,
                'Campaign financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.9. VALIDATE DISCOUNT ALLOCATIONS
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

              AND OD.DiscountStatus = 'CONFIRMED'

              AND OD.ProductDiscountAmount
                  <> A.AllocatedAmount
        )
        BEGIN

            THROW 54332,
                'Confirmed discount allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.10. VALIDATE INDIVIDUAL ITEM ALLOCATIONS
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

                  AND OD.DiscountStatus = 'CONFIRMED'

            ) AS A

            WHERE OI.OrderId = @OrderId

              AND OI.CampaignDiscountAmount
                  <> A.AllocatedAmount
        )
        BEGIN

            THROW 54333,
                'Order item campaign allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.11. VALIDATE CONFIRMED COUPON USAGES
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

              AND OD.DiscountStatus = 'CONFIRMED'

              AND
              (
                  CU.CouponUsageId IS NULL

                  OR OD.CouponId IS NULL

                  OR CU.CustomerId <> @CustomerId

                  OR CU.OrderId <> @OrderId

                  OR CU.CouponId <> OD.CouponId

                  OR CU.DiscountId <> OD.DiscountId

                  OR CU.UsageStatus <> 'USED'
              )
        )
        BEGIN

            THROW 54334,
                'Confirmed coupon usage records are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.12. VALIDATE UNEXPECTED COUPON USAGES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages AS CU

            LEFT JOIN dbo.OrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            WHERE CU.OrderId = @OrderId

              AND CU.UsageStatus = 'USED'

              AND
              (
                  OD.OrderDiscountId IS NULL

                  OR OD.OrderId <> @OrderId

                  OR OD.ApplicationType <> 'COUPON'

                  OR OD.DiscountStatus <> 'CONFIRMED'
              )
        )
        BEGIN

            THROW 54335,
                'Order contains unexpected coupon usages.',
                1;

        END;

        --------------------------------------------------
        -- 17.13. VALIDATE ITEM TAX CALCULATIONS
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

            THROW 54336,
                'Order item tax calculations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.14. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        IF @ShippingDiscountAmount > @BaseShippingAmount

           OR @ShippingAmount <>
              @BaseShippingAmount - @ShippingDiscountAmount
        BEGIN

            THROW 54337,
                'Order shipping financials are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.15. VALIDATE ORDER HEADER FINANCIALS
        --------------------------------------------------

        IF @OrderSubtotal <> @ItemSubtotal

           OR @OrderDiscountAmount <>
              @ItemBaseDiscount + @ItemCampaignDiscount

           OR @OrderTaxAmount <> @ItemTaxAmount
        BEGIN

            THROW 54338,
                'Order header financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 17.16. VALIDATE FINAL ORDER TOTAL
        --------------------------------------------------

        IF CAST(@OrderTotalAmount AS DECIMAL(28,2))

           <> @ItemTotalAmount
              + CAST(@ShippingAmount AS DECIMAL(28,2))
        BEGIN

            THROW 54339,
                'Order total does not match campaign-adjusted item totals.',
                1;

        END;


        --------------------------------------------------
        -- 18. GENERATE TRANSACTION NUMBER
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
        -- 19. INSERT DIRECT PAYMENT TRANSACTION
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
            'SALE',
            'SUCCESS',
            @CurrencyCode,
            @PaymentAmount,
            @ProviderName,
            @ProviderTransactionId,
            @IdempotencyKey,

            ISNULL(@ResponseCode, N'00'),

            ISNULL
            (
                @ResponseMessage,
                N'Direct payment confirmed.'
            ),

            'PENDING',
            'CAPTURED',
            @CompletedByUserId,
            @Notes,
            @Now,
            @Now
        );


        SET @PaymentTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 20. UPDATE PAYMENT FINANCIAL STATE
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus = 'CAPTURED',

            CapturedAmount = @PaymentAmount,

            CapturedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        --------------------------------------------------
        -- 21. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 22. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @PaymentTransactionId
                AS PaymentTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            @PaymentId
                AS PaymentId,

            'SALE'
                AS TransactionType,

            'SUCCESS'
                AS TransactionStatus,

            @PaymentAmount
                AS CapturedAmount,

            @CurrencyCode
                AS CurrencyCode,

            'CAPTURED'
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