-- =============================================
-- Project: CommerceDB
-- Module: Inventory Management
-- Script: Create InventoryMovements Table
-- =============================================

USE CommerceDB;
GO

CREATE TABLE dbo.InventoryMovements
(
    MovementId BIGINT IDENTITY(1,1) NOT NULL,

    InventoryId INT NOT NULL,

    MovementType VARCHAR(30) NOT NULL,

    Quantity INT NOT NULL,

    PreviousStock INT NOT NULL,

    NewStock INT NOT NULL,

    PreviousReserved INT NOT NULL,

    NewReserved INT NOT NULL,

    ReferenceType VARCHAR(30) NULL,

    ReferenceId BIGINT NULL,

    Description NVARCHAR(500) NULL,

    CreatedByUserId INT NULL,

    CreatedAt DATETIME2(0) NOT NULL
        CONSTRAINT DF_InventoryMovements_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    -- Primary Key

    CONSTRAINT PK_InventoryMovements
        PRIMARY KEY CLUSTERED (MovementId),

    -- Foreign Keys

    CONSTRAINT FK_InventoryMovements_Inventory
        FOREIGN KEY (InventoryId)
        REFERENCES dbo.Inventory(InventoryId),

    CONSTRAINT FK_InventoryMovements_Users
        FOREIGN KEY (CreatedByUserId)
        REFERENCES dbo.Users(UserId),

    -- Check Constraints

    CONSTRAINT CK_InventoryMovements_MovementType
        CHECK
        (
            MovementType IN
            (
                'OPENING',
                'PURCHASE',
                'SALE',
                'RETURN',
                'ADJUSTMENT_IN',
                'ADJUSTMENT_OUT',
                'TRANSFER_IN',
                'TRANSFER_OUT',
                'DAMAGED',
                'RESERVATION',
                'RELEASE'
            )
        ),

    CONSTRAINT CK_InventoryMovements_Quantity
        CHECK (Quantity > 0),

    CONSTRAINT CK_InventoryMovements_Stock
        CHECK
        (
            PreviousStock >= 0
            AND NewStock >= 0
        ),

    CONSTRAINT CK_InventoryMovements_Reserved
        CHECK
        (
            PreviousReserved >= 0
            AND NewReserved >= 0
            AND PreviousReserved <= PreviousStock
            AND NewReserved <= NewStock
        ),

    CONSTRAINT CK_InventoryMovements_Reference
        CHECK
        (
            (
                ReferenceType IS NULL
                AND ReferenceId IS NULL
            )
            OR
            (
                ReferenceType IS NOT NULL
                AND ReferenceId IS NOT NULL
                AND ReferenceId > 0
                AND LEN(TRIM(ReferenceType)) > 0
            )
        ),

    CONSTRAINT CK_InventoryMovements_StockChange
        CHECK
        (
            (
                MovementType IN
                (
                    'OPENING',
                    'PURCHASE',
                    'RETURN',
                    'ADJUSTMENT_IN',
                    'TRANSFER_IN'
                )

                AND NewStock - PreviousStock = Quantity
                AND NewReserved = PreviousReserved
                AND
                (
                    MovementType <> 'OPENING'
                    OR PreviousStock = 0
                )
            )

            OR

            (
                MovementType IN
                (
                    'ADJUSTMENT_OUT',
                    'TRANSFER_OUT',
                    'DAMAGED'
                )

                AND PreviousStock - NewStock = Quantity
                AND NewReserved = PreviousReserved
            )

            OR

            (
                MovementType = 'SALE'

                AND PreviousStock - NewStock = Quantity

                AND
                (
                    NewReserved = PreviousReserved
                    OR PreviousReserved - NewReserved = Quantity
                )
            )

            OR

            (
                MovementType = 'RESERVATION'

                AND NewStock = PreviousStock
                AND NewReserved - PreviousReserved = Quantity
            )

            OR

            (
                MovementType = 'RELEASE'

                AND NewStock = PreviousStock
                AND PreviousReserved - NewReserved = Quantity
            )
        )
);
GO

-- Indexes

CREATE NONCLUSTERED INDEX
    IX_InventoryMovements_InventoryId_CreatedAt

ON dbo.InventoryMovements
(
    InventoryId,
    CreatedAt DESC
);
GO

CREATE NONCLUSTERED INDEX
    IX_InventoryMovements_MovementType_CreatedAt

ON dbo.InventoryMovements
(
    MovementType,
    CreatedAt DESC
);
GO

CREATE NONCLUSTERED INDEX
    IX_InventoryMovements_Reference

ON dbo.InventoryMovements
(
    ReferenceType,
    ReferenceId
)

WHERE ReferenceId IS NOT NULL;
GO

PRINT 'InventoryMovements table created successfully.';
GO