-- =============================================
-- Project: CommerceDB
-- Module: Product Management
-- Script: Seed Product Images
-- Description: Sample product image records
-- =============================================

USE CommerceDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    INSERT INTO dbo.ProductImages
    (
        ProductId,
        ImageUrl,
        AltText,
        DisplayOrder,
        IsPrimary,
        IsActive
    )

    SELECT
        P.ProductId,

        CONCAT(
            N'/images/products/',
            P.Slug,
            N'/',
            V.FileName
        ),

        CONCAT(
            P.ProductName,
            N' - ',
            V.AltDescription
        ),

        V.DisplayOrder,
        V.IsPrimary,
        1

    FROM dbo.Products AS P

    CROSS JOIN
    (
        VALUES
            (N'main.webp', N'Main image', 1, 1),
            (N'alternative.webp', N'Alternative view', 2, 0),
            (N'detail.webp', N'Product detail', 3, 0)

    ) AS V
    (
        FileName,
        AltDescription,
        DisplayOrder,
        IsPrimary
    )

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.ProductImages AS PI

        WHERE PI.ProductId = P.ProductId

          AND PI.ImageUrl = CONCAT(
                N'/images/products/',
                P.Slug,
                N'/',
                V.FileName
          )
    )

    AND
    (
        V.IsPrimary = 0

        OR NOT EXISTS
        (
            SELECT 1
            FROM dbo.ProductImages AS PI
            WHERE PI.ProductId = P.ProductId
              AND PI.IsPrimary = 1
        )
    );


    DECLARE @InsertedCount INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    PRINT CONCAT(
        @InsertedCount,
        ' product image(s) inserted successfully.'
    );

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO