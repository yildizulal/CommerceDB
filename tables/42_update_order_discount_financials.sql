USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCHEMA: Order Discount Financial Infrastructure
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. VALIDATE MIGRATION STATE
    --------------------------------------------------

    IF COL_LENGTH(
        'dbo.Orders',
        'CampaignDiscountAmount'
    ) IS NOT NULL

    OR COL_LENGTH(
        'dbo.OrderItems',
        'CampaignDiscountAmount'
    ) IS NOT NULL

    OR COL_LENGTH(
        'dbo.Orders',
        'BaseShippingAmount'
    ) IS NOT NULL

    OR COL_LENGTH(
        'dbo.Orders',
        'ShippingDiscountAmount'
    ) IS NOT NULL

    BEGIN

        THROW 56301,
            'Financial migration has already been applied or partially exists.',
            1;

    END;

    --------------------------------------------------
    -- 02. VALIDATE EXISTING DISCOUNT RECORDS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM dbo.OrderDiscounts
    )
    BEGIN

        THROW 56302,
            'Existing order discount records require a dedicated migration.',
            1;

    END;

    --------------------------------------------------
    -- 03. ADD ORDER ITEM CAMPAIGN DISCOUNT
    --------------------------------------------------

    ALTER TABLE dbo.OrderItems

    ADD CampaignDiscountAmount DECIMAL(19,2)
        NOT NULL

        CONSTRAINT DF_OrderItems_CampaignDiscountAmount
        DEFAULT (0);

    --------------------------------------------------
    -- 04. ADD ORDER FINANCIAL COLUMNS
    --------------------------------------------------

    ALTER TABLE dbo.Orders

    ADD

        CampaignDiscountAmount DECIMAL(19,2)
            NOT NULL

            CONSTRAINT DF_Orders_CampaignDiscountAmount
            DEFAULT (0),

        BaseShippingAmount DECIMAL(19,2)
            NOT NULL

            CONSTRAINT DF_Orders_BaseShippingAmount
            DEFAULT (0),

        ShippingDiscountAmount DECIMAL(19,2)
            NOT NULL

            CONSTRAINT DF_Orders_ShippingDiscountAmount
            DEFAULT (0);

    --------------------------------------------------
    -- 05. MIGRATE EXISTING SHIPPING AMOUNTS
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        UPDATE dbo.Orders

        SET BaseShippingAmount = ShippingAmount;

    ';

    --------------------------------------------------
    -- 06. ORDER ITEM DISCOUNT CONSTRAINT
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        ALTER TABLE dbo.OrderItems
        WITH CHECK

        ADD CONSTRAINT
            CK_OrderItems_CampaignDiscountAmount

        CHECK
        (
            CampaignDiscountAmount >= 0

            AND CampaignDiscountAmount
                <= LineSubtotal - DiscountAmount
        );

    ';

    --------------------------------------------------
    -- 07. ORDER CAMPAIGN DISCOUNT CONSTRAINT
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        ALTER TABLE dbo.Orders
        WITH CHECK

        ADD CONSTRAINT
            CK_Orders_CampaignDiscountAmount

        CHECK
        (
            CampaignDiscountAmount >= 0

            AND CampaignDiscountAmount
                <= DiscountAmount
        );

    ';

    --------------------------------------------------
    -- 08. SHIPPING DISCOUNT CONSTRAINT
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        ALTER TABLE dbo.Orders
        WITH CHECK

        ADD CONSTRAINT
            CK_Orders_ShippingDiscountAmount

        CHECK
        (
            BaseShippingAmount >= 0

            AND ShippingDiscountAmount >= 0

            AND ShippingDiscountAmount
                <= BaseShippingAmount
        );

    ';

    --------------------------------------------------
    -- 09. ADD CAMPAIGN ADJUSTED LINE AMOUNTS
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        ALTER TABLE dbo.OrderItems

        ADD

            TotalLineDiscountAmount AS

                CAST
                (
                    DiscountAmount
                    + CampaignDiscountAmount

                    AS DECIMAL(19,2)
                )

                PERSISTED,

            NetLineAmountAfterCampaign AS

                CAST
                (
                    Quantity * UnitPrice

                    - DiscountAmount

                    - CampaignDiscountAmount

                    AS DECIMAL(19,2)
                )

                PERSISTED,

            LineTotalAfterCampaign AS

                CAST
                (
                    Quantity * UnitPrice

                    - DiscountAmount

                    - CampaignDiscountAmount

                    + TaxAmount

                    AS DECIMAL(19,2)
                )

                PERSISTED,

            LineGrossProfitAfterCampaign AS

                CAST
                (
                    Quantity * UnitPrice

                    - DiscountAmount

                    - CampaignDiscountAmount

                    - Quantity * UnitCost

                    AS DECIMAL(19,2)
                )

                PERSISTED;

    ';

    --------------------------------------------------
    -- 10. ADD ORDER FINANCIAL COMPUTED COLUMNS
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        ALTER TABLE dbo.Orders

        ADD

            BaseProductDiscountAmount AS

                CAST
                (
                    DiscountAmount

                    - CampaignDiscountAmount

                    AS DECIMAL(19,2)
                )

                PERSISTED,

            TotalCampaignSavings AS

                CAST
                (
                    CampaignDiscountAmount

                    + ShippingDiscountAmount

                    AS DECIMAL(19,2)
                )

                PERSISTED;

    ';

    --------------------------------------------------
    -- 11. VALIDATE MIGRATED FINANCIAL DATA
    --------------------------------------------------

    EXEC sys.sp_executesql N'

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Orders

            WHERE BaseShippingAmount
                  <> ShippingAmount

               OR CampaignDiscountAmount <> 0

               OR ShippingDiscountAmount <> 0
        )
        BEGIN

            THROW 56303,
                ''Order financial migration validation failed.'',
                1;

        END;

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE CampaignDiscountAmount <> 0

               OR LineTotalAfterCampaign <> LineTotal

               OR LineGrossProfitAfterCampaign
                  <> LineGrossProfit
        )
        BEGIN

            THROW 56304,
                ''Order item financial migration validation failed.'',
                1;

        END;

    ';

    COMMIT TRANSACTION;

    PRINT 'Order discount financial infrastructure updated successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO