USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Coupon Usage Relationship Integrity
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. ACQUIRE DISCOUNT ENGINE LOCK
    --------------------------------------------------

    DECLARE @LockResult INT;

    EXEC @LockResult = sys.sp_getapplock

        @Resource = 'CommerceDB.DiscountEngine',
        @LockMode = 'Exclusive',
        @LockOwner = 'Transaction',
        @LockTimeout = 10000;

    IF @LockResult < 0
    BEGIN

        THROW 57001,
            'Unable to acquire discount engine lock.',
            1;

    END;

    --------------------------------------------------
    -- 02. VALIDATE ORDER CUSTOMER RELATIONSHIPS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.CouponUsages AS CU

        LEFT JOIN dbo.Orders AS O

            ON CU.OrderId = O.OrderId

        WHERE O.OrderId IS NULL

           OR CU.CustomerId <> O.CustomerId
    )
    BEGIN

        THROW 57002,
            'Coupon usage contains an invalid order customer relationship.',
            1;

    END;

    --------------------------------------------------
    -- 03. VALIDATE ORDER DISCOUNT RELATIONSHIPS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.CouponUsages AS CU

        LEFT JOIN dbo.OrderDiscounts AS OD

            ON CU.OrderDiscountId =
                OD.OrderDiscountId

        WHERE OD.OrderDiscountId IS NULL

           OR OD.OrderId <> CU.OrderId

           OR OD.DiscountId <> CU.DiscountId

           OR OD.CouponId IS NULL

           OR OD.CouponId <> CU.CouponId
    )
    BEGIN

        THROW 57003,
            'Coupon usage contains an invalid order discount relationship.',
            1;

    END;

    --------------------------------------------------
    -- 04. CREATE ORDER CUSTOMER UNIQUE KEY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.key_constraints

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.Orders')

          AND name =
              N'UQ_Orders_Order_Customer'
    )
    BEGIN

        ALTER TABLE dbo.Orders

        ADD CONSTRAINT UQ_Orders_Order_Customer

        UNIQUE
        (
            OrderId,
            CustomerId
        );

    END;

    --------------------------------------------------
    -- 05. CREATE ORDER DISCOUNT COUPON UNIQUE KEY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.key_constraints

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.OrderDiscounts')

          AND name =
              N'UQ_OrderDiscounts_CouponReference'
    )
    BEGIN

        ALTER TABLE dbo.OrderDiscounts

        ADD CONSTRAINT
            UQ_OrderDiscounts_CouponReference

        UNIQUE
        (
            OrderDiscountId,
            OrderId,
            DiscountId,
            CouponId
        );

    END;

    --------------------------------------------------
    -- 06. CREATE ORDER CUSTOMER FOREIGN KEY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.foreign_keys

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.CouponUsages')

          AND name =
              N'FK_CouponUsages_Order_Customer'
    )
    BEGIN

        ALTER TABLE dbo.CouponUsages
        WITH CHECK

        ADD CONSTRAINT
            FK_CouponUsages_Order_Customer

        FOREIGN KEY
        (
            OrderId,
            CustomerId
        )

        REFERENCES dbo.Orders
        (
            OrderId,
            CustomerId
        );

    END;

    --------------------------------------------------
    -- 07. CREATE EXACT COUPON REFERENCE FOREIGN KEY
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.foreign_keys

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.CouponUsages')

          AND name =
              N'FK_CouponUsages_ExactDiscountReference'
    )
    BEGIN

        ALTER TABLE dbo.CouponUsages
        WITH CHECK

        ADD CONSTRAINT
            FK_CouponUsages_ExactDiscountReference

        FOREIGN KEY
        (
            OrderDiscountId,
            OrderId,
            DiscountId,
            CouponId
        )

        REFERENCES dbo.OrderDiscounts
        (
            OrderDiscountId,
            OrderId,
            DiscountId,
            CouponId
        );

    END;

    --------------------------------------------------
    -- 08. ENABLE AND TRUST FOREIGN KEYS
    --------------------------------------------------

    ALTER TABLE dbo.CouponUsages

    WITH CHECK CHECK CONSTRAINT
        FK_CouponUsages_Order_Customer;

    ALTER TABLE dbo.CouponUsages

    WITH CHECK CHECK CONSTRAINT
        FK_CouponUsages_ExactDiscountReference;

    --------------------------------------------------
    -- 09. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Coupon usage relationship constraints created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO