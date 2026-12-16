-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Seed Inventory
-- =============================================

USE CommerceDB;
GO

INSERT INTO dbo.Inventory
(
    ProductId,
    WarehouseId,
    StockQuantity,
    ReservedQuantity,
    MinimumStockLevel,
    MaximumStockLevel,
    ReorderLevel
)

SELECT
    P.ProductId,
    W.WarehouseId,

    -- Stock quantity based on warehouse

    CASE W.WarehouseCode

        WHEN 'WH-TR-ANK'
            THEN 50 + (P.ProductId * 7 % 101)

        WHEN 'WH-TR-IST'
            THEN 30 + (P.ProductId * 11 % 71)

        WHEN 'WH-TR-IZM'
            THEN
                CASE
                    WHEN P.ProductId % 5 = 0 THEN 0
                    WHEN P.ProductId % 3 = 0 THEN 4
                    ELSE P.ProductId * 13 % 61
                END

        WHEN 'WH-IT-MOD'
            THEN 40 + (P.ProductId * 17 % 81)

        WHEN 'WH-IT-MIL'
            THEN
                CASE
                    WHEN P.ProductId % 7 = 0 THEN 0
                    WHEN P.ProductId % 4 = 0 THEN 3
                    ELSE P.ProductId * 19 % 81
                END

    END AS StockQuantity,

    -- Initial reserved quantity

    0 AS ReservedQuantity,

    -- Minimum stock level

    CASE W.WarehouseCode

        WHEN 'WH-TR-ANK' THEN 15
        WHEN 'WH-TR-IST' THEN 10
        WHEN 'WH-TR-IZM' THEN 10
        WHEN 'WH-IT-MOD' THEN 15
        WHEN 'WH-IT-MIL' THEN 10

    END AS MinimumStockLevel,

    -- Maximum stock level

    CASE W.WarehouseCode

        WHEN 'WH-TR-ANK' THEN 500
        WHEN 'WH-TR-IST' THEN 300
        WHEN 'WH-TR-IZM' THEN 200
        WHEN 'WH-IT-MOD' THEN 400
        WHEN 'WH-IT-MIL' THEN 250

    END AS MaximumStockLevel,

    -- Reorder level

    CASE W.WarehouseCode

        WHEN 'WH-TR-ANK' THEN 25
        WHEN 'WH-TR-IST' THEN 20
        WHEN 'WH-TR-IZM' THEN 15
        WHEN 'WH-IT-MOD' THEN 25
        WHEN 'WH-IT-MIL' THEN 20

    END AS ReorderLevel

FROM dbo.Products AS P

CROSS JOIN dbo.Warehouses AS W

WHERE P.IsActive = 1

    AND W.IsActive = 1

    AND W.WarehouseCode IN
    (
        'WH-TR-ANK',
        'WH-TR-IST',
        'WH-TR-IZM',
        'WH-IT-MOD',
        'WH-IT-MIL'
    )

    AND NOT EXISTS
    (
        SELECT 1

        FROM dbo.Inventory AS I

        WHERE I.ProductId = P.ProductId

            AND I.WarehouseId = W.WarehouseId
    );

PRINT 'Inventory seed data processed successfully.';
GO