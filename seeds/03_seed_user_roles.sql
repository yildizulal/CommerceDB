-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 03_seed_user_roles.sql
-- Description: Assigns roles to sample users
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.UserRoles
(
    UserId,
    RoleId
)
SELECT
    U.UserId,
    R.RoleId
FROM
(
    VALUES
        (N'admin@example.com', N'Admin'),
        (N'admin@example.com', N'SalesManager'),
        (N'emma@example.com', N'Customer'),
        (N'luca@example.com', N'WarehouseManager'),
        (N'sofia@example.com', N'SalesManager'),
        (N'james@example.com', N'SupportAgent'),
        (N'james@example.com', N'Customer')

) AS Source(Email, RoleName)

INNER JOIN dbo.Users AS U
    ON U.Email = Source.Email

INNER JOIN dbo.Roles AS R
    ON R.RoleName = Source.RoleName

WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.UserRoles AS UR
    WHERE UR.UserId = U.UserId
      AND UR.RoleId = R.RoleId
);
GO

SELECT * FROM dbo.UserRoles;