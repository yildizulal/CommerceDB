USE CommerceDB;
GO

--------------------------------------------------
-- TABLE: OrderAddresses
-- MODULE: Order Management
--------------------------------------------------

IF OBJECT_ID('dbo.OrderAddresses', 'U') IS NULL
BEGIN

    CREATE TABLE dbo.OrderAddresses
    (
        OrderAddressId BIGINT IDENTITY(1,1) NOT NULL,

        OrderId BIGINT NOT NULL,

        SourceAddressId INT NULL,

        --------------------------------------------------
        -- ADDRESS TYPE
        --------------------------------------------------

        AddressType VARCHAR(20) NOT NULL,

        --------------------------------------------------
        -- RECIPIENT INFORMATION
        --------------------------------------------------

        RecipientName NVARCHAR(100) NOT NULL,

        Phone NVARCHAR(25) NOT NULL,

        --------------------------------------------------
        -- ADDRESS SNAPSHOT
        --------------------------------------------------

        Country NVARCHAR(100) NOT NULL,

        City NVARCHAR(100) NOT NULL,

        District NVARCHAR(100) NULL,

        PostalCode NVARCHAR(20) NULL,

        AddressLine NVARCHAR(500) NOT NULL,

        --------------------------------------------------
        -- BILLING INFORMATION
        --------------------------------------------------

        CompanyName NVARCHAR(200) NULL,

        TaxOffice NVARCHAR(100) NULL,

        TaxNumber NVARCHAR(50) NULL,

        --------------------------------------------------
        -- DELIVERY INFORMATION
        --------------------------------------------------

        DeliveryInstructions NVARCHAR(500) NULL,

        --------------------------------------------------
        -- AUDIT INFORMATION
        --------------------------------------------------

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_OrderAddresses_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        CONSTRAINT PK_OrderAddresses
            PRIMARY KEY CLUSTERED (OrderAddressId),

        --------------------------------------------------
        -- UNIQUE CONSTRAINTS
        --------------------------------------------------

        CONSTRAINT UQ_OrderAddresses_Order_AddressType
            UNIQUE (OrderId, AddressType),

        --------------------------------------------------
        -- FOREIGN KEYS
        --------------------------------------------------

        CONSTRAINT FK_OrderAddresses_Orders
            FOREIGN KEY (OrderId)
            REFERENCES dbo.Orders(OrderId),

        CONSTRAINT FK_OrderAddresses_CustomerAddresses
            FOREIGN KEY (SourceAddressId)
            REFERENCES dbo.CustomerAddresses(AddressId)
            ON DELETE SET NULL,

        --------------------------------------------------
        -- ADDRESS TYPE VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderAddresses_AddressType
            CHECK
            (
                AddressType IN
                (
                    'SHIPPING',
                    'BILLING'
                )
            ),

        --------------------------------------------------
        -- REQUIRED FIELD VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderAddresses_RecipientName
            CHECK
            (
                LEN(TRIM(RecipientName)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_Phone
            CHECK
            (
                LEN(TRIM(Phone)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_Country
            CHECK
            (
                LEN(TRIM(Country)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_City
            CHECK
            (
                LEN(TRIM(City)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_AddressLine
            CHECK
            (
                LEN(TRIM(AddressLine)) > 0
            ),

        --------------------------------------------------
        -- OPTIONAL FIELD VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderAddresses_District
            CHECK
            (
                District IS NULL
                OR LEN(TRIM(District)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_PostalCode
            CHECK
            (
                PostalCode IS NULL
                OR LEN(TRIM(PostalCode)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_CompanyName
            CHECK
            (
                CompanyName IS NULL
                OR LEN(TRIM(CompanyName)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_TaxOffice
            CHECK
            (
                TaxOffice IS NULL
                OR LEN(TRIM(TaxOffice)) > 0
            ),

        CONSTRAINT CK_OrderAddresses_TaxNumber
            CHECK
            (
                TaxNumber IS NULL
                OR LEN(TRIM(TaxNumber)) > 0
            ),

        --------------------------------------------------
        -- BILLING CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_OrderAddresses_BillingInformation
            CHECK
            (
                AddressType = 'BILLING'

                OR
                (
                    CompanyName IS NULL
                    AND TaxOffice IS NULL
                    AND TaxNumber IS NULL
                )
            ),

        --------------------------------------------------
        -- DELIVERY CONSISTENCY
        --------------------------------------------------

        CONSTRAINT CK_OrderAddresses_DeliveryInstructions
            CHECK
            (
                DeliveryInstructions IS NULL

                OR
                (
                    AddressType = 'SHIPPING'

                    AND LEN(TRIM(DeliveryInstructions)) > 0
                )
            )
    );

    PRINT 'OrderAddresses table created successfully.';

END
ELSE
BEGIN

    PRINT 'OrderAddresses table already exists.';

END;

GO

