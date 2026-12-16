USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_CancelOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CancelOrder

    @OrderId BIGINT,

    @CancelledByUserId INT,

    @CancellationReason NVARCHAR(500)

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @Now DATETIME2(0);

        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @ChangeSource VARCHAR(20);
        DECLARE @LatestHistoryStatus VARCHAR(20);

        DECLARE @CustomerUserId INT;

        DECLARE @ReleasedItemCount INT = 0;

        DECLARE @TotalReleasedQuantity BIGINT = 0;

        DECLARE @LockResult INT;

        DECLARE @PreviousTotalAmount DECIMAL(19,2);
        DECLARE @PreviousCampaignDiscount DECIMAL(19,2);
        DECLARE @PreviousShippingDiscount DECIMAL(19,2);

        DECLARE @ReleasedDiscountCount BIGINT = 0;
        DECLARE @ReleasedCouponUsageCount BIGINT = 0;

        DECLARE @ReleasedProductDiscount DECIMAL(19,2) = 0;
        DECLARE @ReleasedShippingDiscount DECIMAL(19,2) = 0;

        DECLARE @RequiresRefundReview BIT = 0;
        DECLARE @RequiresPaymentCancellation BIT = 0;

        --------------------------------------------------
        -- 02. CANCELLATION REASON VALIDATION
        --------------------------------------------------

        SET @CancellationReason =
            NULLIF(TRIM(@CancellationReason), N'');

        IF @CancellationReason IS NULL
        BEGIN

            THROW 52901,
                'Cancellation reason is required.',
                1;

        END;

        --------------------------------------------------
        -- 02.1. DISCOUNT ENGINE LOCK
        --------------------------------------------------

        IF @OrderId IS NULL OR @OrderId <= 0

           OR @CancelledByUserId IS NULL
           OR @CancelledByUserId <= 0
        BEGIN
            THROW 52923,
                'Invalid order cancellation parameters.',
                1;
        END;

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN
            THROW 52924,
                'Unable to acquire discount engine lock.',
                1;
        END;

        --------------------------------------------------
        -- 03. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus,

            @CustomerUserId = C.UserId,

            @PreviousTotalAmount =
                O.TotalAmount,

            @PreviousCampaignDiscount =
                O.CampaignDiscountAmount,

            @PreviousShippingDiscount =
                O.ShippingDiscountAmount

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN dbo.Customers AS C
            WITH (HOLDLOCK)
            ON O.CustomerId = C.CustomerId

        WHERE O.OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 52902,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus NOT IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING'
        )
        BEGIN

            THROW 52903,
                'Order cannot be cancelled in its current status.',
                1;

        END;

        --------------------------------------------------
        -- 04. USER VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @CancelledByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52904,
                'Cancelling user does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 05. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CancelledByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @ChangeSource = 'ADMIN';

        END

        ELSE IF @CancelledByUserId = @CustomerUserId

            AND @OrderStatus IN
            (
                'PENDING',
                'CONFIRMED'
            )
        BEGIN

            SET @ChangeSource = 'CUSTOMER';

        END

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CancelledByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52905,
                'User is not authorized to cancel this order.',
                1;

        END;

        --------------------------------------------------
        -- 05.1. SHIPPING MANAGEMENT INTEGRATION
        --------------------------------------------------

        IF OBJECT_ID(N'dbo.Shipments', N'U') IS NOT NULL
        BEGIN

            --------------------------------------------------
            -- VALIDATE DISPATCHED SHIPMENTS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.Shipments
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE OrderId = @OrderId

                  AND
                  (
                      ShippedAt IS NOT NULL

                      OR ShipmentStatus IN
                      (
                          'SHIPPED',
                          'IN_TRANSIT',
                          'OUT_FOR_DELIVERY',
                          'DELIVERED',
                          'DELIVERY_FAILED',
                          'RETURNING',
                          'RETURNED'
                      )
                  )
            )
            BEGIN

                THROW 52920,
                    'Order contains dispatched shipments and cannot be cancelled.',
                    1;

            END;


            --------------------------------------------------
            -- VALIDATE ACTIVE SHIPMENTS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.Shipments
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE OrderId = @OrderId

                  AND ShipmentStatus <> 'CANCELLED'
            )
            BEGIN

                THROW 52921,
                    'Cancel all active shipments using usp_CancelShipment before cancelling the order.',
                    1;

            END;


            --------------------------------------------------
            -- VALIDATE SHIPMENT ITEM CONSISTENCY
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.ShipmentItems AS SI
                    WITH (UPDLOCK, HOLDLOCK)

                INNER JOIN dbo.Shipments AS S

                    ON S.ShipmentId =
                       SI.ShipmentId

                WHERE S.OrderId = @OrderId

                  AND
                  (
                      SI.ShippedQuantity > 0

                      OR SI.DeliveredQuantity > 0

                      OR SI.ReturnedQuantity > 0
                  )
            )
            BEGIN

                THROW 52922,
                    'Order contains previously processed shipment items.',
                    1;

            END;

        END;

        --------------------------------------------------
        -- 06. STATUS HISTORY VALIDATION
        --------------------------------------------------

        SELECT TOP (1)

            @LatestHistoryStatus = NewStatus

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;

        IF @LatestHistoryStatus IS NULL

           OR @LatestHistoryStatus <> @OrderStatus
        BEGIN

            THROW 52906,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 07. ORDER ITEM LOCKING AND VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND
              (
                  ShippedQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 52907,
                'Order contains shipped or returned products.',
                1;

        END;

        --------------------------------------------------
        -- 08. DUPLICATE INVENTORY ACTIVITY PROTECTION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

              AND MovementType IN
              (
                  'SALE',
                  'RETURN'
              )
        )
        BEGIN

            THROW 52908,
                'Order contains sale or return movements.',
                1;

        END;

        --------------------------------------------------
        -- 09. PREPARE RESERVATION RELEASE
        --------------------------------------------------

        DECLARE @RequiredRelease TABLE
        (
            ProductId INT NOT NULL,

            WarehouseId INT NOT NULL,

            ReleaseQuantity BIGINT NOT NULL,

            PRIMARY KEY (ProductId, WarehouseId)
        );

        INSERT INTO @RequiredRelease
        (
            ProductId,
            WarehouseId,
            ReleaseQuantity
        )
        SELECT

            ProductId,

            WarehouseId,

            SUM(CAST(ReservedQuantity AS BIGINT))

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND ReservedQuantity > 0

        GROUP BY

            ProductId,

            WarehouseId;

        --------------------------------------------------
        -- 10. PENDING ORDER VALIDATION
        --------------------------------------------------

        IF @OrderStatus = 'PENDING'
        BEGIN

            IF EXISTS
            (
                SELECT 1
                FROM @RequiredRelease
            )

            OR EXISTS
            (
                SELECT 1

                FROM dbo.InventoryMovements
                    WITH (HOLDLOCK)

                WHERE ReferenceType = 'ORDER'

                  AND ReferenceId = @OrderId
            )
            BEGIN

                THROW 52909,
                    'Pending order contains unexpected inventory activity.',
                    1;

            END;

        END;

        --------------------------------------------------
        -- 11. CONFIRMED AND PROCESSING VALIDATION
        --------------------------------------------------

        IF @OrderStatus IN
        (
            'CONFIRMED',
            'PROCESSING'
        )
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1
                FROM @RequiredRelease
            )
            BEGIN

                THROW 52910,
                    'Order reservation was not found.',
                    1;

            END;

            IF EXISTS
            (
                SELECT 1

                FROM dbo.OrderItems

                WHERE OrderId = @OrderId

                  AND ReservedQuantity <> Quantity
            )
            BEGIN

                THROW 52911,
                    'Order item reservations are inconsistent.',
                    1;

            END;

        END;

        --------------------------------------------------
        -- 12. INVENTORY VALIDATION AND LOCKING
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredRelease AS RR

            LEFT JOIN dbo.Inventory AS I
                WITH (UPDLOCK, HOLDLOCK)

                ON RR.ProductId = I.ProductId

               AND RR.WarehouseId = I.WarehouseId

            WHERE I.InventoryId IS NULL

               OR I.ReservedQuantity
                  < RR.ReleaseQuantity
        )
        BEGIN

            THROW 52912,
                'Insufficient reserved inventory for cancellation.',
                1;

        END;

        --------------------------------------------------
        -- 13. ORDER RESERVATION HISTORY VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RequiredRelease AS RR

            INNER JOIN dbo.Inventory AS I

                ON RR.ProductId = I.ProductId

               AND RR.WarehouseId = I.WarehouseId

            OUTER APPLY
            (
                SELECT

                    SUM
                    (
                        CAST(IM.NewReserved AS BIGINT)
                        - IM.PreviousReserved
                    ) AS NetReservedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS M

            WHERE COALESCE(M.NetReservedQuantity, 0)
                  <> RR.ReleaseQuantity
        )
        BEGIN

            THROW 52913,
                'Order reservation movement history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 14. PREPARE INVENTORY CHANGE TRACKING
        --------------------------------------------------

        DECLARE @InventoryChanges TABLE
        (
            InventoryId INT PRIMARY KEY,

            Quantity INT NOT NULL,

            PreviousStock INT NOT NULL,

            NewStock INT NOT NULL,

            PreviousReserved INT NOT NULL,

            NewReserved INT NOT NULL
        );

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 15. RELEASE RESERVED INVENTORY
        --------------------------------------------------

        UPDATE I

        SET

            I.ReservedQuantity =
                I.ReservedQuantity
                - CAST(RR.ReleaseQuantity AS INT),

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            deleted.ReservedQuantity
                - inserted.ReservedQuantity,

            deleted.StockQuantity,

            inserted.StockQuantity,

            deleted.ReservedQuantity,

            inserted.ReservedQuantity

        INTO @InventoryChanges
        (
            InventoryId,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved
        )

        FROM dbo.Inventory AS I

        INNER JOIN @RequiredRelease AS RR

            ON I.ProductId = RR.ProductId

           AND I.WarehouseId = RR.WarehouseId;

        --------------------------------------------------
        -- 16. INVENTORY UPDATE COUNT VALIDATION
        --------------------------------------------------

        IF
        (
            SELECT COUNT(*)
            FROM @InventoryChanges
        )
        <>
        (
            SELECT COUNT(*)
            FROM @RequiredRelease
        )
        BEGIN

            THROW 52914,
                'Unexpected inventory release count.',
                1;

        END;

        --------------------------------------------------
        -- 17. CREATE RELEASE MOVEMENTS
        --------------------------------------------------

        INSERT INTO dbo.InventoryMovements
        (
            InventoryId,
            MovementType,
            Quantity,
            PreviousStock,
            NewStock,
            PreviousReserved,
            NewReserved,
            ReferenceType,
            ReferenceId,
            Description,
            CreatedByUserId,
            CreatedAt
        )
        SELECT

            InventoryId,

            'RELEASE',

            Quantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            'ORDER',

            @OrderId,

            N'Inventory reservation released for cancelled order.',

            @CancelledByUserId,

            @Now

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 18. UPDATE ORDER ITEM RESERVATIONS
        --------------------------------------------------

        UPDATE dbo.OrderItems

        SET

            ReservedQuantity = 0,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId

          AND ReservedQuantity > 0;

        SET @ReleasedItemCount = @@ROWCOUNT;

        SELECT

            @TotalReleasedQuantity =
                COALESCE
                (
                    SUM(CAST(Quantity AS BIGINT)),
                    0
                )

        FROM @InventoryChanges;

        --------------------------------------------------
        -- 19. FINAL RESERVATION BALANCE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT InventoryId

            FROM dbo.InventoryMovements
                WITH (HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

            GROUP BY InventoryId

            HAVING SUM
            (
                CAST(NewReserved AS BIGINT)
                - PreviousReserved
            ) <> 0
        )
        BEGIN

            THROW 52915,
                'Order contains remaining inventory reservations.',
                1;

        END;

        --------------------------------------------------
        -- 20. UPDATE ORDER STATUS
        --------------------------------------------------

        UPDATE dbo.Orders

        SET

            OrderStatus = 'CANCELLED',

            CancelledAt = @Now,

            CancellationReason = @CancellationReason,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 20.1. PAYMENT CANCELLATION REVIEW
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND PaymentStatus IN
              (
                  'PENDING',
                  'AUTHORIZED',
                  'PARTIALLY_CAPTURED'
              )
        )
        BEGIN

            SET @RequiresPaymentCancellation = 1;

        END;

        --------------------------------------------------
        -- 20.2. REFUND REQUIREMENT REVIEW
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OrderId = @OrderId

              AND CapturedAmount > RefundedAmount
        )
        BEGIN

            SET @RequiresRefundReview = 1;

        END;

        --------------------------------------------------
        -- 20.3. CAPTURE ACTIVE DISCOUNT TOTALS
        --------------------------------------------------

        SELECT

            @ReleasedDiscountCount =
                COUNT_BIG(*),

            @ReleasedProductDiscount =
                COALESCE(SUM(ProductDiscountAmount), 0),

            @ReleasedShippingDiscount =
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
        -- 20.4. CAPTURE ACTIVE COUPON USAGES
        --------------------------------------------------

        SELECT

            @ReleasedCouponUsageCount =
                COUNT_BIG(*)

        FROM dbo.CouponUsages
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

          AND UsageStatus IN
          (
              'RESERVED',
              'USED'
          );

        --------------------------------------------------
        -- 20.5. RELEASE ORDER DISCOUNTS
        --------------------------------------------------

        EXEC dbo.usp_ReleaseOrderDiscounts

            @OrderId = @OrderId,

            @ReleasedByUserId = @CancelledByUserId,

            @ReleaseReason = @CancellationReason,

            @ReturnResults = 0;

        --------------------------------------------------
        -- 20.6. VALIDATE FINAL DISCOUNT STATES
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
        BEGIN

            THROW 52925,
                'Cancelled order contains active discounts.',
                1;

        END;

        --------------------------------------------------
        -- 20.7. VALIDATE FINAL COUPON STATES
        --------------------------------------------------

        IF EXISTS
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

            THROW 52926,
                'Cancelled order contains active coupon usages.',
                1;

        END;

        --------------------------------------------------
        -- 20.8. VALIDATE FINANCIAL IMMUTABILITY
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
                     <> @PreviousCampaignDiscount

                  OR ShippingDiscountAmount
                     <> @PreviousShippingDiscount
              )
        )
        BEGIN

            THROW 52927,
                'Cancelled order financial snapshot was modified.',
                1;

        END;

        --------------------------------------------------
        -- 21. CREATE STATUS HISTORY
        --------------------------------------------------

        INSERT INTO dbo.OrderStatusHistory
        (
            OrderId,
            PreviousStatus,
            NewStatus,
            ChangedByUserId,
            ChangeSource,
            Reason,
            Notes,
            CreatedAt
        )
        VALUES
        (
            @OrderId,

            @OrderStatus,

            'CANCELLED',

            @CancelledByUserId,

            @ChangeSource,

            @CancellationReason,

            N'Order cancelled. Applicable inventory reservations, discounts and coupon usages released.',

            @Now
        );

        --------------------------------------------------
        -- 22. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 23. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            @OrderStatus AS PreviousStatus,

            O.OrderStatus,

            O.CancelledAt,

            O.CancellationReason,

            O.TotalAmount,

            O.CurrencyCode,

            @ReleasedItemCount AS ReleasedItemCount,

            @TotalReleasedQuantity
                AS TotalReleasedQuantity,

            @CancelledByUserId AS CancelledByUserId,

            'SUCCESS' AS ExecutionStatus,

            @ReleasedDiscountCount
                AS ReleasedDiscountCount,

            @ReleasedCouponUsageCount
                AS ReleasedCouponUsageCount,

            @ReleasedProductDiscount
                AS ReleasedProductDiscountAmount,

            @ReleasedShippingDiscount
                AS ReleasedShippingDiscountAmount,

            CAST
            (
                @ReleasedProductDiscount
                + @ReleasedShippingDiscount

                AS DECIMAL(19,2)

            ) AS TotalReleasedDiscountAmount,

            O.BaseProductDiscountAmount,

            O.CampaignDiscountAmount,

            O.DiscountAmount,

            O.TaxAmount,

            O.BaseShippingAmount,

            O.ShippingDiscountAmount,

            O.ShippingAmount,

            O.TotalCampaignSavings,

            CAST(1 AS BIT)
                AS FinancialSnapshotPreserved,

            @RequiresPaymentCancellation
                AS RequiresPaymentCancellation,

            @RequiresRefundReview
                AS RequiresRefundReview

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;

        THROW;

    END CATCH;

END;

GO