USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: DiscountCategories
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.DiscountCategories
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    DiscountCategoryId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- DISCOUNT REFERENCE
    --------------------------------------------------

    DiscountId INT NOT NULL,

    --------------------------------------------------
    -- CATEGORY REFERENCE
    --------------------------------------------------

    CategoryId INT NOT NULL,

    --------------------------------------------------
    -- CATEGORY CONFIGURATION
    --------------------------------------------------

    IncludeSubcategories BIT NOT NULL

        CONSTRAINT DF_DiscountCategories_IncludeSubcategories
            DEFAULT (1),

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_DiscountCategories_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_DiscountCategories

        PRIMARY KEY CLUSTERED (DiscountCategoryId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_DiscountCategories_Discount_Category

        UNIQUE
        (
            DiscountId,
            CategoryId
        ),

    --------------------------------------------------
    -- DISCOUNT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountCategories_Discounts

        FOREIGN KEY (DiscountId)

        REFERENCES dbo.Discounts(DiscountId),

    --------------------------------------------------
    -- CATEGORY FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountCategories_Categories

        FOREIGN KEY (CategoryId)

        REFERENCES dbo.Categories(CategoryId)
);

GO

PRINT 'DiscountCategories table created successfully.';
GO