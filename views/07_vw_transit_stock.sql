USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_TransitStock
AS

WITH TransitInformation AS
(
    SELECT

        -- Transfer information

        STS.TransferId,
        STS.TransferNumber,
        STI.TransferItemId,
        STS.Status,

        -- Product information

        P.ProductId,
        P.ProductName,
        P.SKU,
        P.IsActive AS IsProductActive,

        -- Source warehouse

        STS.SourceWarehouseId,
        STS.SourceWarehouseName,
        STS.SourceCountry,
        STS.SourceCity,

        -- Destination warehouse

        STS.DestinationWarehouseId,
        STS.DestinationWarehouseName,
        STS.DestinationCountry,
        STS.DestinationCity,

        STS.IsInternationalTransfer,

        -- Transfer quantities

        STI.RequestedQuantity,
        STI.ShippedQuantity,
        STI.ReceivedQuantity,

        STI.ShippedQuantity -
            STI.ReceivedQuantity
                AS InTransitQuantity,

        -- Product pricing

        P.CostPrice,
        P.SalePrice,
        P.DiscountPrice,

        COALESCE
        (
            P.DiscountPrice,
            P.SalePrice

        ) AS EffectiveSalePrice,

        -- Transfer timestamps

        STS.RequestedAt,
        STS.ApprovedAt,
        STS.ShippedAt,

        -- Transit duration

        DATEDIFF_BIG
        (
            SECOND,
            STS.ShippedAt,
            SYSUTCDATETIME()

        ) AS TransitAgeSeconds

    FROM dbo.vw_StockTransferSummary AS STS

    INNER JOIN dbo.StockTransferItems AS STI
        ON STS.TransferId = STI.TransferId

    INNER JOIN dbo.Products AS P
        ON STI.ProductId = P.ProductId

    WHERE STS.Status = 'IN_TRANSIT'

      AND STI.ShippedQuantity >
          STI.ReceivedQuantity
)

SELECT

    -- Transfer information

    TransferId,
    TransferNumber,
    TransferItemId,
    Status,

    -- Product information

    ProductId,
    ProductName,
    SKU,
    IsProductActive,

    -- Source warehouse

    SourceWarehouseId,
    SourceWarehouseName,
    SourceCountry,
    SourceCity,

    -- Destination warehouse

    DestinationWarehouseId,
    DestinationWarehouseName,
    DestinationCountry,
    DestinationCity,

    IsInternationalTransfer,

    -- Transfer quantities

    RequestedQuantity,
    ShippedQuantity,
    ReceivedQuantity,
    InTransitQuantity,

    -- Product pricing

    CostPrice,
    SalePrice,
    DiscountPrice,
    EffectiveSalePrice,

    -- Transit inventory cost

    CAST
    (
        InTransitQuantity * CostPrice

        AS DECIMAL(30, 2)

    ) AS TransitInventoryCost,

    -- Potential revenue

    CAST
    (
        InTransitQuantity * EffectiveSalePrice

        AS DECIMAL(30, 2)

    ) AS TransitPotentialRevenue,

    -- Potential gross profit

    CAST
    (
        InTransitQuantity *
        (EffectiveSalePrice - CostPrice)

        AS DECIMAL(30, 2)

    ) AS TransitPotentialGrossProfit,

    -- Transfer timestamps

    RequestedAt,
    ApprovedAt,
    ShippedAt,

    -- Transit duration

    TransitAgeSeconds,

    CAST
    (
        TransitAgeSeconds / 60.0

        AS DECIMAL(19, 2)

    ) AS TransitAgeMinutes,

    CAST
    (
        TransitAgeSeconds / 3600.0

        AS DECIMAL(19, 2)

    ) AS TransitAgeHours,

    CAST
    (
        TransitAgeSeconds / 86400.0

        AS DECIMAL(19, 2)

    ) AS TransitAgeDays,

    -- Transit age classification

    CASE

        WHEN TransitAgeSeconds < 0
            THEN 'INVALID_TIMESTAMP'

        WHEN TransitAgeSeconds < 86400
            THEN 'UNDER_24_HOURS'

        WHEN TransitAgeSeconds < 259200
            THEN '1_TO_3_DAYS'

        WHEN TransitAgeSeconds < 604800
            THEN '3_TO_7_DAYS'

        ELSE '7_DAYS_OR_MORE'

    END AS TransitAgeCategory

FROM TransitInformation;

GO