USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_OrderOverview
-- MODULE: Order Reporting
-- GRANULARITY: One row per order
-- UPDATED: Discount & Coupon Financial Integration
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_OrderOverview
AS

--------------------------------------------------
-- 01. ORDER ITEM SUMMARY
--------------------------------------------------

WITH OrderItemSummary AS
(
    SELECT
        OrderId,

        COUNT_BIG(*) AS TotalOrderItems,

        COUNT(DISTINCT ProductId)
            AS DistinctProductCount,

        COUNT(DISTINCT WarehouseId)
            AS WarehouseCount,

        SUM(CAST(Quantity AS BIGINT))
            AS TotalOrderedQuantity,

        SUM(CAST(ReservedQuantity AS BIGINT))
            AS TotalReservedQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS TotalShippedQuantity,

        SUM(CAST(ReturnedQuantity AS BIGINT))
            AS TotalReturnedQuantity,

        SUM
        (
            CAST(ShippedQuantity AS BIGINT)
            - ReturnedQuantity
        ) AS NetShippedQuantity,

        SUM(LineSubtotal)
            AS ItemSubtotal,

        SUM(TotalLineDiscountAmount)
            AS ItemDiscountAmount,

        SUM(DiscountAmount)
            AS ItemBaseDiscountAmount,

        SUM(CampaignDiscountAmount)
            AS ItemCampaignDiscountAmount,

        SUM(NetLineAmountAfterCampaign)
            AS ItemNetProductAmount,

        SUM(TaxAmount)
            AS ItemTaxAmount,

        SUM(LineTotalAfterCampaign)
            AS ItemTotalAmount,

        SUM(LineCost)
            AS TotalProductCost,

        SUM(LineGrossProfit)
            AS PotentialGrossProfitBeforeCampaign,

        SUM(LineGrossProfitAfterCampaign)
            AS PotentialGrossProfit,

        SUM
        (
            CAST
            (
                LineTotalAfterCampaign
                AS DECIMAL(28,2)
            )

            * CAST(ReturnedQuantity AS DECIMAL(10,0))

            / NULLIF(Quantity, 0)

        ) AS EstimatedReturnedProductAmount

    FROM dbo.OrderItems

    GROUP BY OrderId
),

--------------------------------------------------
-- 02. LATEST STATUS HISTORY
--------------------------------------------------

LatestStatusHistory AS
(
    SELECT
        OrderId,
        PreviousStatus,
        NewStatus,
        ChangedByUserId,
        ChangeSource,
        Reason,
        CreatedAt,

        ROW_NUMBER() OVER
        (
            PARTITION BY OrderId

            ORDER BY
                CreatedAt DESC,
                OrderStatusHistoryId DESC

        ) AS RowNumber

    FROM dbo.OrderStatusHistory
),

--------------------------------------------------
-- 03. STATUS HISTORY SUMMARY
--------------------------------------------------

StatusHistorySummary AS
(
    SELECT
        OrderId,

        COUNT_BIG(*) AS TotalStatusHistoryRecords,

        MIN(CreatedAt) AS FirstStatusChangeAt,

        MAX(CreatedAt) AS LastStatusChangeAt

    FROM dbo.OrderStatusHistory

    GROUP BY OrderId
)

