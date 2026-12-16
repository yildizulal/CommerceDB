USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_RemoveOrderDiscount
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RemoveOrderDiscount

    @OrderDiscountId BIGINT,
    @RemovedByUserId INT,
    @ReleaseReason NVARCHAR(MAX)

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

    DECLARE @OrderId BIGINT;

    DECLARE @CustomerId INT;
    DECLARE @CustomerUserId INT;

    DECLARE @OrderStatus VARCHAR(20);
    DECLARE @CurrencyCode CHAR(3);

    DECLARE @DiscountId INT;
    DECLARE @CouponId INT;

    DECLARE @ApplicationType VARCHAR(20);
    DECLARE @DiscountStatus VARCHAR(20);

    DECLARE @ApplicationOrder INT;

    DECLARE @AppliedAt DATETIME2(0);

    DECLARE @CouponUsageId BIGINT;
    DECLARE @CouponUsageStatus VARCHAR(20);

    DECLARE @PreviousTotalAmount DECIMAL(19,2);

    DECLARE @BaseShippingAmount DECIMAL(19,2);
    DECLARE @CurrentShippingAmount DECIMAL(19,2);

    DECLARE @RemovedProductDiscountAmount
        DECIMAL(19,2);

    DECLARE @RemovedShippingDiscountAmount
        DECIMAL(19,2);

    DECLARE @RemovedTotalDiscountAmount
        DECIMAL(19,2);

    DECLARE @NewSubtotal DECIMAL(19,2);

    DECLARE @NewBaseDiscountAmount
        DECIMAL(19,2);

    DECLARE @NewCampaignDiscountAmount
        DECIMAL(19,2);

    DECLARE @NewTaxAmount
        DECIMAL(19,2);

    DECLARE @NewShippingDiscountAmount
        DECIMAL(19,2);

    DECLARE @RemainingDiscountCount BIGINT;

    DECLARE @ReleasedCouponUsageCount INT = 0;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderDiscountId IS NULL
           OR @OrderDiscountId <= 0

           OR @RemovedByUserId IS NULL
           OR @RemovedByUserId <= 0

        BEGIN
            THROW 56601,
                'Invalid discount removal parameters.',
                1;
        END;

        SET @ReleaseReason = TRIM(@ReleaseReason);

        IF @ReleaseReason IS NULL

           OR LEN(@ReleaseReason) = 0

           OR DATALENGTH(@ReleaseReason) > 1000

        BEGIN
            THROW 56602,
                'A valid release reason is required.',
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
            THROW 56603,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 03. IDENTIFY ORDER
        --------------------------------------------------

        SELECT
            @OrderId = OrderId

        FROM dbo.OrderDiscounts

        WHERE OrderDiscountId = @OrderDiscountId;

        IF @OrderId IS NULL
        BEGIN
            THROW 56604,
                'Order discount does not exist.',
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
            THROW 56605,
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
            THROW 56606,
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

            WHERE UserId = @RemovedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56607,
                'Removing user does not exist or is inactive.',
                1;
        END;

        IF @RemovedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @RemovedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56608,
                'User is not authorized to remove order discounts.',
                1;
        END;

        --------------------------------------------------
        -- 07. VALIDATE ORDER STATUS AND CURRENCY
        --------------------------------------------------

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 56609,
                'Discounts can only be removed from pending orders.',
                1;
        END;

        IF @CurrencyCode <> 'TRY'
        BEGIN
            THROW 56610,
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
            THROW 56611,
                'Order financials cannot be changed after payment initiation.',
                1;
        END;

        --------------------------------------------------
        -- 09. IDENTIFY CAMPAIGN AND COUPON
        --------------------------------------------------

        SELECT
            @DiscountId = DiscountId,
            @CouponId = CouponId

        FROM dbo.OrderDiscounts

        WHERE OrderDiscountId = @OrderDiscountId

          AND OrderId = @OrderId;

        --------------------------------------------------
        -- 10. LOCK CAMPAIGN
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Discounts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE DiscountId = @DiscountId
        )
        BEGIN
            THROW 56612,
                'Parent discount campaign does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 11. LOCK COUPON IF REQUIRED
        --------------------------------------------------

        IF @CouponId IS NOT NULL
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.Coupons
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE CouponId = @CouponId

                  AND DiscountId = @DiscountId
            )
            BEGIN
                THROW 56613,
                    'Parent coupon does not exist.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 12. LOCK AND LOAD ORDER DISCOUNT
        --------------------------------------------------

        SELECT
            @DiscountStatus = DiscountStatus,

            @ApplicationType = ApplicationType,

            @ApplicationOrder = ApplicationOrder,

            @AppliedAt = AppliedAt,

            @RemovedProductDiscountAmount =
                ProductDiscountAmount,

            @RemovedShippingDiscountAmount =
                ShippingDiscountAmount,

            @RemovedTotalDiscountAmount =
                TotalDiscountAmount

        FROM dbo.OrderDiscounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderDiscountId = @OrderDiscountId

          AND OrderId = @OrderId

          AND DiscountId = @DiscountId;

        IF @DiscountStatus IS NULL
        BEGIN
            THROW 56614,
                'Order discount configuration has changed.',
                1;
        END;

        --------------------------------------------------
        -- 13. VALIDATE DISCOUNT STATUS
        --------------------------------------------------

        IF @DiscountStatus <> 'APPLIED'
        BEGIN
            THROW 56615,
                'Only applied discounts can be removed.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE SEQUENTIAL REMOVAL
        --------------------------------------------------

        -- Discounts are calculated sequentially.
        -- Remove the latest active discount first.

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND ApplicationOrder > @ApplicationOrder

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )
        BEGIN
            THROW 56616,
                'Later discounts must be removed before this discount.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE ORDER DISCOUNT STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus = 'CONFIRMED'
        )
        BEGIN
            THROW 56617,
                'Pending order contains confirmed discounts.',
                1;
        END;

        --------------------------------------------------
        -- 16. VALIDATE COUPON USAGE RELATIONSHIP
        --------------------------------------------------

        IF @ApplicationType = 'COUPON'
        BEGIN

            SELECT
                @CouponUsageId = CouponUsageId,

                @CouponUsageStatus = UsageStatus

            FROM dbo.CouponUsages
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderDiscountId = @OrderDiscountId

              AND CouponId = @CouponId

              AND DiscountId = @DiscountId

              AND OrderId = @OrderId

              AND CustomerId = @CustomerId;

            IF @CouponUsageId IS NULL
            BEGIN
                THROW 56618,
                    'Coupon usage relationship is inconsistent.',
                    1;
            END;

            IF @CouponUsageStatus <> 'RESERVED'
            BEGIN
                THROW 56619,
                    'Coupon usage must be reserved before removal.',
                    1;
            END;

        END;

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages

            WHERE OrderDiscountId = @OrderDiscountId
        )
        BEGIN
            THROW 56620,
                'Automatic discount contains an unexpected coupon usage.',
                1;
        END;

        --------------------------------------------------
        -- 17. VALIDATE DISCOUNT ITEM SNAPSHOTS
        --------------------------------------------------

        IF
        (
            SELECT
                ISNULL(SUM(AllocatedDiscountAmount), 0)

            FROM dbo.OrderDiscountItems

            WHERE OrderDiscountId = @OrderDiscountId

              AND OrderId = @OrderId
        )
        <> @RemovedProductDiscountAmount

        BEGIN
            THROW 56621,
                'Discount item allocations do not match discount total.',
                1;
        END;

        --------------------------------------------------
        -- 18. VALIDATE EXISTING ITEM FINANCIALS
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
            THROW 56622,
                'Existing order item financials are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE EXISTING SHIPPING FINANCIALS
        --------------------------------------------------

        IF
        (
            SELECT
                ISNULL(SUM(ShippingDiscountAmount), 0)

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
            THROW 56623,
                'Existing shipping financials are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 20. VALIDATE EXISTING ORDER HEADER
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

              AND O.CampaignDiscountAmount =
                  A.CampaignDiscountAmount

              AND O.BaseProductDiscountAmount =
                  A.BaseDiscountAmount

              AND O.TaxAmount = A.ItemTaxAmount

              AND O.ShippingDiscountAmount =
                  @BaseShippingAmount - @CurrentShippingAmount
        )
        BEGIN
            THROW 56624,
                'Existing order header financials are inconsistent.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        IF @Now < @AppliedAt
        BEGIN
            THROW 56625,
                'Release timestamp cannot precede application timestamp.',
                1;
        END;

        --------------------------------------------------
        -- 21. CAPTURE PREVIOUS ITEM FINANCIALS
        --------------------------------------------------

        SELECT
            OI.OrderItemId,
            OI.ProductId,
            OI.ProductName,
            OI.SKU,

            ODI.AllocatedDiscountAmount
                AS RemovedDiscountAmount,

            OI.CampaignDiscountAmount
                AS PreviousCampaignDiscountAmount,

            OI.TaxAmount
                AS PreviousTaxAmount,

            OI.LineTotalAfterCampaign
                AS PreviousLineTotal

        INTO #PreviousItemFinancials

        FROM dbo.OrderDiscountItems AS ODI

        INNER JOIN dbo.OrderItems AS OI

            ON ODI.OrderItemId = OI.OrderItemId

            AND ODI.OrderId = OI.OrderId

        WHERE ODI.OrderDiscountId = @OrderDiscountId

          AND ODI.OrderId = @OrderId;

        --------------------------------------------------
        -- 22. RELEASE ORDER DISCOUNT
        --------------------------------------------------

        UPDATE dbo.OrderDiscounts
        SET
            DiscountStatus = 'RELEASED',
            ReleaseSource = 'MANUAL_REMOVAL',
            ReleasedByUserId = @RemovedByUserId,
            ReleasedAt = @Now,
            ReleaseReason = @ReleaseReason,
            UpdatedAt = @Now
        WHERE OrderDiscountId = @OrderDiscountId
          AND DiscountStatus = 'APPLIED';

        IF @@ROWCOUNT <> 1
        BEGIN
            THROW 56626,
                'Order discount release failed.',
                1;
        END;

        --------------------------------------------------
        -- 23. RELEASE COUPON USAGE
        --------------------------------------------------

        IF @CouponUsageId IS NOT NULL
        BEGIN

            UPDATE dbo.CouponUsages

            SET

                UsageStatus = 'RELEASED',

                ReleasedAt = @Now,

                ReleaseReason = @ReleaseReason,

                UpdatedAt = @Now

            WHERE CouponUsageId = @CouponUsageId

              AND UsageStatus = 'RESERVED';

            SET @ReleasedCouponUsageCount = @@ROWCOUNT;

            IF @ReleasedCouponUsageCount <> 1
            BEGIN
                THROW 56627,
                    'Coupon usage release failed.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 24. CALCULATE REMAINING ITEM ALLOCATIONS
        --------------------------------------------------

        SELECT
            ODI.OrderItemId,

            CAST
            (
                SUM(ODI.AllocatedDiscountAmount)

                AS DECIMAL(19,2)

            ) AS RemainingCampaignDiscountAmount

        INTO #RemainingItemAllocations

        FROM dbo.OrderDiscountItems AS ODI

        INNER JOIN dbo.OrderDiscounts AS OD

            ON ODI.OrderDiscountId =
               OD.OrderDiscountId

        WHERE ODI.OrderId = @OrderId

          AND OD.DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          )

        GROUP BY
            ODI.OrderItemId;

        --------------------------------------------------
        -- 25. VALIDATE REMAINING ALLOCATIONS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            LEFT JOIN #RemainingItemAllocations AS RIA

                ON OI.OrderItemId = RIA.OrderItemId

            WHERE OI.OrderId = @OrderId

              AND ISNULL
                  (
                      RIA.RemainingCampaignDiscountAmount,
                      0
                  )
                  >
                  OI.LineSubtotal - OI.DiscountAmount
        )
        BEGIN
            THROW 56628,
                'Remaining discounts exceed order item amount.',
                1;
        END;

        --------------------------------------------------
        -- 26. RESTORE ORDER ITEM FINANCIALS
        --------------------------------------------------

        UPDATE OI

        SET

            CampaignDiscountAmount =

                ISNULL
                (
                    RIA.RemainingCampaignDiscountAmount,
                    0
                ),

            TaxAmount =

                ROUND
                (
                    (
                        OI.LineSubtotal

                        - OI.DiscountAmount

                        - ISNULL
                          (
                              RIA.RemainingCampaignDiscountAmount,
                              0
                          )
                    )

                    * CAST(0.20 AS DECIMAL(3,2)),

                    2
                ),

            UpdatedAt = @Now

        FROM dbo.OrderItems AS OI

        LEFT JOIN #RemainingItemAllocations AS RIA

            ON OI.OrderItemId = RIA.OrderItemId

        WHERE OI.OrderId = @OrderId

          AND OI.CampaignDiscountAmount
              <> ISNULL
                 (
                     RIA.RemainingCampaignDiscountAmount,
                     0
                 );

        --------------------------------------------------
        -- 27. RECALCULATE ORDER FINANCIALS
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

        --------------------------------------------------
        -- 28. RECALCULATE SHIPPING DISCOUNTS
        --------------------------------------------------

        SELECT

            @NewShippingDiscountAmount =
                ISNULL(SUM(ShippingDiscountAmount), 0),

            @RemainingDiscountCount =
                COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        --------------------------------------------------
        -- 29. VALIDATE FINANCIAL TOTALS
        --------------------------------------------------

        IF @NewBaseDiscountAmount
           + @NewCampaignDiscountAmount
           > @NewSubtotal

        BEGIN
            THROW 56629,
                'Total product discounts exceed order subtotal.',
                1;
        END;

        IF @NewShippingDiscountAmount
           > @BaseShippingAmount

        BEGIN
            THROW 56630,
                'Shipping discounts exceed base shipping amount.',
                1;
        END;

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
            THROW 56631,
                'Remaining campaign totals are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 30. UPDATE ORDER HEADER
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
        -- 31. VALIDATE FINAL ORDER TOTAL
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Orders

            WHERE OrderId = @OrderId

              AND TotalAmount < @PreviousTotalAmount
        )
        BEGIN
            THROW 56632,
                'Order total cannot decrease after discount removal.',
                1;
        END;

        --------------------------------------------------
        -- 32. CAPTURE REMOVAL RESULT
        --------------------------------------------------

        SELECT
            OD.OrderDiscountId,
            OD.OrderId,

            O.OrderNumber,
            O.CustomerId,

            OD.DiscountId,
            OD.DiscountCode,
            OD.DiscountName,

            OD.CouponId,
            OD.CouponCode,

            OD.DiscountType,
            OD.DiscountScope,
            OD.ApplicationType,

            OD.CurrencyCode,

            OD.ApplicationOrder,

            'APPLIED' AS PreviousDiscountStatus,

            OD.DiscountStatus,

            @RemovedProductDiscountAmount
                AS RemovedProductDiscountAmount,

            @RemovedShippingDiscountAmount
                AS RemovedShippingDiscountAmount,

            @RemovedTotalDiscountAmount
                AS RemovedTotalDiscountAmount,

            CU.CouponUsageId,

            CU.UsageStatus,

            CAST
            (
                @ReleasedCouponUsageCount AS BIT

            ) AS CouponUsageReleased,

            @PreviousTotalAmount
                AS PreviousOrderTotalAmount,

            O.Subtotal,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.DiscountAmount,

            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount
                AS RemainingShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings,

            O.TotalAmount
                AS NewOrderTotalAmount,

            CAST
            (
                O.TotalAmount - @PreviousTotalAmount

                AS DECIMAL(19,2)

            ) AS OrderTotalIncrease,

            @RemainingDiscountCount
                AS RemainingDiscountCount,

            OD.AppliedAt,

            OD.ReleasedByUserId,

            OD.ReleasedAt,

            OD.ReleaseReason,

            'DISCOUNT_REMOVED'
                AS OperationResult,

            OD.ReleaseSource

        INTO #RemovalResult

        FROM dbo.OrderDiscounts AS OD

        INNER JOIN dbo.Orders AS O

            ON OD.OrderId = O.OrderId

        LEFT JOIN dbo.CouponUsages AS CU

            ON OD.OrderDiscountId = CU.OrderDiscountId

        WHERE OD.OrderDiscountId = @OrderDiscountId;

        --------------------------------------------------
        -- 33. CAPTURE ITEM RESTORATION RESULT
        --------------------------------------------------

        SELECT
            @OrderId AS OrderId,

            @OrderDiscountId AS OrderDiscountId,

            PIF.OrderItemId,
            PIF.ProductId,
            PIF.ProductName,
            PIF.SKU,

            PIF.RemovedDiscountAmount,

            PIF.PreviousCampaignDiscountAmount,

            OI.CampaignDiscountAmount
                AS CurrentCampaignDiscountAmount,

            PIF.PreviousTaxAmount,

            OI.TaxAmount
                AS CurrentTaxAmount,

            PIF.PreviousLineTotal,

            OI.LineTotalAfterCampaign
                AS CurrentLineTotal,

            CAST
            (
                OI.LineTotalAfterCampaign

                - PIF.PreviousLineTotal

                AS DECIMAL(19,2)

            ) AS LineTotalIncrease

        INTO #ItemRestorationResult

        FROM #PreviousItemFinancials AS PIF

        INNER JOIN dbo.OrderItems AS OI

            ON PIF.OrderItemId = OI.OrderItemId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 34. RETURN REMOVAL RESULTS
        --------------------------------------------------

        SELECT *
        FROM #RemovalResult;

        SELECT *
        FROM #ItemRestorationResult

        ORDER BY OrderItemId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_RemoveOrderDiscount created successfully.';
GO