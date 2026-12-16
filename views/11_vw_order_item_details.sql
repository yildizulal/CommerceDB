USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_OrderItemDetails
-- MODULE: Order Reporting
-- GRANULARITY: One row per order item
-- UPDATED: Discount & Coupon Financial Integration
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_OrderItemDetails
AS

SELECT

    --------------------------------------------------
    -- 01. ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CurrencyCode,

    O.OrderDate,

    CAST(O.OrderDate AS DATE) AS OrderDateOnly,

    YEAR(O.OrderDate) AS OrderYear,
    MONTH(O.OrderDate) AS OrderMonth,
    DAY(O.OrderDate) AS OrderDay,

    --------------------------------------------------
    -- 02. CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    U.UserId AS CustomerUserId,

    U.Email AS CustomerEmail,

    U.IsActive AS IsCustomerActive,

    --------------------------------------------------
    -- 03. ORDER ITEM INFORMATION
    --------------------------------------------------

    OI.OrderItemId,

    OI.ProductId,

    OI.ProductName,

    OI.SKU,

    --------------------------------------------------
    -- 04. CURRENT PRODUCT INFORMATION
    --------------------------------------------------

    P.ProductName AS CurrentProductName,

    P.SKU AS CurrentSKU,

    P.IsActive AS IsProductActive,

    P.CostPrice AS CurrentCatalogUnitCost,

    P.SalePrice AS CurrentCatalogUnitPrice,

    P.DiscountPrice AS CurrentCatalogDiscountPrice,

    COALESCE
    (
        P.DiscountPrice,
        P.SalePrice

    ) AS CurrentCatalogEffectivePrice,

    --------------------------------------------------
    -- 05. WAREHOUSE INFORMATION
    --------------------------------------------------

    W.WarehouseId,

    W.WarehouseCode,

    W.WarehouseName,

    W.Country AS WarehouseCountry,

    W.City AS WarehouseCity,

    W.IsActive AS IsWarehouseActive,

    --------------------------------------------------
    -- 06. QUANTITY INFORMATION
    --------------------------------------------------

    OI.Quantity AS OrderedQuantity,

    OI.ReservedQuantity,

    OI.ShippedQuantity,

    OI.ReturnedQuantity,

    OI.ShippedQuantity - OI.ReturnedQuantity
        AS NetShippedQuantity,

    CASE

        WHEN O.OrderStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING'
        )

        THEN OI.Quantity - OI.ShippedQuantity

        ELSE 0

    END AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- 07. HISTORICAL PRICE AND COST SNAPSHOTS
    --------------------------------------------------

    OI.UnitCost,

    OI.UnitPrice,

    CAST
    (
        OI.TotalLineDiscountAmount
        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS UnitDiscountAmount,

    CAST
    (
        OI.NetLineAmountAfterCampaign
        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS EffectiveUnitPrice,

    --------------------------------------------------
    -- 08. LINE FINANCIAL INFORMATION
    --------------------------------------------------

    OI.LineSubtotal,

    OI.DiscountAmount,

    OI.NetLineAmountAfterCampaign
        AS NetLineRevenue,

    OI.TaxAmount,

    OI.LineTotalAfterCampaign
        AS LineTotal,

    OI.LineCost,

    OI.LineGrossProfitAfterCampaign
        AS LineGrossProfit,

    --------------------------------------------------
    -- 09. DISCOUNT AND PROFITABILITY
    --------------------------------------------------

    CAST
    (
        OI.TotalLineDiscountAmount * 100.0

        / NULLIF(OI.LineSubtotal, 0)

        AS DECIMAL(19,2)

    ) AS DiscountPercentage,

    CAST
    (
        OI.LineGrossProfitAfterCampaign * 100.0

        / NULLIF
        (
            OI.NetLineAmountAfterCampaign,
            0
        )

        AS DECIMAL(19,2)

    ) AS GrossProfitMargin,

    CAST
    (
        OI.LineGrossProfitAfterCampaign

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS GrossProfitPerUnit,

    --------------------------------------------------
    -- 10. CATALOG PRICE CHANGE ANALYSIS
    -- Catalog prices currently use TRY
    --------------------------------------------------

    CASE

        WHEN O.CurrencyCode = 'TRY'

        THEN CAST
        (
            P.CostPrice - OI.UnitCost

            AS DECIMAL(19,2)
        )

        ELSE NULL

    END AS UnitCostChange,

    CASE

        WHEN O.CurrencyCode = 'TRY'

        THEN CAST
        (
            P.SalePrice - OI.UnitPrice

            AS DECIMAL(19,2)
        )

        ELSE NULL

    END AS UnitPriceChange,

    CASE

        WHEN O.CurrencyCode = 'TRY'

        THEN CAST
        (
            (P.SalePrice - OI.UnitPrice) * 100.0

            / NULLIF(OI.UnitPrice, 0)

            AS DECIMAL(19,2)
        )

        ELSE NULL

    END AS UnitPriceChangePercentage,

    --------------------------------------------------
    -- 11. COMPLETED SALES METRICS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.ShippedQuantity - OI.ReturnedQuantity

        ELSE 0

    END AS CompletedSalesQuantity,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.NetLineAmountAfterCampaign

        ELSE 0

    END AS CompletedNetRevenue,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.LineCost

        ELSE 0

    END AS CompletedProductCost,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.LineGrossProfitAfterCampaign

        ELSE 0

    END AS CompletedGrossProfit,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.LineTotalAfterCampaign

        ELSE 0

    END AS CompletedLineAmount,

    --------------------------------------------------
    -- 12. CANCELLED ORDER METRICS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

        THEN OI.Quantity

        ELSE 0

    END AS CancelledQuantity,

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

        THEN OI.LineTotalAfterCampaign

        ELSE 0

    END AS CancelledLineAmount,

    --------------------------------------------------
    -- 13. RETURN METRICS
    --------------------------------------------------

    CAST
    (
        OI.LineTotalAfterCampaign

        * CAST(OI.ReturnedQuantity AS DECIMAL(10,0))

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS ReturnedLineAmount,

    CAST
    (
        OI.UnitCost * OI.ReturnedQuantity

        AS DECIMAL(19,2)

    ) AS ReturnedProductCost,

    CAST
    (
        OI.NetLineAmountAfterCampaign

        * CAST(OI.ReturnedQuantity AS DECIMAL(10,0))

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS ReturnedNetRevenue,

    --------------------------------------------------
    -- 14. FULFILLMENT PERCENTAGES
    --------------------------------------------------

    CAST
    (
        OI.ReservedQuantity * 100.0

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS ReservationPercentage,

    CAST
    (
        OI.ShippedQuantity * 100.0

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS ShipmentPercentage,

    CAST
    (
        OI.ReturnedQuantity * 100.0

        / NULLIF(OI.ShippedQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ReturnPercentage,

    --------------------------------------------------
    -- 15. ITEM FULFILLMENT STATUS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

            THEN 'CANCELLED'

        WHEN OI.ReturnedQuantity = OI.Quantity

            THEN 'FULLY_RETURNED'

        WHEN OI.ReturnedQuantity > 0

            THEN 'PARTIALLY_RETURNED'

        WHEN O.OrderStatus = 'COMPLETED'

         AND OI.ShippedQuantity = OI.Quantity

            THEN 'COMPLETED'

        WHEN O.OrderStatus = 'DELIVERED'

         AND OI.ShippedQuantity = OI.Quantity

            THEN 'DELIVERED'

        WHEN OI.ShippedQuantity = OI.Quantity

            THEN 'FULLY_SHIPPED'

        WHEN OI.ShippedQuantity > 0

            THEN 'PARTIALLY_SHIPPED'

        WHEN OI.ReservedQuantity = OI.Quantity

            THEN 'FULLY_RESERVED'

        WHEN OI.ReservedQuantity > 0

            THEN 'PARTIALLY_RESERVED'

        ELSE 'AWAITING_RESERVATION'

    END AS ItemFulfillmentStatus,

    --------------------------------------------------
    -- 16. OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN OI.ReservedQuantity > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasActiveReservation,

    CAST
    (
        CASE
            WHEN OI.ShippedQuantity = OI.Quantity THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFullyShipped,

    CAST
    (
        CASE
            WHEN OI.ReturnedQuantity > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasReturn,

    CAST
    (
        CASE
            WHEN OI.ReturnedQuantity = OI.Quantity THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsFullyReturned,

    CAST
    (
        CASE
            WHEN OI.LineGrossProfitAfterCampaign > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS IsProfitable,

    CAST
    (
        CASE
            WHEN OI.TotalLineDiscountAmount > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasDiscount,

    --------------------------------------------------
    -- 17. CURRENT INVENTORY INFORMATION
    --------------------------------------------------

    I.InventoryId,

    I.StockQuantity AS CurrentStockQuantity,

    I.ReservedQuantity AS CurrentInventoryReservedQuantity,

    I.AvailableQuantity AS CurrentAvailableQuantity,

    --------------------------------------------------
    -- 18. ORDER LIFECYCLE DATES
    --------------------------------------------------

    O.ConfirmedAt,

    O.ProcessingAt,

    O.ShippedAt,

    O.DeliveredAt,

    O.CompletedAt,

    O.CancelledAt,

    O.ReturnedAt,

    --------------------------------------------------
    -- 19. AUDIT INFORMATION
    --------------------------------------------------

    OI.Notes,

    OI.CreatedAt,

    OI.UpdatedAt,

    --------------------------------------------------
    -- 20. CAMPAIGN FINANCIAL INFORMATION
    --------------------------------------------------

    OI.DiscountAmount
        AS BaseProductDiscountAmount,

    OI.CampaignDiscountAmount,

    OI.TotalLineDiscountAmount,

    CAST
    (
        OI.LineSubtotal - OI.DiscountAmount

        AS DECIMAL(19,2)

    ) AS NetLineAmountBeforeCampaign,

    OI.NetLineAmountAfterCampaign,

    OI.LineTotal
        AS LineTotalBeforeCampaignAtCurrentTax,

    OI.LineTotalAfterCampaign,

    OI.LineGrossProfit
        AS LineGrossProfitBeforeCampaign,

    OI.LineGrossProfitAfterCampaign,

    --------------------------------------------------
    -- 21. CAMPAIGN UNIT PRICE ANALYSIS
    --------------------------------------------------

    CAST
    (
        OI.DiscountAmount

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS UnitBaseDiscountAmount,

    CAST
    (
        OI.CampaignDiscountAmount

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS UnitCampaignDiscountAmount,

    CAST
    (
        (OI.LineSubtotal - OI.DiscountAmount)

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS EffectiveUnitPriceBeforeCampaign,

    --------------------------------------------------
    -- 22. CAMPAIGN PROFITABILITY ANALYSIS
    --------------------------------------------------

    CAST
    (
        OI.CampaignDiscountAmount * 100.0

        / NULLIF
        (
            OI.LineSubtotal - OI.DiscountAmount,
            0
        )

        AS DECIMAL(19,2)

    ) AS CampaignDiscountPercentage,

    CAST
    (
        OI.LineGrossProfit * 100.0

        / NULLIF
        (
            OI.LineSubtotal - OI.DiscountAmount,
            0
        )

        AS DECIMAL(19,2)

    ) AS GrossProfitMarginBeforeCampaign,

    CAST
    (
        OI.LineGrossProfit - OI.LineGrossProfitAfterCampaign

        AS DECIMAL(19,2)

    ) AS CampaignGrossProfitReduction,

    --------------------------------------------------
    -- 23. CAMPAIGN OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN OI.DiscountAmount > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasBaseProductDiscount,

    CAST
    (
        CASE
            WHEN OI.CampaignDiscountAmount > 0 THEN 1
            ELSE 0
        END

        AS BIT

    ) AS HasCampaignDiscount,

    CAST
    (
        CASE

            WHEN OI.LineGrossProfit >= 0

             AND OI.LineGrossProfitAfterCampaign < 0

                THEN 1

            ELSE 0

        END

        AS BIT

    ) AS HasCampaignInducedLoss,

    --------------------------------------------------
    -- 24. CAMPAIGN LIFECYCLE METRICS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

        THEN OI.CampaignDiscountAmount

        ELSE 0

    END AS CompletedCampaignDiscountAmount,

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

        THEN OI.CampaignDiscountAmount

        ELSE 0

    END AS CancelledCampaignDiscountAmount,

    CAST
    (
        OI.CampaignDiscountAmount

        * CAST(OI.ReturnedQuantity AS DECIMAL(10,0))

        / NULLIF(OI.Quantity, 0)

        AS DECIMAL(19,2)

    ) AS ReturnedCampaignDiscountAmount

FROM dbo.OrderItems AS OI

INNER JOIN dbo.Orders AS O

    ON OI.OrderId = O.OrderId

INNER JOIN dbo.Customers AS C

    ON O.CustomerId = C.CustomerId

INNER JOIN dbo.Users AS U

    ON C.UserId = U.UserId

INNER JOIN dbo.Products AS P

    ON OI.ProductId = P.ProductId

INNER JOIN dbo.Warehouses AS W

    ON OI.WarehouseId = W.WarehouseId

INNER JOIN dbo.Inventory AS I

    ON OI.ProductId = I.ProductId

   AND OI.WarehouseId = I.WarehouseId;

GO

--------------------------------------------------
-- VERIFICATION
--------------------------------------------------

SELECT

    OrderId,

    OrderItemId,

    OrderStatus,

    ProductName,

    CurrencyCode,

    LineSubtotal,

    BaseProductDiscountAmount,

    CampaignDiscountAmount,

    TotalLineDiscountAmount,

    NetLineAmountBeforeCampaign,

    NetLineAmountAfterCampaign,

    TaxAmount,

    LineTotal,

    LineTotalAfterCampaign,

    LineGrossProfitBeforeCampaign,

    LineGrossProfitAfterCampaign,

    CampaignGrossProfitReduction,

    HasDiscount,

    HasCampaignDiscount,

    HasCampaignInducedLoss

FROM dbo.vw_OrderItemDetails

WHERE CampaignDiscountAmount > 0

ORDER BY OrderId, OrderItemId;

GO