--------------------------------------------------
-- 04. ORDER OVERVIEW
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    O.OrderId,
    O.OrderNumber,
    O.OrderStatus,
    O.CurrencyCode,

    CASE

        WHEN O.OrderStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED'
        )
            THEN 'ACTIVE'

        WHEN O.OrderStatus = 'COMPLETED'

            THEN 'SUCCESSFUL'

        WHEN O.OrderStatus IN
        (
            'CANCELLED',
            'RETURNED',
            'DELIVERY_FAILED'
        )
            THEN 'CLOSED_UNSUCCESSFUL'

        WHEN O.OrderStatus = 'PARTIALLY_RETURNED'

            THEN 'PARTIALLY_RETURNED'

        ELSE 'UNKNOWN'

    END AS OrderStatusCategory,

    --------------------------------------------------
    -- CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    U.UserId AS CustomerUserId,

    U.Email AS CustomerEmail,

    C.Phone AS CustomerPhone,

    C.LoyaltyPoints,

    U.IsActive AS IsCustomerActive,

    --------------------------------------------------
    -- ORDER ITEM SUMMARY
    --------------------------------------------------

    COALESCE(OIS.TotalOrderItems, 0)
        AS TotalOrderItems,

    COALESCE(OIS.DistinctProductCount, 0)
        AS DistinctProductCount,

    COALESCE(OIS.WarehouseCount, 0)
        AS WarehouseCount,

    COALESCE(OIS.TotalOrderedQuantity, 0)
        AS TotalOrderedQuantity,

    COALESCE(OIS.TotalReservedQuantity, 0)
        AS TotalReservedQuantity,

    COALESCE(OIS.TotalShippedQuantity, 0)
        AS TotalShippedQuantity,

    COALESCE(OIS.TotalReturnedQuantity, 0)
        AS TotalReturnedQuantity,

    COALESCE(OIS.NetShippedQuantity, 0)
        AS NetShippedQuantity,

    --------------------------------------------------
    -- REMAINING QUANTITIES
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING'
        )

        THEN

            COALESCE(OIS.TotalOrderedQuantity, 0)

            - COALESCE(OIS.TotalShippedQuantity, 0)

        ELSE 0

    END AS RemainingShipmentQuantity,

    --------------------------------------------------
    -- FINANCIAL INFORMATION
    --------------------------------------------------

    O.Subtotal,

    O.DiscountAmount,

    O.Subtotal - O.DiscountAmount
        AS NetProductRevenue,

    O.TaxAmount,

    O.ShippingAmount,

    O.TotalAmount,

    COALESCE(OIS.TotalProductCost, 0)
        AS TotalProductCost,

    COALESCE(OIS.PotentialGrossProfit, 0)
        AS PotentialGrossProfit,

    --------------------------------------------------
    -- DISCOUNT RATE
    --------------------------------------------------

    CAST
    (
        O.DiscountAmount * 100.0

        / NULLIF(O.Subtotal, 0)

        AS DECIMAL(19,2)

    ) AS DiscountPercentage,

    --------------------------------------------------
    -- POTENTIAL GROSS PROFIT MARGIN
    --------------------------------------------------

    CAST
    (
        CAST
        (
            COALESCE(OIS.PotentialGrossProfit, 0)

            AS DECIMAL(28,2)
        )

        * 100.0

        / NULLIF
        (
            O.Subtotal - O.DiscountAmount,
            0
        )

        AS DECIMAL(19,2)

    ) AS PotentialGrossProfitMargin,

    --------------------------------------------------
    -- COMPLETED ORDER FINANCIAL METRICS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

            THEN O.TotalAmount

        ELSE 0

    END AS CompletedOrderAmount,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

            THEN O.Subtotal - O.DiscountAmount

        ELSE 0

    END AS CompletedNetProductRevenue,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

            THEN COALESCE(OIS.TotalProductCost, 0)

        ELSE 0

    END AS CompletedProductCost,

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

            THEN COALESCE(OIS.PotentialGrossProfit, 0)

        ELSE 0

    END AS CompletedGrossProfit,

    --------------------------------------------------
    -- CANCELLED AND RETURNED ORDER AMOUNTS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

            THEN O.TotalAmount

        ELSE 0

    END AS CancelledOrderAmount,

    CASE

        WHEN O.OrderStatus = 'RETURNED'

            THEN O.TotalAmount

        ELSE 0

    END AS ReturnedOrderAmount,

    --------------------------------------------------
    -- SHIPPING ADDRESS
    --------------------------------------------------

    SA.RecipientName AS ShippingRecipientName,

    SA.Phone AS ShippingPhone,

    SA.Country AS ShippingCountry,

    SA.City AS ShippingCity,

    SA.District AS ShippingDistrict,

    SA.PostalCode AS ShippingPostalCode,

    SA.AddressLine AS ShippingAddressLine,

    SA.DeliveryInstructions,

    --------------------------------------------------
    -- BILLING ADDRESS
    --------------------------------------------------

    BA.RecipientName AS BillingRecipientName,

    BA.Country AS BillingCountry,

    BA.City AS BillingCity,

    BA.District AS BillingDistrict,

    BA.PostalCode AS BillingPostalCode,

    BA.AddressLine AS BillingAddressLine,

    BA.CompanyName AS BillingCompanyName,

    BA.TaxOffice AS BillingTaxOffice,

    BA.TaxNumber AS BillingTaxNumber,

    --------------------------------------------------
    -- ORDER LIFECYCLE DATES
    --------------------------------------------------

    O.OrderDate,

    CAST(O.OrderDate AS DATE)
        AS OrderDateOnly,

    YEAR(O.OrderDate)
        AS OrderYear,

    MONTH(O.OrderDate)
        AS OrderMonth,

    DAY(O.OrderDate)
        AS OrderDay,

    O.ConfirmedAt,
    O.ProcessingAt,
    O.ShippedAt,
    O.DeliveredAt,
    O.CompletedAt,
    O.CancelledAt,
    O.ReturnedAt,

    --------------------------------------------------
    -- LIFECYCLE DURATIONS
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        O.OrderDate,
        O.ConfirmedAt

    ) AS ConfirmationDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.ConfirmedAt,
        O.ProcessingAt

    ) AS ProcessingWaitSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.ProcessingAt,
        O.ShippedAt

    ) AS PreparationDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.ShippedAt,
        O.DeliveredAt

    ) AS DeliveryDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.DeliveredAt,
        O.CompletedAt

    ) AS CompletionDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.OrderDate,
        O.CompletedAt

    ) AS OrderLifecycleSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.OrderDate,
        O.CancelledAt

    ) AS CancellationDurationSeconds,

    DATEDIFF_BIG
    (
        SECOND,
        O.DeliveredAt,
        O.ReturnedAt

    ) AS ReturnDurationSeconds,

    --------------------------------------------------
    -- ACTIVE ORDER AGE
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED'
        )

        THEN DATEDIFF_BIG
        (
            SECOND,
            O.OrderDate,
            SYSUTCDATETIME()
        )

        ELSE NULL

    END AS ActiveOrderAgeSeconds,

    --------------------------------------------------
    -- STATUS HISTORY INFORMATION
    --------------------------------------------------

    COALESCE(SHS.TotalStatusHistoryRecords, 0)
        AS TotalStatusHistoryRecords,

    SHS.FirstStatusChangeAt,

    SHS.LastStatusChangeAt,

    LSH.PreviousStatus AS LastPreviousStatus,

    LSH.NewStatus AS LastRecordedStatus,

    LSH.ChangedByUserId AS LastChangedByUserId,

    LSH.ChangeSource AS LastChangeSource,

    LSH.Reason AS LastStatusChangeReason,

    --------------------------------------------------
    -- OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.OrderStatus IN
            (
                'PENDING',
                'CONFIRMED',
                'PROCESSING',
                'SHIPPED',
                'DELIVERED'
            )

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsActiveOrder,

    CAST
    (
        CASE
            WHEN O.OrderStatus = 'COMPLETED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsCompletedOrder,

    CAST
    (
        CASE
            WHEN O.OrderStatus = 'CANCELLED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsCancelledOrder,

    CAST
    (
        CASE
            WHEN O.OrderStatus = 'RETURNED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsReturnedOrder,

    CAST
    (
        CASE
            WHEN COALESCE(OIS.WarehouseCount, 0) > 1
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsMultiWarehouseOrder,

    CAST
    (
        CASE

            WHEN COALESCE(OIS.TotalOrderedQuantity, 0) > 0

             AND OIS.TotalOrderedQuantity
                 = OIS.TotalShippedQuantity

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsFullyShipped,

    CAST
    (
        CASE

            WHEN COALESCE(OIS.TotalReservedQuantity, 0) > 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasActiveReservation,

    CAST
    (
        CASE

            WHEN SA.OrderAddressId IS NOT NULL

             AND BA.OrderAddressId IS NOT NULL

                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasRequiredAddresses,

    --------------------------------------------------
    -- DATA CONSISTENCY FLAGS
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN O.Subtotal
                 = COALESCE(OIS.ItemSubtotal, 0)

             AND O.DiscountAmount
                 = COALESCE(OIS.ItemDiscountAmount, 0)

             AND O.BaseProductDiscountAmount
                 = COALESCE(OIS.ItemBaseDiscountAmount, 0)

             AND O.CampaignDiscountAmount
                 = COALESCE(OIS.ItemCampaignDiscountAmount, 0)

             AND O.Subtotal - O.DiscountAmount
                 = COALESCE(OIS.ItemNetProductAmount, 0)

             AND O.TaxAmount
                 = COALESCE(OIS.ItemTaxAmount, 0)

             AND O.ShippingAmount
                 = O.BaseShippingAmount
                   - O.ShippingDiscountAmount

             AND O.TotalAmount
                 = CAST
                   (
                       COALESCE(OIS.ItemTotalAmount, 0)
                       AS DECIMAL(28,2)
                   )
                   + O.ShippingAmount

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsFinanciallyConsistent,

    CAST
    (
        CASE

            WHEN O.OrderStatus = LSH.NewStatus

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsStatusHistoryConsistent,

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    O.CustomerNotes,

    O.InternalNotes,

    O.CancellationReason,

    O.CreatedByUserId,

    CU.Email AS CreatedByUserEmail,

    O.CreatedAt,

    O.UpdatedAt,

    --------------------------------------------------
    -- 05. CAMPAIGN FINANCIAL INFORMATION
    --------------------------------------------------

    O.BaseProductDiscountAmount,

    O.CampaignDiscountAmount,

    O.DiscountAmount
        AS TotalProductDiscountAmount,

    O.BaseShippingAmount,

    O.ShippingDiscountAmount,

    O.TotalCampaignSavings,

    CAST
    (
        O.DiscountAmount + O.ShippingDiscountAmount

        AS DECIMAL(28,2)

    ) AS TotalOrderSavings,

    CAST
    (
        O.Subtotal - O.BaseProductDiscountAmount

        AS DECIMAL(19,2)

    ) AS NetProductRevenueBeforeCampaign,

    --------------------------------------------------
    -- 06. CAMPAIGN PROFITABILITY
    --------------------------------------------------

    COALESCE(OIS.PotentialGrossProfitBeforeCampaign, 0)

        AS PotentialGrossProfitBeforeCampaign,

    CAST
    (
        COALESCE
        (
            OIS.PotentialGrossProfitBeforeCampaign,
            0
        )

        AS DECIMAL(28,2)
    )

    - CAST
      (
          COALESCE(OIS.PotentialGrossProfit, 0)

          AS DECIMAL(28,2)
      )

        AS CampaignGrossProfitReduction,

    CAST
    (
        O.CampaignDiscountAmount * 100.0

        / NULLIF
        (
            O.Subtotal - O.BaseProductDiscountAmount,
            0
        )

        AS DECIMAL(19,2)

    ) AS CampaignDiscountPercentage,

    CAST
    (
        O.ShippingDiscountAmount * 100.0

        / NULLIF(O.BaseShippingAmount, 0)

        AS DECIMAL(19,2)

    ) AS ShippingDiscountPercentage,

    --------------------------------------------------
    -- 07. CAMPAIGN LIFECYCLE METRICS
    --------------------------------------------------

    CASE

        WHEN O.OrderStatus = 'COMPLETED'

            THEN O.TotalCampaignSavings

        ELSE 0

    END AS CompletedCampaignSavings,

    CASE

        WHEN O.OrderStatus = 'CANCELLED'

            THEN O.TotalCampaignSavings

        ELSE 0

    END AS CancelledCampaignSavings,

    --------------------------------------------------
    -- 08. RETURN FINANCIAL METRICS
    --------------------------------------------------

    CAST
    (
        COALESCE(OIS.EstimatedReturnedProductAmount, 0)

        AS DECIMAL(28,2)

    ) AS EstimatedReturnedProductAmount,

    --------------------------------------------------
    -- 09. EXTENDED OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN O.BaseProductDiscountAmount > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasBaseProductDiscount,

    CAST
    (
        CASE
            WHEN O.CampaignDiscountAmount > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignDiscount,

    CAST
    (
        CASE
            WHEN O.ShippingDiscountAmount > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasShippingDiscount,

    CAST
    (
        CASE
            WHEN O.TotalCampaignSavings > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignSavings,

    CAST
    (
        CASE
            WHEN O.OrderStatus = 'PARTIALLY_RETURNED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsPartiallyReturnedOrder,

    CAST
    (
        CASE
            WHEN O.OrderStatus = 'DELIVERY_FAILED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsDeliveryFailedOrder,

    CAST
    (
        CASE
            WHEN COALESCE(OIS.TotalReturnedQuantity, 0) > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasReturnedItems,

    CAST
    (
        CASE

            WHEN COALESCE
                 (
                     OIS.PotentialGrossProfitBeforeCampaign,
                     0
                 ) >= 0

             AND COALESCE(OIS.PotentialGrossProfit, 0) < 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS HasCampaignInducedLoss

FROM dbo.Orders AS O

INNER JOIN dbo.Customers AS C

    ON O.CustomerId = C.CustomerId

INNER JOIN dbo.Users AS U

    ON C.UserId = U.UserId

LEFT JOIN OrderItemSummary AS OIS

    ON O.OrderId = OIS.OrderId

LEFT JOIN dbo.OrderAddresses AS SA

    ON O.OrderId = SA.OrderId

   AND SA.AddressType = 'SHIPPING'

LEFT JOIN dbo.OrderAddresses AS BA

    ON O.OrderId = BA.OrderId

   AND BA.AddressType = 'BILLING'

LEFT JOIN LatestStatusHistory AS LSH

    ON O.OrderId = LSH.OrderId

   AND LSH.RowNumber = 1

LEFT JOIN StatusHistorySummary AS SHS

    ON O.OrderId = SHS.OrderId

LEFT JOIN dbo.Users AS CU

    ON O.CreatedByUserId = CU.UserId;

GO

--------------------------------------------------
-- VERIFICATION
--------------------------------------------------

SELECT

    OrderId,
    OrderNumber,
    OrderStatus,
    OrderStatusCategory,
    CurrencyCode,

    Subtotal,

    BaseProductDiscountAmount,
    CampaignDiscountAmount,
    TotalProductDiscountAmount,

    NetProductRevenueBeforeCampaign,
    NetProductRevenue,

    BaseShippingAmount,
    ShippingDiscountAmount,
    ShippingAmount,

    TotalCampaignSavings,
    TotalOrderSavings,

    TotalAmount,

    PotentialGrossProfitBeforeCampaign,
    PotentialGrossProfit,

    CampaignGrossProfitReduction,

    IsFinanciallyConsistent,
    IsStatusHistoryConsistent

FROM dbo.vw_OrderOverview

WHERE HasCampaignSavings = 1

ORDER BY OrderId;

GO

--------------------------------------------------
-- FINANCIAL INTEGRATION SUMMARY
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalOrders,

    COUNT_BIG
    (
        CASE
            WHEN HasCampaignSavings = 1
                THEN 1
        END
    ) AS CampaignOrderCount,

    COUNT_BIG
    (
        CASE
            WHEN IsFinanciallyConsistent = 0
                THEN 1
        END
    ) AS InconsistentOrderCount,

    COUNT_BIG
    (
        CASE
            WHEN OrderStatusCategory = 'UNKNOWN'
                THEN 1
        END
    ) AS UnknownOrderStatusCount,

    CASE

        WHEN COUNT_BIG
        (
            CASE
                WHEN IsFinanciallyConsistent = 0
                    THEN 1
            END
        ) = 0

        THEN 'PASSED'

        ELSE 'FAILED'

    END AS FinancialIntegrationStatus

FROM dbo.vw_OrderOverview;

GO