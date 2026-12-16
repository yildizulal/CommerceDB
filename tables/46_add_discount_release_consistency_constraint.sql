USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Discount Release Status Consistency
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

        THROW 57201,
            'Unable to acquire discount engine lock.',
            1;

    END;

    --------------------------------------------------
    -- 02. VALIDATE EXISTING RELEASE STATES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderDiscounts

        WHERE
        (
            DiscountStatus IN
            (
                'APPLIED',
                'CONFIRMED'
            )

            AND ReleaseSource IS NOT NULL
        )

        OR
        (
            DiscountStatus = 'RELEASED'

            AND
            (
                ReleaseSource IS NULL

                OR ReleaseSource NOT IN
                (
                    'MANUAL_REMOVAL',
                    'ORDER_CANCELLATION'
                )
            )
        )
    )
    BEGIN

        THROW 57202,
            'Existing discount release states are inconsistent.',
            1;

    END;

    --------------------------------------------------
    -- 03. VALIDATE MANUAL REMOVAL HISTORY
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderDiscounts

        WHERE ReleaseSource = 'MANUAL_REMOVAL'

          AND ConfirmedAt IS NOT NULL
    )
    BEGIN

        THROW 57203,
            'Confirmed discounts cannot have a manual removal source.',
            1;

    END;

    --------------------------------------------------
    -- 04. CREATE RELEASE STATUS CONSISTENCY CONSTRAINT
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.check_constraints

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.OrderDiscounts')

          AND name =
              N'CK_OrderDiscounts_ReleaseStatusConsistency'
    )
    BEGIN

        ALTER TABLE dbo.OrderDiscounts
        WITH CHECK

        ADD CONSTRAINT
            CK_OrderDiscounts_ReleaseStatusConsistency

        CHECK
        (
            (
                DiscountStatus IN
                (
                    'APPLIED',
                    'CONFIRMED'
                )

                AND ReleaseSource IS NULL
            )

            OR

            (
                DiscountStatus = 'RELEASED'

                AND ReleaseSource IS NOT NULL

                AND
                (
                    (
                        ReleaseSource = 'MANUAL_REMOVAL'

                        AND ConfirmedAt IS NULL
                    )

                    OR

                    ReleaseSource = 'ORDER_CANCELLATION'
                )
            )
        );

    END;

    --------------------------------------------------
    -- 05. ENABLE AND TRUST CONSTRAINT
    --------------------------------------------------

    ALTER TABLE dbo.OrderDiscounts

    WITH CHECK CHECK CONSTRAINT
        CK_OrderDiscounts_ReleaseStatusConsistency;

    --------------------------------------------------
    -- 06. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Discount release status consistency constraint created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO