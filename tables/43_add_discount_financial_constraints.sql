USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Financial Integrity Constraints
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. VALIDATE EXISTING FINANCIAL DATA
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders

        WHERE ShippingAmount
              <> BaseShippingAmount
                 - ShippingDiscountAmount
    )
    BEGIN

        THROW 56901,
            'Existing orders contain inconsistent shipping amounts.',
            1;

    END;

    --------------------------------------------------
    -- 02. VALIDATE CAMPAIGN DISCOUNT AMOUNTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders

        WHERE CampaignDiscountAmount < 0

           OR CampaignDiscountAmount > DiscountAmount
    )
    BEGIN

        THROW 56902,
            'Existing orders contain invalid campaign discounts.',
            1;

    END;

    --------------------------------------------------
    -- 03. VALIDATE ORDER ITEM DISCOUNTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.OrderItems

        WHERE CampaignDiscountAmount < 0

           OR CampaignDiscountAmount
              > LineSubtotal - DiscountAmount
    )
    BEGIN

        THROW 56903,
            'Existing order items contain invalid campaign discounts.',
            1;

    END;

    --------------------------------------------------
    -- 04. CREATE SHIPPING FINANCIAL CONSTRAINT
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM sys.check_constraints

        WHERE parent_object_id =
              OBJECT_ID(N'dbo.Orders')

          AND name =
              N'CK_Orders_ShippingAmountConsistency'
    )
    BEGIN

        ALTER TABLE dbo.Orders
        WITH CHECK

        ADD CONSTRAINT
            CK_Orders_ShippingAmountConsistency

        CHECK
        (
            ShippingAmount =
                BaseShippingAmount
                - ShippingDiscountAmount
        );

    END;

    --------------------------------------------------
    -- 05. ENABLE AND TRUST CONSTRAINT
    --------------------------------------------------

    ALTER TABLE dbo.Orders

    WITH CHECK CHECK CONSTRAINT
        CK_Orders_ShippingAmountConsistency;

    --------------------------------------------------
    -- 06. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Discount financial constraints created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO