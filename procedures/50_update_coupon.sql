USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_UpdateCoupon
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_UpdateCoupon

    @CouponId INT,
    @CouponName NVARCHAR(MAX),
    @StartDate DATETIME2(0),
    @UpdatedByUserId INT,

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

    DECLARE @Now DATETIME2(0);

    DECLARE @LockResult INT;

    DECLARE @DiscountId INT;
    DECLARE @LockedCouponId INT;

    DECLARE @CampaignApplicationType VARCHAR(20);
    DECLARE @CampaignIsActive BIT;

    DECLARE @CampaignStartDate DATETIME2(0);
    DECLARE @CampaignEndDate DATETIME2(0);

    DECLARE @CampaignMaximumUsageCount INT;
    DECLARE @CampaignMaximumUsagePerCustomer INT;

    DECLARE @PreviousIsActive BIT;
    DECLARE @PreviousIsCustomerRestricted BIT;
    DECLARE @PreviousIsFirstOrderOnly BIT;

    DECLARE @CreatedAt DATETIME2(0);
    DECLARE @PreviousUpdatedAt DATETIME2(0);

    DECLARE @ConsumedUsageCount BIGINT;
    DECLARE @ReservedUsageCount BIGINT;
    DECLARE @UsedUsageCount BIGINT;
    DECLARE @HighestCustomerUsage BIGINT;
    DECLARE @AuthorizedCustomerCount BIGINT;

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

            THROW 55823,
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
            THROW 55801,
                'User is not authorized to update coupons.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE COUPON IDENTIFIER
        --------------------------------------------------

        IF @CouponId IS NULL
           OR @CouponId <= 0
        BEGIN
            THROW 55802,
                'Invalid coupon identifier.',
                1;
        END;

        --------------------------------------------------
        -- 03. IDENTIFY PARENT CAMPAIGN
        --------------------------------------------------

        SELECT
            @DiscountId = DiscountId

        FROM dbo.Coupons

        WHERE CouponId = @CouponId;

        IF @DiscountId IS NULL
        BEGIN
            THROW 55803,
                'Coupon does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. LOCK AND LOAD PARENT CAMPAIGN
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
            THROW 55804,
                'Parent discount campaign does not exist.',
                1;
        END;

        IF @CampaignApplicationType <> 'COUPON'
        BEGIN
            THROW 55805,
                'Parent campaign does not support coupons.',
                1;
        END;

        --------------------------------------------------
        -- 05. LOCK AND LOAD COUPON
        --------------------------------------------------

        SELECT
            @LockedCouponId = CouponId,

            @PreviousIsActive = IsActive,

            @PreviousIsCustomerRestricted =
                IsCustomerRestricted,

            @PreviousIsFirstOrderOnly =
                IsFirstOrderOnly,

            @CreatedAt = CreatedAt,
            @PreviousUpdatedAt = UpdatedAt

        FROM dbo.Coupons
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CouponId = @CouponId

          AND DiscountId = @DiscountId;

        IF @LockedCouponId IS NULL
        BEGIN
            THROW 55806,
                'Coupon no longer exists or its campaign has changed.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 06. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @CouponName = TRIM(@CouponName);

        SET @Description =
            NULLIF(TRIM(@Description), N'');

        --------------------------------------------------
        -- 07. VALIDATE COUPON NAME
        --------------------------------------------------

        IF @CouponName IS NULL

           OR LEN(@CouponName) = 0

           OR DATALENGTH(@CouponName) > 300

        BEGIN
            THROW 55807,
                'Invalid coupon name.',
                1;
        END;

        --------------------------------------------------
        -- 08. VALIDATE DESCRIPTION LENGTH
        --------------------------------------------------

        IF DATALENGTH(@Description) > 2000
        BEGIN
            THROW 55808,
                'Coupon description exceeds its maximum length.',
                1;
        END;

        --------------------------------------------------
        -- 09. VALIDATE TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount <= 0

        BEGIN
            THROW 55809,
                'Maximum usage count must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 10. VALIDATE CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer <= 0

        BEGIN
            THROW 55810,
                'Customer usage limit must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE USAGE LIMIT CONSISTENCY
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               > @MaximumUsageCount

        BEGIN
            THROW 55811,
                'Customer usage limit cannot exceed total usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 12. VALIDATE CAMPAIGN TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @CampaignMaximumUsageCount IS NOT NULL

           AND
           (
               @MaximumUsageCount IS NULL

               OR @MaximumUsageCount
                   > @CampaignMaximumUsageCount
           )
        BEGIN
            THROW 55812,
                'Coupon usage limit cannot exceed campaign usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 13. VALIDATE CAMPAIGN CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @CampaignMaximumUsagePerCustomer IS NOT NULL

           AND
           (
               @MaximumUsagePerCustomer IS NULL

               OR @MaximumUsagePerCustomer
                   > @CampaignMaximumUsagePerCustomer
           )
        BEGIN
            THROW 55813,
                'Coupon customer usage limit cannot exceed campaign customer usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 14. VALIDATE CONFIGURATION PARAMETERS
        --------------------------------------------------

        IF @IsCustomerRestricted IS NULL

           OR @IsFirstOrderOnly IS NULL

           OR @IsActive IS NULL

        BEGIN
            THROW 55814,
                'Coupon configuration parameters cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 15. VALIDATE START DATE
        --------------------------------------------------

        IF @StartDate IS NULL
        BEGIN
            THROW 55815,
                'Coupon start date is required.',
                1;
        END;

        IF @StartDate < @CampaignStartDate
        BEGIN
            THROW 55816,
                'Coupon cannot start before its campaign.',
                1;
        END;

        --------------------------------------------------
        -- 16. INHERIT CAMPAIGN END DATE
        --------------------------------------------------

        IF @EndDate IS NULL

           AND @CampaignEndDate IS NOT NULL

        BEGIN

            SET @EndDate = @CampaignEndDate;

        END;

        --------------------------------------------------
        -- 17. VALIDATE COUPON DATE RANGE
        --------------------------------------------------

        IF @EndDate IS NOT NULL

           AND @EndDate <= @StartDate

        BEGIN
            THROW 55817,
                'Coupon end date must be after start date.',
                1;
        END;

        --------------------------------------------------
        -- 18. VALIDATE CAMPAIGN END DATE
        --------------------------------------------------

        IF @CampaignEndDate IS NOT NULL

           AND @EndDate > @CampaignEndDate

        BEGIN
            THROW 55818,
                'Coupon cannot expire after its campaign.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE ACTIVE COUPON EXPIRATION
        --------------------------------------------------

        IF @IsActive = 1

           AND @EndDate IS NOT NULL

           AND @EndDate <= @Now

        BEGIN
            THROW 55819,
                'An expired coupon cannot remain active.',
                1;
        END;

        --------------------------------------------------
        -- 20. CALCULATE EXISTING COUPON USAGE
        --------------------------------------------------

        SELECT

            @ReservedUsageCount =
                COUNT_BIG
                (
                    CASE
                        WHEN UsageStatus = 'RESERVED'
                            THEN 1
                    END
                ),

            @UsedUsageCount =
                COUNT_BIG
                (
                    CASE
                        WHEN UsageStatus = 'USED'
                            THEN 1
                    END
                )

        FROM dbo.CouponUsages

        WHERE CouponId = @CouponId;

        SET @ConsumedUsageCount =
            @ReservedUsageCount + @UsedUsageCount;

        --------------------------------------------------
        -- 21. VALIDATE NEW TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount
               < @ConsumedUsageCount

        BEGIN
            THROW 55820,
                'New coupon usage limit is below consumed usage.',
                1;
        END;

        --------------------------------------------------
        -- 22. CALCULATE HIGHEST CUSTOMER USAGE
        --------------------------------------------------

        SELECT
            @HighestCustomerUsage =
                ISNULL(MAX(S.CustomerUsageCount), 0)

        FROM
        (
            SELECT
                CustomerId,

                COUNT_BIG(*) AS CustomerUsageCount

            FROM dbo.CouponUsages

            WHERE CouponId = @CouponId

              AND UsageStatus IN
              (
                  'RESERVED',
                  'USED'
              )

            GROUP BY CustomerId

        ) AS S;

        --------------------------------------------------
        -- 23. VALIDATE NEW CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               < @HighestCustomerUsage

        BEGIN
            THROW 55821,
                'New customer usage limit is below existing customer usage.',
                1;
        END;

        --------------------------------------------------
        -- 24. CALCULATE AUTHORIZED CUSTOMERS
        --------------------------------------------------

        SELECT
            @AuthorizedCustomerCount = COUNT_BIG(*)

        FROM dbo.CouponCustomers

        WHERE CouponId = @CouponId

          AND IsActive = 1;

        --------------------------------------------------
        -- 25. VALIDATE AUDIT TIMESTAMP
        --------------------------------------------------

        IF @Now < @CreatedAt

           OR
           (
               @PreviousUpdatedAt IS NOT NULL

               AND @Now < @PreviousUpdatedAt
           )
        BEGIN
            THROW 55822,
                'Invalid coupon update timestamp.',
                1;
        END;

        --------------------------------------------------
        -- 26. UPDATE COUPON
        --------------------------------------------------

        UPDATE dbo.Coupons

        SET
            CouponName = @CouponName,
            Description = @Description,
            MaximumUsageCount = @MaximumUsageCount,
            MaximumUsagePerCustomer = @MaximumUsagePerCustomer,
            IsCustomerRestricted = @IsCustomerRestricted,
            IsFirstOrderOnly = @IsFirstOrderOnly,
            StartDate = @StartDate,
            EndDate = @EndDate,
            IsActive = @IsActive,
            UpdatedAt = @Now

        WHERE CouponId = @CouponId

          AND DiscountId = @DiscountId;

        --------------------------------------------------
        -- 27. CAPTURE RESULT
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

            @ReservedUsageCount
                AS ReservedUsageCount,

            @UsedUsageCount
                AS UsedUsageCount,

            @ConsumedUsageCount
                AS ConsumedUsageCount,

            @HighestCustomerUsage
                AS HighestCustomerUsage,

            CASE

                WHEN C.MaximumUsageCount IS NULL
                    THEN NULL

                ELSE
                    C.MaximumUsageCount
                    - @ConsumedUsageCount

            END AS RemainingUsageCount,

            @PreviousIsCustomerRestricted
                AS PreviousIsCustomerRestricted,

            C.IsCustomerRestricted,

            @PreviousIsFirstOrderOnly
                AS PreviousIsFirstOrderOnly,

            C.IsFirstOrderOnly,

            @AuthorizedCustomerCount
                AS AuthorizedCustomerCount,

            C.StartDate,
            C.EndDate,

            @PreviousIsActive
                AS PreviousIsActive,

            C.IsActive AS CouponIsActive,

            D.IsActive AS CampaignIsActive,

            CAST
            (
                CASE

                    WHEN C.IsCustomerRestricted = 1

                         AND @AuthorizedCustomerCount = 0

                        THEN 1

                    ELSE 0

                END

                AS BIT

            ) AS RequiresCustomerAssignment,

            CAST
            (
                CASE

                    WHEN @ReservedUsageCount > 0
                        THEN 1

                    ELSE 0

                END

                AS BIT

            ) AS RequiresOrderDiscountReview,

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

                WHEN C.MaximumUsageCount IS NOT NULL
                     AND @ConsumedUsageCount
                         >= C.MaximumUsageCount
                    THEN 'USAGE_LIMIT_REACHED'

                WHEN C.IsCustomerRestricted = 1
                     AND @AuthorizedCustomerCount = 0
                    THEN 'CUSTOMER_ASSIGNMENT_REQUIRED'

                ELSE 'ACTIVE'

            END AS CouponStatus,

            C.CreatedByUserId,
            C.CreatedAt,

            @UpdatedByUserId AS UpdatedByUserId,

            C.UpdatedAt,

            'COUPON_UPDATED' AS OperationResult

        INTO #CouponUpdateResult

        FROM dbo.Coupons AS C

        INNER JOIN dbo.Discounts AS D
            ON C.DiscountId = D.DiscountId

        WHERE C.CouponId = @CouponId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 28. RETURN UPDATED COUPON
        --------------------------------------------------

        SELECT *
        FROM #CouponUpdateResult;

        DROP TABLE #CouponUpdateResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_UpdateCoupon created successfully.';
GO