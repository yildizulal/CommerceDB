-- =============================================
-- Project: CommerceDB
-- Module: Customer Management
-- Script: 05_create_customer_addresses.sql
-- Description: Creates customer addresses
-- =============================================

USE CommerceDB;
GO

IF OBJECT_ID(N'dbo.CustomerAddresses', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.CustomerAddresses
    (
        AddressId INT IDENTITY(1,1) NOT NULL,

        CustomerId INT NOT NULL,

        AddressTitle NVARCHAR(50) NOT NULL,

        AddressType NVARCHAR(20) NOT NULL,

        RecipientName NVARCHAR(100) NOT NULL,

        Phone NVARCHAR(25) NOT NULL,

        Country NVARCHAR(100) NOT NULL,

        City NVARCHAR(100) NOT NULL,

        District NVARCHAR(100) NULL,

        PostalCode NVARCHAR(20) NULL,

        AddressLine NVARCHAR(500) NOT NULL,

        IsDefault BIT NOT NULL
            CONSTRAINT DF_CustomerAddresses_IsDefault
            DEFAULT (0),

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_CustomerAddresses_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        CONSTRAINT PK_CustomerAddresses
            PRIMARY KEY (AddressId),

        CONSTRAINT FK_CustomerAddresses_Customers
            FOREIGN KEY (CustomerId)
            REFERENCES dbo.Customers(CustomerId),

        CONSTRAINT CK_CustomerAddresses_AddressType
            CHECK (AddressType IN (N'Shipping', N'Billing'))
    );

    PRINT 'CustomerAddresses table created successfully.';
END
ELSE
BEGIN
    PRINT 'CustomerAddresses table already exists.';
END;
GO