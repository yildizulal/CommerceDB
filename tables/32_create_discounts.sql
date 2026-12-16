USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: Discounts
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.Discounts
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    DiscountId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- DISCOUNT INFORMATION
    --------------------------------------------------

    DiscountCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    DiscountName NVARCHAR(150) NOT NULL,

    Description NVARCHAR(1000) NULL,

    --------------------------------------------------
    -- DISCOUNT CONFIGURATION
    --------------------------------------------------

    DiscountType VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    DiscountScope VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    ApplicationType VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    --------------------------------------------------
    -- FINANCIAL CONFIGURATION
    --------------------------------------------------

    CurrencyCode CHAR(3)
        COLLATE Latin1_General_100_BIN2 NOT NULL

        CONSTRAINT DF_Discounts_CurrencyCode
            DEFAULT ('TRY'),

    DiscountValue DECIMAL(19,2) NOT NULL,

    MinimumOrderAmount DECIMAL(19,2) NOT NULL

        CONSTRAINT DF_Discounts_MinimumOrderAmount
            DEFAULT (0),

    MaximumDiscountAmount DECIMAL(19,2) NULL,

    --------------------------------------------------
    -- USAGE LIMITS
    --------------------------------------------------

    MaximumUsageCount INT NULL,

    MaximumUsagePerCustomer INT NULL,

    --------------------------------------------------
    -- CAMPAIGN VALIDITY
    --------------------------------------------------

    StartDate DATETIME2(0) NOT NULL,

    EndDate DATETIME2(0) NULL,

    --------------------------------------------------
    -- CAMPAIGN MANAGEMENT
    --------------------------------------------------

    Priority INT NOT NULL

        CONSTRAINT DF_Discounts_Priority
            DEFAULT (100),

    IsStackable BIT NOT NULL

        CONSTRAINT DF_Discounts_IsStackable
            DEFAULT (0),

    IsActive BIT NOT NULL

        CONSTRAINT DF_Discounts_IsActive
            DEFAULT (1),

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedByUserId INT NULL,

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_Discounts_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_Discounts
        PRIMARY KEY CLUSTERED (DiscountId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT UQ_Discounts_DiscountCode
        UNIQUE (DiscountCode),

    --------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT FK_Discounts_Users

        FOREIGN KEY (CreatedByUserId)

        REFERENCES dbo.Users(UserId),

    --------------------------------------------------
    -- TEXT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_DiscountCode

        CHECK
        (
            LEN(TRIM(DiscountCode)) > 0

            AND DiscountCode NOT LIKE '%[^A-Z0-9_-]%'

            AND DATALENGTH(DiscountCode)
                = DATALENGTH(TRIM(DiscountCode))
        ),

    CONSTRAINT CK_Discounts_DiscountName

        CHECK
        (
            LEN(TRIM(DiscountName)) > 0
        ),

    --------------------------------------------------
    -- DISCOUNT TYPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_DiscountType

        CHECK
        (
            DiscountType IN
            (
                'PERCENTAGE',
                'FIXED_AMOUNT',
                'FREE_SHIPPING'
            )
        ),

    --------------------------------------------------
    -- DISCOUNT SCOPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_DiscountScope

        CHECK
        (
            DiscountScope IN
            (
                'ORDER',
                'PRODUCT',
                'CATEGORY',
                'BRAND',
                'SHIPPING'
            )
        ),

    --------------------------------------------------
    -- APPLICATION TYPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_ApplicationType

        CHECK
        (
            ApplicationType IN
            (
                'AUTOMATIC',
                'COUPON'
            )
        ),

    --------------------------------------------------
    -- CURRENCY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_CurrencyCode

        CHECK
        (
            CurrencyCode IN
            (
                'TRY',
                'USD',
                'EUR'
            )
        ),

    --------------------------------------------------
    -- DISCOUNT VALUE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_DiscountValue

        CHECK
        (
            (
                DiscountType = 'PERCENTAGE'

                AND DiscountValue > 0
                AND DiscountValue <= 100
            )

            OR

            (
                DiscountType = 'FIXED_AMOUNT'

                AND DiscountValue > 0
            )

            OR

            (
                DiscountType = 'FREE_SHIPPING'

                AND DiscountValue = 0
            )
        ),

    --------------------------------------------------
    -- DISCOUNT TYPE AND SCOPE CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_Discounts_TypeScopeConsistency

        CHECK
        (
            (
                DiscountType = 'FREE_SHIPPING'

                AND DiscountScope = 'SHIPPING'
            )

            OR

            (
                DiscountType IN
                (
                    'PERCENTAGE',
                    'FIXED_AMOUNT'
                )

                AND DiscountScope IN
                (
                    'ORDER',
                    'PRODUCT',
                    'CATEGORY',
                    'BRAND'
                )
            )
        ),

    --------------------------------------------------
    -- MINIMUM ORDER AMOUNT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_MinimumOrderAmount

        CHECK
        (
            MinimumOrderAmount >= 0
        ),

    --------------------------------------------------
    -- MAXIMUM DISCOUNT AMOUNT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_MaximumDiscountAmount

        CHECK
        (
            MaximumDiscountAmount IS NULL

            OR MaximumDiscountAmount > 0
        ),

    --------------------------------------------------
    -- MAXIMUM DISCOUNT CONFIGURATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_MaximumAmountConsistency

        CHECK
        (
            DiscountType = 'PERCENTAGE'

            OR MaximumDiscountAmount IS NULL
        ),

    --------------------------------------------------
    -- TOTAL USAGE LIMIT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_MaximumUsageCount

        CHECK
        (
            MaximumUsageCount IS NULL

            OR MaximumUsageCount > 0
        ),

    --------------------------------------------------
    -- CUSTOMER USAGE LIMIT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_MaximumUsagePerCustomer

        CHECK
        (
            MaximumUsagePerCustomer IS NULL

            OR MaximumUsagePerCustomer > 0
        ),

    --------------------------------------------------
    -- USAGE LIMIT CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_Discounts_UsageLimitConsistency

        CHECK
        (
            MaximumUsageCount IS NULL

            OR MaximumUsagePerCustomer IS NULL

            OR MaximumUsagePerCustomer
               <= MaximumUsageCount
        ),

    --------------------------------------------------
    -- CAMPAIGN DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_DateRange

        CHECK
        (
            EndDate IS NULL

            OR EndDate > StartDate
        ),

    --------------------------------------------------
    -- PRIORITY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_Priority

        CHECK
        (
            Priority >= 0
        ),

    --------------------------------------------------
    -- AUDIT DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_Discounts_AuditDates

        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= CreatedAt
        )
);

GO

PRINT 'Discounts table created successfully.';
GO