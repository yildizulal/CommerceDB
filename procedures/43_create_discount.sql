USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_CreateDiscount
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CreateDiscount

    @DiscountCode VARCHAR(50),
    @DiscountName NVARCHAR(150),
    @DiscountType VARCHAR(20),
    @DiscountScope VARCHAR(20),
    @ApplicationType VARCHAR(20),
    @DiscountValue DECIMAL(19,2),
    @StartDate DATETIME2(0),
    @CreatedByUserId INT,

    @Description NVARCHAR(1000) = NULL,
    @CurrencyCode CHAR(3) = 'TRY',
    @MinimumOrderAmount DECIMAL(19,2) = 0,
    @MaximumDiscountAmount DECIMAL(19,2) = NULL,
    @MaximumUsageCount INT = NULL,
    @MaximumUsagePerCustomer INT = NULL,
    @EndDate DATETIME2(0) = NULL,
    @Priority INT = 100,
    @IsStackable BIT = 0,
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

    DECLARE @DiscountId INT;

    DECLARE @LockResult INT;

    DECLARE @Now DATETIME2(0);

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

            THROW 55124,
                'Unable to acquire discount engine lock.',
                1;

        END;

        SET @Now = SYSUTCDATETIME();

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
            THROW 55101,
                'User is not authorized to create discounts.',
                1;
        END;

        --------------------------------------------------
        -- 02. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @DiscountCode =
            UPPER
            (
                TRIM(@DiscountCode)
                COLLATE Latin1_General_100_CI_AS
            );

        SET @DiscountName = TRIM(@DiscountName);

        SET @Description =
            NULLIF(TRIM(@Description), N'');

        SET @DiscountType =
            UPPER
            (
                TRIM(@DiscountType)
                COLLATE Latin1_General_100_CI_AS
            );

        SET @DiscountScope =
            UPPER
            (
                TRIM(@DiscountScope)
                COLLATE Latin1_General_100_CI_AS
            );

        SET @ApplicationType =
            UPPER
            (
                TRIM(@ApplicationType)
                COLLATE Latin1_General_100_CI_AS
            );

        SET @CurrencyCode =
            UPPER
            (
                TRIM(@CurrencyCode)
                COLLATE Latin1_General_100_CI_AS
            );

        --------------------------------------------------
        -- 03. DISCOUNT CODE VALIDATION
        --------------------------------------------------

        IF @DiscountCode IS NULL

           OR LEN(@DiscountCode) = 0

           OR @DiscountCode
              COLLATE Latin1_General_100_BIN2
              LIKE '%[^A-Z0-9_-]%'

        BEGIN
            THROW 55102,
                'Invalid discount code.',
                1;
        END;

        --------------------------------------------------
        -- 04. DISCOUNT NAME VALIDATION
        --------------------------------------------------

        IF @DiscountName IS NULL

           OR LEN(@DiscountName) = 0

        BEGIN
            THROW 55103,
                'Discount name is required.',
                1;
        END;

        --------------------------------------------------
        -- 05. DUPLICATE DISCOUNT CODE VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Discounts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE DiscountCode =
                @DiscountCode
                COLLATE Latin1_General_100_BIN2
        )
        BEGIN
            THROW 55104,
                'Discount code already exists.',
                1;
        END;

        --------------------------------------------------
        -- 06. DISCOUNT TYPE VALIDATION
        --------------------------------------------------

        IF @DiscountType IS NULL

           OR @DiscountType
              COLLATE Latin1_General_100_BIN2
              NOT IN
              (
                  'PERCENTAGE',
                  'FIXED_AMOUNT',
                  'FREE_SHIPPING'
              )
        BEGIN
            THROW 55105,
                'Invalid discount type.',
                1;
        END;

        --------------------------------------------------
        -- 07. DISCOUNT SCOPE VALIDATION
        --------------------------------------------------

        IF @DiscountScope IS NULL

           OR @DiscountScope
              COLLATE Latin1_General_100_BIN2
              NOT IN
              (
                  'ORDER',
                  'PRODUCT',
                  'CATEGORY',
                  'BRAND',
                  'SHIPPING'
              )
        BEGIN
            THROW 55106,
                'Invalid discount scope.',
                1;
        END;

        --------------------------------------------------
        -- 08. APPLICATION TYPE VALIDATION
        --------------------------------------------------

        IF @ApplicationType IS NULL

           OR @ApplicationType
              COLLATE Latin1_General_100_BIN2
              NOT IN
              (
                  'AUTOMATIC',
                  'COUPON'
              )
        BEGIN
            THROW 55107,
                'Invalid application type.',
                1;
        END;

        --------------------------------------------------
        -- 09. CURRENCY VALIDATION
        --------------------------------------------------

        IF @CurrencyCode IS NULL

           OR @CurrencyCode
              COLLATE Latin1_General_100_BIN2
              NOT IN ('TRY', 'USD', 'EUR')

        BEGIN
            THROW 55108,
                'Unsupported currency code.',
                1;
        END;

        --------------------------------------------------
        -- 10. DISCOUNT VALUE VALIDATION
        --------------------------------------------------

        IF @DiscountValue IS NULL
        BEGIN
            THROW 55109,
                'Discount value is required.',
                1;
        END;

        IF @DiscountType = 'PERCENTAGE'

           AND
           (
               @DiscountValue <= 0

               OR @DiscountValue > 100
           )
        BEGIN
            THROW 55110,
                'Percentage discount must be between 0 and 100.',
                1;
        END;

        IF @DiscountType = 'FIXED_AMOUNT'

           AND @DiscountValue <= 0

        BEGIN
            THROW 55111,
                'Fixed discount amount must be greater than zero.',
                1;
        END;

        IF @DiscountType = 'FREE_SHIPPING'

           AND @DiscountValue <> 0

        BEGIN
            THROW 55112,
                'Free shipping discount value must be zero.',
                1;
        END;

        --------------------------------------------------
        -- 11. DISCOUNT SCOPE CONSISTENCY
        --------------------------------------------------

        IF
        (
            @DiscountType = 'FREE_SHIPPING'

            AND @DiscountScope <> 'SHIPPING'
        )

        OR

        (
            @DiscountType <> 'FREE_SHIPPING'

            AND @DiscountScope = 'SHIPPING'
        )
        BEGIN
            THROW 55113,
                'Discount type and scope are incompatible.',
                1;
        END;

        --------------------------------------------------
        -- 12. MINIMUM ORDER AMOUNT VALIDATION
        --------------------------------------------------

        IF @MinimumOrderAmount IS NULL

           OR @MinimumOrderAmount < 0

        BEGIN
            THROW 55114,
                'Minimum order amount cannot be negative.',
                1;
        END;

        --------------------------------------------------
        -- 13. MAXIMUM DISCOUNT AMOUNT VALIDATION
        --------------------------------------------------

        IF @MaximumDiscountAmount IS NOT NULL

           AND
           (
               @MaximumDiscountAmount <= 0

               OR @DiscountType <> 'PERCENTAGE'
           )
        BEGIN
            THROW 55115,
                'Invalid maximum discount amount.',
                1;
        END;

        --------------------------------------------------
        -- 14. TOTAL USAGE LIMIT VALIDATION
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount <= 0

        BEGIN
            THROW 55116,
                'Maximum usage count must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 15. CUSTOMER USAGE LIMIT VALIDATION
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer <= 0

        BEGIN
            THROW 55117,
                'Customer usage limit must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 16. USAGE LIMIT CONSISTENCY
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               > @MaximumUsageCount

        BEGIN
            THROW 55118,
                'Customer usage limit cannot exceed total usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 17. DATE RANGE VALIDATION
        --------------------------------------------------

        IF @StartDate IS NULL
        BEGIN
            THROW 55119,
                'Campaign start date is required.',
                1;
        END;

        IF @EndDate IS NOT NULL

           AND @EndDate <= @StartDate

        BEGIN
            THROW 55120,
                'Campaign end date must be after start date.',
                1;
        END;

        --------------------------------------------------
        -- 18. EXPIRED ACTIVE CAMPAIGN VALIDATION
        --------------------------------------------------

        IF @IsActive = 1

           AND @EndDate IS NOT NULL

           AND @EndDate <= @Now

        BEGIN
            THROW 55121,
                'An expired campaign cannot be created as active.',
                1;
        END;

        --------------------------------------------------
        -- 19. PRIORITY VALIDATION
        --------------------------------------------------

        IF @Priority IS NULL

           OR @Priority < 0

        BEGIN
            THROW 55122,
                'Campaign priority cannot be negative.',
                1;
        END;

        --------------------------------------------------
        -- 20. STATUS PARAMETER VALIDATION
        --------------------------------------------------

        IF @IsStackable IS NULL

           OR @IsActive IS NULL

        BEGIN
            THROW 55123,
                'Campaign status parameters cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 21. CREATE DISCOUNT
        --------------------------------------------------

        INSERT INTO dbo.Discounts
        (
            DiscountCode,
            DiscountName,
            Description,
            DiscountType,
            DiscountScope,
            ApplicationType,
            CurrencyCode,
            DiscountValue,
            MinimumOrderAmount,
            MaximumDiscountAmount,
            MaximumUsageCount,
            MaximumUsagePerCustomer,
            StartDate,
            EndDate,
            Priority,
            IsStackable,
            IsActive,
            CreatedByUserId,
            CreatedAt
        )
        VALUES
        (
            @DiscountCode,
            @DiscountName,
            @Description,
            @DiscountType,
            @DiscountScope,
            @ApplicationType,
            @CurrencyCode,
            @DiscountValue,
            @MinimumOrderAmount,
            @MaximumDiscountAmount,
            @MaximumUsageCount,
            @MaximumUsagePerCustomer,
            @StartDate,
            @EndDate,
            @Priority,
            @IsStackable,
            @IsActive,
            @CreatedByUserId,
            @Now
        );

        SET @DiscountId =
            CONVERT(INT, SCOPE_IDENTITY());

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 22. RETURN CREATED DISCOUNT
        --------------------------------------------------

        SELECT
            DiscountId,
            DiscountCode,
            DiscountName,
            Description,
            DiscountType,
            DiscountScope,
            ApplicationType,
            CurrencyCode,
            DiscountValue,
            MinimumOrderAmount,
            MaximumDiscountAmount,
            MaximumUsageCount,
            MaximumUsagePerCustomer,
            StartDate,
            EndDate,
            Priority,
            IsStackable,
            IsActive,
            CreatedByUserId,
            CreatedAt,

            CASE

                WHEN IsActive = 0
                    THEN 'INACTIVE'

                WHEN StartDate > @Now
                    THEN 'UPCOMING'

                WHEN EndDate IS NOT NULL
                     AND EndDate <= @Now
                    THEN 'EXPIRED'

                ELSE 'ACTIVE'

            END AS CampaignStatus

        FROM dbo.Discounts

        WHERE DiscountId = @DiscountId;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_CreateDiscount created successfully.';
GO