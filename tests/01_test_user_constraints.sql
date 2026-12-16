-- =============================================
-- Project: CommerceDB
-- Module: User Management
-- Script: 01_test_user_constraints.sql
-- Description: Tests database integrity
-- =============================================

USE CommerceDB;
GO

-- TEST 1: Duplicate email

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.Users
    (
        FirstName,
        LastName,
        Email,
        PasswordHash
    )
    VALUES
    (
        N'Test',
        N'User',
        N'admin@example.com',
        N'DEMO_NOT_VALID_HASH'
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 1 FAILED: Duplicate email accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 1 PASSED: Duplicate email prevented.';
    ELSE
        PRINT 'TEST 1 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 2: Duplicate role assignment

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.UserRoles (UserId, RoleId)
    SELECT TOP (1) UserId, RoleId
    FROM dbo.UserRoles
    ORDER BY UserId, RoleId;

    ROLLBACK TRANSACTION;

    PRINT 'TEST 2 FAILED: Duplicate role accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 2 PASSED: Duplicate role prevented.';
    ELSE
        PRINT 'TEST 2 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 3: Invalid foreign key

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.UserRoles (UserId, RoleId)
    VALUES (-1, 1);

    ROLLBACK TRANSACTION;

    PRINT 'TEST 3 FAILED: Invalid foreign key accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 3 PASSED: Invalid foreign key prevented.';
    ELSE
        PRINT 'TEST 3 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO


-- TEST 4: Required field validation

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.Users
    (
        FirstName,
        LastName,
        Email,
        PasswordHash
    )
    VALUES
    (
        NULL,
        N'Test',
        N'constraint-test@example.com',
        N'DEMO_NOT_VALID_HASH'
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 4 FAILED: NULL value accepted.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 515
        PRINT 'TEST 4 PASSED: NULL value prevented.';
    ELSE
        PRINT 'TEST 4 ERROR: ' + ERROR_MESSAGE();

END CATCH;
GO