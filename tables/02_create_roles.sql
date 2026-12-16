-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 02_create_roles.sql
-- Description: Creates the Roles table
-- =============================================

USE CommerceDB;
GO

IF OBJECT_ID(N'dbo.Roles', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Roles
    (
        RoleId INT IDENTITY(1,1) NOT NULL,

        RoleName NVARCHAR(50) NOT NULL,

        Description NVARCHAR(255) NULL,

        CreatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_Roles_CreatedAt
            DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_Roles
            PRIMARY KEY (RoleId),

        CONSTRAINT UQ_Roles_RoleName
            UNIQUE (RoleName)
    );

    PRINT 'Roles table created successfully.';
END
ELSE
BEGIN
    PRINT 'Roles table already exists.';
END;
GO