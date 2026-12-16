USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- VIEW: vw_OrderStatusHistory
-- MODULE: Order Reporting
-- GRANULARITY: One row per status history record
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vw_OrderStatusHistory
AS

--------------------------------------------------
-- 01. STATUS HISTORY TIMELINE
--------------------------------------------------

WITH StatusTimeline AS
(
    SELECT

        OSH.OrderStatusHistoryId,

        OSH.OrderId,

        OSH.PreviousStatus,

        OSH.NewStatus,

        OSH.ChangedByUserId,

        OSH.ChangeSource,

        OSH.Reason,

        OSH.Notes,

        OSH.CreatedAt,

        --------------------------------------------------
        -- CHRONOLOGICAL SEQUENCE
        --------------------------------------------------

        ROW_NUMBER() OVER
        (
            PARTITION BY OSH.OrderId

            ORDER BY
                OSH.CreatedAt,
                OSH.OrderStatusHistoryId

        ) AS StatusSequenceNumber,

        COUNT_BIG(*) OVER
        (
            PARTITION BY OSH.OrderId

        ) AS TotalStatusHistoryRecords,

        --------------------------------------------------
        -- PREVIOUS HISTORY RECORD
        --------------------------------------------------

        LAG(OSH.NewStatus) OVER
        (
            PARTITION BY OSH.OrderId

            ORDER BY
                OSH.CreatedAt,
                OSH.OrderStatusHistoryId

        ) AS PreviousRecordedStatus,

        LAG(OSH.CreatedAt) OVER
        (
            PARTITION BY OSH.OrderId

            ORDER BY
                OSH.CreatedAt,
                OSH.OrderStatusHistoryId

        ) AS PreviousStatusChangeAt,

        --------------------------------------------------
        -- NEXT HISTORY RECORD
        --------------------------------------------------

        LEAD(OSH.NewStatus) OVER
        (
            PARTITION BY OSH.OrderId

            ORDER BY
                OSH.CreatedAt,
                OSH.OrderStatusHistoryId

        ) AS NextRecordedStatus,

        LEAD(OSH.CreatedAt) OVER
        (
            PARTITION BY OSH.OrderId

            ORDER BY
                OSH.CreatedAt,
                OSH.OrderStatusHistoryId

        ) AS NextStatusChangeAt

    FROM dbo.OrderStatusHistory AS OSH
),

--------------------------------------------------
-- 02. STATUS DURATION ANALYSIS
--------------------------------------------------

StatusDuration AS
(
    SELECT

        ST.*,

        --------------------------------------------------
        -- TIME SINCE PREVIOUS TRANSITION
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            ST.PreviousStatusChangeAt,
            ST.CreatedAt

        ) AS PreviousStatusDurationSeconds,

        --------------------------------------------------
        -- TIME SPENT IN THIS STATUS
        --------------------------------------------------

        CASE

            WHEN ST.NextStatusChangeAt IS NOT NULL

            THEN DATEDIFF_BIG
            (
                SECOND,
                ST.CreatedAt,
                ST.NextStatusChangeAt
            )

            WHEN ST.NewStatus IN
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
                ST.CreatedAt,
                SYSUTCDATETIME()
            )

            ELSE NULL

        END AS StatusDurationSeconds

    FROM StatusTimeline AS ST
)

--------------------------------------------------
-- 03. FINAL STATUS HISTORY VIEW
--------------------------------------------------

