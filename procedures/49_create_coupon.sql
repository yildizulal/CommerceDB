USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_CreateCoupon
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CreateCoupon

    @DiscountId INT,
    @CouponCode VARCHAR(MAX),
    @CouponName NVARCHAR(MAX),
    @StartDate DATETIME2(0),
    @CreatedByUserId INT,

    @Description NVARCHAR(MAX) = NULL,
    @MaximumUsageCount INT = NULL,
    @MaximumUsagePerCustomer INT = NULL,
    @IsCustomerRestricted BIT = 0,
    @IsFirstOrderOnly BIT = 0,
    @EndDate DATETIME2(0) = NULL,
    @IsActive BIT = 1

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

    DECLARE @CouponId INT;
    DECLARE @Now DATETIME2(0);

    DECLARE @LockResult INT;

    DECLARE @CampaignApplicationType VARCHAR(20);
    DECLARE @CampaignIsActive BIT;

    DECLARE @CampaignStartDate DATETIME2(0);
    DECLARE @CampaignEndDate DATETIME2(0);

    DECLARE @CampaignMaximumUsageCount INT;
    DECLARE @CampaignMaximumUsagePerCustomer INT;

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

            THROW 55720,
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

            WHERE U.UserId = @CreatedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN
            THROW 55701,
                'User is not authorized to create coupons.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE DISCOUNT IDENTIFIER
        --------------------------------------------------

        IF @DiscountId IS NULL
           OR @DiscountId <= 0
        BEGIN
            THROW 55702,
                'Invalid discount identifier.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOCK AND LOAD CAMPAIGN
        --------------------------------------------------

        SELECT
            @CampaignApplicationType = ApplicationType,
            @CampaignIsActive = IsActive,
            @CampaignStartDate = StartDate,
            @CampaignEndDate = EndDate,

            @CampaignMaximumUsageCount =
                MaximumUsageCount,

            @CampaignMaximumUsagePerCustomer =
                MaximumUsagePerCustomer

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @CampaignApplicationType IS NULL
        BEGIN
            THROW 55703,
                'Discount campaign does not exist.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 04. VALIDATE CAMPAIGN APPLICATION TYPE
        --------------------------------------------------

        IF @CampaignApplicationType <> 'COUPON'
        BEGIN
            THROW 55704,
                'Coupons can only be created for COUPON campaigns.',
                1;
        END;

        --------------------------------------------------
        -- 05. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @CouponCode =
            UPPER
            (
                TRIM(@CouponCode)
                COLLATE Latin1_General_100_CI_AS
            );

        SET @CouponName = TRIM(@CouponName);

        SET @Description =
            NULLIF(TRIM(@Description), N'');

        --------------------------------------------------
        -- 06. VALIDATE COUPON CODE
        --------------------------------------------------

        IF @CouponCode IS NULL

           OR LEN(@CouponCode) = 0

           OR DATALENGTH(@CouponCode) > 50

           OR @CouponCode
              COLLATE Latin1_General_100_BIN2
              LIKE '%[^A-Z0-9_-]%'

        BEGIN
            THROW 55705,
                'Invalid coupon code.',
                1;
        END;

        --------------------------------------------------
        -- 07. VALIDATE COUPON NAME
        --------------------------------------------------

        IF @CouponName IS NULL

           OR LEN(@CouponName) = 0

           OR DATALENGTH(@CouponName) > 300

        BEGIN
            THROW 55706,
                'Coupon name is required and cannot exceed its maximum length.',
                1;
        END;

        --------------------------------------------------
        -- 08. VALIDATE DESCRIPTION LENGTH
        --------------------------------------------------

        IF DATALENGTH(@Description) > 2000
        BEGIN
            THROW 55707,
                'Coupon description exceeds its maximum length.',
                1;
        END;

        --------------------------------------------------
        -- 09. DUPLICATE COUPON CODE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Coupons
                WITH (UPDLOCK, HOLDLOCK)

            WHERE CouponCode =
                CONVERT(VARCHAR(50), @CouponCode)
                COLLATE Latin1_General_100_BIN2
        )
        BEGIN
            THROW 55708,
                'Coupon code already exists.',
                1;
        END;

        --------------------------------------------------
        -- 10. VALIDATE TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount <= 0

        BEGIN
            THROW 55709,
                'Maximum usage count must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer <= 0

        BEGIN
            THROW 55710,
                'Customer usage limit must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 12. VALIDATE COUPON USAGE CONSISTENCY
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               > @MaximumUsageCount

        BEGIN
            THROW 55711,
                'Customer usage limit cannot exceed total usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 13. VALIDATE CAMPAIGN TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @CampaignMaximumUsageCount IS NOT NULL

           AND
           (
               @MaximumUsageCount IS NULL

               OR @MaximumUsageCount
                   > @CampaignMaximumUsageCount
           )
        BEGIN
            THROW 55712,
                'Coupon usage limit cannot exceed campaign usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE CAMPAIGN CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @CampaignMaximumUsagePerCustomer IS NOT NULL

           AND
           (
               @MaximumUsagePerCustomer IS NULL

               OR @MaximumUsagePerCustomer
                   > @CampaignMaximumUsagePerCustomer
           )
        BEGIN
            THROW 55713,
                'Coupon customer usage limit cannot exceed campaign customer usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE CONFIGURATION PARAMETERS
        --------------------------------------------------

        IF @IsCustomerRestricted IS NULL

           OR @IsFirstOrderOnly IS NULL

           OR @IsActive IS NULL

        BEGIN
            THROW 55714,
                'Coupon configuration parameters cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 16. VALIDATE COUPON START DATE
        --------------------------------------------------

        IF @StartDate IS NULL
        BEGIN
            THROW 55715,
                'Coupon start date is required.',
                1;
        END;

        IF @StartDate < @CampaignStartDate
        BEGIN
            THROW 55716,
                'Coupon cannot start before its campaign.',
                1;
        END;

        --------------------------------------------------
        -- 17. INHERIT CAMPAIGN END DATE
        --------------------------------------------------

        IF @EndDate IS NULL

           AND @CampaignEndDate IS NOT NULL

        BEGIN

            SET @EndDate = @CampaignEndDate;

        END;

        --------------------------------------------------
        -- 18. VALIDATE COUPON DATE RANGE
        --------------------------------------------------

        IF @EndDate IS NOT NULL

           AND @EndDate <= @StartDate

        BEGIN
            THROW 55717,
                'Coupon end date must be after start date.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE CAMPAIGN END DATE
        --------------------------------------------------

        IF @CampaignEndDate IS NOT NULL

           AND @EndDate > @CampaignEndDate

        BEGIN
            THROW 55718,
                'Coupon cannot expire after its campaign.',
                1;
        END;

        --------------------------------------------------
        -- 20. VALIDATE ACTIVE COUPON EXPIRATION
        --------------------------------------------------

        IF @IsActive = 1

           AND @EndDate IS NOT NULL

           AND @EndDate <= @Now

        BEGIN
            THROW 55719,
                'An expired coupon cannot be created as active.',
                1;
        END;

        --------------------------------------------------
        -- 21. CREATE COUPON
        --------------------------------------------------

        INSERT INTO dbo.Coupons
        (
            DiscountId,
            CouponCode,
            CouponName,
            Description,
            MaximumUsageCount,
            MaximumUsagePerCustomer,
            IsCustomerRestricted,
            IsFirstOrderOnly,
            StartDate,
            EndDate,
            IsActive,
            CreatedByUserId,
            CreatedAt
        )
        VALUES
        (
            @DiscountId,
            @CouponCode,
            @CouponName,
            @Description,
            @MaximumUsageCount,
            @MaximumUsagePerCustomer,
            @IsCustomerRestricted,
            @IsFirstOrderOnly,
            @StartDate,
            @EndDate,
            @IsActive,
            @CreatedByUserId,
            @Now
        );

        SET @CouponId =
            CONVERT(INT, SCOPE_IDENTITY());

        --------------------------------------------------
        -- 22. CAPTURE RESULT
        --------------------------------------------------

        SELECT
            C.CouponId,
            C.CouponCode,
            C.CouponName,
            C.Description,

            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.DiscountType,
            D.DiscountScope,
            D.DiscountValue,
            D.CurrencyCode,

            C.MaximumUsageCount,
            C.MaximumUsagePerCustomer,

            CAST(0 AS BIGINT) AS ConsumedUsageCount,

            C.MaximumUsageCount
                AS RemainingUsageCount,

            C.IsCustomerRestricted,
            C.IsFirstOrderOnly,

            C.StartDate,
            C.EndDate,

            C.IsActive AS CouponIsActive,

            D.IsActive AS CampaignIsActive,

            C.CreatedByUserId,
            C.CreatedAt,

            CAST
            (
                CASE
                    WHEN C.IsCustomerRestricted = 1
                        THEN 1
                    ELSE 0
                END

                AS BIT

            ) AS RequiresCustomerAssignment,

            CASE

                WHEN C.IsActive = 0
                    THEN 'INACTIVE'

                WHEN D.IsActive = 0
                    THEN 'CAMPAIGN_INACTIVE'

                WHEN C.EndDate IS NOT NULL
                     AND C.EndDate <= @Now
                    THEN 'EXPIRED'

                WHEN C.StartDate > @Now
                    THEN 'UPCOMING'

                WHEN C.IsCustomerRestricted = 1
                    THEN 'CUSTOMER_ASSIGNMENT_REQUIRED'

                ELSE 'ACTIVE'

            END AS CouponStatus,

            'COUPON_CREATED' AS OperationResult

        INTO #CouponCreationResult

        FROM dbo.Coupons AS C

        INNER JOIN dbo.Discounts AS D
            ON C.DiscountId = D.DiscountId

        WHERE C.CouponId = @CouponId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 23. RETURN CREATED COUPON
        --------------------------------------------------

        SELECT *
        FROM #CouponCreationResult;

        DROP TABLE #CouponCreationResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_CreateCoupon created successfully.';
GO