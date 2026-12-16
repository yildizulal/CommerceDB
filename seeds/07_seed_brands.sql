-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Seed Brands
-- Description: Sample brand data
-- =============================================

USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.Brands
    (
        BrandName,
        Slug,
        Description,
        WebsiteUrl
    )
    SELECT
        V.BrandName,
        V.Slug,
        V.Description,
        V.WebsiteUrl
    FROM
    (
        VALUES

        (
            N'Apple',
            N'apple',
            N'Consumer electronics and technology products',
            N'https://www.apple.com'
        ),
        (
            N'Samsung',
            N'samsung',
            N'Electronics and smart devices',
            N'https://www.samsung.com'
        ),
        (
            N'Lenovo',
            N'lenovo',
            N'Computers and technology solutions',
            N'https://www.lenovo.com'
        ),
        (
            N'HP',
            N'hp',
            N'Computers, printers and accessories',
            N'https://www.hp.com'
        ),
        (
            N'Dell',
            N'dell',
            N'Computers and enterprise technology',
            N'https://www.dell.com'
        ),
        (
            N'Logitech',
            N'logitech',
            N'Computer peripherals and accessories',
            N'https://www.logitech.com'
        ),
        (
            N'ASUS',
            N'asus',
            N'Computer hardware and electronics',
            N'https://www.asus.com'
        ),
        (
            N'Sony',
            N'sony',
            N'Consumer electronics and entertainment',
            N'https://www.sony.com'
        ),
        (
            N'Nike',
            N'nike',
            N'Sportswear and athletic footwear',
            N'https://www.nike.com'
        ),
        (
            N'Adidas',
            N'adidas',
            N'Sportswear and sports equipment',
            N'https://www.adidas.com'
        ),
        (
            N'Puma',
            N'puma',
            N'Sportswear and lifestyle products',
            N'https://www.puma.com'
        ),
        (
            N'IKEA',
            N'ikea',
            N'Furniture and home living products',
            N'https://www.ikea.com'
        ),
        (
            N'Philips',
            N'philips',
            N'Consumer electronics and home appliances',
            N'https://www.philips.com'
        ),
        (
            N'Bosch',
            N'bosch',
            N'Home appliances and engineering products',
            N'https://www.bosch.com'
        ),
        (
            N'Faber-Castell',
            N'faber-castell',
            N'Stationery and art supplies',
            N'https://www.faber-castell.com'
        )

    ) AS V
    (
        BrandName,
        Slug,
        Description,
        WebsiteUrl
    )

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Brands AS B
        WHERE B.Slug = V.Slug
    );

    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        @InsertedCount,
        ' brand(s) inserted successfully.'
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO