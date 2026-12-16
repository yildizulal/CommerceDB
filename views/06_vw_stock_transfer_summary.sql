USE CommerceDB;
GO

CREATE OR ALTER VIEW dbo.vw_StockTransferSummary
AS

WITH TransferItemAggregation AS
(
    SELECT

        TransferId,

        COUNT(*) AS TotalItemCount,

        COUNT(DISTINCT ProductId)
            AS TotalProductCount,

        SUM(CAST(RequestedQuantity AS BIGINT))
            AS TotalRequestedQuantity,

        SUM(CAST(ShippedQuantity AS BIGINT))
            AS TotalShippedQuantity,

        SUM(CAST(ReceivedQuantity AS BIGINT))
            AS TotalReceivedQuantity

    FROM dbo.StockTransferItems

    GROUP BY TransferId
),

TransferInformation AS
(
    SELECT

        -- Transfer information

        ST.TransferId,
        ST.TransferNumber,
        ST.Status,
        ST.Notes,

        -- Source warehouse

        SW.WarehouseId AS SourceWarehouseId,
        SW.WarehouseName AS SourceWarehouseName,
        SW.Country AS SourceCountry,
        SW.City AS SourceCity,
        SW.IsActive AS IsSourceWarehouseActive,

        -- Destination warehouse

        DW.WarehouseId AS DestinationWarehouseId,
        DW.WarehouseName AS DestinationWarehouseName,
        DW.Country AS DestinationCountry,
        DW.City AS DestinationCity,
        DW.IsActive AS IsDestinationWarehouseActive,

        -- International transfer classification

        CAST
        (
            CASE
                WHEN SW.Country <> DW.Country
                    THEN 1
                ELSE 0
            END

            AS BIT

        ) AS IsInternationalTransfer,

        -- Transfer quantities

        COALESCE(TIA.TotalItemCount, 0)
            AS TotalItemCount,

        COALESCE(TIA.TotalProductCount, 0)
            AS TotalProductCount,

        COALESCE(TIA.TotalRequestedQuantity, 0)
            AS TotalRequestedQuantity,

        COALESCE(TIA.TotalShippedQuantity, 0)
            AS TotalShippedQuantity,

        COALESCE(TIA.TotalReceivedQuantity, 0)
            AS TotalReceivedQuantity,

        -- User information

        ST.RequestedByUserId,
        ST.ApprovedByUserId,
        ST.CompletedByUserId,

        -- Transfer timestamps

        ST.RequestedAt,
        ST.ApprovedAt,
        ST.ShippedAt,
        ST.CompletedAt,
        ST.CancelledAt,

        ST.CancellationReason

    FROM dbo.StockTransfers AS ST

    INNER JOIN dbo.Warehouses AS SW
        ON ST.SourceWarehouseId = SW.WarehouseId

    INNER JOIN dbo.Warehouses AS DW
        ON ST.DestinationWarehouseId = DW.WarehouseId

    LEFT JOIN TransferItemAggregation AS TIA
        ON ST.TransferId = TIA.TransferId
)

SELECT

    -- Transfer information

    TransferId,
    TransferNumber,
    Status,
    Notes,

    -- Source warehouse

    SourceWarehouseId,
    SourceWarehouseName,
    SourceCountry,
    SourceCity,
    IsSourceWarehouseActive,

    -- Destination warehouse

    DestinationWarehouseId,
    DestinationWarehouseName,
    DestinationCountry,
    DestinationCity,
    IsDestinationWarehouseActive,

    IsInternationalTransfer,

    -- Transfer quantities

    TotalItemCount,
    TotalProductCount,
    TotalRequestedQuantity,
    TotalShippedQuantity,
    TotalReceivedQuantity,

    -- Pending shipment quantity

    CASE

        WHEN Status IN ('PENDING', 'APPROVED')

            THEN TotalRequestedQuantity -
                 TotalShippedQuantity

        ELSE 0

    END AS PendingShipmentQuantity,

    -- In-transit quantity

    CASE

        WHEN Status = 'IN_TRANSIT'

            THEN TotalShippedQuantity -
                 TotalReceivedQuantity

        ELSE 0

    END AS InTransitQuantity,

    -- Cancelled quantity

    CASE

        WHEN Status = 'CANCELLED'

            THEN TotalRequestedQuantity -
                 TotalShippedQuantity

        ELSE 0

    END AS CancelledQuantity,

    -- Shipment percentage

    CAST
    (
        COALESCE
        (
            CAST(TotalShippedQuantity AS DECIMAL(28, 4))
            * 100.0
            / NULLIF(TotalRequestedQuantity, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS ShipmentPercentage,

    -- Receipt percentage

    CAST
    (
        COALESCE
        (
            CAST(TotalReceivedQuantity AS DECIMAL(28, 4))
            * 100.0
            / NULLIF(TotalShippedQuantity, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS ReceiptPercentage,

    -- Overall completion percentage

    CAST
    (
        COALESCE
        (
            CAST(TotalReceivedQuantity AS DECIMAL(28, 4))
            * 100.0
            / NULLIF(TotalRequestedQuantity, 0),
            0
        )

        AS DECIMAL(19, 2)

    ) AS CompletionPercentage,

    -- Approval duration

    DATEDIFF_BIG
    (
        MINUTE,
        RequestedAt,
        ApprovedAt

    ) AS ApprovalDurationMinutes,

    -- Shipping preparation duration

    DATEDIFF_BIG
    (
        MINUTE,
        ApprovedAt,
        ShippedAt

    ) AS ShippingDurationMinutes,

    -- Transit duration

    DATEDIFF_BIG
    (
        MINUTE,
        ShippedAt,
        CompletedAt

    ) AS TransitDurationMinutes,

    -- Total completion duration

    DATEDIFF_BIG
    (
        MINUTE,
        RequestedAt,
        CompletedAt

    ) AS TotalDurationMinutes,

    -- Cancellation duration

    DATEDIFF_BIG
    (
        MINUTE,
        RequestedAt,
        CancelledAt

    ) AS CancellationDurationMinutes,

    -- Active transfer age

    CASE

        WHEN Status IN
        (
            'PENDING',
            'APPROVED',
            'IN_TRANSIT'
        )

            THEN DATEDIFF_BIG
            (
                MINUTE,
                RequestedAt,
                SYSUTCDATETIME()
            )

        ELSE NULL

    END AS ActiveTransferAgeMinutes,

    -- Transfer progress classification

    CASE

        WHEN Status = 'CANCELLED'
            THEN 'CANCELLED'

        WHEN Status = 'COMPLETED'
            THEN 'DELIVERED'

        WHEN Status = 'IN_TRANSIT'
            THEN 'ON_THE_WAY'

        WHEN Status = 'APPROVED'
            THEN 'READY_TO_SHIP'

        WHEN Status = 'PENDING'
            THEN 'AWAITING_APPROVAL'

        ELSE 'UNKNOWN'

    END AS TransferProgressStatus,

    -- User information

    RequestedByUserId,
    ApprovedByUserId,
    CompletedByUserId,

    -- Transfer timestamps

    RequestedAt,
    ApprovedAt,
    ShippedAt,
    CompletedAt,
    CancelledAt,
    CancellationReason

FROM TransferInformation;

GO