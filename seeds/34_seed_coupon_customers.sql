USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Seed CouponCustomers
--------------------------------------------------

SET NOCOUNT ON;
SET XACT_ABORT ON;

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;

DECLARE @AdminUserId INT = 1;

--------------------------------------------------
-- SEED DATA
--------------------------------------------------

DECLARE @SeedData TABLE
(
    CouponCode VARCHAR(50)
        COLLATE Latin1_General_100_BIN2 NOT NULL,

    CustomerId INT NOT NULL,

    IsActive BIT NOT NULL,

    Notes NVARCHAR(500) NULL,

    PRIMARY KEY (CouponCode, CustomerId)
);

INSERT INTO @SeedData
(
    CouponCode,
    CustomerId,
    IsActive,
    Notes
)
VALUES

    --------------------------------------------------
    -- VIP CUSTOMER AUTHORIZATION
    --------------------------------------------------

    (
        'VIP25',
        1,
        1,
        N'Exclusive VIP coupon assigned to Emma Wilson.'
    ),

    --------------------------------------------------
    -- SPECIAL VIP AUTHORIZATION
    --------------------------------------------------

    (
        'VIPSPECIAL25',
        2,
        1,
        N'Special VIP coupon assigned to James Miller.'
    ),

    --------------------------------------------------
    -- LOYALTY CUSTOMER AUTHORIZATIONS
    --------------------------------------------------

    (
        'LOYALTY200',
        1,
        1,
        N'Loyalty reward assigned to Emma Wilson.'
    ),

    (
        'LOYALTY200',
        2,
        1,
        N'Loyalty reward assigned to James Miller.'
    ),

    --------------------------------------------------
    -- INACTIVE CUSTOMER AUTHORIZATION
    --------------------------------------------------

    (
        'VIP25',
        2,
        0,
        N'Inactive VIP coupon authorization.'
    );

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- VALIDATE ADMIN USER
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Users
        WHERE UserId = @AdminUserId
    )
    BEGIN
        THROW 55016,
            'Seed user does not exist.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE COUPON REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        LEFT JOIN dbo.Coupons AS C
            ON C.CouponCode = S.CouponCode

        WHERE C.CouponId IS NULL
    )
    BEGIN
        THROW 55017,
            'One or more coupons do not exist.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE CUSTOMER RESTRICTION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        INNER JOIN dbo.Coupons AS C
            ON C.CouponCode = S.CouponCode

        WHERE C.IsCustomerRestricted = 0
    )
    BEGIN
        THROW 55018,
            'Only customer-restricted coupons can be assigned.',
            1;
    END;

    --------------------------------------------------
    -- VALIDATE CUSTOMER REFERENCES
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM @SeedData AS S

        LEFT JOIN dbo.Customers AS CU
            ON CU.CustomerId = S.CustomerId

        WHERE CU.CustomerId IS NULL
    )
    BEGIN
        THROW 55019,
            'One or more customers do not exist.',
            1;
    END;

    --------------------------------------------------
    -- INSERT COUPON CUSTOMER AUTHORIZATIONS
    --------------------------------------------------

    INSERT INTO dbo.CouponCustomers
    (
        CouponId,
        CustomerId,
        IsActive,
        AssignedByUserId,
        Notes
    )
    SELECT
        C.CouponId,
        S.CustomerId,
        S.IsActive,
        @AdminUserId,
        S.Notes

    FROM @SeedData AS S

    INNER JOIN dbo.Coupons AS C
        ON C.CouponCode = S.CouponCode

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.CouponCustomers AS CC

        WHERE CC.CouponId = C.CouponId

          AND CC.CustomerId = S.CustomerId
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        'CouponCustomers seed completed. Inserted records: ',
        @InsertedCount
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO