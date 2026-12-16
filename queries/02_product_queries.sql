-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Advanced Product Queries
-- =============================================

USE CommerceDB;
GO

-- QUERY 1: Product catalog

SELECT
    P.ProductId,
    P.ProductName,
    P.SKU,
    C.CategoryName,
    B.BrandName,
    P.CostPrice,
    P.SalePrice,
    P.DiscountPrice,

    COALESCE(
        P.DiscountPrice,
        P.SalePrice
    ) AS CurrentPrice,

    PI.ImageUrl AS PrimaryImage,

    P.IsFeatured,
    P.IsActive

FROM dbo.Products AS P

INNER JOIN dbo.Categories AS C
    ON P.CategoryId = C.CategoryId

LEFT JOIN dbo.Brands AS B
    ON P.BrandId = B.BrandId

OUTER APPLY
(
    SELECT TOP (1)
        I.ImageUrl

    FROM dbo.ProductImages AS I

    WHERE I.ProductId = P.ProductId
      AND I.IsPrimary = 1
      AND I.IsActive = 1

    ORDER BY I.ProductImageId

) AS PI

ORDER BY P.ProductName;
GO

-- QUERY 2: Recursive category hierarchy

;WITH CategoryHierarchy AS
(
    -- Root categories

    SELECT
        CategoryId,
        ParentCategoryId,
        CategoryName,

        0 AS CategoryLevel,

        CAST(
            CategoryName AS NVARCHAR(MAX)
        ) AS CategoryPath

    FROM dbo.Categories

    WHERE ParentCategoryId IS NULL

    UNION ALL

    -- Child categories

    SELECT
        C.CategoryId,
        C.ParentCategoryId,
        C.CategoryName,

        CH.CategoryLevel + 1,

        CAST(
            CONCAT(
                CH.CategoryPath,
                N' > ',
                C.CategoryName
            ) AS NVARCHAR(MAX)
        )

    FROM dbo.Categories AS C

    INNER JOIN CategoryHierarchy AS CH
        ON C.ParentCategoryId = CH.CategoryId
)

SELECT
    CategoryId,
    ParentCategoryId,
    CategoryLevel,

    CONCAT(
        REPLICATE(N'    ', CategoryLevel),
        CategoryName
    ) AS CategoryTree,

    CategoryPath

FROM CategoryHierarchy

ORDER BY CategoryPath

OPTION (MAXRECURSION 100);
GO

-- QUERY 3: Product profitability analysis

;WITH ProductPricing AS
(
    SELECT
        ProductId,
        ProductName,
        CostPrice,
        SalePrice,
        DiscountPrice,

        COALESCE(
            DiscountPrice,
            SalePrice
        ) AS CurrentPrice

    FROM dbo.Products
)

SELECT
    ProductId,
    ProductName,
    CostPrice,
    SalePrice,
    DiscountPrice,
    CurrentPrice,

    CurrentPrice - CostPrice AS GrossProfit,

    CAST(
        (
            (CurrentPrice - CostPrice) * 100.0
        ) / NULLIF(CurrentPrice, 0)

        AS DECIMAL(10, 2)

    ) AS ProfitMarginPercent,

    CASE

        WHEN CurrentPrice < CostPrice
            THEN 'Loss'

        WHEN CurrentPrice = CostPrice
            THEN 'Break Even'

        ELSE 'Profitable'

    END AS ProfitStatus

FROM ProductPricing

ORDER BY GrossProfit DESC;
GO

-- QUERY 4: Category based product ranking

;WITH ProductPrices AS
(
    SELECT
        P.ProductId,
        P.ProductName,
        C.CategoryId,
        C.CategoryName,

        COALESCE(
            P.DiscountPrice,
            P.SalePrice
        ) AS CurrentPrice

    FROM dbo.Products AS P

    INNER JOIN dbo.Categories AS C
        ON P.CategoryId = C.CategoryId

    WHERE P.IsActive = 1
)

SELECT
    ProductId,
    ProductName,
    CategoryName,
    CurrentPrice,

    ROW_NUMBER() OVER
    (
        PARTITION BY CategoryId
        ORDER BY CurrentPrice DESC, ProductId
    ) AS RowNumber,

    DENSE_RANK() OVER
    (
        PARTITION BY CategoryId
        ORDER BY CurrentPrice DESC
    ) AS PriceRank

FROM ProductPrices

ORDER BY
    CategoryName,
    PriceRank,
    ProductId;
GO

-- QUERY 5: Category product statistics

SELECT
    C.CategoryId,
    C.CategoryName,

    COUNT(P.ProductId) AS TotalProducts,

    SUM(
        CASE
            WHEN P.IsActive = 1 THEN 1
            ELSE 0
        END
    ) AS ActiveProducts,

    SUM(
        CASE
            WHEN P.IsActive = 0 THEN 1
            ELSE 0
        END
    ) AS InactiveProducts,

    MIN(
        COALESCE(P.DiscountPrice, P.SalePrice)
    ) AS MinimumPrice,

    MAX(
        COALESCE(P.DiscountPrice, P.SalePrice)
    ) AS MaximumPrice,

    CAST(
        AVG(
            COALESCE(P.DiscountPrice, P.SalePrice)
        ) AS DECIMAL(18, 2)
    ) AS AveragePrice

FROM dbo.Categories AS C

LEFT JOIN dbo.Products AS P
    ON C.CategoryId = P.CategoryId

GROUP BY
    C.CategoryId,
    C.CategoryName

ORDER BY TotalProducts DESC, C.CategoryName;
GO

-- QUERY 6: Brand product summary

SELECT
    B.BrandId,
    B.BrandName,

    COUNT(P.ProductId) AS TotalProducts,

    CAST(
        AVG(P.SalePrice)
        AS DECIMAL(18, 2)
    ) AS AverageSalePrice,

    STRING_AGG(
        CAST(P.ProductName AS NVARCHAR(MAX)),
        N', '
    ) WITHIN GROUP
    (
        ORDER BY P.ProductName
    ) AS ProductList

FROM dbo.Brands AS B

LEFT JOIN dbo.Products AS P
    ON B.BrandId = P.BrandId

GROUP BY
    B.BrandId,
    B.BrandName

ORDER BY TotalProducts DESC, B.BrandName;
GO

-- QUERY 7: Product discount analysis

SELECT
    ProductId,
    ProductName,
    SalePrice,
    DiscountPrice,

    SalePrice - DiscountPrice AS DiscountAmount,

    CAST(
        (
            (SalePrice - DiscountPrice) * 100.0
        ) / NULLIF(SalePrice, 0)

        AS DECIMAL(10, 2)

    ) AS DiscountPercent

FROM dbo.Products

WHERE DiscountPrice IS NOT NULL
  AND DiscountPrice < SalePrice
  AND IsActive = 1

ORDER BY DiscountPercent DESC;
GO