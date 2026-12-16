USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_InventoryMovementHistory
AS

WITH MovementInformation AS
(
    SELECT

        -- Movement information

        IM.MovementId,
        IM.InventoryId,
        IM.MovementType,
        IM.Quantity,

        -- Product information

        P.ProductId,
        P.ProductName,
        P.SKU,
        P.IsActive AS IsProductActive,

        -- Warehouse information

        W.WarehouseId,
        W.WarehouseCode,
        W.WarehouseName,
        W.Country,
        W.City,
        W.IsActive AS IsWarehouseActive,

        -- Physical stock information

        IM.PreviousStock,
        IM.NewStock,

        IM.NewStock - IM.PreviousStock
            AS StockChange,

        -- Reserved stock information

        IM.PreviousReserved,
        IM.NewReserved,

        IM.NewReserved - IM.PreviousReserved
            AS ReservedChange,

        -- Available stock information

        IM.PreviousStock - IM.PreviousReserved
            AS PreviousAvailable,

        IM.NewStock - IM.NewReserved
            AS NewAvailable,

        -- Reference information

        IM.ReferenceType,
        IM.ReferenceId,

        ST.TransferNumber,
        ST.Status AS CurrentTransferStatus,

        -- User information

        IM.CreatedByUserId,

        U.Email AS CreatedByUserEmail,

        -- Movement details

        IM.Description,
        IM.CreatedAt,

        -- Current product cost

        P.CostPrice AS CurrentUnitCost

    FROM dbo.InventoryMovements AS IM

    INNER JOIN dbo.Inventory AS I
        ON IM.InventoryId = I.InventoryId

    INNER JOIN dbo.Products AS P
        ON I.ProductId = P.ProductId

    INNER JOIN dbo.Warehouses AS W
        ON I.WarehouseId = W.WarehouseId

    LEFT JOIN dbo.Users AS U
        ON IM.CreatedByUserId = U.UserId

    LEFT JOIN dbo.StockTransfers AS ST
        ON IM.ReferenceType = 'STOCK_TRANSFER'
        AND IM.ReferenceId = ST.TransferId
),

MovementClassification AS
(
    SELECT

        MI.*,

        -- Movement category

        CASE

            WHEN MovementType = 'OPENING'
                THEN 'INITIALIZATION'

            WHEN MovementType = 'PURCHASE'
                THEN 'PROCUREMENT'

            WHEN MovementType IN
            (
                'SALE',
                'RETURN'
            )
                THEN 'SALES'

            WHEN MovementType IN
            (
                'ADJUSTMENT_IN',
                'ADJUSTMENT_OUT'
            )
                THEN 'ADJUSTMENT'

            WHEN MovementType IN
            (
                'TRANSFER_IN',
                'TRANSFER_OUT'
            )
                THEN 'TRANSFER'

            WHEN MovementType = 'DAMAGED'
                THEN 'LOSS'

            WHEN MovementType IN
            (
                'RESERVATION',
                'RELEASE'
            )
                THEN 'RESERVATION'

            ELSE 'UNKNOWN'

        END AS MovementCategory,

        -- Movement direction

        CASE

            WHEN StockChange > 0
                THEN 'INBOUND'

            WHEN StockChange < 0
                THEN 'OUTBOUND'

            WHEN ReservedChange > 0
                THEN 'RESERVATION_INCREASE'

            WHEN ReservedChange < 0
                THEN 'RESERVATION_DECREASE'

            ELSE 'NO_CHANGE'

        END AS MovementDirection,

        -- Available stock change

        NewAvailable - PreviousAvailable
            AS AvailableChange

    FROM MovementInformation AS MI
)

SELECT

    -- Movement information

    MovementId,
    InventoryId,
    MovementType,
    MovementCategory,
    MovementDirection,
    Quantity,

    -- Product information

    ProductId,
    ProductName,
    SKU,
    IsProductActive,

    -- Warehouse information

    WarehouseId,
    WarehouseCode,
    WarehouseName,
    Country,
    City,
    IsWarehouseActive,

    -- Physical stock information

    PreviousStock,
    NewStock,
    StockChange,

    -- Reserved stock information

    PreviousReserved,
    NewReserved,
    ReservedChange,

    -- Available stock information

    PreviousAvailable,
    NewAvailable,
    AvailableChange,

    -- Financial impact at current cost

    CurrentUnitCost,

    CAST
    (
        Quantity * CurrentUnitCost

        AS DECIMAL(30, 2)

    ) AS CurrentMovementValue,

    CAST
    (
        StockChange * CurrentUnitCost

        AS DECIMAL(30, 2)

    ) AS CurrentStockValueChange,

    CAST
    (
        ReservedChange * CurrentUnitCost

        AS DECIMAL(30, 2)

    ) AS CurrentReservedValueChange,

    -- Reference information

    ReferenceType,
    ReferenceId,
    TransferNumber,
    CurrentTransferStatus,

    -- User information

    CreatedByUserId,
    CreatedByUserEmail,

    CASE

        WHEN CreatedByUserId IS NULL
            THEN 'NO_USER_RECORDED'

        ELSE 'USER'

    END AS ActorType,

    -- Movement details

    Description,
    CreatedAt,

    -- Date dimensions

    CAST(CreatedAt AS DATE)
        AS MovementDate,

    DATEPART(YEAR, CreatedAt)
        AS MovementYear,

    DATEPART(MONTH, CreatedAt)
        AS MovementMonth,

    DATEPART(DAY, CreatedAt)
        AS MovementDay,

    DATEPART(HOUR, CreatedAt)
        AS MovementHour

FROM MovementClassification;

GO