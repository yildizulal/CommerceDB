USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_OrderCancellationReturnSummary
AS

--------------------------------------------------
-- 01. CANCELLATION AND RETURN HISTORY
--------------------------------------------------

WITH ClosureHistory AS
(
    SELECT

        OrderId,

        OrderStatusHistoryId,

        PreviousStatus,

        NewStatus,

        ChangedByUserId,

        ChangedByUserEmail,

        ChangeSource,

        Reason,

        Notes,

        StatusChangedAt,

        ROW_NUMBER() OVER
        (
            PARTITION BY OrderId

            ORDER BY
                StatusChangedAt DESC,
                OrderStatusHistoryId DESC

        ) AS RowNumber

    FROM dbo.vw_OrderStatusHistory

        WHERE NewStatus IN
    (
        'CANCELLED',
        'RETURNED',
        'PARTIALLY_RETURNED',
        'DELIVERY_FAILED'
    )
),

--------------------------------------------------
-- 02. INVENTORY MOVEMENT AGGREGATION
--------------------------------------------------

InventoryMovementSummary AS
(
    SELECT

        ReferenceId AS OrderId,

        COUNT_BIG(*) AS TotalInventoryMovements,

        --------------------------------------------------
        -- RESERVATION MOVEMENTS
        --------------------------------------------------

        SUM
        (
            CASE WHEN MovementType = 'RESERVATION'
                THEN CAST(Quantity AS BIGINT)
                ELSE 0
            END
        ) AS HistoricallyReservedQuantity,

        --------------------------------------------------
        -- RELEASE MOVEMENTS
        --------------------------------------------------

        SUM
        (
            CASE WHEN MovementType = 'RELEASE'
                THEN CAST(Quantity AS BIGINT)
                ELSE 0
            END
        ) AS ReleasedReservationQuantity,

        --------------------------------------------------
        -- SALE MOVEMENTS
        --------------------------------------------------

        SUM
        (
            CASE WHEN MovementType = 'SALE'
                THEN CAST(Quantity AS BIGINT)
                ELSE 0
            END
        ) AS InventorySaleQuantity,

        --------------------------------------------------
        -- RETURN MOVEMENTS
        --------------------------------------------------

        SUM
        (
            CASE WHEN MovementType = 'RETURN'
                THEN CAST(Quantity AS BIGINT)
                ELSE 0
            END
        ) AS RestockedQuantity,

        --------------------------------------------------
        -- NET INVENTORY CHANGES
        --------------------------------------------------

        SUM
        (
            CAST(NewStock AS BIGINT)
            - PreviousStock

        ) AS NetPhysicalStockChange,

        SUM
        (
            CAST(NewReserved AS BIGINT)
            - PreviousReserved

        ) AS NetReservationChange,

        MIN(CreatedAt)
            AS FirstInventoryMovementAt,

        MAX(CreatedAt)
            AS LastInventoryMovementAt

    FROM dbo.InventoryMovements

    WHERE ReferenceType = 'ORDER'

    GROUP BY ReferenceId
),

--------------------------------------------------
-- 03. PRODUCT AND WAREHOUSE MOVEMENT INTEGRITY
--------------------------------------------------

InventoryMovementDetails AS
(
    SELECT

        IM.ReferenceId AS OrderId,

        I.ProductId,

        I.WarehouseId,

        SUM
        (
            CAST(IM.NewStock AS BIGINT)
            - IM.PreviousStock

        ) AS NetPhysicalStockChange,

        SUM
        (
            CAST(IM.NewReserved AS BIGINT)
            - IM.PreviousReserved

        ) AS NetReservationChange,

        SUM
        (
            CASE WHEN IM.MovementType = 'SALE'
                THEN CAST(IM.Quantity AS BIGINT)
                ELSE 0
            END
        ) AS SaleQuantity,

        SUM
        (
            CASE WHEN IM.MovementType = 'RETURN'
                THEN CAST(IM.Quantity AS BIGINT)
                ELSE 0
            END
        ) AS ReturnQuantity

    FROM dbo.InventoryMovements AS IM

    INNER JOIN dbo.Inventory AS I
        ON IM.InventoryId = I.InventoryId

    WHERE IM.ReferenceType = 'ORDER'

    GROUP BY

        IM.ReferenceId,

        I.ProductId,

        I.WarehouseId
),

