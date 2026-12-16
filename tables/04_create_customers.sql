-- =============================================
-- Project: CommerceDB
-- Module: Customer Management
-- Script: 04_create_customers.sql
-- Description: Creates the Customers table
-- =============================================

USE CommerceDB;
GO

IF OBJECT_ID(N'dbo.Customers', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Customers
    (
        CustomerId INT IDENTITY(1,1) NOT NULL,

        UserId INT NOT NULL,

        Phone NVARCHAR(25) NULL,

        DateOfBirth DATE NULL,

        LoyaltyPoints INT NOT NULL
            CONSTRAINT DF_Customers_LoyaltyPoints
            DEFAULT (0),

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_Customers_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        CONSTRAINT PK_Customers
            PRIMARY KEY (CustomerId),

        CONSTRAINT UQ_Customers_UserId
            UNIQUE (UserId),

        CONSTRAINT FK_Customers_Users
            FOREIGN KEY (UserId)
            REFERENCES dbo.Users(UserId),

        CONSTRAINT CK_Customers_LoyaltyPoints
            CHECK (LoyaltyPoints >= 0)
    );

    PRINT 'Customers table created successfully.';
END
ELSE
BEGIN
    PRINT 'Customers table already exists.';
END;
GO