USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_AssignDiscountProduct
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AssignDiscountProduct

    @DiscountId INT,
    @ProductId INT,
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

    DECLARE @TotalAssignedProducts BIGINT;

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

            THROW 55407,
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
            THROW 55401,
                'User is not authorized to assign discount products.',
                1;
        END;

        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @DiscountId IS NULL
           OR @DiscountId <= 0
        BEGIN
            THROW 55402,
                'Invalid discount identifier.',
                1;
        END;

        IF @ProductId IS NULL
           OR @ProductId <= 0
        BEGIN
            THROW 55403,
                'Invalid product identifier.',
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
            THROW 55404,
                'Discount campaign does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 04. VALIDATE DISCOUNT SCOPE
        --------------------------------------------------

        IF @DiscountScope <> 'PRODUCT'
        BEGIN
            THROW 55405,
                'Products can only be assigned to PRODUCT scope discounts.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE PRODUCT
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Products
                WITH (HOLDLOCK)

            WHERE ProductId = @ProductId
        )
        BEGIN
            THROW 55406,
                'Product does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 06. CHECK EXISTING RELATIONSHIP
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DiscountProducts
                WITH (UPDLOCK, HOLDLOCK)

            WHERE DiscountId = @DiscountId

              AND ProductId = @ProductId
        )
        BEGIN

            --------------------------------------------------
            -- 07. CREATE PRODUCT RELATIONSHIP
            --------------------------------------------------

            INSERT INTO dbo.DiscountProducts
            (
                DiscountId,
                ProductId
            )
            VALUES
            (
                @DiscountId,
                @ProductId
            );

            SET @RelationshipCreated = 1;

        END;

        --------------------------------------------------
        -- 08. CALCULATE TOTAL ASSIGNED PRODUCTS
        --------------------------------------------------

        SELECT
            @TotalAssignedProducts = COUNT_BIG(*)

        FROM dbo.DiscountProducts

        WHERE DiscountId = @DiscountId;

        --------------------------------------------------
        -- 09. CAPTURE RESULT
        --------------------------------------------------

        SELECT
            DP.DiscountProductId,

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

            P.ProductId,
            P.ProductName,
            P.SalePrice,
            P.DiscountPrice,

            @RelationshipCreated
                AS RelationshipCreated,

            @TotalAssignedProducts
                AS TotalAssignedProducts,

            @AssignedByUserId
                AS AssignedByUserId,

            DP.CreatedAt,

            CASE

                WHEN @RelationshipCreated = 1
                    THEN 'PRODUCT_ASSIGNED'

                ELSE 'ALREADY_ASSIGNED'

            END AS OperationResult

        INTO #AssignmentResult

        FROM dbo.DiscountProducts AS DP

        INNER JOIN dbo.Discounts AS D
            ON DP.DiscountId = D.DiscountId

        INNER JOIN dbo.Products AS P
            ON DP.ProductId = P.ProductId

        WHERE DP.DiscountId = @DiscountId

          AND DP.ProductId = @ProductId;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 10. RETURN ASSIGNMENT RESULT
        --------------------------------------------------

        SELECT *
        FROM #AssignmentResult;

        DROP TABLE #AssignmentResult;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_AssignDiscountProduct created successfully.';
GO