SELECT

    --------------------------------------------------
    -- ORDER INFORMATION
    --------------------------------------------------

    SD.OrderStatusHistoryId,

    SD.OrderId,

    O.OrderNumber,

    O.OrderStatus AS CurrentOrderStatus,

    O.CurrencyCode,

    O.TotalAmount AS CurrentOrderAmount,

    O.OrderDate,

    --------------------------------------------------
    -- CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,

    CU.UserId AS CustomerUserId,

    CU.Email AS CustomerEmail,

    --------------------------------------------------
    -- STATUS TRANSITION
    --------------------------------------------------

    SD.PreviousStatus,

    SD.NewStatus,

    SD.PreviousRecordedStatus,

    SD.NextRecordedStatus,

    CASE

        WHEN SD.PreviousStatus IS NULL

        THEN CONCAT
        (
            'INITIAL',
            ' -> ',
            SD.NewStatus
        )

        ELSE CONCAT
        (
            SD.PreviousStatus,
            ' -> ',
            SD.NewStatus
        )

    END AS StatusTransition,

    --------------------------------------------------
    -- TRANSITION CLASSIFICATION
    --------------------------------------------------

    CASE

        WHEN SD.PreviousStatus IS NULL
         AND SD.NewStatus = 'PENDING'
            THEN 'ORDER_CREATION'

        WHEN SD.NewStatus = 'CONFIRMED'
            THEN 'ORDER_CONFIRMATION'

        WHEN SD.NewStatus = 'PROCESSING'
            THEN 'ORDER_PREPARATION'

        WHEN SD.NewStatus = 'SHIPPED'
            THEN 'ORDER_SHIPMENT'

        WHEN SD.NewStatus = 'DELIVERED'
            THEN 'ORDER_DELIVERY'

        WHEN SD.NewStatus = 'COMPLETED'
            THEN 'ORDER_COMPLETION'

        WHEN SD.NewStatus = 'CANCELLED'
            THEN 'ORDER_CANCELLATION'

        WHEN SD.NewStatus = 'RETURNED'
            THEN 'ORDER_RETURN'

        ELSE 'UNKNOWN'

    END AS TransitionCategory,

    --------------------------------------------------
    -- STATUS CATEGORY
    --------------------------------------------------

    CASE

        WHEN SD.NewStatus IN
        (
            'PENDING',
            'CONFIRMED',
            'PROCESSING',
            'SHIPPED',
            'DELIVERED'
        )
            THEN 'ACTIVE'

        WHEN SD.NewStatus = 'COMPLETED'
            THEN 'SUCCESSFUL'

        WHEN SD.NewStatus IN
        (
            'CANCELLED',
            'RETURNED'
        )
            THEN 'CLOSED_UNSUCCESSFUL'

        ELSE 'UNKNOWN'

    END AS StatusCategory,

    --------------------------------------------------
    -- ACTOR INFORMATION
    --------------------------------------------------

    SD.ChangedByUserId,

    AU.Email AS ChangedByUserEmail,

    AU.IsActive AS IsActorCurrentlyActive,

    SD.ChangeSource,

    CASE

        WHEN SD.ChangedByUserId IS NULL
            THEN 'NO_USER_RECORDED'

        WHEN SD.ChangedByUserId = C.UserId
            THEN 'ORDER_CUSTOMER'

        ELSE 'OTHER_USER'

    END AS ActorType,

    --------------------------------------------------
    -- CHRONOLOGICAL INFORMATION
    --------------------------------------------------

    SD.StatusSequenceNumber,

    SD.TotalStatusHistoryRecords,

    SD.PreviousStatusChangeAt,

    SD.CreatedAt AS StatusChangedAt,

    SD.NextStatusChangeAt,

    --------------------------------------------------
    -- DURATION ANALYSIS
    --------------------------------------------------

    SD.PreviousStatusDurationSeconds,

    SD.StatusDurationSeconds,

    CAST
    (
        SD.StatusDurationSeconds / 60.0

        AS DECIMAL(19,2)

    ) AS StatusDurationMinutes,

    CAST
    (
        SD.StatusDurationSeconds / 3600.0

        AS DECIMAL(19,2)

    ) AS StatusDurationHours,

    CAST
    (
        SD.StatusDurationSeconds / 86400.0

        AS DECIMAL(19,2)

    ) AS StatusDurationDays,

    --------------------------------------------------
    -- ELAPSED TIME SINCE ORDER CREATION
    --------------------------------------------------

    DATEDIFF_BIG
    (
        SECOND,
        O.OrderDate,
        SD.CreatedAt

    ) AS ElapsedSecondsSinceOrderCreation,

    --------------------------------------------------
    -- REPORTING DATE DIMENSIONS
    --------------------------------------------------

    CAST(SD.CreatedAt AS DATE)
        AS StatusChangeDate,

    YEAR(SD.CreatedAt)
        AS StatusChangeYear,

    MONTH(SD.CreatedAt)
        AS StatusChangeMonth,

    DAY(SD.CreatedAt)
        AS StatusChangeDay,

    DATEPART(HOUR, SD.CreatedAt)
        AS StatusChangeHour,

    --------------------------------------------------
    -- AUDIT INFORMATION
    --------------------------------------------------

    SD.Reason,

    SD.Notes,

    --------------------------------------------------
    -- INITIAL STATUS FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.StatusSequenceNumber = 1

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsInitialStatus,

    --------------------------------------------------
    -- LATEST STATUS FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.StatusSequenceNumber =
                 SD.TotalStatusHistoryRecords

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsLatestStatus,

    --------------------------------------------------
    -- CURRENT ACTIVE STATUS FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.StatusSequenceNumber =
                 SD.TotalStatusHistoryRecords

             AND SD.NewStatus = O.OrderStatus

             AND SD.NewStatus IN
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

    ) AS IsCurrentActiveStatus,

    --------------------------------------------------
    -- CLOSED STATUS FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.NewStatus IN
            (
                'COMPLETED',
                'CANCELLED',
                'RETURNED'
            )

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsClosedStatus,

    --------------------------------------------------
    -- TERMINAL STATUS FLAG
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.NewStatus IN
            (
                'CANCELLED',
                'RETURNED'
            )

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsTerminalStatus,

    --------------------------------------------------
    -- STATUS CHAIN CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.StatusSequenceNumber = 1

             AND SD.PreviousStatus IS NULL

             AND SD.NewStatus = 'PENDING'

                THEN 1

            WHEN SD.StatusSequenceNumber > 1

             AND SD.PreviousStatus =
                 SD.PreviousRecordedStatus

                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsStatusChainConsistent,

    --------------------------------------------------
    -- TRANSITION VALIDATION
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.PreviousStatus IS NULL
             AND SD.NewStatus = 'PENDING'
                THEN 1

            WHEN SD.PreviousStatus = 'PENDING'
             AND SD.NewStatus IN
             (
                 'CONFIRMED',
                 'CANCELLED'
             )
                THEN 1

            WHEN SD.PreviousStatus = 'CONFIRMED'
             AND SD.NewStatus IN
             (
                 'PROCESSING',
                 'CANCELLED'
             )
                THEN 1

            WHEN SD.PreviousStatus = 'PROCESSING'
             AND SD.NewStatus IN
             (
                 'SHIPPED',
                 'CANCELLED'
             )
                THEN 1

            WHEN SD.PreviousStatus = 'SHIPPED'
             AND SD.NewStatus = 'DELIVERED'
                THEN 1

            WHEN SD.PreviousStatus = 'DELIVERED'
             AND SD.NewStatus IN
             (
                 'COMPLETED',
                 'RETURNED'
             )
                THEN 1

            WHEN SD.PreviousStatus = 'COMPLETED'
             AND SD.NewStatus = 'RETURNED'
                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsValidTransition,

    --------------------------------------------------
    -- TIMESTAMP CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.CreatedAt < O.OrderDate
                THEN 0

            WHEN SD.StatusSequenceNumber = 1

             AND SD.CreatedAt <> O.OrderDate
                THEN 0

            WHEN SD.PreviousStatusChangeAt IS NOT NULL

             AND SD.CreatedAt < SD.PreviousStatusChangeAt
                THEN 0

            ELSE 1

        END AS BIT

    ) AS IsTimestampConsistent,

    --------------------------------------------------
    -- CURRENT ORDER STATUS CONSISTENCY
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.StatusSequenceNumber =
                 SD.TotalStatusHistoryRecords

            THEN

                CASE

                    WHEN SD.NewStatus = O.OrderStatus
                        THEN 1

                    ELSE 0

                END

            ELSE NULL

        END AS BIT

    ) AS IsCurrentStatusConsistent,

    --------------------------------------------------
    -- ACTOR VALIDATION
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.ChangedByUserId IS NOT NULL
                THEN 1

            WHEN SD.ChangeSource IN
            (
                'SYSTEM',
                'API'
            )
                THEN 1

            ELSE 0

        END AS BIT

    ) AS IsActorConsistent,

    --------------------------------------------------
    -- REQUIRED REASON VALIDATION
    --------------------------------------------------

    CAST
    (
        CASE

            WHEN SD.NewStatus IN
            (
                'CANCELLED',
                'RETURNED'
            )

             AND NULLIF
             (
                 TRIM(SD.Reason),
                 N''
             ) IS NULL

                THEN 0

            ELSE 1

        END AS BIT

    ) AS IsReasonConsistent

FROM StatusDuration AS SD

INNER JOIN dbo.Orders AS O
    ON SD.OrderId = O.OrderId

INNER JOIN dbo.Customers AS C
    ON O.CustomerId = C.CustomerId

INNER JOIN dbo.Users AS CU
    ON C.UserId = CU.UserId

LEFT JOIN dbo.Users AS AU
    ON SD.ChangedByUserId = AU.UserId;

GO