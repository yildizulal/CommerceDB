-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 02_seed_users.sql
-- Description: Inserts sample users
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.Users
(
    FirstName,
    LastName,
    Email,
    PasswordHash
)
SELECT
    FirstName,
    LastName,
    Email,
    PasswordHash
FROM
(
    VALUES
        (N'John', N'Anderson',
         N'admin@example.com', N'DEMO_NOT_VALID_HASH'),

        (N'Emma', N'Wilson',
         N'emma@example.com', N'DEMO_NOT_VALID_HASH'),

        (N'Luca', N'Rossi',
         N'luca@example.com', N'DEMO_NOT_VALID_HASH'),

        (N'Sofia', N'Romano',
         N'sofia@example.com', N'DEMO_NOT_VALID_HASH'),

        (N'James', N'Miller',
         N'james@example.com', N'DEMO_NOT_VALID_HASH')

) AS Source(FirstName, LastName, Email, PasswordHash)

WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.Users AS U
    WHERE U.Email = Source.Email
);
GO

SELECT
    UserId,
    FirstName,
    LastName,
    Email,
    IsActive,
    CreatedAt,
    UpdatedAt
FROM dbo.Users;