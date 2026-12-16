USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_AssignDiscountBrand
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AssignDiscountBrand

    @DiscountId INT,
    @BrandId INT,
    @AssignedByUserId INT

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

    DECLARE @LockResult INT;

    DECLARE @DiscountScope VARCHAR(20);
    DECLARE @DiscountIsActive BIT;

    DECLARE @RelationshipCreated BIT = 0;

    DECLARE @TotalAssignedBrands BIGINT;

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

            THROW 55607,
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
            THROW 55601,
                'User is not authorized to assign discount brands.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @DiscountId IS NULL
           OR @DiscountId <= 0
        BEGIN
            THROW 55602,
                'Invalid discount identifier.',
                1;
        END;

        IF @BrandId IS NULL
           OR @BrandId <= 0
        BEGIN
            THROW 55603,
                'Invalid brand identifier.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOCK AND LOAD DISCOUNT
        --------------------------------------------------

        SELECT
            @DiscountScope = DiscountScope,
            @DiscountIsActive = IsActive

        FROM dbo.Discounts
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId;

        IF @DiscountScope IS NULL
        BEGIN
            THROW 55604,
                'Discount campaign does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. VALIDATE DISCOUNT SCOPE
        --------------------------------------------------

        IF @DiscountScope <> 'BRAND'
        BEGIN
            THROW 55605,
                'Brands can only be assigned to BRAND scope discounts.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE BRAND
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Brands
                WITH (HOLDLOCK)

            WHERE BrandId = @BrandId
        )
        BEGIN
            THROW 55606,
                'Brand does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 06. CHECK EXISTING RELATIONSHIP
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DiscountBrands
                WITH (UPDLOCK, HOLDLOCK)

            WHERE DiscountId = @DiscountId

              AND BrandId = @BrandId
        )
        BEGIN

            --------------------------------------------------
            -- 07. CREATE BRAND RELATIONSHIP
            --------------------------------------------------

            INSERT INTO dbo.DiscountBrands
            (
                DiscountId,
                BrandId
            )
            VALUES
            (
                @DiscountId,
                @BrandId
            );

            SET @RelationshipCreated = 1;

        END;

        --------------------------------------------------
        -- 08. CALCULATE TOTAL ASSIGNED BRANDS
        --------------------------------------------------

        SELECT
            @TotalAssignedBrands = COUNT_BIG(*)

        FROM dbo.DiscountBrands

        WHERE DiscountId = @DiscountId;

        --------------------------------------------------
        -- 09. CAPTURE RESULT
        --------------------------------------------------

        SELECT
            DB.DiscountBrandId,

            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.DiscountType,
            D.DiscountScope,
            D.ApplicationType,
            D.DiscountValue,
            D.CurrencyCode,
            D.Priority,
            D.IsStackable,

            @DiscountIsActive
                AS DiscountIsActive,

            B.BrandId,
            B.BrandName,
            B.Slug,

            @RelationshipCreated
                AS RelationshipCreated,

            @TotalAssignedBrands
                AS TotalAssignedBrands,

            @AssignedByUserId
                AS AssignedByUserId,

            DB.CreatedAt,

            CASE

                WHEN @RelationshipCreated = 1
                    THEN 'BRAND_ASSIGNED'

                ELSE 'ALREADY_ASSIGNED'

            END AS OperationResult

        INTO #BrandAssignmentResult

        FROM dbo.DiscountBrands AS DB

        INNER JOIN dbo.Discounts AS D
            ON DB.DiscountId = D.DiscountId

        INNER JOIN dbo.Brands AS B
            ON DB.BrandId = B.BrandId

        WHERE DB.DiscountId = @DiscountId

          AND DB.BrandId = @BrandId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 10. RETURN ASSIGNMENT RESULT
        --------------------------------------------------

        SELECT *
        FROM #BrandAssignmentResult;

        DROP TABLE #BrandAssignmentResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_AssignDiscountBrand created successfully.';
GO