--------------------------------------------------
-- 04. ITEM LEVEL INVENTORY RECONCILIATION
--------------------------------------------------

ItemInventoryReconciliation AS
(
    SELECT

        COALESCE(OI.OrderId, IMD.OrderId)
            AS OrderId,

        SUM
        (
            CASE

                WHEN OI.OrderItemId IS NULL
                    THEN CAST(1 AS BIGINT)

                WHEN COALESCE(IMD.SaleQuantity, 0)
                     <> OI.ShippedQuantity
                    THEN CAST(1 AS BIGINT)

                WHEN COALESCE(IMD.ReturnQuantity, 0)
                     <> OI.ReturnedQuantity
                    THEN CAST(1 AS BIGINT)

                WHEN COALESCE(IMD.NetPhysicalStockChange, 0)
                     <>
                     CAST(OI.ReturnedQuantity AS BIGINT)
                     - OI.ShippedQuantity
                    THEN CAST(1 AS BIGINT)

                WHEN COALESCE(IMD.NetReservationChange, 0)
                     <> OI.ReservedQuantity
                    THEN CAST(1 AS BIGINT)

                ELSE 0

            END

        ) AS InconsistentInventoryItems

    FROM dbo.OrderItems AS OI

    FULL OUTER JOIN InventoryMovementDetails AS IMD

        ON OI.OrderId = IMD.OrderId

       AND OI.ProductId = IMD.ProductId

       AND OI.WarehouseId = IMD.WarehouseId

    GROUP BY

        COALESCE(OI.OrderId, IMD.OrderId)
),

--------------------------------------------------
-- RETURN ITEM FINANCIAL AGGREGATION
--------------------------------------------------

ReturnItemFinancialSummary AS
(
    SELECT

        OrderId,

        SUM
        (
            CAST
            (
                CAST(NetLineAmountAfterCampaign AS DECIMAL(28,6))

                / NULLIF(Quantity, 0)

                * ReturnedQuantity

                AS DECIMAL(28,2)
            )
        ) AS EstimatedReturnedNetProductRevenue,

        SUM
        (
            CAST
            (
                CAST(LineGrossProfitAfterCampaign AS DECIMAL(28,6))

                / NULLIF(Quantity, 0)

                * ReturnedQuantity

                AS DECIMAL(28,2)
            )
        ) AS EstimatedReturnedGrossProfit,

        SUM
        (
            CAST
            (
                CAST(CampaignDiscountAmount AS DECIMAL(28,6))

                / NULLIF(Quantity, 0)

                * ReturnedQuantity

                AS DECIMAL(28,2)
            )
        ) AS EstimatedReturnedCampaignDiscountAmount,

        SUM
        (
            CAST
            (
                UnitCost * ReturnedQuantity

                AS DECIMAL(28,2)
            )
        ) AS ReturnedProductCost

    FROM dbo.OrderItems

    GROUP BY OrderId
),

--------------------------------------------------
-- 05. CANCELLATION AND RETURN BASE DATA
--------------------------------------------------

