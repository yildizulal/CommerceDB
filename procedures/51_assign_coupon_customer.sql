USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_AssignCouponCustomer
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AssignCouponCustomer

    @CouponId INT,
    @CustomerId INT,
    @AssignedByUserId INT,
    @IsActive BIT = 1,
    @Notes NVARCHAR(MAX) = NULL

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
    DECLARE @LockedDiscountId INT;
    DECLARE @LockedCouponId INT;

    DECLARE @CampaignApplicationType VARCHAR(20);
    DECLARE @CampaignIsActive BIT;

    DECLARE @CouponIsActive BIT;
    DECLARE @IsCustomerRestricted BIT;

    DECLARE @CouponCustomerId INT;

    DECLARE @PreviousIsActive BIT;
    DECLARE @PreviousNotes NVARCHAR(500);
    DECLARE @PreviousAssignedAt DATETIME2(0);
    DECLARE @PreviousUpdatedAt DATETIME2(0);

    DECLARE @RelationshipCreated BIT = 0;
    DECLARE @RelationshipUpdated BIT = 0;

    DECLARE @AuthorizedCustomerCount BIGINT;
    DECLARE @ReservedUsageCount BIGINT;
    DECLARE @UsedUsageCount BIGINT;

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

            THROW 55915,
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

            WHERE U.UserId = @AssignedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN
            THROW 55901,
                'User is not authorized to assign coupon customers.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @CouponId IS NULL
           OR @CouponId <= 0
        BEGIN
            THROW 55902,
                'Invalid coupon identifier.',
                1;
        END;

        IF @CustomerId IS NULL
           OR @CustomerId <= 0
        BEGIN
            THROW 55903,
                'Invalid customer identifier.',
                1;
        END;

        IF @IsActive IS NULL
        BEGIN
            THROW 55904,
                'Customer authorization status cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 03. NORMALIZE NOTES
        --------------------------------------------------

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');

        IF DATALENGTH(@Notes) > 1000
        BEGIN
            THROW 55905,
                'Authorization notes exceed their maximum length.',
                1;
        END;

        --------------------------------------------------
        -- 04. IDENTIFY PARENT CAMPAIGN
        --------------------------------------------------

        SELECT
            @DiscountId = DiscountId

        FROM dbo.Coupons

        WHERE CouponId = @CouponId;

        IF @DiscountId IS NULL
        BEGIN
            THROW 55906,
                'Coupon does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 05. LOCK AND LOAD PARENT CAMPAIGN
        --------------------------------------------------

        SELECT
            @LockedDiscountId = DiscountId,

            @CampaignApplicationType =
                ApplicationType,

            @CampaignIsActive = IsActive

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @LockedDiscountId IS NULL
        BEGIN
            THROW 55907,
                'Parent discount campaign does not exist.',
                1;
        END;

        IF @CampaignApplicationType <> 'COUPON'
        BEGIN
            THROW 55908,
                'Parent campaign does not support coupons.',
                1;
        END;

        --------------------------------------------------
        -- 06. LOCK AND LOAD COUPON
        --------------------------------------------------

        SELECT
            @LockedCouponId = CouponId,

            @CouponIsActive = IsActive,

            @IsCustomerRestricted =
                IsCustomerRestricted

        FROM dbo.Coupons
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CouponId = @CouponId

          AND DiscountId = @DiscountId;

        IF @LockedCouponId IS NULL
        BEGIN
            THROW 55909,
                'Coupon no longer exists or its campaign has changed.',
                1;
        END;

        --------------------------------------------------
        -- 07. VALIDATE CUSTOMER
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Customers AS C

            WHERE C.CustomerId = @CustomerId
        )
        BEGIN
            THROW 55910,
                'Customer does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 08. LOAD EXISTING AUTHORIZATION
        --------------------------------------------------

        SELECT
            @CouponCustomerId = CouponCustomerId,

            @PreviousIsActive = IsActive,

            @PreviousNotes = Notes,

            @PreviousAssignedAt = AssignedAt,

            @PreviousUpdatedAt = UpdatedAt

        FROM dbo.CouponCustomers
            WITH (UPDLOCK, HOLDLOCK)

        WHERE CouponId = @CouponId

          AND CustomerId = @CustomerId;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 09. VALIDATE CUSTOMER RESTRICTION
        --------------------------------------------------

        IF @IsActive = 1

           AND @IsCustomerRestricted = 0

        BEGIN
            THROW 55911,
                'Customer authorization requires a restricted coupon.',
                1;
        END;

        --------------------------------------------------
        -- 10. VALIDATE CUSTOMER ACCOUNT STATUS
        --------------------------------------------------

        IF @IsActive = 1

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.Customers AS C

               INNER JOIN dbo.Users AS U
                   ON C.UserId = U.UserId

               WHERE C.CustomerId = @CustomerId

                 AND U.IsActive = 1
           )
        BEGIN
            THROW 55912,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 11. VALIDATE DEACTIVATION REQUEST
        --------------------------------------------------

        IF @CouponCustomerId IS NULL

           AND @IsActive = 0

        BEGIN
            THROW 55913,
                'Customer authorization does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 12. CREATE CUSTOMER AUTHORIZATION
        --------------------------------------------------

        IF @CouponCustomerId IS NULL
        BEGIN

            INSERT INTO dbo.CouponCustomers
            (
                CouponId,
                CustomerId,
                IsActive,
                AssignedByUserId,
                AssignedAt,
                Notes
            )
            VALUES
            (
                @CouponId,
                @CustomerId,
                @IsActive,
                @AssignedByUserId,
                @Now,
                @Notes
            );

            SET @CouponCustomerId =
                CONVERT(INT, SCOPE_IDENTITY());

            SET @RelationshipCreated = 1;

        END;

        --------------------------------------------------
        -- 13. UPDATE EXISTING AUTHORIZATION
        --------------------------------------------------

        ELSE IF
        (
            @PreviousIsActive <> @IsActive

            OR
            (
                @PreviousNotes IS NULL
                AND @Notes IS NOT NULL
            )

            OR
            (
                @PreviousNotes IS NOT NULL
                AND @Notes IS NULL
            )

            OR
            (
                @PreviousNotes
                    COLLATE Latin1_General_100_BIN2
                <>
                @Notes
                    COLLATE Latin1_General_100_BIN2
            )
        )
        BEGIN

            IF @Now < @PreviousAssignedAt

               OR
               (
                   @PreviousUpdatedAt IS NOT NULL

                   AND @Now < @PreviousUpdatedAt
               )
            BEGIN
                THROW 55914,
                    'Invalid authorization update timestamp.',
                    1;
            END;

            UPDATE dbo.CouponCustomers

            SET
                IsActive = @IsActive,
                Notes = @Notes,
                UpdatedAt = @Now

            WHERE CouponCustomerId =
                @CouponCustomerId;

            SET @RelationshipUpdated = 1;

        END;

        --------------------------------------------------
        -- 14. CALCULATE AUTHORIZED CUSTOMERS
        --------------------------------------------------

        SELECT
            @AuthorizedCustomerCount = COUNT_BIG(*)

        FROM dbo.CouponCustomers

        WHERE CouponId = @CouponId

          AND IsActive = 1;

        --------------------------------------------------
        -- 15. CALCULATE CUSTOMER COUPON USAGE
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

        WHERE CouponId = @CouponId

          AND CustomerId = @CustomerId;

        --------------------------------------------------
        -- 16. CAPTURE RESULT
        --------------------------------------------------

        SELECT
            CC.CouponCustomerId,

            C.CouponId,
            C.CouponCode,
            C.CouponName,

            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.DiscountType,
            D.DiscountScope,
            D.DiscountValue,
            D.CurrencyCode,

            CC.CustomerId,

            C.IsCustomerRestricted,
            C.IsFirstOrderOnly,

            @CouponIsActive
                AS CouponIsActive,

            @CampaignIsActive
                AS CampaignIsActive,

            @PreviousIsActive
                AS PreviousAuthorizationStatus,

            CC.IsActive
                AS CurrentAuthorizationStatus,

            @RelationshipCreated
                AS RelationshipCreated,

            @RelationshipUpdated
                AS RelationshipUpdated,

            @AuthorizedCustomerCount
                AS AuthorizedCustomerCount,

            @ReservedUsageCount
                AS ReservedUsageCount,

            @UsedUsageCount
                AS UsedUsageCount,

            @ReservedUsageCount + @UsedUsageCount
                AS ConsumedUsageCount,

            CAST
            (
                CASE

                    WHEN C.IsCustomerRestricted = 1

                         AND CC.IsActive = 0

                         AND @ReservedUsageCount > 0

                        THEN 1

                    ELSE 0

                END

                AS BIT

            ) AS RequiresOrderDiscountReview,

            CC.AssignedByUserId,

            @AssignedByUserId
                AS ProcessedByUserId,

            CC.AssignedAt,
            CC.UpdatedAt,
            CC.Notes,

            CASE

                WHEN @RelationshipCreated = 1
                    THEN 'CUSTOMER_ASSIGNED'

                WHEN @RelationshipUpdated = 1
                     AND @PreviousIsActive = 0
                     AND CC.IsActive = 1
                    THEN 'AUTHORIZATION_REACTIVATED'

                WHEN @RelationshipUpdated = 1
                     AND @PreviousIsActive = 1
                     AND CC.IsActive = 0
                    THEN 'AUTHORIZATION_DEACTIVATED'

                WHEN @RelationshipUpdated = 1
                    THEN 'AUTHORIZATION_UPDATED'

                ELSE 'NO_CHANGES'

            END AS OperationResult

        INTO #CouponCustomerAssignmentResult

        FROM dbo.CouponCustomers AS CC

        INNER JOIN dbo.Coupons AS C
            ON CC.CouponId = C.CouponId

        INNER JOIN dbo.Discounts AS D
            ON C.DiscountId = D.DiscountId

        WHERE CC.CouponCustomerId =
            @CouponCustomerId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 17. RETURN AUTHORIZATION RESULT
        --------------------------------------------------

        SELECT *
        FROM #CouponCustomerAssignmentResult;

        DROP TABLE #CouponCustomerAssignmentResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_AssignCouponCustomer created successfully.';
GO