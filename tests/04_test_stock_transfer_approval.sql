SELECT
    ST.TransferNumber,
    P.ProductName,
    W.WarehouseName,
    IM.MovementType,
    IM.Quantity,
    IM.PreviousStock,
    IM.NewStock,
    IM.PreviousReserved,
    IM.NewReserved,
    IM.CreatedAt

FROM dbo.InventoryMovements AS IM

INNER JOIN dbo.Inventory AS I
    ON IM.InventoryId = I.InventoryId

INNER JOIN dbo.Products AS P
    ON I.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W
    ON I.WarehouseId = W.WarehouseId

INNER JOIN dbo.StockTransfers AS ST
    ON IM.ReferenceId = ST.TransferId

WHERE IM.ReferenceType = 'STOCK_TRANSFER'
    AND IM.MovementType = 'RESERVATION'
    AND ST.TransferNumber = 'TRF-0003'

ORDER BY IM.MovementId;

GO

SELECT
    @@TRANCOUNT AS OpenTransactions,
    XACT_STATE() AS TransactionState;

GO