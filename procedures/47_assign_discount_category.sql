USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_AssignDiscountCategory
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AssignDiscountCategory

    @DiscountId INT,
    @CategoryId INT,
    @AssignedByUserId INT,
    @IncludeSubcategories BIT = 1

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

    DECLARE @PreviousIncludeSubcategories BIT;

    DECLARE @RelationshipCreated BIT = 0;
    DECLARE @RelationshipUpdated BIT = 0;

    DECLARE @TotalAssignedCategories BIGINT;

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

            THROW 55508,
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
            THROW 55501,
                'User is not authorized to assign discount categories.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @DiscountId IS NULL
           OR @DiscountId <= 0
        BEGIN
            THROW 55502,
                'Invalid discount identifier.',
                1;
        END;

        IF @CategoryId IS NULL
           OR @CategoryId <= 0
        BEGIN
            THROW 55503,
                'Invalid category identifier.',
                1;
        END;

        IF @IncludeSubcategories IS NULL
        BEGIN
            THROW 55504,
                'IncludeSubcategories cannot be null.',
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
            THROW 55505,
                'Discount campaign does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. VALIDATE DISCOUNT SCOPE
        --------------------------------------------------

        IF @DiscountScope <> 'CATEGORY'
        BEGIN
            THROW 55506,
                'Categories can only be assigned to CATEGORY scope discounts.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE CATEGORY
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Categories
                WITH (HOLDLOCK)

            WHERE CategoryId = @CategoryId
        )
        BEGIN
            THROW 55507,
                'Category does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 06. LOAD EXISTING RELATIONSHIP
        --------------------------------------------------

        SELECT
            @PreviousIncludeSubcategories =
                IncludeSubcategories

        FROM dbo.DiscountCategories
            WITH (UPDLOCK, HOLDLOCK)

        WHERE DiscountId = @DiscountId

          AND CategoryId = @CategoryId;

        --------------------------------------------------
        -- 07. CREATE CATEGORY RELATIONSHIP
        --------------------------------------------------

        IF @PreviousIncludeSubcategories IS NULL
        BEGIN

            INSERT INTO dbo.DiscountCategories
            (
                DiscountId,
                CategoryId,
                IncludeSubcategories
            )
            VALUES
            (
                @DiscountId,
                @CategoryId,
                @IncludeSubcategories
            );

            SET @RelationshipCreated = 1;

        END;

        --------------------------------------------------
        -- 08. UPDATE EXISTING RELATIONSHIP
        --------------------------------------------------

        ELSE IF @PreviousIncludeSubcategories
                <> @IncludeSubcategories
        BEGIN

            UPDATE dbo.DiscountCategories

            SET
                IncludeSubcategories =
                    @IncludeSubcategories

            WHERE DiscountId = @DiscountId

              AND CategoryId = @CategoryId;

            SET @RelationshipUpdated = 1;

        END;

        --------------------------------------------------
        -- 09. CALCULATE TOTAL ASSIGNED CATEGORIES
        --------------------------------------------------

        SELECT
            @TotalAssignedCategories = COUNT_BIG(*)

        FROM dbo.DiscountCategories

        WHERE DiscountId = @DiscountId;

        --------------------------------------------------
        -- 10. CAPTURE RESULT
        --------------------------------------------------

        SELECT
            DC.DiscountCategoryId,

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

            @DiscountIsActive AS DiscountIsActive,

            C.CategoryId,
            C.CategoryName,
            C.Slug,

            @PreviousIncludeSubcategories
                AS PreviousIncludeSubcategories,

            DC.IncludeSubcategories
                AS CurrentIncludeSubcategories,

            @RelationshipCreated
                AS RelationshipCreated,

            @RelationshipUpdated
                AS RelationshipUpdated,

            @TotalAssignedCategories
                AS TotalAssignedCategories,

            @AssignedByUserId
                AS AssignedByUserId,

            DC.CreatedAt,

            CASE

                WHEN @RelationshipCreated = 1
                    THEN 'CATEGORY_ASSIGNED'

                WHEN @RelationshipUpdated = 1
                    THEN 'CATEGORY_UPDATED'

                ELSE 'ALREADY_ASSIGNED'

            END AS OperationResult

        INTO #CategoryAssignmentResult

        FROM dbo.DiscountCategories AS DC

        INNER JOIN dbo.Discounts AS D
            ON DC.DiscountId = D.DiscountId

        INNER JOIN dbo.Categories AS C
            ON DC.CategoryId = C.CategoryId

        WHERE DC.DiscountId = @DiscountId

          AND DC.CategoryId = @CategoryId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 11. RETURN ASSIGNMENT RESULT
        --------------------------------------------------

        SELECT *
        FROM #CategoryAssignmentResult;

        DROP TABLE #CategoryAssignmentResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_AssignDiscountCategory created successfully.';
GO