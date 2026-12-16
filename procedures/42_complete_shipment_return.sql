USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- SHIPPING MANAGEMENT
-- COMPLETE SHIPMENT RETURN PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CompleteShipmentReturn

    @ShipmentId BIGINT,

    @ReceivedByUserId INT,

    @ItemsReceivedAndResalable BIT,

    @Notes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- DECLARE VARIABLES
        --------------------------------------------------

        DECLARE

            @Now DATETIME2(0),

            @OrderId BIGINT,

            @WarehouseId INT,

            @OrderStatus VARCHAR(20),

            @FinalOrderStatus VARCHAR(20),

            @ShipmentStatus VARCHAR(25),

            @LastTrackingStatus VARCHAR(25),

            @LastOrderStatus VARCHAR(20),

            @LastTrackingEventAt DATETIME2(0),

            @LastOrderEventAt DATETIME2(0),

            @ReturningAt DATETIME2(0),

            @ReturnedAt DATETIME2(0),

            @OrderDeliveredAt DATETIME2(0),

            @OrderCompletedAt DATETIME2(0),

            @ReturnReason NVARCHAR(500),

            @TotalItemCount INT,

            @TotalReturnQuantity BIGINT,

            @TotalOrderQuantity BIGINT,

            @TotalOrderReturnedQuantity BIGINT,

            @TotalOrderShippedQuantity BIGINT,

            @IsOrderFullyReturned BIT = 0,

            @RequiresOrderReview BIT = 0,

            @RequiresRefundReview BIT = 0,

            @ShipmentTrackingHistoryId BIGINT;


        --------------------------------------------------
        -- DECLARE RETURN ITEM TABLE
        --------------------------------------------------

        DECLARE @ReturnItems TABLE
        (
            ShipmentItemId BIGINT PRIMARY KEY,

            OrderItemId BIGINT NOT NULL,

            ProductId INT NOT NULL,

            InventoryId INT NOT NULL,

            ReturnQuantity INT NOT NULL
        );


        --------------------------------------------------
        -- DECLARE STOCK CHANGE TABLE
        --------------------------------------------------

        DECLARE @StockChanges TABLE
        (
            InventoryId INT PRIMARY KEY,

            ReturnQuantity INT NOT NULL,

            PreviousStock INT NOT NULL,

            NewStock INT NOT NULL,

            PreviousReserved INT NOT NULL,

            NewReserved INT NOT NULL
        );


        --------------------------------------------------
        -- 01. NORMALIZE INPUT PARAMETERS
        --------------------------------------------------

        SET @Notes =
            NULLIF(TRIM(@Notes), N'');


        --------------------------------------------------
        -- 02. VALIDATE INPUT PARAMETERS
        --------------------------------------------------

        IF @ShipmentId IS NULL
           OR @ShipmentId <= 0

           OR @ReceivedByUserId IS NULL
           OR @ReceivedByUserId <= 0
        BEGIN

            THROW 51001,
                'Invalid shipment return parameters.',
                1;

        END;


        IF ISNULL(@ItemsReceivedAndResalable, 0) <> 1
        BEGIN

            THROW 51002,
                'Physical receipt and resalable condition must be confirmed.',
                1;

        END;


        --------------------------------------------------
        -- 03. VALIDATE USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON UR.UserId = U.UserId

            INNER JOIN dbo.Roles AS R
                ON R.RoleId = UR.RoleId

            WHERE U.UserId = @ReceivedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'WarehouseManager'
              )
        )
        BEGIN

            THROW 51003,
                'User is not authorized to receive shipment returns.',
                1;

        END;


        --------------------------------------------------
        -- 04. IDENTIFY ORDER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Shipments

        WHERE ShipmentId = @ShipmentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 51004,
                'Shipment does not exist.',
                1;

        END;


        --------------------------------------------------
        -- 05. LOCK AND VALIDATE ORDER
        --------------------------------------------------

        SELECT

            @OrderStatus = OrderStatus,

            @OrderDeliveredAt = DeliveredAt,

            @OrderCompletedAt = CompletedAt

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderStatus IS NULL

           OR @OrderStatus NOT IN
           (
               'PROCESSING',
               'SHIPPED',
               'DELIVERED',
               'COMPLETED',
               'PARTIALLY_RETURNED'
           )
        BEGIN

            THROW 51005,
                'Order status does not allow return completion.',
                1;

        END;


        --------------------------------------------------
        -- 06. LOCK AND VALIDATE SHIPMENT
        --------------------------------------------------

        SELECT

            @ShipmentStatus = ShipmentStatus,

            @WarehouseId = WarehouseId,

            @ReturningAt = ReturningAt,

            @ReturnedAt = ReturnedAt,

            @ReturnReason = ReturnReason

        FROM dbo.Shipments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND OrderId = @OrderId;


        IF @ShipmentStatus IS NULL

           OR @ShipmentStatus <> 'RETURNING'

           OR @ReturningAt IS NULL

           OR @ReturnedAt IS NOT NULL

           OR NULLIF(TRIM(@ReturnReason), N'') IS NULL
        BEGIN

            THROW 51006,
                'Shipment is not eligible for return completion.',
                1;

        END;


        --------------------------------------------------
        -- 07. VALIDATE RETURN WAREHOUSE
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Warehouses
                WITH (HOLDLOCK)

            WHERE WarehouseId = @WarehouseId

              AND IsActive = 1
        )
        BEGIN

            THROW 51007,
                'Return warehouse is not active.',
                1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE SHIPMENT ITEMS
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems
                WITH (UPDLOCK, HOLDLOCK)

            WHERE ShipmentId = @ShipmentId
        )
        BEGIN

            THROW 51008,
                'Shipment does not contain returnable items.',
                1;

        END;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.ShipmentItems

            WHERE ShipmentId = @ShipmentId

              AND
              (
                  ShippedQuantity <> Quantity

                  OR ShippedQuantity <= 0

                  OR ReturnedQuantity <> 0

                  OR DeliveredQuantity NOT IN
                     (0, ShippedQuantity)
              )
        )
        BEGIN

            THROW 51009,
                'Shipment return quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE ORDER ITEM CONSISTENCY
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
                        SUM(CAST(SI.ShippedQuantity AS BIGINT)),
                        0
                    ) AS TotalShippedQuantity,

                    COALESCE
                    (
                        SUM(CAST(SI.ReturnedQuantity AS BIGINT)),
                        0
                    ) AS TotalReturnedQuantity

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
                  A.TotalShippedQuantity <>
                      OI.ShippedQuantity

                  OR A.TotalReturnedQuantity <>
                      OI.ReturnedQuantity

                  OR CAST(OI.ReservedQuantity AS BIGINT)
                     + OI.ShippedQuantity <> OI.Quantity
              )
        )
        BEGIN

            THROW 51010,
                'Order and shipment return quantities are inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 10. PREPARE RETURN ITEMS
        --------------------------------------------------

        INSERT INTO @ReturnItems
        (
            ShipmentItemId,

            OrderItemId,

            ProductId,

            InventoryId,

            ReturnQuantity
        )

        SELECT

            SI.ShipmentItemId,

            OI.OrderItemId,

            OI.ProductId,

            I.InventoryId,

            SI.ShippedQuantity

        FROM dbo.ShipmentItems AS SI

        INNER JOIN dbo.OrderItems AS OI

            ON OI.OrderItemId =
               SI.OrderItemId

        INNER JOIN dbo.Inventory AS I
            WITH (UPDLOCK, HOLDLOCK)

            ON I.ProductId =
               OI.ProductId

           AND I.WarehouseId =
               @WarehouseId

        WHERE SI.ShipmentId = @ShipmentId;


        SELECT

            @TotalItemCount = COUNT(*),

            @TotalReturnQuantity =

                COALESCE
                (
                    SUM(CAST(ReturnQuantity AS BIGINT)),
                    0
                )

        FROM @ReturnItems;


        IF @TotalItemCount <>
        (
            SELECT COUNT(*)

            FROM dbo.ShipmentItems

            WHERE ShipmentId = @ShipmentId
        )

           OR @TotalReturnQuantity <= 0
        BEGIN

            THROW 51011,
                'Inventory records are missing for return items.',
                1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE REMAINING RETURN QUANTITY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @ReturnItems AS RI

            INNER JOIN dbo.OrderItems AS OI

                ON OI.OrderItemId =
                   RI.OrderItemId

            WHERE CAST(OI.ReturnedQuantity AS BIGINT)
                  + RI.ReturnQuantity >
                  OI.ShippedQuantity
        )
        BEGIN

            THROW 51012,
                'Return quantity exceeds shipped quantity.',
                1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE INVENTORY MOVEMENT HISTORY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @ReturnItems AS RI

            INNER JOIN dbo.OrderItems AS OI

                ON OI.OrderItemId =
                   RI.OrderItemId

            OUTER APPLY
            (
                SELECT

                    COALESCE
                    (
                        SUM
                        (
                            CASE

                                WHEN IM.MovementType = 'SALE'

                                THEN CAST(IM.Quantity AS BIGINT)

                                ELSE 0

                            END
                        ),
                        0
                    ) AS TotalSaleQuantity,

                    COALESCE
                    (
                        SUM
                        (
                            CASE

                                WHEN IM.MovementType = 'RETURN'

                                THEN CAST(IM.Quantity AS BIGINT)

                                ELSE 0

                            END
                        ),
                        0
                    ) AS TotalReturnedQuantity

                FROM dbo.InventoryMovements AS IM
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE IM.InventoryId =
                      RI.InventoryId

                  AND IM.ReferenceType = 'ORDER'

                  AND IM.ReferenceId = @OrderId

            ) AS M

            WHERE M.TotalSaleQuantity <>
                  OI.ShippedQuantity

               OR M.TotalReturnedQuantity <>
                  OI.ReturnedQuantity

               OR M.TotalReturnedQuantity
                  + RI.ReturnQuantity >
                  M.TotalSaleQuantity
        )
        BEGIN

            THROW 51013,
                'Inventory movement history does not support this return.',
                1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE STOCK OVERFLOW
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Inventory AS I

            INNER JOIN
            (
                SELECT

                    InventoryId,

                    SUM(CAST(ReturnQuantity AS BIGINT))
                        AS ReturnQuantity

                FROM @ReturnItems

                GROUP BY InventoryId

            ) AS R

                ON R.InventoryId =
                   I.InventoryId

            WHERE CAST(I.StockQuantity AS BIGINT)
                  + R.ReturnQuantity >
                  2147483647
        )
        BEGIN

            THROW 51014,
                'Returned quantity exceeds inventory capacity.',
                1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE TRACKING STATUS HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastTrackingStatus = NewStatus

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId

          AND EventType = 'STATUS_CHANGE'

        ORDER BY

            EventAt DESC,

            ShipmentTrackingHistoryId DESC;


        IF @LastTrackingStatus IS NULL

           OR @LastTrackingStatus <> 'RETURNING'
        BEGIN

            THROW 51015,
                'Shipment tracking history is inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 15. VALIDATE ORDER STATUS HISTORY
        --------------------------------------------------

        SELECT TOP (1)

            @LastOrderStatus = NewStatus,

            @LastOrderEventAt = CreatedAt

        FROM dbo.OrderStatusHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId

        ORDER BY

            CreatedAt DESC,

            OrderStatusHistoryId DESC;


        IF @LastOrderStatus IS NULL

           OR @LastOrderStatus <> @OrderStatus
        BEGIN

            THROW 51016,
                'Order status history is inconsistent.',
                1;

        END;


        --------------------------------------------------
        -- 16. VALIDATE EVENT CHRONOLOGY
        --------------------------------------------------

        SELECT

            @LastTrackingEventAt = MAX(EventAt)

        FROM dbo.ShipmentTrackingHistory
            WITH (UPDLOCK, HOLDLOCK)

        WHERE ShipmentId = @ShipmentId;


        SET @Now = SYSUTCDATETIME();


        IF @ReturningAt > @Now

           OR @LastTrackingEventAt > @Now

           OR @LastOrderEventAt > @Now

           OR @OrderDeliveredAt > @Now

           OR @OrderCompletedAt > @Now
        BEGIN

            THROW 51017,
                'Invalid shipment return chronology.',
                1;

        END;


        --------------------------------------------------
        -- 17. RESTORE PHYSICAL INVENTORY
        --------------------------------------------------

        UPDATE I

        SET

            I.StockQuantity =

                I.StockQuantity
                + R.ReturnQuantity,

            I.UpdatedAt = @Now

        OUTPUT

            inserted.InventoryId,

            inserted.StockQuantity
                - deleted.StockQuantity,

            deleted.StockQuantity,

            inserted.StockQuantity,

            deleted.ReservedQuantity,

            inserted.ReservedQuantity

        INTO @StockChanges
        (
            InventoryId,

            ReturnQuantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved
        )

        FROM dbo.Inventory AS I

        INNER JOIN
        (
            SELECT

                InventoryId,

                SUM(CAST(ReturnQuantity AS BIGINT))
                    AS ReturnQuantity

            FROM @ReturnItems

            GROUP BY InventoryId

        ) AS R

            ON R.InventoryId =
               I.InventoryId;


        --------------------------------------------------
        -- 18. CREATE INVENTORY RETURN MOVEMENTS
        --------------------------------------------------

        INSERT INTO dbo.InventoryMovements
        (
            InventoryId,

            MovementType,

            Quantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            ReferenceType,

            ReferenceId,

            Description,

            CreatedByUserId,

            CreatedAt
        )

        SELECT

            InventoryId,

            'RETURN',

            ReturnQuantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved,

            'ORDER',

            @OrderId,

            CONCAT
            (
                N'Shipment return received. ShipmentId: ',

                @ShipmentId
            ),

            @ReceivedByUserId,

            @Now

        FROM @StockChanges;


        --------------------------------------------------
        -- 19. UPDATE ORDER ITEM RETURN QUANTITIES
        --------------------------------------------------

        UPDATE OI

        SET

            OI.ReturnedQuantity =

                OI.ReturnedQuantity
                + R.ReturnQuantity,

            OI.UpdatedAt = @Now

        FROM dbo.OrderItems AS OI

        INNER JOIN
        (
            SELECT

                OrderItemId,

                SUM(CAST(ReturnQuantity AS BIGINT))
                    AS ReturnQuantity

            FROM @ReturnItems

            GROUP BY OrderItemId

        ) AS R

            ON R.OrderItemId =
               OI.OrderItemId;


        --------------------------------------------------
        -- 20. UPDATE SHIPMENT ITEM RETURN QUANTITIES
        --------------------------------------------------

        UPDATE SI

        SET

            SI.ReturnedQuantity =

                RI.ReturnQuantity,

            SI.UpdatedAt = @Now

        FROM dbo.ShipmentItems AS SI

        INNER JOIN @ReturnItems AS RI

            ON RI.ShipmentItemId =
               SI.ShipmentItemId;


        --------------------------------------------------
        -- 21. COMPLETE SHIPMENT RETURN
        --------------------------------------------------

        UPDATE dbo.Shipments

        SET

            ShipmentStatus = 'RETURNED',

            ReturnedAt = @Now,

            Notes = COALESCE(@Notes, Notes),

            UpdatedAt = @Now

        WHERE ShipmentId = @ShipmentId;


        --------------------------------------------------
        -- 22. CREATE SHIPMENT TRACKING EVENT
        --------------------------------------------------

        INSERT INTO dbo.ShipmentTrackingHistory
        (
            ShipmentId,

            PreviousStatus,

            NewStatus,

            EventType,

            EventSource,

            EventDescription,

            Reason,

            IsCustomerVisible,

            ChangedByUserId,

            EventAt,

            CreatedAt
        )

        VALUES
        (
            @ShipmentId,

            'RETURNING',

            'RETURNED',

            'STATUS_CHANGE',

            'WAREHOUSE',

            N'Returned shipment received and accepted into inventory.',

            @ReturnReason,

            1,

            @ReceivedByUserId,

            @Now,

            @Now
        );


        SET @ShipmentTrackingHistoryId =

            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 23. CALCULATE ORDER RETURN SUMMARY
        --------------------------------------------------

        SELECT

            @TotalOrderQuantity =

                COALESCE
                (
                    SUM(CAST(Quantity AS BIGINT)),
                    0
                ),

            @TotalOrderShippedQuantity =

                COALESCE
                (
                    SUM(CAST(ShippedQuantity AS BIGINT)),
                    0
                ),

            @TotalOrderReturnedQuantity =

                COALESCE
                (
                    SUM(CAST(ReturnedQuantity AS BIGINT)),
                    0
                )

        FROM dbo.OrderItems

        WHERE OrderId = @OrderId;


        SET @FinalOrderStatus = @OrderStatus;


        --------------------------------------------------
        -- 24. DETERMINE FULL ORDER RETURN
        --------------------------------------------------

        IF @TotalOrderQuantity > 0

           AND @TotalOrderReturnedQuantity =
               @TotalOrderQuantity

           AND @TotalOrderShippedQuantity =
               @TotalOrderQuantity

           AND NOT EXISTS
           (
               SELECT 1

               FROM dbo.Shipments

               WHERE OrderId = @OrderId

                 AND ShipmentStatus NOT IN
                 (
                     'RETURNED',
                     'CANCELLED'
                 )
           )
        BEGIN

            SET @IsOrderFullyReturned = 1;

        END;


        --------------------------------------------------
        -- 25. SYNCHRONIZE ORDER STATUS
        --------------------------------------------------

        SET @FinalOrderStatus = @OrderStatus;


        --------------------------------------------------
        -- 25.1. DETERMINE FINAL ORDER STATUS
        --------------------------------------------------

        IF @IsOrderFullyReturned = 1

           AND @OrderDeliveredAt IS NOT NULL

           AND @OrderStatus IN
           (
               'DELIVERED',
               'COMPLETED',
               'PARTIALLY_RETURNED'
           )
        BEGIN

            SET @FinalOrderStatus = 'RETURNED';

        END;

        ELSE IF @IsOrderFullyReturned = 1

            AND @OrderDeliveredAt IS NULL

            AND @OrderStatus IN
            (
                'PROCESSING',
                'SHIPPED'
            )

            AND NOT EXISTS
            (
                SELECT 1

                FROM dbo.ShipmentItems

                WHERE OrderId = @OrderId

                  AND DeliveredQuantity > 0
            )
        BEGIN

            SET @FinalOrderStatus = 'DELIVERY_FAILED';

        END;

        ELSE IF @TotalOrderReturnedQuantity > 0

            AND @TotalOrderReturnedQuantity <
                @TotalOrderQuantity

            AND @OrderStatus IN
            (
                'DELIVERED',
                'COMPLETED',
                'PARTIALLY_RETURNED'
            )
        BEGIN

            SET @FinalOrderStatus = 'PARTIALLY_RETURNED';

        END;

        ELSE
        BEGIN

            SET @RequiresOrderReview = 1;

        END;


        --------------------------------------------------
        -- 25.2. UPDATE ORDER STATUS
        --------------------------------------------------

        IF @FinalOrderStatus <> @OrderStatus
        BEGIN

            UPDATE dbo.Orders

            SET

                OrderStatus = @FinalOrderStatus,

                ReturnedAt = @Now,

                UpdatedAt = @Now

            WHERE OrderId = @OrderId;


            --------------------------------------------------
            -- 25.3. CREATE ORDER STATUS HISTORY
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

                @OrderStatus,

                @FinalOrderStatus,

                @ReceivedByUserId,

                'STAFF',

                CASE @FinalOrderStatus

                    WHEN 'RETURNED'
                        THEN N'All order items have been returned.'

                    WHEN 'PARTIALLY_RETURNED'
                        THEN N'Order items have been partially returned.'

                    WHEN 'DELIVERY_FAILED'
                        THEN N'Undelivered order items have been returned.'

                END,

                N'Order synchronized with completed shipment returns.',

                @Now
            );

        END;

        ELSE
        BEGIN

            UPDATE dbo.Orders

            SET

                ReturnedAt =
                    CASE
                        WHEN @OrderStatus = 'PARTIALLY_RETURNED'
                            THEN @Now
                        ELSE ReturnedAt
                    END,

                UpdatedAt = @Now

            WHERE OrderId = @OrderId;

        END;


        --------------------------------------------------
        -- 26. CHECK FINANCIAL REVIEW REQUIREMENT
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments

            WHERE OrderId = @OrderId

              AND
              (
                  CapturedAmount > RefundedAmount

                  OR PaymentStatus IN
                  (
                      'PENDING',
                      'AUTHORIZED',
                      'PARTIALLY_CAPTURED'
                  )
              )
        )
        BEGIN

            SET @RequiresRefundReview = 1;

        END;


        --------------------------------------------------
        -- 27. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 28. RETURN RESULT
        --------------------------------------------------

        SELECT

            @ShipmentId AS ShipmentId,

            @ShipmentTrackingHistoryId
                AS ShipmentTrackingHistoryId,

            @OrderId AS OrderId,

            @WarehouseId AS WarehouseId,

            'RETURNING' AS PreviousShipmentStatus,

            'RETURNED' AS NewShipmentStatus,

            @OrderStatus AS PreviousOrderStatus,

            @FinalOrderStatus AS OrderStatus,

            @ReturnReason AS ReturnReason,

            @TotalItemCount AS TotalItemCount,

            @TotalReturnQuantity AS RestoredStockQuantity,

            @TotalOrderQuantity AS TotalOrderQuantity,

            @TotalOrderShippedQuantity
                AS TotalOrderShippedQuantity,

            @TotalOrderReturnedQuantity
                AS TotalOrderReturnedQuantity,

            @IsOrderFullyReturned AS IsOrderFullyReturned,

            @RequiresOrderReview AS RequiresOrderReview,

            @RequiresRefundReview AS RequiresRefundReview,

            CAST(1 AS BIT) AS InventoryRestored,

            CAST(0 AS BIT) AS PaymentRefunded,

            @Now AS ReturnedAt,

            'SUCCESS' AS Result;


        --------------------------------------------------
        -- 29. RETURN INVENTORY CHANGE DETAILS
        --------------------------------------------------

        SELECT

            InventoryId,

            ReturnQuantity,

            PreviousStock,

            NewStock,

            PreviousReserved,

            NewReserved

        FROM @StockChanges

        ORDER BY InventoryId;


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

PRINT 'usp_CompleteShipmentReturn created successfully.';
GO