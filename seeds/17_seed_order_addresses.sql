USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

--------------------------------------------------
-- SEED: ORDER ADDRESSES
-- MODULE: ORDER MANAGEMENT
--------------------------------------------------

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. ADDRESS SEED CONFIGURATION
    --------------------------------------------------

    DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

    DECLARE @AddressSeed TABLE
    (
        OrderNumber NVARCHAR(50) PRIMARY KEY,
        ShippingAddressId INT NOT NULL,
        BillingAddressId INT NOT NULL,
        DeliveryInstructions NVARCHAR(500) NULL
    );

    INSERT INTO @AddressSeed
    (
        OrderNumber,
        ShippingAddressId,
        BillingAddressId,
        DeliveryInstructions
    )
    VALUES
    (
        'ORD-0001', 2, 3,
        N'Please deliver during business hours.'
    ),
    (
        'ORD-0002', 4, 5,
        N'Please handle the package with care.'
    ),
    (
        'ORD-0003', 1, 3,
        N'Please contact the recipient before delivery.'
    ),
    (
        'ORD-0004', 4, 5,
        NULL
    ),
    (
        'ORD-0005', 1, 3,
        N'Please deliver to the home address.'
    ),
    (
        'ORD-0006', 4, 5,
        NULL
    ),
    (
        'ORD-0007', 1, 3,
        NULL
    ),
    (
        'ORD-0008', 4, 5,
        N'Separate packages may be delivered.'
    ),
    (
        'ORD-0009', 2, 3,
        N'Please deliver to the office address.'
    ),
    (
        'ORD-0010', 4, 5,
        NULL
    );

    --------------------------------------------------
    -- 02. ORDER VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @AddressSeed AS S

        LEFT JOIN dbo.Orders AS O
            ON S.OrderNumber = O.OrderNumber

        WHERE O.OrderId IS NULL
    )
    BEGIN

        THROW 51201,
            'One or more seed orders were not found.',
            1;

    END;

    --------------------------------------------------
    -- 03. RESOLVE TARGET ADDRESSES
    --------------------------------------------------

    DECLARE @ResolvedAddresses TABLE
    (
        OrderId BIGINT NOT NULL,
        CustomerId INT NOT NULL,
        SourceAddressId INT NOT NULL,
        AddressType VARCHAR(20) NOT NULL,
        DeliveryInstructions NVARCHAR(500) NULL,

        PRIMARY KEY (OrderId, AddressType)
    );

    INSERT INTO @ResolvedAddresses
    (
        OrderId,
        CustomerId,
        SourceAddressId,
        AddressType,
        DeliveryInstructions
    )
    SELECT

        O.OrderId,

        O.CustomerId,

        A.SourceAddressId,

        A.AddressType,

        A.DeliveryInstructions

    FROM @AddressSeed AS S

    INNER JOIN dbo.Orders AS O
        WITH (UPDLOCK, HOLDLOCK)
        ON S.OrderNumber = O.OrderNumber

    CROSS APPLY
    (
        VALUES
        (
            S.ShippingAddressId,
            'SHIPPING',
            S.DeliveryInstructions
        ),
        (
            S.BillingAddressId,
            'BILLING',
            NULL
        )
    ) AS A
    (
        SourceAddressId,
        AddressType,
        DeliveryInstructions
    );

    --------------------------------------------------
    -- 04. DUPLICATE SEED PROTECTION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderAddresses AS OA

        INNER JOIN @ResolvedAddresses AS R
            ON OA.OrderId = R.OrderId
    )
    BEGIN

        IF NOT EXISTS
        (
            SELECT 1

            FROM @ResolvedAddresses AS R

            LEFT JOIN dbo.OrderAddresses AS OA
                ON R.OrderId = OA.OrderId
               AND R.AddressType = OA.AddressType

            WHERE OA.OrderAddressId IS NULL
        )
        BEGIN

            COMMIT TRANSACTION;

            SELECT

                0 AS InsertedOrderAddresses,

                'ALREADY SEEDED' AS ExecutionStatus;

            RETURN;

        END;

        THROW 51202,
            'Partial order address seed data already exists.',
            1;

    END;

    --------------------------------------------------
    -- 05. ORDER STATUS VALIDATION
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN @ResolvedAddresses AS R
            ON O.OrderId = R.OrderId

        WHERE O.OrderStatus <> 'PENDING'
    )
    BEGIN

        THROW 51203,
            'Order addresses can only be seeded for pending orders.',
            1;

    END;

    --------------------------------------------------
-- 06. CUSTOMER ADDRESS VALIDATION
--------------------------------------------------

IF EXISTS
(
    SELECT 1

    FROM @ResolvedAddresses AS R

    LEFT JOIN dbo.CustomerAddresses AS CA
        ON R.SourceAddressId = CA.AddressId

    WHERE CA.AddressId IS NULL

       OR CA.CustomerId <> R.CustomerId

       OR UPPER
       (
           CA.AddressType COLLATE Latin1_General_100_CI_AS
       ) <> R.AddressType
)
BEGIN

    THROW 51204,
        'Invalid customer address ownership or address type.',
        1;

END;

    --------------------------------------------------
    -- 07. INSERT ADDRESS SNAPSHOTS
    --------------------------------------------------

    DECLARE @InsertedOrderAddresses INT;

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

        R.OrderId,

        CA.AddressId,

        R.AddressType,

        CA.RecipientName,

        CA.Phone,

        CA.Country,

        CA.City,

        NULLIF(TRIM(CA.District), N''),

        NULLIF(TRIM(CA.PostalCode), N''),

        CA.AddressLine,

        NULL,

        NULL,

        NULL,

        R.DeliveryInstructions,

        @Now

    FROM @ResolvedAddresses AS R

    INNER JOIN dbo.CustomerAddresses AS CA
        ON R.SourceAddressId = CA.AddressId
       AND R.CustomerId = CA.CustomerId;

    SET @InsertedOrderAddresses = @@ROWCOUNT;

    --------------------------------------------------
    -- 08. INSERT COUNT VALIDATION
    --------------------------------------------------

    IF @InsertedOrderAddresses <>
    (
        SELECT COUNT(*)
        FROM @ResolvedAddresses
    )
    BEGIN

        THROW 51205,
            'Unexpected number of inserted order addresses.',
            1;

    END;

    --------------------------------------------------
    -- 09. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    --------------------------------------------------
    -- 10. EXECUTION RESULT
    --------------------------------------------------

    SELECT

        @InsertedOrderAddresses
            AS InsertedOrderAddresses,

        (
            SELECT COUNT(*)
            FROM @AddressSeed
        ) AS TotalSeedOrders,

        (
            SELECT COUNT(*)
            FROM @ResolvedAddresses
            WHERE AddressType = 'SHIPPING'
        ) AS ShippingAddresses,

        (
            SELECT COUNT(*)
            FROM @ResolvedAddresses
            WHERE AddressType = 'BILLING'
        ) AS BillingAddresses,

        'SUCCESS' AS ExecutionStatus;

    PRINT 'Order address seed completed successfully.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;

GO