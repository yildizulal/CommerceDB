USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_ReleaseOrderDiscounts
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ReleaseOrderDiscounts

    @OrderId BIGINT,
    @ReleasedByUserId INT,
    @ReleaseReason NVARCHAR(MAX),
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
    DECLARE @CancelledAt DATETIME2(0);

    DECLARE @PreviousTotalAmount DECIMAL(19,2);

    DECLARE @PreviousCampaignDiscountAmount
        DECIMAL(19,2);

    DECLARE @PreviousShippingDiscountAmount
        DECIMAL(19,2);

    DECLARE @ActiveDiscountCount BIGINT = 0;
    DECLARE @AppliedDiscountCount BIGINT = 0;
    DECLARE @ConfirmedDiscountCount BIGINT = 0;

    DECLARE @ActiveCouponUsageCount BIGINT = 0;

    DECLARE @ReleasedDiscountCount BIGINT = 0;
    DECLARE @ReleasedCouponUsageCount BIGINT = 0;

    DECLARE @ReleasedProductDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @ReleasedShippingDiscountAmount
        DECIMAL(19,2) = 0;

    DECLARE @RequiresRefundReview BIT = 0;

    DECLARE @OperationResult VARCHAR(50);

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0

           OR @ReleasedByUserId IS NULL
           OR @ReleasedByUserId <= 0
        BEGIN
            THROW 56801,
                'Invalid discount release parameters.',
                1;
        END;

        SET @ReleaseReason = TRIM(@ReleaseReason);

        IF @ReleaseReason IS NULL
           OR LEN(@ReleaseReason) = 0
           OR DATALENGTH(@ReleaseReason) > 1000
        BEGIN
            THROW 56802,
                'A valid release reason is required.',
                1;
        END;

        IF @ReturnResults IS NULL
        BEGIN

            THROW 56821,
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
            THROW 56803,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOCK AND LOAD ORDER
        --------------------------------------------------

        SELECT

            @CustomerId = CustomerId,

            @OrderStatus = OrderStatus,

            @CancelledAt = CancelledAt,

            @PreviousTotalAmount = TotalAmount,

            @PreviousCampaignDiscountAmount =
                CampaignDiscountAmount,

            @PreviousShippingDiscountAmount =
                ShippingDiscountAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @CustomerId IS NULL
        BEGIN
            THROW 56804,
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
            THROW 56805,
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

            WHERE UserId = @ReleasedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56806,
                'Releasing user does not exist or is inactive.',
                1;
        END;

        IF @ReleasedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @ReleasedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56807,
                'User is not authorized to release discounts.',
                1;
        END;

        --------------------------------------------------
        -- 06. VALIDATE ORDER CANCELLATION
        --------------------------------------------------

        IF @OrderStatus <> 'CANCELLED'
           OR @CancelledAt IS NULL
        BEGIN
            THROW 56808,
                'Order must be cancelled before releasing discounts.',
                1;
        END;

        --------------------------------------------------
        -- 07. CHECK PAYMENT AND REFUND REQUIREMENTS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND
              (
                  CapturedAmount > RefundedAmount

                  OR PaymentStatus IN
                  (
                      'PENDING',
                      'AUTHORIZED',
                      'PARTIALLY_CAPTURED'
                  )
              )
        )
        BEGIN

            SET @RequiresRefundReview = 1;

        END;

        --------------------------------------------------
        -- 08. LOCK RELATED CAMPAIGNS
        --------------------------------------------------

        SELECT
            D.DiscountId

        INTO #LockedCampaigns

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
        -- 09. LOCK RELATED COUPONS
        --------------------------------------------------

        SELECT
            C.CouponId,
            C.DiscountId

        INTO #LockedCoupons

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
        -- 10. LOAD ACTIVE ORDER DISCOUNTS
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

        --------------------------------------------------
        -- 11. CALCULATE RELEASE TOTALS
        --------------------------------------------------

        SELECT

            @ActiveDiscountCount = COUNT_BIG(*),

            @ReleasedProductDiscountAmount =
                ISNULL(SUM(ProductDiscountAmount), 0),

            @ReleasedShippingDiscountAmount =
                ISNULL(SUM(ShippingDiscountAmount), 0)

        FROM #ActiveOrderDiscounts;

        SELECT

            @AppliedDiscountCount = COUNT_BIG(*)

        FROM #ActiveOrderDiscounts

        WHERE DiscountStatus = 'APPLIED';

        SELECT

            @ConfirmedDiscountCount = COUNT_BIG(*)

        FROM #ActiveOrderDiscounts

        WHERE DiscountStatus = 'CONFIRMED';

        --------------------------------------------------
        -- 12. VALIDATE DISCOUNT STATE CONSISTENCY
        --------------------------------------------------

        IF @AppliedDiscountCount > 0
           AND @ConfirmedDiscountCount > 0
        BEGIN
            THROW 56809,
                'Order contains mixed applied and confirmed discounts.',
                1;
        END;

        --------------------------------------------------
        -- 13. VALIDATE CAMPAIGN RELATIONSHIPS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveOrderDiscounts AS OD

            LEFT JOIN #LockedCampaigns AS D

                ON OD.DiscountId = D.DiscountId

            WHERE D.DiscountId IS NULL
        )
        BEGIN
            THROW 56810,
                'Order contains an invalid campaign relationship.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE COUPON RELATIONSHIPS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveOrderDiscounts AS OD

            LEFT JOIN #LockedCoupons AS C

                ON OD.CouponId = C.CouponId

                AND OD.DiscountId = C.DiscountId

            WHERE OD.ApplicationType = 'COUPON'

              AND C.CouponId IS NULL
        )
        BEGIN
            THROW 56811,
                'Order contains an invalid coupon relationship.',
                1;
        END;

        --------------------------------------------------
        -- 15. LOAD RELATED COUPON USAGES
        --------------------------------------------------

        SELECT
            CU.*

        INTO #ActiveCouponUsages

        FROM dbo.CouponUsages AS CU
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CU.OrderId = @OrderId

          AND CU.UsageStatus IN
          (
              'RESERVED',
              'USED'
          );

        SELECT

            @ActiveCouponUsageCount = COUNT_BIG(*)

        FROM #ActiveCouponUsages;

        --------------------------------------------------
        -- 16. VALIDATE COUPON USAGE CONSISTENCY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveOrderDiscounts AS OD

            LEFT JOIN #ActiveCouponUsages AS CU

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
            THROW 56812,
                'Coupon usage relationship is inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 17. VALIDATE UNEXPECTED COUPON USAGES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM #ActiveCouponUsages AS CU

            LEFT JOIN #ActiveOrderDiscounts AS OD

                ON CU.OrderDiscountId =
                   OD.OrderDiscountId

            WHERE OD.OrderDiscountId IS NULL

               OR OD.ApplicationType <> 'COUPON'
        )
        BEGIN
            THROW 56813,
                'Order contains unexpected active coupon usages.',
                1;
        END;

        --------------------------------------------------
        -- 18. VALIDATE HISTORICAL ITEM ALLOCATIONS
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
            THROW 56814,
                'Historical discount allocations are inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE ORDER FINANCIAL SNAPSHOT
        --------------------------------------------------

        IF @ActiveDiscountCount > 0

           AND
           (
               @PreviousCampaignDiscountAmount
                   <> @ReleasedProductDiscountAmount

               OR @PreviousShippingDiscountAmount
                   <> @ReleasedShippingDiscountAmount
           )
        BEGIN
            THROW 56815,
                'Order discount financial snapshot is inconsistent.',
                1;
        END;

        --------------------------------------------------
        -- 20. VALIDATE RELEASE TIMESTAMPS
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        IF @Now < @CancelledAt

           OR EXISTS
           (
               SELECT 1

               FROM #ActiveOrderDiscounts

               WHERE AppliedAt > @Now

                  OR ConfirmedAt > @Now

                  OR UpdatedAt > @Now
           )

           OR EXISTS
           (
               SELECT 1

               FROM #ActiveCouponUsages

               WHERE ReservedAt > @Now

                  OR UsedAt > @Now

                  OR CreatedAt > @Now

                  OR UpdatedAt > @Now
           )
        BEGIN
            THROW 56816,
                'Invalid discount release timestamp.',
                1;
        END;

        --------------------------------------------------
        -- 21. DETERMINE OPERATION TYPE
        --------------------------------------------------

        IF @ActiveDiscountCount = 0
        BEGIN

            IF EXISTS
            (
                SELECT 1

                FROM dbo.OrderDiscounts

                WHERE OrderId = @OrderId

                  AND DiscountStatus = 'RELEASED'

                  AND ReleaseSource = 'ORDER_CANCELLATION'
            )
            BEGIN

                SET @OperationResult =
                    'DISCOUNTS_ALREADY_RELEASED';

            END;

            ELSE
            BEGIN

                SET @OperationResult =
                    'NO_DISCOUNTS_TO_RELEASE';

            END;

        END;

        ELSE
        BEGIN

            --------------------------------------------------
            -- 22. RELEASE ALL ACTIVE ORDER DISCOUNTS
            --------------------------------------------------

            UPDATE OD
                SET
                    DiscountStatus = 'RELEASED',

                    ReleaseSource = 'ORDER_CANCELLATION',

                    ReleasedByUserId = @ReleasedByUserId,

                    ReleasedAt = @Now,

                    ReleaseReason = @ReleaseReason,

                    UpdatedAt = @Now

                FROM dbo.OrderDiscounts AS OD

                INNER JOIN #ActiveOrderDiscounts AS A
                    ON OD.OrderDiscountId = A.OrderDiscountId

                WHERE OD.OrderId = @OrderId

                  AND OD.DiscountStatus IN
                  (
                      'APPLIED',
                      'CONFIRMED'
                  );

            SET @ReleasedDiscountCount =
                ROWCOUNT_BIG();

            IF @ReleasedDiscountCount
               <> @ActiveDiscountCount
            BEGIN
                THROW 56817,
                    'Released discount count is inconsistent.',
                    1;
            END;

            --------------------------------------------------
            -- 23. RELEASE ALL ACTIVE COUPON USAGES
            --------------------------------------------------

            UPDATE CU

            SET

                UsageStatus = 'RELEASED',

                ReleasedAt = @Now,

                ReleaseReason = @ReleaseReason,

                UpdatedAt = @Now

            FROM dbo.CouponUsages AS CU

            INNER JOIN #ActiveCouponUsages AS A

                ON CU.CouponUsageId =
                   A.CouponUsageId

            WHERE CU.OrderId = @OrderId

              AND CU.UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              );

            SET @ReleasedCouponUsageCount =
                ROWCOUNT_BIG();

            IF @ReleasedCouponUsageCount
               <> @ActiveCouponUsageCount
            BEGIN
                THROW 56818,
                    'Released coupon usage count is inconsistent.',
                    1;
            END;

            SET @OperationResult =
                'DISCOUNTS_RELEASED';

        END;

        --------------------------------------------------
        -- 24. VALIDATE FINAL DISCOUNT STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts

            WHERE OrderId = @OrderId

              AND DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )
        )

        OR EXISTS
        (
            SELECT 1

            FROM dbo.CouponUsages

            WHERE OrderId = @OrderId

              AND UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              )
        )
        BEGIN
            THROW 56819,
                'Cancelled order contains active discount reservations.',
                1;
        END;

        --------------------------------------------------
        -- 25. VALIDATE FINANCIAL IMMUTABILITY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Orders

            WHERE OrderId = @OrderId

              AND
              (
                  TotalAmount <> @PreviousTotalAmount

                  OR CampaignDiscountAmount
                     <> @PreviousCampaignDiscountAmount

                  OR ShippingDiscountAmount
                     <> @PreviousShippingDiscountAmount
              )
        )
        BEGIN
            THROW 56820,
                'Cancelled order financial snapshot cannot be changed.',
                1;
        END;

        IF @ReturnResults = 1
        BEGIN

        --------------------------------------------------
        -- 26. CAPTURE RELEASE SUMMARY
        --------------------------------------------------

        SELECT

            O.OrderId,
            O.OrderNumber,
            O.CustomerId,

            O.OrderStatus,
            O.CurrencyCode,

            @AppliedDiscountCount
                AS PreviouslyAppliedDiscountCount,

            @ConfirmedDiscountCount
                AS PreviouslyConfirmedDiscountCount,

            @ReleasedDiscountCount
                AS ReleasedDiscountCount,

            @ReleasedCouponUsageCount
                AS ReleasedCouponUsageCount,

            @ReleasedProductDiscountAmount
                AS ReleasedProductDiscountAmount,

            @ReleasedShippingDiscountAmount
                AS ReleasedShippingDiscountAmount,

            CAST
            (
                @ReleasedProductDiscountAmount

                + @ReleasedShippingDiscountAmount

                AS DECIMAL(19,2)

            ) AS TotalReleasedDiscountAmount,

            O.Subtotal,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.DiscountAmount,

            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings,

            O.TotalAmount
                AS PreservedOrderTotalAmount,

            CAST(1 AS BIT)
                AS FinancialSnapshotPreserved,

            @RequiresRefundReview
                AS RequiresRefundReview,

            O.CancelledAt,

            @ReleasedByUserId
                AS ReleasedByUserId,

            @ReleaseReason
                AS ReleaseReason,

            @Now AS OperationAt,

            @OperationResult
                AS OperationResult

        INTO #ReleaseResult

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

        --------------------------------------------------
        -- 27. CAPTURE RELEASED DISCOUNT DETAILS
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

            OD.EligibleAmount,

            OD.ProductDiscountAmount,
            OD.ShippingDiscountAmount,
            OD.TotalDiscountAmount,

            A.DiscountStatus
                AS PreviousDiscountStatus,

            OD.DiscountStatus,

            OD.ApplicationOrder,

            CU.CouponUsageId,

            ACU.UsageStatus
                AS PreviousCouponUsageStatus,

            CU.UsageStatus,

            OD.AppliedAt,
            OD.ConfirmedAt,

            OD.ReleasedByUserId,
            OD.ReleasedAt,
            OD.ReleaseReason,

            CU.ReservedAt,
            CU.UsedAt,

            CU.ReleasedAt
                AS CouponReleasedAt,

            OD.ReleaseSource

            INTO #ReleaseDetails

        FROM dbo.OrderDiscounts AS OD

        INNER JOIN #ActiveOrderDiscounts AS A

            ON OD.OrderDiscountId =
               A.OrderDiscountId

        LEFT JOIN dbo.CouponUsages AS CU

            ON OD.OrderDiscountId =
               CU.OrderDiscountId

        LEFT JOIN #ActiveCouponUsages AS ACU

            ON CU.CouponUsageId =
               ACU.CouponUsageId;

        END;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 28. RETURN RELEASE RESULTS
        --------------------------------------------------

        IF @ReturnResults = 1
        BEGIN

            SELECT *
            FROM #ReleaseResult;

            SELECT *
            FROM #ReleaseDetails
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

PRINT 'usp_ReleaseOrderDiscounts created successfully.';
GO