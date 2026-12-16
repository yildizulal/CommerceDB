-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Create StockTransfers Table
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.StockTransfers
(
    TransferId BIGINT IDENTITY(1,1) NOT NULL,

    TransferNumber NVARCHAR(50) NOT NULL,

    SourceWarehouseId INT NOT NULL,

    DestinationWarehouseId INT NOT NULL,

    Status VARCHAR(20) NOT NULL
        CONSTRAINT DF_StockTransfers_Status
        DEFAULT ('PENDING'),

    Notes NVARCHAR(1000) NULL,

    RequestedByUserId INT NOT NULL,

    ApprovedByUserId INT NULL,

    CompletedByUserId INT NULL,

    RequestedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_StockTransfers_RequestedAt
        DEFAULT (SYSUTCDATETIME()),

    ApprovedAt DATETIME2(0) NULL,

    ShippedAt DATETIME2(0) NULL,

    CompletedAt DATETIME2(0) NULL,

    CancelledAt DATETIME2(0) NULL,

    CancellationReason NVARCHAR(500) NULL,

    UpdatedAt DATETIME2(0) NULL,

    -- Primary Key

    CONSTRAINT PK_StockTransfers
        PRIMARY KEY CLUSTERED (TransferId),

    -- Unique Constraints

    CONSTRAINT UQ_StockTransfers_TransferNumber
        UNIQUE (TransferNumber),

    -- Foreign Keys

    CONSTRAINT FK_StockTransfers_SourceWarehouse
        FOREIGN KEY (SourceWarehouseId)
        REFERENCES dbo.Warehouses(WarehouseId),

    CONSTRAINT FK_StockTransfers_DestinationWarehouse
        FOREIGN KEY (DestinationWarehouseId)
        REFERENCES dbo.Warehouses(WarehouseId),

    CONSTRAINT FK_StockTransfers_RequestedBy
        FOREIGN KEY (RequestedByUserId)
        REFERENCES dbo.Users(UserId),

    CONSTRAINT FK_StockTransfers_ApprovedBy
        FOREIGN KEY (ApprovedByUserId)
        REFERENCES dbo.Users(UserId),

    CONSTRAINT FK_StockTransfers_CompletedBy
        FOREIGN KEY (CompletedByUserId)
        REFERENCES dbo.Users(UserId),

    -- Check Constraints

    CONSTRAINT CK_StockTransfers_TransferNumber
        CHECK (LEN(TRIM(TransferNumber)) > 0),

    CONSTRAINT CK_StockTransfers_DifferentWarehouses
        CHECK
        (
            SourceWarehouseId <> DestinationWarehouseId
        ),

    CONSTRAINT CK_StockTransfers_Status
        CHECK
        (
            Status IN
            (
                'PENDING',
                'APPROVED',
                'IN_TRANSIT',
                'COMPLETED',
                'CANCELLED'
            )
        ),

    CONSTRAINT CK_StockTransfers_Approval
        CHECK
        (
            (
                ApprovedAt IS NULL
                AND ApprovedByUserId IS NULL
            )
            OR
            (
                ApprovedAt IS NOT NULL
                AND ApprovedByUserId IS NOT NULL
                AND ApprovedAt >= RequestedAt
            )
        ),

    CONSTRAINT CK_StockTransfers_Shipping
        CHECK
        (
            ShippedAt IS NULL
            OR
            (
                ApprovedAt IS NOT NULL
                AND ShippedAt >= ApprovedAt
            )
        ),

    CONSTRAINT CK_StockTransfers_Completion
        CHECK
        (
            (
                CompletedAt IS NULL
                AND CompletedByUserId IS NULL
            )
            OR
            (
                CompletedAt IS NOT NULL
                AND CompletedByUserId IS NOT NULL
                AND ShippedAt IS NOT NULL
                AND CompletedAt >= ShippedAt
            )
        ),

    CONSTRAINT CK_StockTransfers_Cancellation
        CHECK
        (
            (
                CancelledAt IS NULL
                AND CancellationReason IS NULL
            )
            OR
            (
                CancelledAt IS NOT NULL
                AND CancelledAt >= RequestedAt
                AND
                (
                    ApprovedAt IS NULL
                    OR CancelledAt >= ApprovedAt
                )
                AND CancellationReason IS NOT NULL
                AND LEN(TRIM(CancellationReason)) > 0
            )
        ),

    CONSTRAINT CK_StockTransfers_StatusConsistency
        CHECK
        (
            (
                Status = 'PENDING'
                AND ApprovedAt IS NULL
                AND ShippedAt IS NULL
                AND CompletedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                Status = 'APPROVED'
                AND ApprovedAt IS NOT NULL
                AND ShippedAt IS NULL
                AND CompletedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                Status = 'IN_TRANSIT'
                AND ApprovedAt IS NOT NULL
                AND ShippedAt IS NOT NULL
                AND CompletedAt IS NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                Status = 'COMPLETED'
                AND ApprovedAt IS NOT NULL
                AND ShippedAt IS NOT NULL
                AND CompletedAt IS NOT NULL
                AND CancelledAt IS NULL
            )

            OR

            (
                Status = 'CANCELLED'
                AND CancelledAt IS NOT NULL
                AND ShippedAt IS NULL
                AND CompletedAt IS NULL
            )
        )
);
GO

-- Indexes

CREATE NONCLUSTERED INDEX
    IX_StockTransfers_SourceWarehouseId

ON dbo.StockTransfers
(
    SourceWarehouseId
);
GO

CREATE NONCLUSTERED INDEX
    IX_StockTransfers_DestinationWarehouseId

ON dbo.StockTransfers
(
    DestinationWarehouseId
);
GO

CREATE NONCLUSTERED INDEX
    IX_StockTransfers_Status_RequestedAt

ON dbo.StockTransfers
(
    Status,
    RequestedAt DESC
);
GO

PRINT 'StockTransfers table created successfully.';
GO