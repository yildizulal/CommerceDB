USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: DiscountBrands
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.DiscountBrands
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    DiscountBrandId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- DISCOUNT REFERENCE
    --------------------------------------------------

    DiscountId INT NOT NULL,

    --------------------------------------------------
    -- BRAND REFERENCE
    --------------------------------------------------

    BrandId INT NOT NULL,

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_DiscountBrands_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_DiscountBrands

        PRIMARY KEY CLUSTERED (DiscountBrandId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_DiscountBrands_Discount_Brand

        UNIQUE
        (
            DiscountId,
            BrandId
        ),

    --------------------------------------------------
    -- DISCOUNT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountBrands_Discounts

        FOREIGN KEY (DiscountId)

        REFERENCES dbo.Discounts(DiscountId),

    --------------------------------------------------
    -- BRAND FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountBrands_Brands

        FOREIGN KEY (BrandId)

        REFERENCES dbo.Brands(BrandId)
);

GO

PRINT 'DiscountBrands table created successfully.';
GO