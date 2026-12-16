USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: CouponUsages
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.CouponUsages
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CouponUsageId BIGINT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- REFERENCES
    --------------------------------------------------

    CouponId INT NOT NULL,

    DiscountId INT NOT NULL,

    CustomerId INT NOT NULL,

    OrderId BIGINT NOT NULL,

    OrderDiscountId BIGINT NOT NULL,

    --------------------------------------------------
    -- USAGE STATUS
    --------------------------------------------------

    UsageStatus VARCHAR(20)
        COLLATE Latin1_General_100_BIN2 NOT NULL

        CONSTRAINT DF_CouponUsages_UsageStatus
            DEFAULT ('RESERVED'),

    --------------------------------------------------
    -- LIFECYCLE INFORMATION
    --------------------------------------------------

    ReservedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_CouponUsages_ReservedAt
            DEFAULT (SYSUTCDATETIME()),

    UsedAt DATETIME2(0) NULL,

    ReleasedAt DATETIME2(0) NULL,

    ReleaseReason NVARCHAR(500) NULL,

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    CreatedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_CouponUsages_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

    UpdatedAt DATETIME2(0) NULL,

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_CouponUsages

        PRIMARY KEY CLUSTERED (CouponUsageId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_CouponUsages_OrderDiscount

        UNIQUE (OrderDiscountId),

    --------------------------------------------------
    -- COUPON AND DISCOUNT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponUsages_Coupons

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

    --------------------------------------------------
    -- CUSTOMER FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponUsages_Customers

        FOREIGN KEY (CustomerId)

        REFERENCES dbo.Customers(CustomerId),

    --------------------------------------------------
    -- ORDER FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponUsages_Orders

        FOREIGN KEY (OrderId)

        REFERENCES dbo.Orders(OrderId),

    --------------------------------------------------
    -- ORDER DISCOUNT FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponUsages_OrderDiscounts

        FOREIGN KEY
        (
            OrderDiscountId,
            OrderId,
            DiscountId
        )

        REFERENCES dbo.OrderDiscounts
        (
            OrderDiscountId,
            OrderId,
            DiscountId
        ),

    --------------------------------------------------
    -- USAGE STATUS VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_CouponUsages_UsageStatus

        CHECK
        (
            UsageStatus IN
            (
                'RESERVED',
                'USED',
                'RELEASED'
            )
        ),

    --------------------------------------------------
    -- STATUS CONSISTENCY
    --------------------------------------------------

    CONSTRAINT CK_CouponUsages_StatusConsistency

        CHECK
        (
            (
                UsageStatus = 'RESERVED'

                AND UsedAt IS NULL

                AND ReleasedAt IS NULL

                AND ReleaseReason IS NULL
            )

            OR

            (
                UsageStatus = 'USED'

                AND UsedAt IS NOT NULL

                AND ReleasedAt IS NULL

                AND ReleaseReason IS NULL
            )

            OR

            (
                UsageStatus = 'RELEASED'

                AND ReleasedAt IS NOT NULL

                AND ReleaseReason IS NOT NULL

                AND LEN(TRIM(ReleaseReason)) > 0
            )
        ),

    --------------------------------------------------
    -- LIFECYCLE DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_CouponUsages_LifecycleDates

        CHECK
        (
            (
                UsedAt IS NULL

                OR UsedAt >= ReservedAt
            )

            AND

            (
                ReleasedAt IS NULL

                OR ReleasedAt >= ReservedAt
            )

            AND

            (
                ReleasedAt IS NULL

                OR UsedAt IS NULL

                OR ReleasedAt >= UsedAt
            )
        ),

    --------------------------------------------------
    -- AUDIT DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_CouponUsages_AuditDates

        CHECK
        (
            CreatedAt >= ReservedAt

            AND

            (
                UpdatedAt IS NULL

                OR
                (
                    UpdatedAt >= CreatedAt

                    AND

                    (
                        UsedAt IS NULL
                        OR UpdatedAt >= UsedAt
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

PRINT 'CouponUsages table created successfully.';
GO