USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: CouponCustomers
-- MODULE: Discount & Coupon Management
--------------------------------------------------

CREATE TABLE dbo.CouponCustomers
(
    --------------------------------------------------
    -- PRIMARY KEY
    --------------------------------------------------

    CouponCustomerId INT IDENTITY(1,1) NOT NULL,

    --------------------------------------------------
    -- COUPON REFERENCE
    --------------------------------------------------

    CouponId INT NOT NULL,

    --------------------------------------------------
    -- CUSTOMER REFERENCE
    --------------------------------------------------

    CustomerId INT NOT NULL,

    --------------------------------------------------
    -- ASSIGNMENT STATUS
    --------------------------------------------------

    IsActive BIT NOT NULL

        CONSTRAINT DF_CouponCustomers_IsActive
            DEFAULT (1),

    --------------------------------------------------
    -- ASSIGNMENT INFORMATION
    --------------------------------------------------

    AssignedByUserId INT NULL,

    AssignedAt DATETIME2(0) NOT NULL

        CONSTRAINT DF_CouponCustomers_AssignedAt
            DEFAULT (SYSUTCDATETIME()),

    Notes NVARCHAR(500) NULL,

    UpdatedAt DATETIME2(0) NULL,

    --------------------------------------------------
    -- PRIMARY KEY CONSTRAINT
    --------------------------------------------------

    CONSTRAINT PK_CouponCustomers

        PRIMARY KEY CLUSTERED (CouponCustomerId),

    --------------------------------------------------
    -- UNIQUE CONSTRAINT
    --------------------------------------------------

    CONSTRAINT UQ_CouponCustomers_Coupon_Customer

        UNIQUE
        (
            CouponId,
            CustomerId
        ),

    --------------------------------------------------
    -- COUPON FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponCustomers_Coupons

        FOREIGN KEY (CouponId)

        REFERENCES dbo.Coupons(CouponId),

    --------------------------------------------------
    -- CUSTOMER FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponCustomers_Customers

        FOREIGN KEY (CustomerId)

        REFERENCES dbo.Customers(CustomerId),

    --------------------------------------------------
    -- ASSIGNED USER FOREIGN KEY
    --------------------------------------------------

    CONSTRAINT FK_CouponCustomers_Users

        FOREIGN KEY (AssignedByUserId)

        REFERENCES dbo.Users(UserId),

    --------------------------------------------------
    -- AUDIT DATE VALIDATION
    --------------------------------------------------

    CONSTRAINT CK_CouponCustomers_AuditDates

        CHECK
        (
            UpdatedAt IS NULL

            OR UpdatedAt >= AssignedAt
        )
);

GO

PRINT 'CouponCustomers table created successfully.';
GO