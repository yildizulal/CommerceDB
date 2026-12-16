-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 01_create_users.sql
-- Description: Creates the Users table
-- =============================================

USE CommerceDB;
GO

IF OBJECT_ID(N'dbo.Users', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Users
    (
        UserId INT IDENTITY(1,1) NOT NULL,

        FirstName NVARCHAR(50) NOT NULL,

        LastName NVARCHAR(50) NOT NULL,

        Email NVARCHAR(254) NOT NULL,

        PasswordHash NVARCHAR(255) NOT NULL,

        IsActive BIT NOT NULL
            CONSTRAINT DF_Users_IsActive DEFAULT (1),

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_Users_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        UpdatedAt DATETIME2(0) NULL,

        CONSTRAINT PK_Users
            PRIMARY KEY (UserId),

        CONSTRAINT UQ_Users_Email
            UNIQUE (Email)
    );

    PRINT 'Users table created successfully.';
END
ELSE
BEGIN
    PRINT 'Users table already exists.';
END;
GO