USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_SetOrderAddresses
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_SetOrderAddresses

    @OrderId BIGINT,

    @ShippingAddressId INT,

    @BillingAddressId INT,

    @UpdatedByUserId INT,

    @DeliveryInstructions NVARCHAR(500) = NULL,

    @CompanyName NVARCHAR(200) = NULL,

    @TaxOffice NVARCHAR(100) = NULL,

    @TaxNumber NVARCHAR(50) = NULL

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

        DECLARE @Now DATETIME2(0);

        DECLARE @OrderStatus VARCHAR(20);

        DECLARE @CustomerId INT;

        DECLARE @CustomerUserId INT;

        DECLARE @InsertedAddresses INT = 0;

        DECLARE @UpdatedAddresses INT = 0;

        --------------------------------------------------
        -- 02. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = O.OrderStatus,

            @CustomerId = O.CustomerId,

            @CustomerUserId = C.UserId

        FROM dbo.Orders AS O
            WITH (UPDLOCK, HOLDLOCK)

        INNER JOIN dbo.Customers AS C
            WITH (HOLDLOCK)
            ON O.CustomerId = C.CustomerId

        WHERE O.OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 52301,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'PENDING'
        BEGIN

            THROW 52302,
                'Addresses can only be modified for pending orders.',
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

            WHERE UserId = @UpdatedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52303,
                'User does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 04. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF @UpdatedByUserId <> @CustomerUserId

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.UserRoles AS UR

               INNER JOIN dbo.Roles AS R
                   ON UR.RoleId = R.RoleId

               WHERE UR.UserId = @UpdatedByUserId

                 AND R.RoleName IN
                 (
                     'Admin',
                     'SalesManager'
                 )
           )
        BEGIN

            THROW 52304,
                'User is not authorized to modify this order.',
                1;

        END;

        --------------------------------------------------
        -- 05. SHIPPING ADDRESS VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.CustomerAddresses
                WITH (HOLDLOCK)

            WHERE AddressId = @ShippingAddressId

              AND CustomerId = @CustomerId

              AND AddressType
                  COLLATE Latin1_General_100_CI_AS
                  = N'SHIPPING'
        )
        BEGIN

            THROW 52305,
                'Invalid shipping address for this customer.',
                1;

        END;

        --------------------------------------------------
        -- 06. BILLING ADDRESS VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.CustomerAddresses
                WITH (HOLDLOCK)

            WHERE AddressId = @BillingAddressId

              AND CustomerId = @CustomerId

              AND AddressType
                  COLLATE Latin1_General_100_CI_AS
                  = N'BILLING'
        )
        BEGIN

            THROW 52306,
                'Invalid billing address for this customer.',
                1;

        END;

        --------------------------------------------------
        -- 07. NORMALIZE OPTIONAL PARAMETERS
        --------------------------------------------------

        SET @DeliveryInstructions =
            NULLIF(TRIM(@DeliveryInstructions), N'');

        SET @CompanyName =
            NULLIF(TRIM(@CompanyName), N'');

        SET @TaxOffice =
            NULLIF(TRIM(@TaxOffice), N'');

        SET @TaxNumber =
            NULLIF(TRIM(@TaxNumber), N'');

        --------------------------------------------------
        -- 08. CORPORATE BILLING VALIDATION
        --------------------------------------------------

        IF @CompanyName IS NOT NULL
           AND @TaxNumber IS NULL
        BEGIN

            THROW 52307,
                'Tax number is required for corporate billing.',
                1;

        END;

        IF @CompanyName IS NULL

           AND
           (
               @TaxOffice IS NOT NULL
               OR @TaxNumber IS NOT NULL
           )
        BEGIN

            THROW 52308,
                'Company name is required for corporate tax information.',
                1;

        END;

        --------------------------------------------------
        -- 09. PREPARE ADDRESS SNAPSHOTS
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        DECLARE @AddressSnapshots TABLE
        (
            AddressType VARCHAR(20) PRIMARY KEY,

            SourceAddressId INT NOT NULL,

            RecipientName NVARCHAR(100) NOT NULL,

            Phone NVARCHAR(25) NOT NULL,

            Country NVARCHAR(100) NOT NULL,

            City NVARCHAR(100) NOT NULL,

            District NVARCHAR(100) NULL,

            PostalCode NVARCHAR(20) NULL,

            AddressLine NVARCHAR(500) NOT NULL,

            CompanyName NVARCHAR(200) NULL,

            TaxOffice NVARCHAR(100) NULL,

            TaxNumber NVARCHAR(50) NULL,

            DeliveryInstructions NVARCHAR(500) NULL
        );

        INSERT INTO @AddressSnapshots
        (
            AddressType,
            SourceAddressId,
            RecipientName,
            Phone,
            Country,
            City,
            District,
            PostalCode,
            AddressLine,
            CompanyName,
            TaxOffice,
            TaxNumber,
            DeliveryInstructions
        )
        SELECT

            A.AddressType,

            CA.AddressId,

            CA.RecipientName,

            CA.Phone,

            CA.Country,

            CA.City,

            NULLIF(TRIM(CA.District), N''),

            NULLIF(TRIM(CA.PostalCode), N''),

            CA.AddressLine,

            CASE
                WHEN A.AddressType = 'BILLING'
                    THEN @CompanyName
                ELSE NULL
            END,

            CASE
                WHEN A.AddressType = 'BILLING'
                    THEN @TaxOffice
                ELSE NULL
            END,

            CASE
                WHEN A.AddressType = 'BILLING'
                    THEN @TaxNumber
                ELSE NULL
            END,

            CASE
                WHEN A.AddressType = 'SHIPPING'
                    THEN @DeliveryInstructions
                ELSE NULL
            END

        FROM
        (
            VALUES

                ('SHIPPING', @ShippingAddressId),

                ('BILLING', @BillingAddressId)

        ) AS A (AddressType, SourceAddressId)

        INNER JOIN dbo.CustomerAddresses AS CA
            ON A.SourceAddressId = CA.AddressId

           AND CA.CustomerId = @CustomerId;

        IF
        (
            SELECT COUNT(*)
            FROM @AddressSnapshots
        ) <> 2
        BEGIN

            THROW 52309,
                'Required address snapshots could not be created.',
                1;

        END;

        --------------------------------------------------
        -- 10. UPDATE EXISTING ORDER ADDRESSES
        --------------------------------------------------

        UPDATE OA

        SET

            OA.SourceAddressId = S.SourceAddressId,

            OA.RecipientName = S.RecipientName,

            OA.Phone = S.Phone,

            OA.Country = S.Country,

            OA.City = S.City,

            OA.District = S.District,

            OA.PostalCode = S.PostalCode,

            OA.AddressLine = S.AddressLine,

            OA.CompanyName = S.CompanyName,

            OA.TaxOffice = S.TaxOffice,

            OA.TaxNumber = S.TaxNumber,

            OA.DeliveryInstructions =
                S.DeliveryInstructions

        FROM dbo.OrderAddresses AS OA

        INNER JOIN @AddressSnapshots AS S
            ON OA.AddressType = S.AddressType

        WHERE OA.OrderId = @OrderId;

        SET @UpdatedAddresses = @@ROWCOUNT;

        --------------------------------------------------
        -- 11. INSERT MISSING ORDER ADDRESSES
        --------------------------------------------------

        INSERT INTO dbo.OrderAddresses
        (
            OrderId,
            SourceAddressId,
            AddressType,
            RecipientName,
            Phone,
            Country,
            City,
            District,
            PostalCode,
            AddressLine,
            CompanyName,
            TaxOffice,
            TaxNumber,
            DeliveryInstructions,
            CreatedAt
        )
        SELECT

            @OrderId,

            S.SourceAddressId,

            S.AddressType,

            S.RecipientName,

            S.Phone,

            S.Country,

            S.City,

            S.District,

            S.PostalCode,

            S.AddressLine,

            S.CompanyName,

            S.TaxOffice,

            S.TaxNumber,

            S.DeliveryInstructions,

            @Now

        FROM @AddressSnapshots AS S

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses AS OA
                WITH (UPDLOCK, HOLDLOCK)

            WHERE OA.OrderId = @OrderId

              AND OA.AddressType = S.AddressType
        );

        SET @InsertedAddresses = @@ROWCOUNT;

        --------------------------------------------------
        -- 12. ADDRESS CONSISTENCY VALIDATION
        --------------------------------------------------

        IF
        (
            SELECT COUNT(*)

            FROM dbo.OrderAddresses

            WHERE OrderId = @OrderId
        ) <> 2
        BEGIN

            THROW 52310,
                'Order must contain shipping and billing addresses.',
                1;

        END;

        --------------------------------------------------
        -- 13. UPDATE ORDER HEADER
        --------------------------------------------------

        UPDATE dbo.Orders

        SET UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 14. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 15. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            @OrderId AS OrderId,

            @InsertedAddresses AS InsertedAddresses,

            @UpdatedAddresses AS UpdatedAddresses,

            'SUCCESS' AS ExecutionStatus;

        SELECT

            OA.OrderAddressId,

            O.OrderNumber,

            OA.AddressType,

            OA.SourceAddressId,

            OA.RecipientName,

            OA.Phone,

            OA.Country,

            OA.City,

            OA.District,

            OA.PostalCode,

            OA.AddressLine,

            OA.CompanyName,

            OA.TaxOffice,

            OA.TaxNumber,

            OA.DeliveryInstructions

        FROM dbo.OrderAddresses AS OA

        INNER JOIN dbo.Orders AS O
            ON OA.OrderId = O.OrderId

        WHERE OA.OrderId = @OrderId

        ORDER BY OA.AddressType;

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