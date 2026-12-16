-- =============================================
-- Project: CommerceDB
-- Module: Customer Management
-- Script: 04_seed_customers.sql
-- Description: Inserts sample customer profiles
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.Customers
(
    UserId,
    Phone,
    DateOfBirth,
    LoyaltyPoints
)
SELECT
    U.UserId,
    Source.Phone,
    Source.DateOfBirth,
    Source.LoyaltyPoints
FROM
(
    VALUES
        (N'emma@example.com', N'5550000001',
         CAST('1995-04-15' AS DATE), 150),

        (N'james@example.com', N'5550000002',
         CAST('1992-08-22' AS DATE), 300)

) AS Source(Email, Phone, DateOfBirth, LoyaltyPoints)

INNER JOIN dbo.Users AS U
    ON U.Email = Source.Email

WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.Customers AS C
    WHERE C.UserId = U.UserId
);
GO

SELECT * FROM dbo.Customers;