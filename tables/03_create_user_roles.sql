-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 03_create_user_roles.sql
-- Description: Creates the UserRoles junction table
-- =============================================

USE CommerceDB;
GO

IF OBJECT_ID(N'dbo.UserRoles', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.UserRoles
    (
        UserId INT NOT NULL,

        RoleId INT NOT NULL,

        AssignedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_UserRoles_AssignedAt
            DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_UserRoles
            PRIMARY KEY (UserId, RoleId),

        CONSTRAINT FK_UserRoles_Users
            FOREIGN KEY (UserId)
            REFERENCES dbo.Users(UserId),

        CONSTRAINT FK_UserRoles_Roles
            FOREIGN KEY (RoleId)
            REFERENCES dbo.Roles(RoleId)
    );

    PRINT 'UserRoles table created successfully.';
END
ELSE
BEGIN
    PRINT 'UserRoles table already exists.';
END;
GO