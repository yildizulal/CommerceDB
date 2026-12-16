-- =============================================
-- Project: CommerceDB
-- Module: Customer Management
-- Script: 02_test_customer_constraints.sql
-- Description: Tests customer data integrity
-- =============================================

USE CommerceDB;
GO

-- TEST 1: Negative loyalty points

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.Customers
    SET LoyaltyPoints = -100
    WHERE CustomerId = (
        SELECT MIN(CustomerId)
        FROM dbo.Customers
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 1 FAILED: Negative loyalty points accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 1 PASSED: Negative loyalty points prevented.';
    ELSE
        PRINT 'TEST 1 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 2: Duplicate customer profile

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.Customers (UserId)
    SELECT TOP (1) UserId
    FROM dbo.Customers
    ORDER BY CustomerId;

    ROLLBACK TRANSACTION;

    PRINT 'TEST 2 FAILED: Duplicate customer profile accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 2 PASSED: Duplicate customer profile prevented.';
    ELSE
        PRINT 'TEST 2 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 3: Invalid address type

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.CustomerAddresses
    SET AddressType = N'InvalidType'
    WHERE AddressId = (
        SELECT MIN(AddressId)
        FROM dbo.CustomerAddresses
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 3 FAILED: Invalid address type accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 3 PASSED: Invalid address type prevented.';
    ELSE
        PRINT 'TEST 3 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 4: Multiple default shipping addresses

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE A
    SET IsDefault = 1
    FROM dbo.CustomerAddresses AS A

    INNER JOIN dbo.Customers AS C
        ON A.CustomerId = C.CustomerId

    INNER JOIN dbo.Users AS U
        ON C.UserId = U.UserId

    WHERE U.Email = N'emma@example.com'
      AND A.AddressType = N'Shipping'
      AND A.IsDefault = 0;

    ROLLBACK TRANSACTION;

    PRINT 'TEST 4 FAILED: Multiple default addresses accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 4 PASSED: Multiple default addresses prevented.';
    ELSE
        PRINT 'TEST 4 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO