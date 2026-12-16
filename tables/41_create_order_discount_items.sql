USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- TABLE: OrderDiscountItems
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;

SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- COMPOSITE REFERENCE KEYS
    --------------------------------------------------

    ALTER TABLE dbo.OrderDiscounts

    ADD CONSTRAINT UQ_OrderDiscounts_Id_Order

        UNIQUE
        (
            OrderDiscountId,
            OrderId
        );

    ALTER TABLE dbo.OrderItems

    ADD CONSTRAINT UQ_OrderItems_Id_Order

        UNIQUE
        (
            OrderItemId,
            OrderId
        );

    --------------------------------------------------
    -- CREATE ORDER DISCOUNT ITEMS TABLE
    --------------------------------------------------

    CREATE TABLE dbo.OrderDiscountItems
    (
        --------------------------------------------------
        -- PRIMARY KEY
        --------------------------------------------------

        OrderDiscountItemId BIGINT
            IDENTITY(1,1) NOT NULL,

        --------------------------------------------------
        -- REFERENCES
        --------------------------------------------------

        OrderDiscountId BIGINT NOT NULL,

        OrderId BIGINT NOT NULL,

        OrderItemId BIGINT NOT NULL,

        --------------------------------------------------
        -- QUANTITY INFORMATION
        --------------------------------------------------

        EligibleQuantity INT NOT NULL,

        --------------------------------------------------
        -- FINANCIAL INFORMATION
        --------------------------------------------------

        EligibleAmount DECIMAL(19,2) NOT NULL,

        AllocatedDiscountAmount DECIMAL(19,2) NOT NULL,

        NetEligibleAmount AS
        (
            CAST
            (
                EligibleAmount
                - AllocatedDiscountAmount

                AS DECIMAL(19,2)
            )
        ) PERSISTED,

        --------------------------------------------------
        -- AUDIT INFORMATION
        --------------------------------------------------

        CreatedAt DATETIME2(0) NOT NULL

            CONSTRAINT DF_OrderDiscountItems_CreatedAt
                DEFAULT (SYSUTCDATETIME()),

        --------------------------------------------------
        -- PRIMARY KEY CONSTRAINT
        --------------------------------------------------

        CONSTRAINT PK_OrderDiscountItems

            PRIMARY KEY CLUSTERED
            (
                OrderDiscountItemId
            ),

        --------------------------------------------------
        -- UNIQUE CONSTRAINT
        --------------------------------------------------

        CONSTRAINT UQ_OrderDiscountItems_Discount_Item

            UNIQUE
            (
                OrderDiscountId,
                OrderItemId
            ),

        --------------------------------------------------
        -- ORDER DISCOUNT FOREIGN KEY
        --------------------------------------------------

        CONSTRAINT FK_OrderDiscountItems_OrderDiscounts

            FOREIGN KEY
            (
                OrderDiscountId,
                OrderId
            )

            REFERENCES dbo.OrderDiscounts
            (
                OrderDiscountId,
                OrderId
            ),

        --------------------------------------------------
        -- ORDER ITEM FOREIGN KEY
        --------------------------------------------------

        CONSTRAINT FK_OrderDiscountItems_OrderItems

            FOREIGN KEY
            (
                OrderItemId,
                OrderId
            )

            REFERENCES dbo.OrderItems
            (
                OrderItemId,
                OrderId
            ),

        --------------------------------------------------
        -- QUANTITY VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderDiscountItems_EligibleQuantity

            CHECK
            (
                EligibleQuantity > 0
            ),

        --------------------------------------------------
        -- ELIGIBLE AMOUNT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderDiscountItems_EligibleAmount

            CHECK
            (
                EligibleAmount > 0
            ),

        --------------------------------------------------
        -- DISCOUNT AMOUNT VALIDATION
        --------------------------------------------------

        CONSTRAINT CK_OrderDiscountItems_AllocatedAmount

            CHECK
            (
                AllocatedDiscountAmount > 0

                AND AllocatedDiscountAmount
                    <= EligibleAmount
            )
    );

    --------------------------------------------------
    -- ORDER ITEM DISCOUNT LOOKUP
    --------------------------------------------------

    CREATE NONCLUSTERED INDEX
        IX_OrderDiscountItems_OrderItemId

    ON dbo.OrderDiscountItems
    (
        OrderItemId,
        OrderDiscountId
    )

    INCLUDE
    (
        OrderId,
        EligibleQuantity,
        EligibleAmount,
        AllocatedDiscountAmount,
        NetEligibleAmount
    );

    --------------------------------------------------
    -- ORDER DISCOUNT ALLOCATION LOOKUP
    --------------------------------------------------

    CREATE NONCLUSTERED INDEX
        IX_OrderDiscountItems_OrderId

    ON dbo.OrderDiscountItems
    (
        OrderId,
        OrderDiscountId
    )

    INCLUDE
    (
        OrderItemId,
        EligibleQuantity,
        EligibleAmount,
        AllocatedDiscountAmount
    );

    COMMIT TRANSACTION;

    PRINT 'OrderDiscountItems table created successfully.';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO