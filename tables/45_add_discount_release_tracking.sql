USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Historical Discount Release Tracking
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

        THROW 57101,
            'Unable to acquire discount engine lock.',
            1;

    END;

    --------------------------------------------------
    -- 02. VALIDATE EXISTING RELEASED DISCOUNTS
    --------------------------------------------------

    IF COL_LENGTH
    (
        'dbo.OrderDiscounts',
        'ReleaseSource'
    ) IS NULL

    AND EXISTS
    (
        SELECT 1

        FROM dbo.OrderDiscounts

        WHERE DiscountStatus = 'RELEASED'
    )
    BEGIN

        THROW 57102,
            'Existing released discounts require historical classification.',
            1;

    END;

    --------------------------------------------------
    -- 03. ADD RELEASE SOURCE COLUMN
    --------------------------------------------------

    IF COL_LENGTH
    (
        'dbo.OrderDiscounts',
        'ReleaseSource'
    ) IS NULL
    BEGIN

        ALTER TABLE dbo.OrderDiscounts

        ADD ReleaseSource VARCHAR(30)
            COLLATE Latin1_General_100_BIN2
            NULL;

    END;

    --------------------------------------------------
    -- 04. CREATE RELEASE SOURCE DOMAIN CONSTRAINT
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.check_constraints

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.OrderDiscounts')

          AND name =
              N'CK_OrderDiscounts_ReleaseSource'
    )
    BEGIN

        EXEC sys.sp_executesql N'

            ALTER TABLE dbo.OrderDiscounts
            WITH CHECK

            ADD CONSTRAINT
                CK_OrderDiscounts_ReleaseSource

            CHECK
            (
                ReleaseSource IS NULL

                OR ReleaseSource IN
                (
                    ''MANUAL_REMOVAL'',
                    ''ORDER_CANCELLATION''
                )
            );

        ';

    END;

    --------------------------------------------------
    -- 05. ENABLE AND TRUST CONSTRAINT
    --------------------------------------------------

    ALTER TABLE dbo.OrderDiscounts

    WITH CHECK CHECK CONSTRAINT
        CK_OrderDiscounts_ReleaseSource;

    --------------------------------------------------
    -- 06. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Historical discount release tracking created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO