-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Seed Warehouses
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.Warehouses
(
    WarehouseCode,
    WarehouseName,
    Description,
    Country,
    City,
    District,
    AddressLine,
    PostalCode,
    Phone,
    Email,
    IsActive
)
SELECT
    W.WarehouseCode,
    W.WarehouseName,
    W.Description,
    W.Country,
    W.City,
    W.District,
    W.AddressLine,
    W.PostalCode,
    W.Phone,
    W.Email,
    W.IsActive

FROM
(
    VALUES

    (
        N'WH-TR-ANK',
        N'Ankara Central Warehouse',
        N'Main warehouse for central Turkey operations.',
        N'Turkey',
        N'Ankara',
        N'Golbasi',
        N'Demo Logistics Zone, Building 1',
        N'06830',
        NULL,
        N'ankara@example.com',
        1
    ),

    (
        N'WH-TR-IST',
        N'Istanbul Distribution Center',
        N'Distribution center for Marmara region.',
        N'Turkey',
        N'Istanbul',
        N'Tuzla',
        N'Demo Logistics Zone, Building 2',
        N'34940',
        NULL,
        N'istanbul@example.com',
        1
    ),

    (
        N'WH-TR-IZM',
        N'Izmir Regional Warehouse',
        N'Regional warehouse for Aegean operations.',
        N'Turkey',
        N'Izmir',
        N'Bornova',
        N'Demo Logistics Zone, Building 3',
        N'35040',
        NULL,
        N'izmir@example.com',
        1
    ),

    (
        N'WH-IT-MOD',
        N'Modena Central Warehouse',
        N'Main warehouse for Italian operations.',
        N'Italy',
        N'Modena',
        NULL,
        N'Demo Logistics Zone, Building 4',
        N'41122',
        NULL,
        N'modena@example.com',
        1
    ),

    (
        N'WH-IT-MIL',
        N'Milan Distribution Center',
        N'Distribution center for northern Italy.',
        N'Italy',
        N'Milan',
        NULL,
        N'Demo Logistics Zone, Building 5',
        N'20100',
        NULL,
        N'milan@example.com',
        1
    ),

    (
        N'WH-IT-ROM',
        N'Rome Regional Warehouse',
        N'Inactive warehouse reserved for future expansion.',
        N'Italy',
        N'Rome',
        NULL,
        N'Demo Logistics Zone, Building 6',
        N'00100',
        NULL,
        N'rome@example.com',
        0
    )

) AS W
(
    WarehouseCode,
    WarehouseName,
    Description,
    Country,
    City,
    District,
    AddressLine,
    PostalCode,
    Phone,
    Email,
    IsActive
)

WHERE NOT EXISTS
(
    SELECT 1

    FROM dbo.Warehouses AS Existing

    WHERE Existing.WarehouseCode = W.WarehouseCode
);

PRINT 'Warehouse seed data processed successfully.';
GO