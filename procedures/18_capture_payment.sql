USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- CAPTURE PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CapturePayment

    @PaymentId BIGINT,

    @AuthorizationTransactionId BIGINT,

    @CaptureAmount DECIMAL(19,2),

    @CapturedByUserId INT,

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

        THROW 54201,
              'Invalid payment identifier.',
              1;

    END;


    IF @AuthorizationTransactionId IS NULL

       OR @AuthorizationTransactionId <= 0
    BEGIN

        THROW 54202,
              'Invalid authorization transaction identifier.',
              1;

    END;


    IF @CaptureAmount IS NULL OR @CaptureAmount <= 0
    BEGIN

        THROW 54203,
              'Capture amount must be greater than zero.',
              1;

    END;


    IF @CapturedByUserId IS NULL

       OR @CapturedByUserId <= 0
    BEGIN

        THROW 54204,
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

        THROW 54205,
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

        THROW 54206,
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

        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @NewPaymentStatus VARCHAR(25);

        DECLARE @PaymentAmount DECIMAL(19,2);
        DECLARE @AuthorizedAmount DECIMAL(19,2);
        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @NewCapturedAmount DECIMAL(19,2);

        DECLARE @CurrencyCode CHAR(3);
        DECLARE @PaymentMethodId INT;

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @ProviderPaymentId NVARCHAR(150);

        DECLARE @AuthorizationAmount DECIMAL(19,2);

        DECLARE @AuthorizationCapturedAmount DECIMAL(28,2);

        DECLARE @LedgerAuthorizedAmount DECIMAL(28,2);
        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @TotalOrderCapturedAmount DECIMAL(28,2);
        DECLARE @TotalCommittedAmount DECIMAL(28,2);

        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @PaymentTransactionId BIGINT;
        DECLARE @ExistingTransactionId BIGINT;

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

            THROW 54230,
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

            WHERE U.UserId = @CapturedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54207,
                  'User is not authorized to capture payments.',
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

            THROW 54208,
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

            THROW 54209,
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

            THROW 54210,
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

                  AND ParentTransactionId =
                      @AuthorizationTransactionId

                  AND TransactionType = 'CAPTURE'

                  AND TransactionStatus = 'SUCCESS'

                  AND Amount = @CaptureAmount

                  AND CurrencyCode = @CurrencyCode

                  AND ProviderName = @ProviderName

                  AND ProviderTransactionId =
                      @ProviderTransactionId

                  AND ProcessedByUserId =
                      @CapturedByUserId
            )
            BEGIN

                THROW 54211,
                      'Idempotency key belongs to a different request.',
                      1;

            END;


            COMMIT TRANSACTION;


            SELECT

                PT.PaymentTransactionId,

                PT.TransactionNumber,

                PT.PaymentId,

                PT.ParentTransactionId,

                PT.TransactionType,

                PT.TransactionStatus,

                PT.Amount AS CaptureAmount,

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

            THROW 54212,
                  'Order status does not allow payment capture.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'AUTHORIZED',
            'PARTIALLY_CAPTURED'
        )
        BEGIN

            THROW 54213,
                  'Payment status does not allow capture.',
                  1;

        END;


        IF @AuthorizedAmount <= 0

           OR @RefundedAmount <> 0
        BEGIN

            THROW 54214,
                  'Payment financial state is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54215,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE PAYMENT METHOD
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.PaymentMethods
                WITH (HOLDLOCK)

            WHERE PaymentMethodId = @PaymentMethodId

              AND PaymentMethodCode = 'CREDIT_CARD'

              AND IsOnlinePayment = 1
        )
        BEGIN

            THROW 54216,
                  'Payment method does not support capture.',
                  1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @ProviderName IS NULL

           OR @ProviderPaymentId IS NULL
        BEGIN

            THROW 54217,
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

            THROW 54218,
                  'Provider transaction reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE AUTHORIZATION TRANSACTION
        --------------------------------------------------

        SELECT

            @AuthorizationAmount = Amount

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentTransactionId =
              @AuthorizationTransactionId

          AND PaymentId = @PaymentId

          AND TransactionType = 'AUTHORIZATION'

          AND TransactionStatus = 'SUCCESS'

          AND CurrencyCode = @CurrencyCode

          AND ProviderName = @ProviderName;


        IF @AuthorizationAmount IS NULL
        BEGIN

            THROW 54219,
                  'Valid authorization transaction was not found.',
                  1;

        END;


        IF @AuthorizationAmount <> @AuthorizedAmount
        BEGIN

            THROW 54220,
                  'Authorization amount reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE AUTHORIZATION HISTORY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionStatus = 'SUCCESS'

              AND TransactionType IN
              (
                  'VOID',
                  'SALE',
                  'REFUND'
              )
        )
        BEGIN

            THROW 54221,
                  'Payment contains incompatible financial transactions.',
                  1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionStatus IN
              (
                  'PENDING',
                  'PROCESSING'
              )
        )
        BEGIN

            THROW 54222,
                  'Payment contains an unfinished transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 15. FINANCIAL LEDGER RECONCILIATION
        --------------------------------------------------

        SELECT

            @LedgerAuthorizedAmount =
                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN TransactionType = 'AUTHORIZATION'
                             AND TransactionStatus = 'SUCCESS'

                                THEN Amount

                            ELSE 0

                        END
                    ),
                    0
                ),

            @LedgerCapturedAmount =
                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN TransactionType IN
                            (
                                'CAPTURE',
                                'SALE'
                            )

                            AND TransactionStatus = 'SUCCESS'

                                THEN Amount

                            ELSE 0

                        END
                    ),
                    0
                ),

            @LedgerRefundedAmount =
                ISNULL
                (
                    SUM
                    (
                        CASE

                            WHEN TransactionType = 'REFUND'
                             AND TransactionStatus = 'SUCCESS'

                                THEN Amount

                            ELSE 0

                        END
                    ),
                    0
                )

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId;


        IF @LedgerAuthorizedAmount <> @AuthorizedAmount

           OR @LedgerCapturedAmount <> @CapturedAmount

           OR @LedgerRefundedAmount <> @RefundedAmount
        BEGIN

            THROW 54223,
                  'Payment financial reconciliation failed.',
                  1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE AUTHORIZATION CAPTURE LIMIT
        --------------------------------------------------

        SELECT

            @AuthorizationCapturedAmount =
                ISNULL(SUM(Amount), 0)

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND ParentTransactionId =
              @AuthorizationTransactionId

          AND TransactionType = 'CAPTURE'

          AND TransactionStatus = 'SUCCESS';


        IF @AuthorizationCapturedAmount <> @CapturedAmount
        BEGIN

            THROW 54224,
                  'Authorization capture reconciliation failed.',
                  1;

        END;


        IF CAST(@CaptureAmount AS DECIMAL(28,2)) >

           CAST(@AuthorizationAmount AS DECIMAL(28,2))

   - @AuthorizationCapturedAmount
        BEGIN

            THROW 54225,
                  'Capture amount exceeds remaining authorization.',
                  1;

        END;


        --------------------------------------------------
        -- 17. VALIDATE PAYMENT CAPTURE LIMIT
        --------------------------------------------------

        IF @CaptureAmount >
           @PaymentAmount - @CapturedAmount
        BEGIN

            THROW 54226,
                  'Capture amount exceeds remaining payment amount.',
                  1;

        END;


        SET @NewCapturedAmount =
            @CapturedAmount + @CaptureAmount;


        --------------------------------------------------
        -- 18. VALIDATE ORDER PAYMENT LIMITS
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

            THROW 54227,
                  'Order contains inconsistent payment currencies.',
                  1;

        END;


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


        IF CAST(@CaptureAmount AS DECIMAL(28,2)) >

           CAST(@OrderTotalAmount AS DECIMAL(28,2))

           - @TotalOrderCapturedAmount
        BEGIN

            THROW 54228,
                  'Capture amount exceeds remaining order amount.',
                  1;

        END;


        IF @TotalCommittedAmount > @OrderTotalAmount
        BEGIN

            THROW 54229,
                  'Order payment commitments exceed order total.',
                  1;

        END;

        --------------------------------------------------
        -- 18.1. VALIDATE ORDER TOTAL
        --------------------------------------------------

        IF @OrderTotalAmount <= 0
        BEGIN

            THROW 54231,
                'Order total amount must be greater than zero.',
                1;

        END;

        --------------------------------------------------
        -- 18.2. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId
        )
        BEGIN

            THROW 54232,
                'Payment cannot be captured for an empty order.',
                1;

        END;

        --------------------------------------------------
        -- 18.3. CAMPAIGN CONFIRMATION PROTECTION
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

            THROW 54233,
                'Order discounts must be confirmed before payment capture.',
                1;

        END;

        --------------------------------------------------
        -- 18.4. COUPON CONFIRMATION PROTECTION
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

            THROW 54234,
                'Coupon usages must be confirmed before payment capture.',
                1;

        END;

        --------------------------------------------------
        -- 18.5. PENDING ORDER DISCOUNT PROTECTION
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

            THROW 54235,
                'Pending order contains invalid confirmed discount records.',
                1;

        END;

        --------------------------------------------------
        -- 18.6. CALCULATE ITEM FINANCIALS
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
        -- 18.7. CALCULATE CONFIRMED DISCOUNT TOTALS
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
        -- 18.8. VALIDATE CAMPAIGN FINANCIAL TOTALS
        --------------------------------------------------

        IF @ItemCampaignDiscount <> @ActiveProductDiscount

           OR @CampaignDiscountAmount <> @ActiveProductDiscount

           OR @ShippingDiscountAmount <> @ActiveShippingDiscount
        BEGIN

            THROW 54236,
                'Campaign financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.9. VALIDATE DISCOUNT ALLOCATIONS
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

            THROW 54237,
                'Confirmed discount allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.10. VALIDATE INDIVIDUAL ITEM ALLOCATIONS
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

            THROW 54238,
                'Order item campaign allocations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.11. VALIDATE CONFIRMED COUPON USAGES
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

                  OR CU.CustomerId <> @CustomerId

                  OR CU.OrderId <> @OrderId

                  OR CU.CouponId <> OD.CouponId

                  OR CU.DiscountId <> OD.DiscountId

                  OR CU.UsageStatus <> 'USED'
              )
        )
        BEGIN

            THROW 54239,
                'Confirmed coupon usage records are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.12. VALIDATE UNEXPECTED COUPON USAGES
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

            THROW 54240,
                'Order contains unexpected coupon usages.',
                1;

        END;

        --------------------------------------------------
        -- 18.13. VALIDATE ITEM TAX CALCULATIONS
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

            THROW 54241,
                'Order item tax calculations are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.14. VALIDATE SHIPPING FINANCIALS
        --------------------------------------------------

        IF @ShippingDiscountAmount > @BaseShippingAmount

           OR @ShippingAmount <>
              @BaseShippingAmount - @ShippingDiscountAmount
        BEGIN

            THROW 54242,
                'Order shipping financials are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.15. VALIDATE ORDER HEADER FINANCIALS
        --------------------------------------------------

        IF @OrderSubtotal <> @ItemSubtotal

           OR @OrderDiscountAmount <>
              @ItemBaseDiscount + @ItemCampaignDiscount

           OR @OrderTaxAmount <> @ItemTaxAmount
        BEGIN

            THROW 54243,
                'Order header financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 18.16. VALIDATE FINAL ORDER TOTAL
        --------------------------------------------------

        IF CAST(@OrderTotalAmount AS DECIMAL(28,2))

           <> @ItemTotalAmount
              + CAST(@ShippingAmount AS DECIMAL(28,2))
        BEGIN

            THROW 54244,
                'Order total does not match campaign-adjusted item totals.',
                1;

        END;


        --------------------------------------------------
        -- 19. DETERMINE NEW PAYMENT STATUS
        --------------------------------------------------

        SET @NewPaymentStatus =

            CASE

                WHEN @NewCapturedAmount = @PaymentAmount

                    THEN 'CAPTURED'

                ELSE 'PARTIALLY_CAPTURED'

            END;


        --------------------------------------------------
        -- 20. GENERATE TRANSACTION NUMBER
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
        -- 21. INSERT CAPTURE TRANSACTION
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
            @AuthorizationTransactionId,
            'CAPTURE',
            'SUCCESS',
            @CurrencyCode,
            @CaptureAmount,
            @ProviderName,
            @ProviderTransactionId,
            @IdempotencyKey,
            @ResponseCode,
            @ResponseMessage,
            @PaymentStatus,
            @NewPaymentStatus,
            @CapturedByUserId,
            @Notes,
            @Now,
            @Now
        );


        SET @PaymentTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 22. UPDATE PAYMENT FINANCIAL STATE
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus = @NewPaymentStatus,

            CapturedAmount = @NewCapturedAmount,

            CapturedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        --------------------------------------------------
        -- 23. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 24. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @PaymentTransactionId
                AS PaymentTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            @PaymentId
                AS PaymentId,

            @AuthorizationTransactionId
                AS ParentTransactionId,

            'CAPTURE'
                AS TransactionType,

            'SUCCESS'
                AS TransactionStatus,

            @CaptureAmount
                AS CaptureAmount,

            @CurrencyCode
                AS CurrencyCode,

            @NewPaymentStatus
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

PRINT 'usp_CapturePayment updated successfully.';
GO