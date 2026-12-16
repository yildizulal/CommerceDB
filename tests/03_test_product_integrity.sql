-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Product Data Integrity Tests
-- =============================================

USE CommerceDB;
GO

-- TEST 1: Duplicate SKU

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @SourceSKU NVARCHAR(50);

    SELECT TOP (1)
        @SourceSKU = SKU
    FROM dbo.Products
    ORDER BY ProductId;

    UPDATE dbo.Products
    SET SKU = @SourceSKU
    WHERE ProductId =
    (
        SELECT MAX(ProductId)
        FROM dbo.Products
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 1 FAILED: Duplicate SKU was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 1 PASSED: Duplicate SKU prevented.';
    ELSE
        PRINT CONCAT('TEST 1 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 2: Negative cost price

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.Products
    SET CostPrice = -100
    WHERE ProductId =
    (
        SELECT MIN(ProductId)
        FROM dbo.Products
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 2 FAILED: Negative cost price was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 2 PASSED: Negative cost price prevented.';
    ELSE
        PRINT CONCAT('TEST 2 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 3: Invalid sale price

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.Products
    SET SalePrice = 0
    WHERE ProductId =
    (
        SELECT MIN(ProductId)
        FROM dbo.Products
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 3 FAILED: Invalid sale price was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 3 PASSED: Invalid sale price prevented.';
    ELSE
        PRINT CONCAT('TEST 3 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 4: Invalid category relationship

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.Products
    SET CategoryId = -999
    WHERE ProductId =
    (
        SELECT MIN(ProductId)
        FROM dbo.Products
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 4 FAILED: Invalid category was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 4 PASSED: Invalid category prevented.';
    ELSE
        PRINT CONCAT('TEST 4 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 5: Invalid discount price

BEGIN TRY

    BEGIN TRANSACTION;

    UPDATE dbo.Products
    SET DiscountPrice = SalePrice + 100
    WHERE ProductId =
    (
        SELECT MIN(ProductId)
        FROM dbo.Products
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 5 FAILED: Invalid discount price was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() = 547
        PRINT 'TEST 5 PASSED: Invalid discount price prevented.';
    ELSE
        PRINT CONCAT('TEST 5 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 6: Multiple primary images

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @ProductId INT;

    SELECT TOP (1)
        @ProductId = ProductId
    FROM dbo.ProductImages
    WHERE IsPrimary = 1
    ORDER BY ProductId;

    IF @ProductId IS NULL
        THROW 50001, 'No primary image found for testing.', 1;

    INSERT INTO dbo.ProductImages
    (
        ProductId,
        ImageUrl,
        AltText,
        DisplayOrder,
        IsPrimary,
        IsActive
    )
    VALUES
    (
        @ProductId,
        N'/images/test-primary-image.jpg',
        N'Test primary image',
        99,
        1,
        1
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 6 FAILED: Multiple primary images were allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 6 PASSED: Multiple primary images prevented.';
    ELSE
        PRINT CONCAT('TEST 6 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO

-- TEST 7: Duplicate barcode

BEGIN TRY

    BEGIN TRANSACTION;

    DECLARE @Barcode NVARCHAR(50);
    DECLARE @SourceProductId INT;

    SELECT TOP (1)
        @Barcode = Barcode,
        @SourceProductId = ProductId
    FROM dbo.Products
    WHERE Barcode IS NOT NULL
    ORDER BY ProductId;

    IF @Barcode IS NULL
        THROW 50002, 'No barcode found for testing.', 1;

    UPDATE dbo.Products
    SET Barcode = @Barcode
    WHERE ProductId =
    (
        SELECT MIN(ProductId)
        FROM dbo.Products
        WHERE ProductId <> @SourceProductId
    );

    ROLLBACK TRANSACTION;

    PRINT 'TEST 7 FAILED: Duplicate barcode was allowed.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() IN (2601, 2627)
        PRINT 'TEST 7 PASSED: Duplicate barcode prevented.';
    ELSE
        PRINT CONCAT('TEST 7 ERROR: ', ERROR_MESSAGE());

END CATCH;
GO