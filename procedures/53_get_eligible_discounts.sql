USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- PROCEDURE: usp_GetEligibleDiscounts
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetEligibleDiscounts

    @OrderId BIGINT,
    @RequestedByUserId INT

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

    DECLARE @CustomerId INT;
    DECLARE @CustomerUserId INT;

    DECLARE @OrderStatus VARCHAR(20);
    DECLARE @CurrencyCode CHAR(3);

    DECLARE @OrderNetAmount DECIMAL(19,2);
    DECLARE @ShippingAmount DECIMAL(19,2);

    DECLARE @ExistingDiscountCount BIGINT = 0;
    DECLARE @HasNonStackableDiscount BIT = 0;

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

            THROW 56109,
                'Unable to acquire discount engine lock.',
                1;

        END;

        --------------------------------------------------
        -- 01. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @OrderId <= 0
        BEGIN
            THROW 56101,
                'Invalid order identifier.',
                1;
        END;

        IF @RequestedByUserId IS NULL
           OR @RequestedByUserId <= 0
        BEGIN
            THROW 56102,
                'Invalid requesting user.',
                1;
        END;

        --------------------------------------------------
        -- 02. LOCK AND LOAD ORDER
        --------------------------------------------------

        SELECT
            @CustomerId = CustomerId,
            @OrderStatus = OrderStatus,
            @CurrencyCode = CurrencyCode,

            @OrderNetAmount =
                Subtotal - DiscountAmount,

            @ShippingAmount = ShippingAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @CustomerId IS NULL
        BEGIN
            THROW 56103,
                'Order does not exist.',
                1;
        END;

        --------------------------------------------------
        -- 03. LOAD CUSTOMER
        --------------------------------------------------

        SELECT
            @CustomerUserId = UserId

        FROM dbo.Customers

        WHERE CustomerId = @CustomerId;

        --------------------------------------------------
        -- 04. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @RequestedByUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56104,
                'Requesting user does not exist or is inactive.',
                1;
        END;

        IF @RequestedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @RequestedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN
            THROW 56105,
                'User is not authorized to view discounts for this order.',
                1;
        END;

        --------------------------------------------------
        -- 05. VALIDATE CUSTOMER ACCOUNT
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @CustomerUserId

              AND IsActive = 1
        )
        BEGIN
            THROW 56106,
                'Customer account is inactive.',
                1;
        END;

        --------------------------------------------------
        -- 06. VALIDATE ORDER STATUS
        --------------------------------------------------

        IF @OrderStatus <> 'PENDING'
        BEGIN
            THROW 56107,
                'Discounts can only be evaluated for pending orders.',
                1;
        END;

        --------------------------------------------------
        -- 07. VALIDATE ORDER ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId
        )
        BEGIN
            THROW 56108,
                'Order does not contain any items.',
                1;
        END;

        SET @Now = SYSUTCDATETIME();

        --------------------------------------------------
        -- 08. LOAD EXISTING DISCOUNT INFORMATION
        --------------------------------------------------

        SELECT
            @ExistingDiscountCount = COUNT_BIG(*)

        FROM dbo.OrderDiscounts

        WHERE OrderId = @OrderId

          AND DiscountStatus IN
          (
              'APPLIED',
              'CONFIRMED'
          );

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderDiscounts AS OD

            INNER JOIN dbo.Discounts AS D
                ON OD.DiscountId = D.DiscountId

            WHERE OD.OrderId = @OrderId

              AND OD.DiscountStatus IN
              (
                  'APPLIED',
                  'CONFIRMED'
              )

              AND D.IsStackable = 0
        )
        BEGIN

            SET @HasNonStackableDiscount = 1;

        END;

        --------------------------------------------------
        -- 09. IDENTIFY CANDIDATE CAMPAIGNS
        --------------------------------------------------

        SELECT
            D.DiscountId,
            D.DiscountCode,
            D.DiscountName,
            D.Description,

            D.DiscountType,
            D.DiscountScope,
            D.ApplicationType,

            D.DiscountValue,
            D.CurrencyCode,

            D.MinimumOrderAmount,
            D.MaximumDiscountAmount,

            D.MaximumUsageCount,
            D.MaximumUsagePerCustomer,

            D.StartDate,
            D.EndDate,

            D.Priority,
            D.IsStackable

        INTO #CandidateDiscounts

        FROM dbo.Discounts AS D

        WHERE D.IsActive = 1

          AND D.ApplicationType = 'AUTOMATIC'

          AND D.CurrencyCode =
              @CurrencyCode
              COLLATE Latin1_General_100_BIN2

          AND D.StartDate <= @Now

          AND
          (
              D.EndDate IS NULL

              OR D.EndDate > @Now
          )

          AND D.MinimumOrderAmount
              <= @OrderNetAmount

          AND NOT EXISTS
          (
              SELECT 1

              FROM dbo.OrderDiscounts AS OD

              WHERE OD.OrderId = @OrderId

                AND OD.DiscountId = D.DiscountId

                AND OD.DiscountStatus IN
                (
                    'APPLIED',
                    'CONFIRMED'
                )
          )

          AND
          (
              @ExistingDiscountCount = 0

              OR
              (
                  @HasNonStackableDiscount = 0

                  AND D.IsStackable = 1
              )
          );

        --------------------------------------------------
        -- 10. CALCULATE CAMPAIGN USAGE COUNTS
        --------------------------------------------------

        SELECT
            CD.DiscountId,

            COUNT_BIG(OD.OrderDiscountId)
                AS TotalUsageCount,

            COUNT_BIG
            (
                CASE

                    WHEN O.CustomerId = @CustomerId
                        THEN OD.OrderDiscountId

                END
            ) AS CustomerUsageCount

        INTO #DiscountUsageCounts

        FROM #CandidateDiscounts AS CD

        LEFT JOIN dbo.OrderDiscounts AS OD

            ON CD.DiscountId = OD.DiscountId

            AND OD.DiscountStatus IN
            (
                'APPLIED',
                'CONFIRMED'
            )

        LEFT JOIN dbo.Orders AS O

            ON OD.OrderId = O.OrderId

        GROUP BY
            CD.DiscountId;

        --------------------------------------------------
        -- 11. REMOVE CAMPAIGNS WITH EXHAUSTED LIMITS
        --------------------------------------------------

        DELETE CD

        FROM #CandidateDiscounts AS CD

        INNER JOIN #DiscountUsageCounts AS DUC

            ON CD.DiscountId = DUC.DiscountId

        WHERE
        (
            CD.MaximumUsageCount IS NOT NULL

            AND DUC.TotalUsageCount
                >= CD.MaximumUsageCount
        )

        OR
        (
            CD.MaximumUsagePerCustomer IS NOT NULL

            AND DUC.CustomerUsageCount
                >= CD.MaximumUsagePerCustomer
        );

        --------------------------------------------------
        -- 12. PREPARE ORDER ITEM DATA
        --------------------------------------------------

        SELECT
            OI.OrderItemId,
            OI.ProductId,

            P.CategoryId,
            P.BrandId,

            OI.Quantity,

            OI.NetLineAmountAfterCampaign AS NetItemAmount

        INTO #OrderItemData

        FROM dbo.OrderItems AS OI

        INNER JOIN dbo.Products AS P

            ON OI.ProductId = P.ProductId

        WHERE OI.OrderId = @OrderId;

        --------------------------------------------------
        -- 13. CREATE ELIGIBLE ITEM WORK TABLE
        --------------------------------------------------

        CREATE TABLE #EligibleDiscountItems
        (
            DiscountId INT NOT NULL,

            OrderItemId BIGINT NOT NULL,

            EligibleQuantity INT NOT NULL,

            EligibleAmount DECIMAL(19,2) NOT NULL,

            PRIMARY KEY
            (
                DiscountId,
                OrderItemId
            )
        );

        --------------------------------------------------
        -- 14. ORDER SCOPE ELIGIBILITY
        --------------------------------------------------

        INSERT INTO #EligibleDiscountItems
        (
            DiscountId,
            OrderItemId,
            EligibleQuantity,
            EligibleAmount
        )

        SELECT
            CD.DiscountId,
            OI.OrderItemId,
            OI.Quantity,
            OI.NetItemAmount

        FROM #CandidateDiscounts AS CD

        CROSS JOIN #OrderItemData AS OI

        WHERE CD.DiscountScope = 'ORDER'

          AND OI.NetItemAmount > 0;

        --------------------------------------------------
        -- 15. PRODUCT SCOPE ELIGIBILITY
        --------------------------------------------------

        INSERT INTO #EligibleDiscountItems
        (
            DiscountId,
            OrderItemId,
            EligibleQuantity,
            EligibleAmount
        )

        SELECT
            CD.DiscountId,
            OI.OrderItemId,
            OI.Quantity,
            OI.NetItemAmount

        FROM #CandidateDiscounts AS CD

        INNER JOIN dbo.DiscountProducts AS DP

            ON CD.DiscountId = DP.DiscountId

        INNER JOIN #OrderItemData AS OI

            ON DP.ProductId = OI.ProductId

        WHERE CD.DiscountScope = 'PRODUCT'

          AND OI.NetItemAmount > 0;

        --------------------------------------------------
        -- 16. BUILD RECURSIVE CATEGORY TREE
        --------------------------------------------------

        ;WITH EligibleCategoryTree AS
        (
            SELECT
                DC.DiscountId,
                DC.CategoryId,
                DC.IncludeSubcategories,

                CAST
                (
                    '/' +
                    CONVERT(VARCHAR(20), DC.CategoryId)
                    + '/'

                    AS VARCHAR(MAX)

                ) AS CategoryPath

            FROM dbo.DiscountCategories AS DC

            INNER JOIN #CandidateDiscounts AS CD

                ON DC.DiscountId = CD.DiscountId

            WHERE CD.DiscountScope = 'CATEGORY'

            UNION ALL

            SELECT
                ECT.DiscountId,
                C.CategoryId,
                ECT.IncludeSubcategories,

                CAST
                (
                    ECT.CategoryPath
                    + CONVERT(VARCHAR(20), C.CategoryId)
                    + '/'

                    AS VARCHAR(MAX)

                )

            FROM dbo.Categories AS C

            INNER JOIN EligibleCategoryTree AS ECT

                ON C.ParentCategoryId =
                    ECT.CategoryId

            WHERE ECT.IncludeSubcategories = 1

              AND CHARINDEX
              (
                  '/' +
                  CONVERT(VARCHAR(20), C.CategoryId)
                  + '/',

                  ECT.CategoryPath
              ) = 0
        )

        SELECT DISTINCT
            DiscountId,
            CategoryId

        INTO #EligibleCategories

        FROM EligibleCategoryTree

        OPTION (MAXRECURSION 32767);

        --------------------------------------------------
        -- 17. CATEGORY SCOPE ELIGIBILITY
        --------------------------------------------------

        INSERT INTO #EligibleDiscountItems
        (
            DiscountId,
            OrderItemId,
            EligibleQuantity,
            EligibleAmount
        )

        SELECT
            EC.DiscountId,
            OI.OrderItemId,
            OI.Quantity,
            OI.NetItemAmount

        FROM #EligibleCategories AS EC

        INNER JOIN #OrderItemData AS OI

            ON EC.CategoryId = OI.CategoryId

        WHERE OI.NetItemAmount > 0;

        --------------------------------------------------
        -- 18. BRAND SCOPE ELIGIBILITY
        --------------------------------------------------

        INSERT INTO #EligibleDiscountItems
        (
            DiscountId,
            OrderItemId,
            EligibleQuantity,
            EligibleAmount
        )

        SELECT
            CD.DiscountId,
            OI.OrderItemId,
            OI.Quantity,
            OI.NetItemAmount

        FROM #CandidateDiscounts AS CD

        INNER JOIN dbo.DiscountBrands AS DB

            ON CD.DiscountId = DB.DiscountId

        INNER JOIN #OrderItemData AS OI

            ON DB.BrandId = OI.BrandId

        WHERE CD.DiscountScope = 'BRAND'

          AND OI.NetItemAmount > 0;

        --------------------------------------------------
        -- 19. AGGREGATE ELIGIBLE ITEM AMOUNTS
        --------------------------------------------------

        SELECT
            DiscountId,

            COUNT_BIG(*) AS EligibleItemCount,

            SUM
            (
                CONVERT(BIGINT, EligibleQuantity)

            ) AS EligibleQuantity,

            CAST
            (
                SUM(EligibleAmount)

                AS DECIMAL(19,2)

            ) AS EligibleAmount

        INTO #EligibleItemSummary

        FROM #EligibleDiscountItems

        GROUP BY
            DiscountId;

        --------------------------------------------------
        -- 20. PREPARE ELIGIBLE CAMPAIGN SUMMARY
        --------------------------------------------------

        SELECT
            CD.*,

            ISNULL(EIS.EligibleItemCount, 0)
                AS EligibleItemCount,

            ISNULL(EIS.EligibleQuantity, 0)
                AS EligibleQuantity,

            CAST
            (
                CASE

                    WHEN CD.DiscountScope = 'SHIPPING'
                        THEN @ShippingAmount

                    ELSE ISNULL(EIS.EligibleAmount, 0)

                END

                AS DECIMAL(19,2)

            ) AS EligibleAmount,

            DUC.TotalUsageCount,
            DUC.CustomerUsageCount

        INTO #EligibleDiscountSummary

        FROM #CandidateDiscounts AS CD

        INNER JOIN #DiscountUsageCounts AS DUC

            ON CD.DiscountId = DUC.DiscountId

        LEFT JOIN #EligibleItemSummary AS EIS

            ON CD.DiscountId = EIS.DiscountId

        WHERE
        (
            CD.DiscountScope = 'SHIPPING'

            AND @ShippingAmount > 0
        )

        OR
        (
            CD.DiscountScope <> 'SHIPPING'

            AND EIS.EligibleAmount > 0
        );

        --------------------------------------------------
        -- 21. CALCULATE PRELIMINARY DISCOUNT AMOUNTS
        --------------------------------------------------

        SELECT
            EDS.*,

            CAST
            (
                CASE

                    WHEN EDS.DiscountType = 'PERCENTAGE'

                        THEN ROUND
                        (
                            EDS.EligibleAmount
                            *
                            (
                                CAST(EDS.DiscountValue AS DECIMAL(5,2))
                                * 0.01
                            ),

                            2
                        )

                    WHEN EDS.DiscountType = 'FIXED_AMOUNT'

                        THEN EDS.DiscountValue

                    WHEN EDS.DiscountType = 'FREE_SHIPPING'

                        THEN EDS.EligibleAmount

                    ELSE 0

                END

                AS DECIMAL(19,2)

            ) AS PreliminaryDiscountAmount

        INTO #PreliminaryDiscounts

        FROM #EligibleDiscountSummary AS EDS;

        --------------------------------------------------
        -- 22. APPLY MAXIMUM DISCOUNT CAP
        --------------------------------------------------

        SELECT
            PD.*,

            CAST
            (
                CASE

                    WHEN PD.MaximumDiscountAmount
                         IS NOT NULL

                         AND PD.PreliminaryDiscountAmount
                             > PD.MaximumDiscountAmount

                        THEN PD.MaximumDiscountAmount

                    ELSE PD.PreliminaryDiscountAmount

                END

                AS DECIMAL(19,2)

            ) AS CappedDiscountAmount

        INTO #CappedDiscounts

        FROM #PreliminaryDiscounts AS PD;

        --------------------------------------------------
        -- 23. PROTECT ELIGIBLE AMOUNT
        --------------------------------------------------

        SELECT
            CD.*,

            CAST
            (
                CASE

                    WHEN CD.CappedDiscountAmount
                         > CD.EligibleAmount

                        THEN CD.EligibleAmount

                    ELSE CD.CappedDiscountAmount

                END

                AS DECIMAL(19,2)

            ) AS EstimatedDiscountAmount

        INTO #FinalEligibleDiscounts

        FROM #CappedDiscounts AS CD;

        --------------------------------------------------
        -- 24. CAPTURE FINAL RESULT
        --------------------------------------------------

        SELECT

            ROW_NUMBER() OVER
            (
                ORDER BY
                    FED.Priority ASC,

                    FED.EstimatedDiscountAmount DESC,

                    FED.DiscountId ASC

            ) AS RecommendationRank,

            @OrderId AS OrderId,
            @CustomerId AS CustomerId,

            @OrderNetAmount AS OrderNetAmount,
            @ShippingAmount AS ShippingAmount,

            FED.DiscountId,
            FED.DiscountCode,
            FED.DiscountName,
            FED.Description,

            FED.DiscountType,
            FED.DiscountScope,
            FED.ApplicationType,

            FED.DiscountValue,
            FED.CurrencyCode,

            FED.MinimumOrderAmount,
            FED.MaximumDiscountAmount,

            FED.EligibleItemCount,
            FED.EligibleQuantity,
            FED.EligibleAmount,

            CASE

                WHEN FED.DiscountScope = 'SHIPPING'
                    THEN CAST(0 AS DECIMAL(19,2))

                ELSE FED.EstimatedDiscountAmount

            END AS EstimatedProductDiscountAmount,

            CASE

                WHEN FED.DiscountScope = 'SHIPPING'
                    THEN FED.EstimatedDiscountAmount

                ELSE CAST(0 AS DECIMAL(19,2))

            END AS EstimatedShippingDiscountAmount,

            FED.EstimatedDiscountAmount,

            FED.MaximumUsageCount,
            FED.TotalUsageCount,

            CASE

                WHEN FED.MaximumUsageCount IS NULL
                    THEN NULL

                ELSE FED.MaximumUsageCount
                     - FED.TotalUsageCount

            END AS RemainingUsageCount,

            FED.MaximumUsagePerCustomer,
            FED.CustomerUsageCount,

            CASE

                WHEN FED.MaximumUsagePerCustomer IS NULL
                    THEN NULL

                ELSE FED.MaximumUsagePerCustomer
                     - FED.CustomerUsageCount

            END AS RemainingCustomerUsageCount,

            FED.Priority,
            FED.IsStackable,

            @ExistingDiscountCount
                AS ExistingDiscountCount,

            FED.StartDate,
            FED.EndDate,

            CAST(1 AS BIT) AS IsEligible,

            @Now AS EvaluatedAt

        INTO #EligibleDiscountResult

        FROM #FinalEligibleDiscounts AS FED

        WHERE FED.EstimatedDiscountAmount > 0;

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 25. RETURN ELIGIBLE DISCOUNTS
        --------------------------------------------------

        SELECT *

        FROM #EligibleDiscountResult

        ORDER BY
            RecommendationRank;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO

PRINT 'usp_GetEligibleDiscounts created successfully.';
GO