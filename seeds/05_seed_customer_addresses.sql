-- =============================================
-- Project: CommerceDB
-- Module: Customer Management
-- Script: 05_seed_customer_addresses.sql
-- Description: Inserts sample customer addresses
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.CustomerAddresses
(
    CustomerId,
    AddressTitle,
    AddressType,
    RecipientName,
    Phone,
    Country,
    City,
    District,
    PostalCode,
    AddressLine,
    IsDefault
)
SELECT
    C.CustomerId,
    Source.AddressTitle,
    Source.AddressType,
    CONCAT(U.FirstName, N' ', U.LastName),
    C.Phone,
    Source.Country,
    Source.City,
    Source.District,
    Source.PostalCode,
    Source.AddressLine,
    Source.IsDefault
FROM
(
    VALUES
        (
            N'emma@example.com',
            N'Home', N'Shipping',
            N'Turkey', N'Ankara', N'Gölbaşı',
            N'06830', N'Demo Home Address 1', 1
        ),
        (
            N'emma@example.com',
            N'Office', N'Shipping',
            N'Turkey', N'Ankara', N'Çankaya',
            N'06420', N'Demo Office Address 2', 0
        ),
        (
            N'emma@example.com',
            N'Billing Address', N'Billing',
            N'Turkey', N'Ankara', N'Gölbaşı',
            N'06830', N'Demo Billing Address 3', 1
        ),
        (
            N'james@example.com',
            N'Home', N'Shipping',
            N'Italy', N'Modena', NULL,
            N'41121', N'Demo Home Address 4', 1
        ),
        (
            N'james@example.com',
            N'Billing Address', N'Billing',
            N'Italy', N'Modena', NULL,
            N'41121', N'Demo Billing Address 5', 1
        )

) AS Source
(
    Email,
    AddressTitle,
    AddressType,
    Country,
    City,
    District,
    PostalCode,
    AddressLine,
    IsDefault
)

INNER JOIN dbo.Users AS U
    ON U.Email = Source.Email

INNER JOIN dbo.Customers AS C
    ON C.UserId = U.UserId

WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.CustomerAddresses AS A
    WHERE A.CustomerId = C.CustomerId
      AND A.AddressTitle = Source.AddressTitle
      AND A.AddressType = Source.AddressType
);
GO

SELECT * FROM dbo.CustomerAddresses;