USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_SetDiscountStatus
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SetDiscountStatus

    @DiscountId INT,
    @IsActive BIT,
    @UpdatedByUserId INT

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

    DECLARE @CurrentIsActive BIT;
    DECLARE @DiscountScope VARCHAR(20);
    DECLARE @ApplicationType VARCHAR(20);
    DECLARE @EndDate DATETIME2(0);
    DECLARE @CreatedAt DATETIME2(0);

    DECLARE @StatusChanged BIT = 0;

    DECLARE @AppliedDiscountCount BIGINT;
    DECLARE @ConfirmedDiscountCount BIGINT;
    DECLARE @ActiveCouponCount BIGINT;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 00. ACQUIRE DISCOUNT ENGINE LOCK
        --------------------------------------------------

        EXEC @LockResult = sys.sp_getapplock

            @Resource = 'CommerceDB.DiscountEngine',
            @LockMode = 'Exclusive',
            @LockOwner = 'Transaction',
            @LockTimeout = 10000;

        IF @LockResult < 0
        BEGIN

            THROW 55309,
                'Unable to acquire discount engine lock.',
                1;

        END;

        --------------------------------------------------
        -- 01. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @UpdatedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN
            THROW 55301,
                'User is not authorized to change discount status.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE STATUS PARAMETER
        --------------------------------------------------

        IF @IsActive IS NULL
        BEGIN
            THROW 55302,
                'Discount status cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOCK AND LOAD DISCOUNT
        --------------------------------------------------

        SELECT
            @CurrentIsActive = IsActive,
            @DiscountScope = DiscountScope,
            @ApplicationType = ApplicationType,
            @EndDate = EndDate,
            @CreatedAt = CreatedAt

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @CurrentIsActive IS NULL
        BEGIN
            THROW 55303,
                'Discount campaign does not exist.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 04. ACTIVATION VALIDATIONS
        --------------------------------------------------

        IF @IsActive = 1
        BEGIN

            --------------------------------------------------
            -- EXPIRED CAMPAIGN VALIDATION
            --------------------------------------------------

            IF @EndDate IS NOT NULL

               AND @EndDate <= @Now

            BEGIN
                THROW 55304,
                    'An expired campaign cannot be activated.',
                    1;
            END;

            --------------------------------------------------
            -- PRODUCT SCOPE VALIDATION
            --------------------------------------------------

            IF @DiscountScope = 'PRODUCT'

               AND NOT EXISTS
               (
                   SELECT 1
                   FROM dbo.DiscountProducts
                   WHERE DiscountId = @DiscountId
               )
            BEGIN
                THROW 55305,
                    'Product campaign requires at least one product.',
                    1;
            END;

            --------------------------------------------------
            -- CATEGORY SCOPE VALIDATION
            --------------------------------------------------

            IF @DiscountScope = 'CATEGORY'

               AND NOT EXISTS
               (
                   SELECT 1
                   FROM dbo.DiscountCategories
                   WHERE DiscountId = @DiscountId
               )
            BEGIN
                THROW 55306,
                    'Category campaign requires at least one category.',
                    1;
            END;

            --------------------------------------------------
            -- BRAND SCOPE VALIDATION
            --------------------------------------------------

            IF @DiscountScope = 'BRAND'

               AND NOT EXISTS
               (
                   SELECT 1
                   FROM dbo.DiscountBrands
                   WHERE DiscountId = @DiscountId
               )
            BEGIN
                THROW 55307,
                    'Brand campaign requires at least one brand.',
                    1;
            END;

        END;

        --------------------------------------------------
        -- 05. CALCULATE EXISTING DISCOUNT USAGE
        --------------------------------------------------

        SELECT

            @AppliedDiscountCount =
                COUNT_BIG
                (
                    CASE
                        WHEN DiscountStatus = 'APPLIED'
                            THEN 1
                    END
                ),

            @ConfirmedDiscountCount =
                COUNT_BIG
                (
                    CASE
                        WHEN DiscountStatus = 'CONFIRMED'
                            THEN 1
                    END
                )

        FROM dbo.OrderDiscounts

        WHERE DiscountId = @DiscountId;

        --------------------------------------------------
        -- 06. CALCULATE ENABLED COUPONS
        --------------------------------------------------

        SELECT
            @ActiveCouponCount = COUNT_BIG(*)

        FROM dbo.Coupons

        WHERE DiscountId = @DiscountId

          AND IsActive = 1;

        --------------------------------------------------
        -- 07. UPDATE DISCOUNT STATUS
        --------------------------------------------------

        IF @CurrentIsActive <> @IsActive
        BEGIN

            IF @Now < @CreatedAt
            BEGIN
                THROW 55308,
                    'Update timestamp cannot precede creation timestamp.',
                    1;
            END;

            UPDATE dbo.Discounts

            SET
                IsActive = @IsActive,
                UpdatedAt = @Now

            WHERE DiscountId = @DiscountId;

            SET @StatusChanged = 1;

        END;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 08. RETURN CAMPAIGN STATUS
        --------------------------------------------------

        SELECT
            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.DiscountType,
            D.DiscountScope,
            D.ApplicationType,
            D.CurrencyCode,
            D.DiscountValue,
            D.StartDate,
            D.EndDate,

            @CurrentIsActive AS PreviousIsActive,

            D.IsActive AS CurrentIsActive,

            @StatusChanged AS StatusChanged,

            @AppliedDiscountCount
                AS AppliedDiscountCount,

            @ConfirmedDiscountCount
                AS ConfirmedDiscountCount,

            @ActiveCouponCount
                AS EnabledCouponCount,

            CAST
            (
                CASE

                    WHEN D.IsActive = 0

                         AND @AppliedDiscountCount > 0

                        THEN 1

                    ELSE 0

                END

                AS BIT

            ) AS RequiresOrderDiscountReview,

            CAST
            (
                CASE

                    WHEN D.ApplicationType = 'COUPON'

                         AND @ActiveCouponCount = 0

                        THEN 1

                    ELSE 0

                END

                AS BIT

            ) AS RequiresCouponConfiguration,

            CASE

                WHEN D.IsActive = 0
                    THEN 'INACTIVE'

                WHEN D.StartDate > @Now
                    THEN 'UPCOMING'

                WHEN D.EndDate IS NOT NULL
                     AND D.EndDate <= @Now
                    THEN 'EXPIRED'

                ELSE 'ACTIVE'

            END AS CampaignStatus,

            @UpdatedByUserId AS UpdatedByUserId,

            D.UpdatedAt

        FROM dbo.Discounts AS D

        WHERE D.DiscountId = @DiscountId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_SetDiscountStatus created successfully.';
GO