USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: DiscountProducts
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.DiscountProducts
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    DiscountProductId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- DISCOUNT REFERENCE
    --------------------------------------------------

    DiscountId INT NOT NULL,

    --------------------------------------------------
    -- PRODUCT REFERENCE
    --------------------------------------------------

    ProductId INT NOT NULL,

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_DiscountProducts_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_DiscountProducts

        PRIMARY KEY CLUSTERED (DiscountProductId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_DiscountProducts_Discount_Product

        UNIQUE
        (
            DiscountId,
            ProductId
        ),

    --------------------------------------------------
    -- DISCOUNT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountProducts_Discounts

        FOREIGN KEY (DiscountId)

        REFERENCES dbo.Discounts(DiscountId),

    --------------------------------------------------
    -- PRODUCT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_DiscountProducts_Products

        FOREIGN KEY (ProductId)

        REFERENCES dbo.Products(ProductId)
);

GO

PRINT 'DiscountProducts table created successfully.';
GO