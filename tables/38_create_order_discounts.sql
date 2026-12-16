USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: OrderDiscounts
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.OrderDiscounts
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    OrderDiscountId BIGINT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- REFERENCES
    --------------------------------------------------

    OrderId BIGINT NOT NULL,

    DiscountId INT NOT NULL,

    CouponId INT NULL,

    --------------------------------------------------
    -- DISCOUNT SNAPSHOT
    --------------------------------------------------

    DiscountCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    DiscountName NVARCHAR(150) NOT NULL,

    CouponCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NULL,

    DiscountType VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    DiscountScope VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    ApplicationType VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    DiscountValue DECIMAL(19,2) NOT NULL,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    CurrencyCode CHAR(3)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    EligibleAmount DECIMAL(19,2) NOT NULL,

    ProductDiscountAmount DECIMAL(19,2) NOT NULL

        CONSTRAINT DF_OrderDiscounts_ProductDiscountAmount
            DEFAULT (0),

    ShippingDiscountAmount DECIMAL(19,2) NOT NULL

        CONSTRAINT DF_OrderDiscounts_ShippingDiscountAmount
            DEFAULT (0),

    TotalDiscountAmount AS
    (
        CAST
        (
            ProductDiscountAmount
            + ShippingDiscountAmount

            AS DECIMAL(19,2)
        )
    ) PERSISTED,

    --------------------------------------------------
    -- APPLICATION STATUS
    --------------------------------------------------

    DiscountStatus VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL

        CONSTRAINT DF_OrderDiscounts_DiscountStatus
            DEFAULT ('APPLIED'),

    ApplicationOrder INT NOT NULL

        CONSTRAINT DF_OrderDiscounts_ApplicationOrder
            DEFAULT (1),

    --------------------------------------------------
    -- USER REFERENCES
    --------------------------------------------------

    AppliedByUserId INT NULL,

    ReleasedByUserId INT NULL,

    --------------------------------------------------
    -- LIFECYCLE INFORMATION
    --------------------------------------------------

    AppliedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_OrderDiscounts_AppliedAt
            DEFAULT (SYSUTCDATETIME()),

    ConfirmedAt DATETIME2(0) NULL,

    ReleasedAt DATETIME2(0) NULL,

    ReleaseReason NVARCHAR(500) NULL,

    UpdatedAt DATETIME2(0) NULL,

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_OrderDiscounts

        PRIMARY KEY CLUSTERED (OrderDiscountId),

    --------------------------------------------------
    -- COMPOSITE UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_OrderDiscounts_Reference

        UNIQUE
        (
            OrderDiscountId,
            OrderId,
            DiscountId
        ),

    --------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    --------------------------------------------------

    CONSTRAINT FK_OrderDiscounts_Orders

        FOREIGN KEY (OrderId)

        REFERENCES dbo.Orders(OrderId),

    CONSTRAINT FK_OrderDiscounts_Discounts

        FOREIGN KEY (DiscountId)

        REFERENCES dbo.Discounts(DiscountId),

    CONSTRAINT FK_OrderDiscounts_Coupons

        FOREIGN KEY
        (
            CouponId,
            DiscountId
        )

        REFERENCES dbo.Coupons
        (
            CouponId,
            DiscountId
        ),

    CONSTRAINT FK_OrderDiscounts_AppliedByUser

        FOREIGN KEY (AppliedByUserId)

        REFERENCES dbo.Users(UserId),

    CONSTRAINT FK_OrderDiscounts_ReleasedByUser

        FOREIGN KEY (ReleasedByUserId)

        REFERENCES dbo.Users(UserId),

    --------------------------------------------------
    -- SNAPSHOT VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_DiscountCode

        CHECK
        (
            LEN(TRIM(DiscountCode)) > 0
            AND DiscountCode NOT LIKE '%[^A-Z0-9_-]%'
            AND DATALENGTH(DiscountCode)
                = DATALENGTH(TRIM(DiscountCode))
        ),

    CONSTRAINT CK_OrderDiscounts_DiscountName

        CHECK
        (
            LEN(TRIM(DiscountName)) > 0
        ),

    CONSTRAINT CK_OrderDiscounts_CouponCode

        CHECK
        (
            CouponCode IS NULL

            OR
            (
                LEN(TRIM(CouponCode)) > 0
                AND CouponCode NOT LIKE '%[^A-Z0-9_-]%'
                AND DATALENGTH(CouponCode)
                    = DATALENGTH(TRIM(CouponCode))
            )
        ),

    --------------------------------------------------
    -- DISCOUNT TYPE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_DiscountType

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

    CONSTRAINT CK_OrderDiscounts_DiscountScope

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

    CONSTRAINT CK_OrderDiscounts_ApplicationType

        CHECK
        (
            ApplicationType IN
            (
                'AUTOMATIC',
                'COUPON'
            )
        ),

    --------------------------------------------------
    -- COUPON CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_CouponConsistency

        CHECK
        (
            (
                ApplicationType = 'AUTOMATIC'

                AND CouponId IS NULL

                AND CouponCode IS NULL
            )

            OR

            (
                ApplicationType = 'COUPON'

                AND CouponId IS NOT NULL

                AND CouponCode IS NOT NULL
            )
        ),

    --------------------------------------------------
    -- DISCOUNT VALUE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_DiscountValue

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
    -- CURRENCY VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_CurrencyCode

        CHECK
        (
            CurrencyCode IN ('TRY', 'USD', 'EUR')
        ),

    --------------------------------------------------
    -- FINANCIAL VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_EligibleAmount

        CHECK
        (
            EligibleAmount > 0
        ),

    CONSTRAINT CK_OrderDiscounts_DiscountAmounts

        CHECK
        (
            ProductDiscountAmount >= 0

            AND ShippingDiscountAmount >= 0

            AND TotalDiscountAmount > 0

            AND TotalDiscountAmount <= EligibleAmount
        ),

    --------------------------------------------------
    -- SCOPE AND AMOUNT CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_ScopeConsistency

        CHECK
        (
            (
                DiscountScope = 'SHIPPING'

                AND DiscountType = 'FREE_SHIPPING'

                AND ProductDiscountAmount = 0

                AND ShippingDiscountAmount = EligibleAmount
            )

            OR

            (
                DiscountScope IN
                (
                    'ORDER',
                    'PRODUCT',
                    'CATEGORY',
                    'BRAND'
                )

                AND DiscountType IN
                (
                    'PERCENTAGE',
                    'FIXED_AMOUNT'
                )

                AND ProductDiscountAmount > 0

                AND ShippingDiscountAmount = 0
            )
        ),

    --------------------------------------------------
    -- FIXED DISCOUNT LIMIT
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_FixedAmount

        CHECK
        (
            DiscountType <> 'FIXED_AMOUNT'

            OR TotalDiscountAmount <= DiscountValue
        ),

    --------------------------------------------------
    -- APPLICATION ORDER VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_ApplicationOrder

        CHECK
        (
            ApplicationOrder > 0
        ),

    --------------------------------------------------
    -- STATUS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_DiscountStatus

        CHECK
        (
            DiscountStatus IN
            (
                'APPLIED',
                'CONFIRMED',
                'RELEASED'
            )
        ),

    --------------------------------------------------
    -- STATUS CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_StatusConsistency

        CHECK
        (
            (
                DiscountStatus = 'APPLIED'

                AND ConfirmedAt IS NULL

                AND ReleasedAt IS NULL

                AND ReleasedByUserId IS NULL

                AND ReleaseReason IS NULL
            )

            OR

            (
                DiscountStatus = 'CONFIRMED'

                AND ConfirmedAt IS NOT NULL

                AND ReleasedAt IS NULL

                AND ReleasedByUserId IS NULL

                AND ReleaseReason IS NULL
            )

            OR

            (
                DiscountStatus = 'RELEASED'

                AND ReleasedAt IS NOT NULL

                AND ReleaseReason IS NOT NULL

                AND LEN(TRIM(ReleaseReason)) > 0
            )
        ),

    --------------------------------------------------
    -- LIFECYCLE DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_OrderDiscounts_LifecycleDates

        CHECK
        (
            (
                ConfirmedAt IS NULL

                OR ConfirmedAt >= AppliedAt
            )

            AND

            (
                ReleasedAt IS NULL

                OR ReleasedAt >= AppliedAt
            )

            AND

            (
                ReleasedAt IS NULL

                OR ConfirmedAt IS NULL

                OR ReleasedAt >= ConfirmedAt
            )

            AND

            (
                UpdatedAt IS NULL

                OR
                (
                    UpdatedAt >= AppliedAt

                    AND
                    (
                        ConfirmedAt IS NULL
                        OR UpdatedAt >= ConfirmedAt
                    )

                    AND
                    (
                        ReleasedAt IS NULL
                        OR UpdatedAt >= ReleasedAt
                    )
                )
            )
        )
);

GO

PRINT 'OrderDiscounts table created successfully.';
GO