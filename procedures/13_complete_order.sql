USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PROCEDURE: usp_CompleteOrder
-- MODULE: Order Management
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CompleteOrder

    @OrderId BIGINT,

    @CompletedByUserId INT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY

        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 01. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @Now DATETIME2(0);

        DECLARE @OrderStatus VARCHAR(20);
        DECLARE @ChangeSource VARCHAR(20);
        DECLARE @LatestHistoryStatus VARCHAR(20);

        DECLARE @TotalItems BIGINT;
        DECLARE @TotalQuantity BIGINT;

        DECLARE @OrderSubtotal DECIMAL(19,2);
        DECLARE @OrderDiscount DECIMAL(19,2);
        DECLARE @OrderTax DECIMAL(19,2);

        DECLARE @ItemSubtotal DECIMAL(19,2);
        DECLARE @ItemDiscount DECIMAL(19,2);
        DECLARE @ItemTax DECIMAL(19,2);

        DECLARE @TotalCost DECIMAL(19,2);
        DECLARE @GrossProfit DECIMAL(19,2);

        --------------------------------------------------
        -- 02. ORDER VALIDATION AND LOCKING
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus,

            @OrderSubtotal = Subtotal,

            @OrderDiscount = DiscountAmount,

            @OrderTax = TaxAmount

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @OrderStatus IS NULL
        BEGIN

            THROW 52801,
                'Order was not found.',
                1;

        END;

        IF @OrderStatus <> 'DELIVERED'
        BEGIN

            THROW 52802,
                'Only delivered orders can be completed.',
                1;

        END;

        --------------------------------------------------
        -- 03. USER VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users
                WITH (HOLDLOCK)

            WHERE UserId = @CompletedByUserId

              AND IsActive = 1
        )
        BEGIN

            THROW 52803,
                'Completing user does not exist or is inactive.',
                1;

        END;

        --------------------------------------------------
        -- 04. AUTHORIZATION VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CompletedByUserId

              AND R.RoleName = 'Admin'
        )
        BEGIN

            SET @ChangeSource = 'ADMIN';

        END

        ELSE IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CompletedByUserId

              AND R.RoleName = 'SalesManager'
        )
        BEGIN

            SET @ChangeSource = 'STAFF';

        END

        ELSE
        BEGIN

            THROW 52804,
                'User is not authorized to complete orders.',
                1;

        END;

        --------------------------------------------------
        -- 04.1. SHIPPING MANAGEMENT INTEGRATION
        --------------------------------------------------

        IF OBJECT_ID(N'dbo.Shipments', N'U') IS NOT NULL
        BEGIN

            IF EXISTS
            (
                SELECT 1

                FROM dbo.Shipments
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE OrderId = @OrderId
            )
            BEGIN

                --------------------------------------------------
                -- VALIDATE ACTIVE SHIPMENTS
                --------------------------------------------------

                IF NOT EXISTS
                (
                    SELECT 1

                    FROM dbo.Shipments
                        WITH (UPDLOCK, HOLDLOCK)

                    WHERE OrderId = @OrderId

                      AND ShipmentStatus <> 'CANCELLED'
                )
                BEGIN

                    THROW 52820,
                        'Order does not contain valid shipments.',
                        1;

                END;


                --------------------------------------------------
                -- VALIDATE SHIPMENT DELIVERY STATUS
                --------------------------------------------------

                IF EXISTS
                (
                    SELECT 1

                    FROM dbo.Shipments
                        WITH (UPDLOCK, HOLDLOCK)

                    WHERE OrderId = @OrderId

                      AND ShipmentStatus NOT IN
                      (
                          'DELIVERED',
                          'CANCELLED'
                      )
                )
                BEGIN

                    THROW 52821,
                        'All active shipments must be delivered before completing the order.',
                        1;

                END;


                --------------------------------------------------
                -- VALIDATE SHIPMENT ITEM QUANTITIES
                --------------------------------------------------

                IF EXISTS
                (
                    SELECT 1

                    FROM dbo.OrderItems AS OI
                        WITH (UPDLOCK, HOLDLOCK)

                    OUTER APPLY
                    (
                        SELECT

                            COALESCE
                            (
                                SUM(CAST(SI.Quantity AS BIGINT)),
                                0
                            ) AS AllocatedQuantity,

                            COALESCE
                            (
                                SUM(CAST(SI.ShippedQuantity AS BIGINT)),
                                0
                            ) AS ShippedQuantity,

                            COALESCE
                            (
                                SUM(CAST(SI.DeliveredQuantity AS BIGINT)),
                                0
                            ) AS DeliveredQuantity,

                            COALESCE
                            (
                                SUM(CAST(SI.ReturnedQuantity AS BIGINT)),
                                0
                            ) AS ReturnedQuantity

                        FROM dbo.ShipmentItems AS SI
                            WITH (HOLDLOCK)

                        INNER JOIN dbo.Shipments AS S

                            ON S.ShipmentId =
                               SI.ShipmentId

                        WHERE SI.OrderItemId =
                              OI.OrderItemId

                          AND S.ShipmentStatus <>
                              'CANCELLED'

                    ) AS A

                    WHERE OI.OrderId = @OrderId

                      AND
                      (
                          A.AllocatedQuantity <> OI.Quantity

                          OR A.ShippedQuantity <> OI.Quantity

                          OR A.DeliveredQuantity <> OI.Quantity

                          OR A.ReturnedQuantity <> 0

                          OR OI.ReturnedQuantity <> 0

                          OR OI.ReservedQuantity <> 0

                          OR OI.ShippedQuantity <> OI.Quantity
                      )
                )
                BEGIN

                    THROW 52822,
                        'Shipment delivery quantities do not match order quantities.',
                        1;

                END;


                --------------------------------------------------
                -- VALIDATE DELIVERED SHIPMENT CONTENT
                --------------------------------------------------

                IF EXISTS
                (
                    SELECT 1

                    FROM dbo.Shipments AS S

                    WHERE S.OrderId = @OrderId

                      AND S.ShipmentStatus = 'DELIVERED'

                      AND NOT EXISTS
                      (
                          SELECT 1

                          FROM dbo.ShipmentItems AS SI

                          WHERE SI.ShipmentId =
                                S.ShipmentId
                      )
                )
                BEGIN

                    THROW 52823,
                        'A delivered shipment does not contain shipment items.',
                        1;

                END;

            END;

        END;

        --------------------------------------------------
        -- 05. STATUS HISTORY VALIDATION
        --------------------------------------------------

        SELECT TOP (1)

            @LatestHistoryStatus = NewStatus

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;

        IF @LatestHistoryStatus IS NULL

           OR @LatestHistoryStatus <> 'DELIVERED'
        BEGIN

            THROW 52805,
                'Order status history is inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 06. ORDER ITEM AND FINANCIAL SUMMARY
        --------------------------------------------------

        SELECT

            @TotalItems = COUNT_BIG(*),

            @TotalQuantity =
                COALESCE(SUM(CAST(Quantity AS BIGINT)), 0),

            @ItemSubtotal =
                COALESCE(SUM(LineSubtotal), 0),

            @ItemDiscount =
                COALESCE(SUM(DiscountAmount), 0),

            @ItemTax =
                COALESCE(SUM(TaxAmount), 0),

            @TotalCost =
                COALESCE(SUM(LineCost), 0),

            @GrossProfit =
                COALESCE(SUM(LineGrossProfit), 0)

        FROM dbo.OrderItems
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;

        IF @TotalItems = 0
        BEGIN

            THROW 52806,
                'An empty order cannot be completed.',
                1;

        END;

        --------------------------------------------------
        -- 07. ORDER ITEM CONSISTENCY VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems

            WHERE OrderId = @OrderId

              AND
              (
                  ShippedQuantity <> Quantity

                  OR ReservedQuantity <> 0

                  OR ReturnedQuantity <> 0
              )
        )
        BEGIN

            THROW 52807,
                'Order items are not eligible for completion.',
                1;

        END;

        --------------------------------------------------
        -- 08. FINANCIAL CONSISTENCY VALIDATION
        --------------------------------------------------

        IF @OrderSubtotal <> @ItemSubtotal

           OR @OrderDiscount <> @ItemDiscount

           OR @OrderTax <> @ItemTax
        BEGIN

            THROW 52808,
                'Order financial totals are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 09. INVENTORY MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.OrderItems AS OI

            INNER JOIN dbo.Inventory AS I
                WITH (HOLDLOCK)

                ON OI.ProductId = I.ProductId

               AND OI.WarehouseId = I.WarehouseId

            OUTER APPLY
            (
                SELECT

                    SUM
                    (
                        CASE

                            WHEN IM.MovementType = 'SALE'
                                THEN CAST(IM.Quantity AS BIGINT)

                            ELSE CAST(0 AS BIGINT)

                        END
                    ) AS TotalSaleQuantity,

                    SUM
                    (
                        CAST(IM.NewReserved AS BIGINT)
                        - IM.PreviousReserved
                    ) AS NetReservedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (HOLDLOCK)

                WHERE IM.InventoryId = I.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS M

            WHERE OI.OrderId = @OrderId

              AND
              (
                  COALESCE(M.TotalSaleQuantity, 0)
                      <> OI.ShippedQuantity

                  OR COALESCE(M.NetReservedQuantity, 0)
                      <> 0
              )
        )
        BEGIN

            THROW 52809,
                'Order inventory movements are inconsistent.',
                1;

        END;

        --------------------------------------------------
        -- 10. RETURN MOVEMENT VALIDATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.InventoryMovements
                WITH (HOLDLOCK)

            WHERE ReferenceType = 'ORDER'

              AND ReferenceId = @OrderId

              AND MovementType = 'RETURN'
        )
        BEGIN

            THROW 52810,
                'Returned orders cannot be completed.',
                1;

        END;

        --------------------------------------------------
        -- 11. ADDRESS VALIDATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses
                WITH (HOLDLOCK)

            WHERE OrderId = @OrderId

              AND AddressType = 'SHIPPING'
        )

        OR NOT EXISTS
        (
            SELECT 1

            FROM dbo.OrderAddresses
                WITH (HOLDLOCK)

            WHERE OrderId = @OrderId

              AND AddressType = 'BILLING'
        )
        BEGIN

            THROW 52811,
                'Required order addresses are missing.',
                1;

        END;

        --------------------------------------------------
        -- 12. UPDATE ORDER STATUS
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();

        UPDATE dbo.Orders

        SET

            OrderStatus = 'COMPLETED',

            CompletedAt = @Now,

            UpdatedAt = @Now

        WHERE OrderId = @OrderId;

        --------------------------------------------------
        -- 13. CREATE STATUS HISTORY
        --------------------------------------------------

        INSERT INTO dbo.OrderStatusHistory
        (
            OrderId,
            PreviousStatus,
            NewStatus,
            ChangedByUserId,
            ChangeSource,
            Reason,
            Notes,
            CreatedAt
        )
        VALUES
        (
            @OrderId,

            'DELIVERED',

            'COMPLETED',

            @CompletedByUserId,

            @ChangeSource,

            N'Order completed.',

            N'Order fulfillment and consistency checks completed successfully.',

            @Now
        );

        --------------------------------------------------
        -- 14. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;

        --------------------------------------------------
        -- 15. RETURN EXECUTION RESULT
        --------------------------------------------------

        SELECT

            O.OrderId,

            O.OrderNumber,

            O.OrderStatus,

            O.OrderDate,

            O.ConfirmedAt,

            O.ProcessingAt,

            O.ShippedAt,

            O.DeliveredAt,

            O.CompletedAt,

            O.CurrencyCode,

            @TotalItems AS TotalItems,

            @TotalQuantity AS TotalQuantity,

            O.Subtotal,

            O.DiscountAmount,

            O.Subtotal - O.DiscountAmount
                AS NetProductRevenue,

            O.TaxAmount,

            O.ShippingAmount,

            O.TotalAmount,

            @TotalCost AS TotalCost,

            @GrossProfit AS GrossProfit,

            CAST
            (
                @GrossProfit * 100.0

                / NULLIF
                (
                    O.Subtotal - O.DiscountAmount,
                    0
                )

                AS DECIMAL(19,2)

            ) AS GrossProfitMargin,

            DATEDIFF_BIG
            (
                SECOND,
                O.OrderDate,
                O.CompletedAt
            ) AS OrderLifecycleSeconds,

            @CompletedByUserId AS CompletedByUserId,

            'SUCCESS' AS ExecutionStatus

        FROM dbo.Orders AS O

        WHERE O.OrderId = @OrderId;

    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
        BEGIN

            ROLLBACK TRANSACTION;

        END;

        THROW;

    END CATCH;

END;

GO