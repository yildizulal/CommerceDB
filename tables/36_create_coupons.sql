USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: Coupons
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.Coupons
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CouponId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- DISCOUNT REFERENCE
    --------------------------------------------------

    DiscountId INT NOT NULL,

    --------------------------------------------------
    -- COUPON INFORMATION
    --------------------------------------------------

    CouponCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CouponName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(1000) NULL,

    --------------------------------------------------
    -- USAGE LIMITS
    --------------------------------------------------

    MaximumUsageCount INT NULL,

    MaximumUsagePerCustomer INT NULL,

    --------------------------------------------------
    -- CUSTOMER RESTRICTIONS
    --------------------------------------------------

    IsCustomerRestricted BIT NOT NULL

        CONSTRAINT DF_Coupons_IsCustomerRestricted
            DEFAULT (0),

    IsFirstOrderOnly BIT NOT NULL

        CONSTRAINT DF_Coupons_IsFirstOrderOnly
            DEFAULT (0),

    --------------------------------------------------
    -- COUPON VALIDITY
    --------------------------------------------------

    StartDate DATETIME2(0) NOT NULL,

    EndDate DATETIME2(0) NULL,

    --------------------------------------------------
    -- COUPON STATUS
    --------------------------------------------------

    IsActive BIT NOT NULL

        CONSTRAINT DF_Coupons_IsActive
            DEFAULT (1),

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedByUserId INT NULL,

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_Coupons_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_Coupons

        PRIMARY KEY CLUSTERED (CouponId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT UQ_Coupons_CouponCode

        UNIQUE (CouponCode),

    CONSTRAINT UQ_Coupons_Coupon_Discount

        UNIQUE
        (
            CouponId,
            DiscountId
        ),

    --------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT FK_Coupons_Discounts

        FOREIGN KEY (DiscountId)

        REFERENCES dbo.Discounts(DiscountId),

    CONSTRAINT FK_Coupons_Users

        FOREIGN KEY (CreatedByUserId)

        REFERENCES dbo.Users(UserId),

    --------------------------------------------------
    -- COUPON CODE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_CouponCode

        CHECK
        (
            LEN(TRIM(CouponCode)) > 0

            AND CouponCode NOT LIKE '%[^A-Z0-9_-]%'

            AND DATALENGTH(CouponCode)
                = DATALENGTH(TRIM(CouponCode))
        ),

    --------------------------------------------------
    -- COUPON NAME VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_CouponName

        CHECK
        (
            LEN(TRIM(CouponName)) > 0
        ),

    --------------------------------------------------
    -- TOTAL USAGE LIMIT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_MaximumUsageCount

        CHECK
        (
            MaximumUsageCount IS NULL

            OR MaximumUsageCount > 0
        ),

    --------------------------------------------------
    -- CUSTOMER USAGE LIMIT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_MaximumUsagePerCustomer

        CHECK
        (
            MaximumUsagePerCustomer IS NULL

            OR MaximumUsagePerCustomer > 0
        ),

    --------------------------------------------------
    -- USAGE LIMIT CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_Coupons_UsageLimitConsistency

        CHECK
        (
            MaximumUsageCount IS NULL

            OR MaximumUsagePerCustomer IS NULL

            OR MaximumUsagePerCustomer
               <= MaximumUsageCount
        ),

    --------------------------------------------------
    -- COUPON DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_DateRange

        CHECK
        (
            EndDate IS NULL

            OR EndDate > StartDate
        ),

    --------------------------------------------------
    -- AUDIT DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Coupons_AuditDates

        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'Coupons table created successfully.';
GO