ClosureData AS
(
    SELECT

        O.OrderId,

        O.OrderNumber,

        O.OrderStatus,

        O.CurrencyCode,

        O.CustomerId,

        O.CustomerEmail,

        O.CustomerPhone,

        O.IsCustomerActive,

        O.TotalOrderItems,

        O.DistinctProductCount,

        O.WarehouseCount,

        O.TotalOrderedQuantity,

        O.TotalReservedQuantity,

        O.TotalShippedQuantity,

        O.TotalReturnedQuantity,

        O.NetShippedQuantity,

        O.Subtotal,

        O.DiscountAmount,

        O.NetProductRevenue,

        O.TaxAmount,

        O.ShippingAmount,

        O.TotalAmount,

        O.TotalProductCost,

        O.PotentialGrossProfit,

        O.PotentialGrossProfitMargin,

        O.OrderDate,

        O.ConfirmedAt,

        O.ProcessingAt,

        O.ShippedAt,

        O.DeliveredAt,

        O.CompletedAt,

        O.CancelledAt,

        O.ReturnedAt,

        O.CancellationReason,

        O.ShippingCountry,

        O.ShippingCity,

        O.IsMultiWarehouseOrder,

        O.IsFinanciallyConsistent,

        O.IsStatusHistoryConsistent,

        CH.OrderStatusHistoryId,

        CH.PreviousStatus AS StatusBeforeClosure,

        CH.NewStatus AS RecordedClosureStatus,

        CH.ChangedByUserId,

        CH.ChangedByUserEmail,

        CH.ChangeSource,

        CH.Reason AS HistoryClosureReason,

        CH.Notes AS ClosureNotes,

        CH.StatusChangedAt AS ClosureHistoryDate,

        --------------------------------------------------
        -- CLOSURE DATE
        --------------------------------------------------

        CASE

            WHEN O.OrderStatus = 'CANCELLED'

                THEN O.CancelledAt

            WHEN O.OrderStatus IN
            (
                'RETURNED',
                'PARTIALLY_RETURNED',
                'DELIVERY_FAILED'
            )

                THEN CH.StatusChangedAt

        END AS ClosureDate,

        --------------------------------------------------
        -- CLOSURE REASON
        --------------------------------------------------

        CASE

            WHEN O.OrderStatus = 'CANCELLED'

                THEN O.CancellationReason

            WHEN O.OrderStatus IN
            (
                'RETURNED',
                'PARTIALLY_RETURNED',
                'DELIVERY_FAILED'
            )

                THEN CH.Reason

        END AS ClosureReason,

        --------------------------------------------------
        -- INVENTORY STATISTICS
        --------------------------------------------------

        COALESCE(IMS.TotalInventoryMovements, 0)
            AS TotalInventoryMovements,

        COALESCE(IMS.HistoricallyReservedQuantity, 0)
            AS HistoricallyReservedQuantity,

        COALESCE(IMS.ReleasedReservationQuantity, 0)
            AS ReleasedReservationQuantity,

        COALESCE(IMS.InventorySaleQuantity, 0)
            AS InventorySaleQuantity,

        COALESCE(IMS.RestockedQuantity, 0)
            AS RestockedQuantity,

        COALESCE(IMS.NetPhysicalStockChange, 0)
            AS NetPhysicalStockChange,

        COALESCE(IMS.NetReservationChange, 0)
            AS NetReservationChange,

        IMS.FirstInventoryMovementAt,

        IMS.LastInventoryMovementAt,

        COALESCE(IIR.InconsistentInventoryItems, 0)
            AS InconsistentInventoryItems

            ,

        --------------------------------------------------
        -- CAMPAIGN FINANCIAL INFORMATION
        --------------------------------------------------

        O.BaseProductDiscountAmount,

        O.CampaignDiscountAmount,

        O.TotalProductDiscountAmount,

        O.BaseShippingAmount,

        O.ShippingDiscountAmount,

        O.TotalCampaignSavings,

        O.TotalOrderSavings,

        O.NetProductRevenueBeforeCampaign,

        O.PotentialGrossProfitBeforeCampaign,

        O.CampaignGrossProfitReduction,

        O.EstimatedReturnedProductAmount,

        --------------------------------------------------
        -- RETURN FINANCIAL INFORMATION
        --------------------------------------------------

        COALESCE(RIFS.EstimatedReturnedNetProductRevenue, 0)
            AS EstimatedReturnedNetProductRevenue,

        COALESCE(RIFS.EstimatedReturnedGrossProfit, 0)
            AS EstimatedReturnedGrossProfit,

        COALESCE(RIFS.EstimatedReturnedCampaignDiscountAmount, 0)
            AS EstimatedReturnedCampaignDiscountAmount,

        COALESCE(RIFS.ReturnedProductCost, 0)
            AS ReturnedProductCost

    FROM dbo.vw_OrderOverview AS O

    LEFT JOIN ClosureHistory AS CH

        ON O.OrderId = CH.OrderId

       AND CH.RowNumber = 1

    LEFT JOIN InventoryMovementSummary AS IMS
        ON O.OrderId = IMS.OrderId

    LEFT JOIN ItemInventoryReconciliation AS IIR
        ON O.OrderId = IIR.OrderId

    LEFT JOIN ReturnItemFinancialSummary AS RIFS

        ON O.OrderId = RIFS.OrderId

    WHERE O.OrderStatus IN
    (
        'CANCELLED',
        'RETURNED',
        'PARTIALLY_RETURNED',
        'DELIVERY_FAILED'
    )

)

