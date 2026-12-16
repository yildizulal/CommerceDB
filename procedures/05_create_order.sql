USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_CreateOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CreateOrder

    @CustomerId INT,

    @CreatedByUserId INT,

    @CurrencyCode CHAR(3) = 'TRY',

    @CustomerNotes NVARCHAR(1000) = NULL,

    @InternalNotes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;

        DECLARE @OrderNumber NVARCHAR(50);

        DECLARE @CustomerUserId INT;

        DECLARE @ChangeSource VARCHAR(20);

        DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

        --------------------------------------------------
        -- 02. CUSTOMER VALIDATION
        --------------------------------------------------

        SELECT

            @CustomerUserId = C.UserId

        FROM dbo.Customers AS C
            WITH (HOLDLOCK)

        INNER JOIN dbo.Users AS U
            WITH (HOLDLOCK)
            ON C.UserId = U.UserId

        WHERE C.CustomerId = @CustomerId

          AND U.IsActive = 1;

        IF @CustomerUserId IS NULL
        BEGIN

            THROW 52001,
                'Customer does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 03. ACTOR VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @CreatedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52002,
                'Order creator does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 04. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CreatedByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @ChangeSource = 'ADMIN';

        END

        ELSE IF @CreatedByUserId = @CustomerUserId
        BEGIN

            SET @ChangeSource = 'CUSTOMER';

        END

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CreatedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52003,
                'User is not authorized to create this order.',
                1;

        END;

        --------------------------------------------------
        -- 05. INTERNAL NOTES VALIDATION
        --------------------------------------------------

        IF @ChangeSource = 'CUSTOMER'
           AND @InternalNotes IS NOT NULL
        BEGIN

            THROW 52004,
                'Customers cannot set internal order notes.',
                1;

        END;

        --------------------------------------------------
        -- 06. CURRENCY VALIDATION
        --------------------------------------------------

        IF @CurrencyCode IS NULL
           OR @CurrencyCode COLLATE Latin1_General_100_BIN2
              NOT IN ('TRY', 'USD', 'EUR')
        BEGIN

            THROW 52005,
                'Invalid currency code.',
                1;

        END;

        --------------------------------------------------
        -- 07. GENERATE UNIQUE ORDER NUMBER
        --------------------------------------------------

        SET @OrderNumber =
            CONCAT
            (
                'ORD-',

                CONVERT(CHAR(8), @Now, 112),

                '-',

                REPLACE
                (
                    CONVERT(VARCHAR(36), NEWID()),
                    '-',
                    ''
                )
            );

        --------------------------------------------------
        -- 08. CREATE ORDER
        --------------------------------------------------

        INSERT INTO dbo.Orders
        (
            OrderNumber,
            CustomerId,
            OrderStatus,
            CurrencyCode,
            Subtotal,
            DiscountAmount,
            TaxAmount,
            ShippingAmount,
            CustomerNotes,
            InternalNotes,
            CreatedByUserId,
            OrderDate,
            CreatedAt
        )
        VALUES
        (
            @OrderNumber,

            @CustomerId,

            'PENDING',

            @CurrencyCode,

            0,

            0,

            0,

            0,

            NULLIF(TRIM(@CustomerNotes), N''),

            NULLIF(TRIM(@InternalNotes), N''),

            @CreatedByUserId,

            @Now,

            @Now
        );

        SET @OrderId =
            CAST(SCOPE_IDENTITY() AS BIGINT);

        --------------------------------------------------
        -- 09. CREATE INITIAL STATUS HISTORY
        --------------------------------------------------

        INSERT INTO dbo.OrderStatusHistory
        (
            OrderId,
            PreviousStatus,
            NewStatus,
            ChangedByUserId,
            ChangeSource,
            Reason,
            Notes,
            CreatedAt
        )
        VALUES
        (
            @OrderId,

            NULL,

            'PENDING',

            @CreatedByUserId,

            @ChangeSource,

            N'Order created.',

            N'Initial order status.',

            @Now
        );

        --------------------------------------------------
        -- 10. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 11. RETURN CREATED ORDER
        --------------------------------------------------

        SELECT

            OrderId,

            OrderNumber,

            CustomerId,

            OrderStatus,

            CurrencyCode,

            Subtotal,

            DiscountAmount,

            TaxAmount,

            ShippingAmount,

            TotalAmount,

            CreatedByUserId,

            OrderDate,

            'SUCCESS' AS ExecutionStatus

        FROM dbo.Orders

        WHERE OrderId = @OrderId;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;

        THROW;

    END CATCH;

END;

GO

