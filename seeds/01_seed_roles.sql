-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 01_seed_roles.sql
-- Description: Inserts default system roles
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.Roles (RoleName, Description)
SELECT RoleName, Description
FROM
(
    VALUES
        (N'Admin', N'System administrator'),
        (N'Customer', N'E-commerce customer'),
        (N'WarehouseManager', N'Warehouse and inventory manager'),
        (N'SalesManager', N'Sales and order manager'),
        (N'SupportAgent', N'Customer support representative')
) AS Source(RoleName, Description)
WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.Roles AS R
    WHERE R.RoleName = Source.RoleName
);
GO

SELECT * FROM dbo.Roles;