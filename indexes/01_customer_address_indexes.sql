USE CommerceDB;
GO

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = N'UX_CustomerAddresses_Default'
      AND object_id = OBJECT_ID(N'dbo.CustomerAddresses')
)
BEGIN
    CREATE UNIQUE INDEX UX_CustomerAddresses_Default
    ON dbo.CustomerAddresses (CustomerId, AddressType)
    WHERE IsDefault = 1;

    PRINT 'Default address index created successfully.';
END;
GO