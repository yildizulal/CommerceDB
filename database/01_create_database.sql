-- =============================================
-- Project: CommerceDB
-- Description: E-Commerce Database System
-- Script: 01_create_database.sql
-- Version: 1.0.0
-- =============================================

USE master;
GO

IF DB_ID(N'CommerceDB') IS NULL
BEGIN
    CREATE DATABASE CommerceDB;

    PRINT 'CommerceDB created successfully.';
END
ELSE
BEGIN
    PRINT 'CommerceDB already exists.';
END;
GO

USE CommerceDB;
GO

SELECT DB_NAME() AS CurrentDatabase;
GO