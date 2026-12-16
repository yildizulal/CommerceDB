USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_UpdateDiscount
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_UpdateDiscount

    @DiscountId INT,
    @DiscountName NVARCHAR(150),
    @DiscountValue DECIMAL(19,2),
    @StartDate DATETIME2(0),
    @UpdatedByUserId INT,

    @Description NVARCHAR(1000) = NULL,
    @MinimumOrderAmount DECIMAL(19,2) = 0,
    @MaximumDiscountAmount DECIMAL(19,2) = NULL,
    @MaximumUsageCount INT = NULL,
    @MaximumUsagePerCustomer INT = NULL,
    @EndDate DATETIME2(0) = NULL,
    @Priority INT = 100,
    @IsStackable BIT = 0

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

    DECLARE @DiscountType VARCHAR(20);
    DECLARE @IsActive BIT;
    DECLARE @CreatedAt DATETIME2(0);

    DECLARE @ConsumedUsageCount BIGINT;
    DECLARE @HighestCustomerUsage BIGINT;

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

            THROW 55223,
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
            THROW 55201,
                'User is not authorized to update discounts.',
                1;
        END;

        --------------------------------------------------
        -- 02. LOCK AND LOAD DISCOUNT
        --------------------------------------------------

        SELECT
            @DiscountType = DiscountType,
            @IsActive = IsActive,
            @CreatedAt = CreatedAt

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @DiscountType IS NULL
        BEGIN
            THROW 55202,
                'Discount campaign does not exist.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 03. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @DiscountName = TRIM(@DiscountName);

        SET @Description =
            NULLIF(TRIM(@Description), N'');

        --------------------------------------------------
        -- 04. DISCOUNT NAME VALIDATION
        --------------------------------------------------

        IF @DiscountName IS NULL

           OR LEN(@DiscountName) = 0

        BEGIN
            THROW 55203,
                'Discount name is required.',
                1;
        END;

        --------------------------------------------------
        -- 05. DISCOUNT VALUE VALIDATION
        --------------------------------------------------

        IF @DiscountValue IS NULL
        BEGIN
            THROW 55204,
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
            THROW 55205,
                'Invalid percentage discount value.',
                1;
        END;

        IF @DiscountType = 'FIXED_AMOUNT'

           AND @DiscountValue <= 0

        BEGIN
            THROW 55206,
                'Fixed discount amount must be greater than zero.',
                1;
        END;

        IF @DiscountType = 'FREE_SHIPPING'

           AND @DiscountValue <> 0

        BEGIN
            THROW 55207,
                'Free shipping discount value must be zero.',
                1;
        END;

        --------------------------------------------------
        -- 06. MINIMUM ORDER AMOUNT VALIDATION
        --------------------------------------------------

        IF @MinimumOrderAmount IS NULL

           OR @MinimumOrderAmount < 0

        BEGIN
            THROW 55208,
                'Invalid minimum order amount.',
                1;
        END;

        --------------------------------------------------
        -- 07. MAXIMUM DISCOUNT AMOUNT VALIDATION
        --------------------------------------------------

        IF @MaximumDiscountAmount IS NOT NULL

           AND
           (
               @MaximumDiscountAmount <= 0

               OR @DiscountType <> 'PERCENTAGE'
           )
        BEGIN
            THROW 55209,
                'Invalid maximum discount amount.',
                1;
        END;

        --------------------------------------------------
        -- 08. TOTAL USAGE LIMIT VALIDATION
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount <= 0

        BEGIN
            THROW 55210,
                'Maximum usage count must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 09. CUSTOMER USAGE LIMIT VALIDATION
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer <= 0

        BEGIN
            THROW 55211,
                'Customer usage limit must be greater than zero.',
                1;
        END;

        --------------------------------------------------
        -- 10. USAGE LIMIT CONSISTENCY
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               > @MaximumUsageCount

        BEGIN
            THROW 55212,
                'Customer usage limit cannot exceed total usage limit.',
                1;
        END;

        --------------------------------------------------
        -- 11. DATE RANGE VALIDATION
        --------------------------------------------------

        IF @StartDate IS NULL
        BEGIN
            THROW 55213,
                'Campaign start date is required.',
                1;
        END;

        IF @EndDate IS NOT NULL

           AND @EndDate <= @StartDate

        BEGIN
            THROW 55214,
                'Campaign end date must be after start date.',
                1;
        END;

        --------------------------------------------------
        -- 12. ACTIVE CAMPAIGN DATE VALIDATION
        --------------------------------------------------

        IF @IsActive = 1

           AND @EndDate IS NOT NULL

           AND @EndDate <= @Now

        BEGIN
            THROW 55215,
                'Deactivate the campaign before assigning an expired end date.',
                1;
        END;

        --------------------------------------------------
        -- 13. PRIORITY AND STACKING VALIDATION
        --------------------------------------------------

        IF @Priority IS NULL

           OR @Priority < 0

        BEGIN
            THROW 55216,
                'Campaign priority cannot be negative.',
                1;
        END;

        IF @IsStackable IS NULL
        BEGIN
            THROW 55217,
                'Stacking configuration cannot be null.',
                1;
        END;

        --------------------------------------------------
        -- 14. CALCULATE CONSUMED CAMPAIGN USAGE
        --------------------------------------------------

        SELECT
            @ConsumedUsageCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE DiscountId = @DiscountId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        --------------------------------------------------
        -- 15. VALIDATE NEW TOTAL USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsageCount IS NOT NULL

           AND @MaximumUsageCount
               < @ConsumedUsageCount

        BEGIN
            THROW 55218,
                'New usage limit is below consumed campaign usage.',
                1;
        END;

        --------------------------------------------------
        -- 16. CALCULATE HIGHEST CUSTOMER USAGE
        --------------------------------------------------

        SELECT
            @HighestCustomerUsage =
                ISNULL(MAX(S.CustomerUsageCount), 0)

        FROM
        (
            SELECT
                O.CustomerId,

                COUNT_BIG(*) AS CustomerUsageCount

            FROM dbo.OrderDiscounts AS OD

            INNER JOIN dbo.Orders AS O
                ON OD.OrderId = O.OrderId

            WHERE OD.DiscountId = @DiscountId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

            GROUP BY O.CustomerId

        ) AS S;

        --------------------------------------------------
        -- 17. VALIDATE NEW CUSTOMER USAGE LIMIT
        --------------------------------------------------

        IF @MaximumUsagePerCustomer IS NOT NULL

           AND @MaximumUsagePerCustomer
               < @HighestCustomerUsage

        BEGIN
            THROW 55219,
                'New customer usage limit is below existing customer usage.',
                1;
        END;

        --------------------------------------------------
        -- 18. VALIDATE COUPON USAGE LIMITS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Coupons AS C

            WHERE C.DiscountId = @DiscountId

              AND
              (
                  (
                      @MaximumUsageCount IS NOT NULL

                      AND
                      (
                          C.MaximumUsageCount IS NULL

                          OR C.MaximumUsageCount
                              > @MaximumUsageCount
                      )
                  )

                  OR

                  (
                      @MaximumUsagePerCustomer IS NOT NULL

                      AND
                      (
                          C.MaximumUsagePerCustomer IS NULL

                          OR C.MaximumUsagePerCustomer
                              > @MaximumUsagePerCustomer
                      )
                  )
              )
        )
        BEGIN
            THROW 55220,
                'New campaign limits conflict with existing coupon limits.',
                1;
        END;

        --------------------------------------------------
        -- 19. VALIDATE COUPON DATE RANGES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Coupons AS C

            WHERE C.DiscountId = @DiscountId

              AND
              (
                  C.StartDate < @StartDate

                  OR

                  (
                      @EndDate IS NOT NULL

                      AND
                      (
                          C.EndDate IS NULL

                          OR C.EndDate > @EndDate
                      )
                  )
              )
        )
        BEGIN
            THROW 55221,
                'New campaign dates conflict with existing coupon dates.',
                1;
        END;

        --------------------------------------------------
        -- 20. VALIDATE AUDIT TIMESTAMP
        --------------------------------------------------

        IF @Now < @CreatedAt
        BEGIN
            THROW 55222,
                'Update timestamp cannot precede creation timestamp.',
                1;
        END;

        --------------------------------------------------
        -- 21. UPDATE DISCOUNT
        --------------------------------------------------

        UPDATE dbo.Discounts

        SET
            DiscountName = @DiscountName,
            Description = @Description,
            DiscountValue = @DiscountValue,
            MinimumOrderAmount = @MinimumOrderAmount,
            MaximumDiscountAmount = @MaximumDiscountAmount,
            MaximumUsageCount = @MaximumUsageCount,
            MaximumUsagePerCustomer = @MaximumUsagePerCustomer,
            StartDate = @StartDate,
            EndDate = @EndDate,
            Priority = @Priority,
            IsStackable = @IsStackable,
            UpdatedAt = @Now

        WHERE DiscountId = @DiscountId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 22. RETURN UPDATED DISCOUNT
        --------------------------------------------------

        SELECT
            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.Description,
            D.DiscountType,
            D.DiscountScope,
            D.ApplicationType,
            D.CurrencyCode,
            D.DiscountValue,
            D.MinimumOrderAmount,
            D.MaximumDiscountAmount,
            D.MaximumUsageCount,
            D.MaximumUsagePerCustomer,
            D.StartDate,
            D.EndDate,
            D.Priority,
            D.IsStackable,
            D.IsActive,
            D.CreatedByUserId,
            D.CreatedAt,
            D.UpdatedAt,

            @UpdatedByUserId AS UpdatedByUserId,

            @ConsumedUsageCount AS ConsumedUsageCount,

            @HighestCustomerUsage AS HighestCustomerUsage,

            CASE

                WHEN D.MaximumUsageCount IS NULL
                    THEN NULL

                ELSE
                    D.MaximumUsageCount
                    - @ConsumedUsageCount

            END AS RemainingUsageCount,

            CASE

                WHEN D.IsActive = 0
                    THEN 'INACTIVE'

                WHEN D.StartDate > @Now
                    THEN 'UPCOMING'

                WHEN D.EndDate IS NOT NULL
                     AND D.EndDate <= @Now
                    THEN 'EXPIRED'

                ELSE 'ACTIVE'

            END AS CampaignStatus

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

PRINT 'usp_UpdateDiscount created successfully.';
GO