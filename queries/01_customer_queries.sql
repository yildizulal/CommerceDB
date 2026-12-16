USE CommerceDB;
GO

-- QUERY 1: Customer address details

SELECT
    C.CustomerId,
    CONCAT(U.FirstName, N' ', U.LastName) AS CustomerName,
    U.Email,
    C.LoyaltyPoints,
    A.AddressTitle,
    A.AddressType,
    A.Country,
    A.City,
    A.IsDefault

FROM dbo.Customers AS C

INNER JOIN dbo.Users AS U
    ON C.UserId = U.UserId

INNER JOIN dbo.CustomerAddresses AS A
    ON C.CustomerId = A.CustomerId

ORDER BY C.CustomerId, A.AddressId;

-- QUERY 2: All users and customer profiles

SELECT
    U.UserId,
    CONCAT(U.FirstName, N' ', U.LastName) AS FullName,
    U.Email,
    C.CustomerId,
    C.LoyaltyPoints,

    CASE
        WHEN C.CustomerId IS NULL
            THEN 'Not a Customer'
        ELSE 'Customer'
    END AS CustomerStatus

FROM dbo.Users AS U

LEFT JOIN dbo.Customers AS C
    ON U.UserId = C.UserId

ORDER BY U.UserId;

-- QUERY 3: Customer address statistics

SELECT
    C.CustomerId,
    U.FirstName,
    U.LastName,
    COUNT(A.AddressId) AS TotalAddresses

FROM dbo.Customers AS C

INNER JOIN dbo.Users AS U
    ON C.UserId = U.UserId

LEFT JOIN dbo.CustomerAddresses AS A
    ON C.CustomerId = A.CustomerId

GROUP BY
    C.CustomerId,
    U.FirstName,
    U.LastName

ORDER BY TotalAddresses DESC;