--------------------------------------------------
-- 06. FINAL CANCELLATION AND RETURN SUMMARY
--------------------------------------------------

SELECT

    CD.*,

    --------------------------------------------------
    -- CLOSURE CLASSIFICATION
    --------------------------------------------------

        CASE

        WHEN CD.OrderStatus = 'CANCELLED'

            THEN 'CANCELLATION'

        WHEN CD.OrderStatus = 'RETURNED'

            THEN 'RETURN'

        WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

            THEN 'PARTIAL_RETURN'

        WHEN CD.OrderStatus = 'DELIVERY_FAILED'

            THEN 'DELIVERY_FAILURE'

        ELSE 'UNKNOWN'

    END AS ClosureType,

    --------------------------------------------------
    -- CLOSURE STAGE
    --------------------------------------------------

        CASE

        WHEN CD.OrderStatus = 'CANCELLED'
         AND CD.StatusBeforeClosure = 'PENDING'

            THEN 'BEFORE_CONFIRMATION'

        WHEN CD.OrderStatus = 'CANCELLED'
         AND CD.StatusBeforeClosure = 'CONFIRMED'

            THEN 'AFTER_CONFIRMATION'

        WHEN CD.OrderStatus = 'CANCELLED'
         AND CD.StatusBeforeClosure = 'PROCESSING'

            THEN 'DURING_PREPARATION'

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED'
        )
         AND CD.StatusBeforeClosure = 'DELIVERED'

            THEN 'AFTER_DELIVERY'

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED'
        )
         AND CD.StatusBeforeClosure = 'COMPLETED'

            THEN 'AFTER_COMPLETION'

        WHEN CD.OrderStatus = 'RETURNED'
         AND CD.StatusBeforeClosure = 'PARTIALLY_RETURNED'

            THEN 'AFTER_PARTIAL_RETURN'

        WHEN CD.OrderStatus IN
        (
            'DELIVERY_FAILED',
            'PARTIALLY_RETURNED'
        )
         AND CD.StatusBeforeClosure = 'PROCESSING'

            THEN 'DURING_PREPARATION'

        WHEN CD.OrderStatus IN
        (
            'DELIVERY_FAILED',
            'PARTIALLY_RETURNED'
        )
         AND CD.StatusBeforeClosure = 'SHIPPED'

            THEN 'DURING_DELIVERY'

        ELSE 'UNKNOWN'

    END AS ClosureStage,

        --------------------------------------------------
    -- FINANCIAL IMPACT
    --------------------------------------------------

    CASE

        WHEN CD.OrderStatus = 'CANCELLED'

            THEN CD.TotalAmount

        ELSE 0

    END AS CancelledOrderValue,

    CASE

        WHEN CD.OrderStatus = 'RETURNED'

            THEN CD.TotalAmount

        ELSE 0

    END AS ReturnedOrderValue,

    CASE

        WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

            THEN CD.EstimatedReturnedProductAmount

        ELSE CD.TotalAmount

    END AS ClosedUnsuccessfulOrderValue,

    CASE

        WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

            THEN CD.EstimatedReturnedNetProductRevenue

        ELSE CD.NetProductRevenue

    END AS UnrealizedNetProductRevenue,

    CASE

        WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

            THEN CD.EstimatedReturnedGrossProfit

        ELSE CD.PotentialGrossProfit

    END AS UnrealizedGrossProfit,

    --------------------------------------------------
    -- RECOVERED INVENTORY COST
    --------------------------------------------------

        CASE

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )

         AND CD.RestockedQuantity = CD.TotalReturnedQuantity

         AND CD.InconsistentInventoryItems = 0

            THEN CD.ReturnedProductCost

        ELSE 0

    END AS RecoveredInventoryCost,

    --------------------------------------------------
    -- CANCELLATION DURATION
    --------------------------------------------------

    CASE

        WHEN CD.OrderStatus = 'CANCELLED'

        THEN DATEDIFF_BIG
        (
            SECOND,
            CD.OrderDate,
            CD.CancelledAt
        )

    END AS CancellationDurationSeconds,

    --------------------------------------------------
    -- RETURN DURATION
    --------------------------------------------------

        CASE

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED'
        )

        THEN DATEDIFF_BIG
        (
            SECOND,
            CD.DeliveredAt,
            CD.ReturnedAt
        )

    END AS ReturnDurationSeconds,

    --------------------------------------------------
    -- TOTAL CLOSURE DURATION
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        CD.OrderDate,
        CD.ClosureDate

    ) AS TotalClosureDurationSeconds,

    CAST
    (
        DATEDIFF_BIG
        (
            SECOND,
            CD.OrderDate,
            CD.ClosureDate
        ) / 3600.0

        AS DECIMAL(19,2)

    ) AS TotalClosureDurationHours,

    --------------------------------------------------
    -- REPORTING DATE DIMENSIONS
    --------------------------------------------------

    CAST(CD.ClosureDate AS DATE)
        AS ClosureDateOnly,

    YEAR(CD.ClosureDate)
        AS ClosureYear,

    MONTH(CD.ClosureDate)
        AS ClosureMonth,

    DAY(CD.ClosureDate)
        AS ClosureDay,

    --------------------------------------------------
    -- RESERVATION RELEASE RATE
    --------------------------------------------------

    CASE

        WHEN CD.OrderStatus = 'CANCELLED'

        THEN CAST
        (
            CD.ReleasedReservationQuantity * 100.0

            / NULLIF
            (
                CD.HistoricallyReservedQuantity,
                0
            )

            AS DECIMAL(19,2)
        )

    END AS ReservationReleaseRate,

    --------------------------------------------------
    -- INVENTORY RECOVERY RATE
    --------------------------------------------------

        CASE

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )

        THEN CAST
        (
            CD.RestockedQuantity * 100.0

            / NULLIF(CD.TotalReturnedQuantity, 0)

            AS DECIMAL(19,2)
        )

    END AS InventoryRecoveryRate,

    --------------------------------------------------
    -- FULL RETURN FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN CD.OrderStatus = 'RETURNED'

             AND CD.TotalOrderedQuantity > 0

             AND CD.TotalReturnedQuantity =
                 CD.TotalOrderedQuantity

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsFullReturn,

    --------------------------------------------------
    -- INVENTORY CONSISTENCY FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            --------------------------------------------------
            -- ITEM LEVEL CONSISTENCY
            --------------------------------------------------

            WHEN CD.InconsistentInventoryItems <> 0

                THEN 0

            WHEN CD.NetReservationChange
                 <> CD.TotalReservedQuantity

                THEN 0

            WHEN CD.NetPhysicalStockChange
                 <> CD.RestockedQuantity
                    - CD.InventorySaleQuantity

                THEN 0

            WHEN CD.InventorySaleQuantity
                 <> CD.TotalShippedQuantity

                THEN 0

            WHEN CD.RestockedQuantity
                 <> CD.TotalReturnedQuantity

                THEN 0

            WHEN CD.HistoricallyReservedQuantity
                 - CD.ReleasedReservationQuantity
                 - CD.InventorySaleQuantity
                 <> CD.TotalReservedQuantity

                THEN 0

            --------------------------------------------------
            -- CANCELLED ORDER
            --------------------------------------------------

            WHEN CD.OrderStatus = 'CANCELLED'

             AND CD.TotalReservedQuantity = 0

             AND CD.TotalShippedQuantity = 0

             AND CD.TotalReturnedQuantity = 0

             AND CD.NetPhysicalStockChange = 0

                THEN 1

            --------------------------------------------------
            -- FULL RETURN
            --------------------------------------------------

            WHEN CD.OrderStatus = 'RETURNED'

             AND CD.TotalOrderedQuantity > 0

             AND CD.TotalReservedQuantity = 0

             AND CD.TotalShippedQuantity
                 = CD.TotalOrderedQuantity

             AND CD.TotalReturnedQuantity
                 = CD.TotalShippedQuantity

                THEN 1

            --------------------------------------------------
            -- PARTIAL RETURN
            --------------------------------------------------

            WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

             AND CD.TotalReturnedQuantity > 0

             AND CD.TotalReturnedQuantity
                 < CD.TotalOrderedQuantity

             AND CD.TotalReturnedQuantity
                 <= CD.TotalShippedQuantity

                THEN 1

            --------------------------------------------------
            -- DELIVERY FAILURE
            --------------------------------------------------

            WHEN CD.OrderStatus = 'DELIVERY_FAILED'

             AND CD.TotalOrderedQuantity > 0

             AND CD.TotalReservedQuantity = 0

             AND CD.TotalShippedQuantity
                 = CD.TotalOrderedQuantity

             AND CD.TotalReturnedQuantity
                 = CD.TotalShippedQuantity

             AND CD.DeliveredAt IS NULL

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsInventoryConsistent,

    --------------------------------------------------
    -- CLOSURE HISTORY CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN CD.OrderStatusHistoryId IS NOT NULL

             AND CD.RecordedClosureStatus =
                 CD.OrderStatus

             AND CD.ClosureHistoryDate =
                 CD.ClosureDate

             AND CD.IsStatusHistoryConsistent = 1

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsClosureHistoryConsistent,

    --------------------------------------------------
    -- REASON CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN NULLIF
            (
                TRIM(CD.ClosureReason),
                N''
            ) IS NULL

                THEN 0

            WHEN NULLIF
            (
                TRIM(CD.HistoryClosureReason),
                N''
            ) IS NULL

                THEN 0

            WHEN CD.ClosureReason <>
                 CD.HistoryClosureReason

                THEN 0

            ELSE 1

        END AS BIT

    ) AS IsClosureReasonConsistent


        ,

    --------------------------------------------------
    -- EXTENDED RETURN FINANCIAL METRICS
    --------------------------------------------------

    CASE

        WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'

            THEN CD.EstimatedReturnedProductAmount

        ELSE 0

    END AS PartiallyReturnedProductValue,

    CASE

        WHEN CD.OrderStatus = 'DELIVERY_FAILED'

            THEN CD.TotalAmount

        ELSE 0

    END AS DeliveryFailedOrderValue,

    --------------------------------------------------
    -- CAMPAIGN FINANCIAL IMPACT
    --------------------------------------------------

    CASE

        WHEN CD.OrderStatus = 'CANCELLED'

            THEN CD.TotalCampaignSavings

        ELSE 0

    END AS CancelledCampaignSavings,

    CASE

        WHEN CD.OrderStatus = 'DELIVERY_FAILED'

            THEN CD.TotalCampaignSavings

        ELSE 0

    END AS DeliveryFailedCampaignSavings,

    CASE

        WHEN CD.OrderStatus IN
        (
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )

            THEN CD.EstimatedReturnedCampaignDiscountAmount

        ELSE 0

    END AS ReturnedCampaignDiscountAmount,

    --------------------------------------------------
    -- RETURN QUANTITY RATE
    --------------------------------------------------

    CAST
    (
        CD.TotalReturnedQuantity * 100.0

        / NULLIF(CD.TotalOrderedQuantity, 0)

        AS DECIMAL(19,2)

    ) AS ReturnedQuantityRate,

    --------------------------------------------------
    -- EXTENDED OPERATIONAL FLAGS
    --------------------------------------------------

    CAST
    (
        CASE
            WHEN CD.OrderStatus = 'PARTIALLY_RETURNED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsPartialReturn,

    CAST
    (
        CASE
            WHEN CD.OrderStatus = 'DELIVERY_FAILED'
                THEN 1
            ELSE 0
        END AS BIT

    ) AS IsDeliveryFailure,

    CAST
    (
        CASE
            WHEN CD.TotalCampaignSavings > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasCampaignSavings,

    CAST
    (
        CASE
            WHEN CD.ShippingDiscountAmount > 0
                THEN 1
            ELSE 0
        END AS BIT

    ) AS HasShippingDiscount,

    CAST
    (
        CASE

            WHEN CD.TotalReservedQuantity > 0

                THEN 1

            ELSE 0

        END AS BIT

    ) AS RequiresReservationReview


FROM ClosureData AS CD;

GO

GO

--------------------------------------------------
-- CLOSURE FINANCIAL INTEGRATION VERIFICATION
--------------------------------------------------

SELECT

    OrderId,
    OrderNumber,
    OrderStatus,

    ClosureType,
    ClosureStage,

    CurrencyCode,

    TotalOrderedQuantity,
    TotalShippedQuantity,
    TotalReturnedQuantity,
    RestockedQuantity,

    BaseProductDiscountAmount,
    CampaignDiscountAmount,
    ShippingDiscountAmount,

    TotalCampaignSavings,

    TotalAmount,

    ClosedUnsuccessfulOrderValue,

    EstimatedReturnedProductAmount,

    UnrealizedNetProductRevenue,
    UnrealizedGrossProfit,

    RecoveredInventoryCost,

    IsFinanciallyConsistent,
    IsInventoryConsistent,
    IsClosureHistoryConsistent,
    IsClosureReasonConsistent,

    RequiresReservationReview,

    CASE

        WHEN IsFinanciallyConsistent = 1

         AND IsInventoryConsistent = 1

         AND IsClosureHistoryConsistent = 1

         AND IsClosureReasonConsistent = 1

            THEN 'PASSED'

        ELSE 'FAILED'

    END AS IntegrationStatus

FROM dbo.vw_OrderCancellationReturnSummary

ORDER BY OrderId;

GO

--------------------------------------------------
-- CLOSURE INTEGRATION SUMMARY
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalClosureRecords,

    COUNT_BIG
    (
        CASE WHEN OrderStatus = 'CANCELLED'
            THEN 1
        END
    ) AS CancelledOrders,

    COUNT_BIG
    (
        CASE WHEN OrderStatus = 'RETURNED'
            THEN 1
        END
    ) AS ReturnedOrders,

    COUNT_BIG
    (
        CASE WHEN OrderStatus = 'PARTIALLY_RETURNED'
            THEN 1
        END
    ) AS PartiallyReturnedOrders,

    COUNT_BIG
    (
        CASE WHEN OrderStatus = 'DELIVERY_FAILED'
            THEN 1
        END
    ) AS DeliveryFailedOrders,

    COUNT_BIG
    (
        CASE

            WHEN IsFinanciallyConsistent = 0

              OR IsInventoryConsistent = 0

              OR IsClosureHistoryConsistent = 0

              OR IsClosureReasonConsistent = 0

                THEN 1

        END

    ) AS InconsistentClosureRecords,

    CASE

        WHEN COUNT_BIG(*) = 0

            THEN 'NO_DATA'

        WHEN COUNT_BIG
        (
            CASE

                WHEN IsFinanciallyConsistent = 0

                  OR IsInventoryConsistent = 0

                  OR IsClosureHistoryConsistent = 0

                  OR IsClosureReasonConsistent = 0

                    THEN 1

            END
        ) = 0

            THEN 'PASSED'

        ELSE 'FAILED'

    END AS IntegrationStatus

FROM dbo.vw_OrderCancellationReturnSummary;

GO