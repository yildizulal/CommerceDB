USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Order & Shipping Integration
-- FILE: 31_update_order_return_statuses.sql
--------------------------------------------------

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. REMOVE EXISTING CONSTRAINTS
    --------------------------------------------------

    ALTER TABLE dbo.Orders
    DROP CONSTRAINT
        CK_Orders_OrderStatus,
        CK_Orders_StatusConsistency,
        CK_Orders_ReturnedAt;

    ALTER TABLE dbo.OrderStatusHistory
    DROP CONSTRAINT
        CK_OrderStatusHistory_NewStatus,
        CK_OrderStatusHistory_PreviousStatus,
        CK_OrderStatusHistory_ValidTransition,
        CK_OrderStatusHistory_Reason;


    --------------------------------------------------
    -- 02. UPDATE ALLOWED ORDER STATUSES
    --------------------------------------------------

    ALTER TABLE dbo.Orders
    WITH CHECK ADD CONSTRAINT CK_Orders_OrderStatus

    CHECK
    (
        OrderStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED',
            'COMPLETED',
            'CANCELLED',
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )
    );


    --------------------------------------------------
    -- 03. UPDATE RETURN DATE VALIDATION
    --------------------------------------------------

    ALTER TABLE dbo.Orders
    WITH CHECK ADD CONSTRAINT CK_Orders_ReturnedAt

    CHECK
    (
        ReturnedAt IS NULL

        OR
        (
            ProcessingAt IS NOT NULL

            AND ReturnedAt >= ProcessingAt

            AND
            (
                ShippedAt IS NULL
                OR ReturnedAt >= ShippedAt
            )

            AND
            (
                DeliveredAt IS NULL
                OR ReturnedAt >= DeliveredAt
            )

            AND
            (
                CompletedAt IS NULL
                OR ReturnedAt >= CompletedAt
            )
        )
    );


    --------------------------------------------------
    -- 04. UPDATE ORDER STATUS CONSISTENCY
    --------------------------------------------------

    ALTER TABLE dbo.Orders
    WITH CHECK ADD CONSTRAINT CK_Orders_StatusConsistency

    CHECK
    (
        (
            OrderStatus = 'PENDING'

            AND ConfirmedAt IS NULL
            AND ProcessingAt IS NULL
            AND ShippedAt IS NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'CONFIRMED'

            AND ConfirmedAt IS NOT NULL
            AND ProcessingAt IS NULL
            AND ShippedAt IS NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'PROCESSING'

            AND ProcessingAt IS NOT NULL
            AND ShippedAt IS NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'SHIPPED'

            AND ShippedAt IS NOT NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'DELIVERED'

            AND DeliveredAt IS NOT NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'COMPLETED'

            AND CompletedAt IS NOT NULL
            AND CancelledAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'CANCELLED'

            AND CancelledAt IS NOT NULL
            AND ShippedAt IS NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND ReturnedAt IS NULL
        )

        OR
        (
            OrderStatus = 'RETURNED'

            AND ProcessingAt IS NOT NULL
            AND ReturnedAt IS NOT NULL
            AND CancelledAt IS NULL
        )

        OR
        (
            OrderStatus = 'PARTIALLY_RETURNED'

            AND ProcessingAt IS NOT NULL
            AND ReturnedAt IS NOT NULL
            AND CancelledAt IS NULL
        )

        OR
        (
            OrderStatus = 'DELIVERY_FAILED'

            AND ProcessingAt IS NOT NULL
            AND ReturnedAt IS NOT NULL
            AND DeliveredAt IS NULL
            AND CompletedAt IS NULL
            AND CancelledAt IS NULL
        )
    );


    --------------------------------------------------
    -- 05. UPDATE HISTORY NEW STATUS
    --------------------------------------------------

    ALTER TABLE dbo.OrderStatusHistory
    WITH CHECK ADD CONSTRAINT CK_OrderStatusHistory_NewStatus

    CHECK
    (
        NewStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED',
            'COMPLETED',
            'CANCELLED',
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )
    );


    --------------------------------------------------
    -- 06. UPDATE HISTORY PREVIOUS STATUS
    --------------------------------------------------

    ALTER TABLE dbo.OrderStatusHistory
    WITH CHECK ADD CONSTRAINT CK_OrderStatusHistory_PreviousStatus

    CHECK
    (
        PreviousStatus IS NULL

        OR PreviousStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED',
            'COMPLETED',
            'CANCELLED',
            'RETURNED',
            'PARTIALLY_RETURNED',
            'DELIVERY_FAILED'
        )
    );


    --------------------------------------------------
    -- 07. UPDATE ALLOWED STATUS TRANSITIONS
    --------------------------------------------------

    ALTER TABLE dbo.OrderStatusHistory
    WITH CHECK ADD CONSTRAINT CK_OrderStatusHistory_ValidTransition

    CHECK
    (
        (
            PreviousStatus IS NULL
            AND NewStatus = 'PENDING'
        )

        OR
        (
            PreviousStatus IS NOT NULL

            AND
            (
                (
                    PreviousStatus = 'PENDING'

                    AND NewStatus IN
                    (
                        'CONFIRMED',
                        'CANCELLED'
                    )
                )

                OR
                (
                    PreviousStatus = 'CONFIRMED'

                    AND NewStatus IN
                    (
                        'PROCESSING',
                        'CANCELLED'
                    )
                )

                OR
                (
                    PreviousStatus = 'PROCESSING'

                    AND NewStatus IN
                    (
                        'SHIPPED',
                        'CANCELLED',
                        'PARTIALLY_RETURNED',
                        'DELIVERY_FAILED'
                    )
                )

                OR
                (
                    PreviousStatus = 'SHIPPED'

                    AND NewStatus IN
                    (
                        'DELIVERED',
                        'PARTIALLY_RETURNED',
                        'DELIVERY_FAILED'
                    )
                )

                OR
                (
                    PreviousStatus = 'DELIVERED'

                    AND NewStatus IN
                    (
                        'COMPLETED',
                        'RETURNED',
                        'PARTIALLY_RETURNED'
                    )
                )

                OR
                (
                    PreviousStatus = 'COMPLETED'

                    AND NewStatus IN
                    (
                        'RETURNED',
                        'PARTIALLY_RETURNED'
                    )
                )

                OR
                (
                    PreviousStatus = 'PARTIALLY_RETURNED'

                    AND NewStatus = 'RETURNED'
                )
            )
        )
    );


    --------------------------------------------------
    -- 08. UPDATE STATUS CHANGE REASON
    --------------------------------------------------

    ALTER TABLE dbo.OrderStatusHistory
    WITH CHECK ADD CONSTRAINT CK_OrderStatusHistory_Reason

    CHECK
    (
        (
            Reason IS NULL
            OR LEN(TRIM(Reason)) > 0
        )

        AND
        (
            NewStatus NOT IN
            (
                'CANCELLED',
                'RETURNED',
                'PARTIALLY_RETURNED',
                'DELIVERY_FAILED'
            )

            OR Reason IS NOT NULL
        )
    );


    --------------------------------------------------
    -- 09. COMMIT TRANSACTION
    --------------------------------------------------

    COMMIT TRANSACTION;

    PRINT 'Order return status constraints updated successfully.';
    PRINT 'PARTIALLY_RETURNED status added.';
    PRINT 'DELIVERY_FAILED status added.';
    PRINT 'Order status transitions updated.';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN

        ROLLBACK TRANSACTION;

    END;

    THROW;

END CATCH;
GO