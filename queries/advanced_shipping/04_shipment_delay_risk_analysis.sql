USE CommerceDB;
GO

--------------------------------------------------
-- ADVANCED QUERY: Shipment Delay Risk Analysis
-- MODULE: Shipping Management
--------------------------------------------------

DECLARE @CurrentDateTime DATETIME2(0) = SYSUTCDATETIME();
DECLARE @CurrentDate DATE = CAST(@CurrentDateTime AS DATE);

--------------------------------------------------
-- ACTIVE SHIPMENT DATA
--------------------------------------------------

;WITH ActiveShipmentData AS
(
    SELECT

        ShipmentId,
        ShipmentNumber,
        ShipmentStatus,
        TrackingNumber,

        OrderId,
        OrderNumber,
        OrderStatus,
        CustomerId,

        ShippingCarrierId,
        CarrierCode,
        CarrierName,

        ShippingMethodId,
        MethodCode,
        MethodName,
        ServiceType,
        ShippingScope,

        WarehouseId,
        WarehouseName,

        CurrencyCode,

        PackageCount,
        PackageWeightKg,

        TotalQuantity,
        TotalShippedQuantity,
        TotalDeliveredQuantity,
        TotalReturnedQuantity,
        RemainingShipmentQuantity,

        ShippingCharge,
        ActualShippingCost,

        IsCashOnDelivery,
        CashOnDeliveryAmount,

        EstimatedDeliveryStartDate,
        EstimatedDeliveryEndDate,

        DeliveryFailureReason,
        ReturnReason,

        CreatedAt,
        PreparingAt,
        ReadyToShipAt,
        ShippedAt,
        InTransitAt,
        OutForDeliveryAt,
        DeliveryFailedAt,
        ReturningAt,
        UpdatedAt,

        --------------------------------------------------
        -- SHIPMENT AGE
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            CreatedAt,
            @CurrentDateTime

        ) AS ShipmentAgeSeconds,

        --------------------------------------------------
        -- DAYS REMAINING UNTIL DELIVERY DEADLINE
        --------------------------------------------------

        DATEDIFF
        (
            DAY,
            @CurrentDate,
            EstimatedDeliveryEndDate

        ) AS DaysUntilDeliveryDeadline,

        --------------------------------------------------
        -- OVERDUE DAYS
        --------------------------------------------------

        CASE

            WHEN EstimatedDeliveryEndDate < @CurrentDate

                THEN DATEDIFF
                (
                    DAY,
                    EstimatedDeliveryEndDate,
                    @CurrentDate
                )

            ELSE 0

        END AS OverdueDays,

        --------------------------------------------------
        -- CURRENT STATUS START DATE
        --------------------------------------------------

        CASE ShipmentStatus

            WHEN 'PENDING'
                THEN CreatedAt

            WHEN 'PREPARING'
                THEN PreparingAt

            WHEN 'READY_TO_SHIP'
                THEN ReadyToShipAt

            WHEN 'SHIPPED'
                THEN ShippedAt

            WHEN 'IN_TRANSIT'
                THEN InTransitAt

            WHEN 'OUT_FOR_DELIVERY'
                THEN OutForDeliveryAt

            WHEN 'DELIVERY_FAILED'
                THEN DeliveryFailedAt

            WHEN 'RETURNING'
                THEN ReturningAt

        END AS CurrentStatusStartedAt

    FROM dbo.vw_ShipmentOverview

    WHERE IsActiveShipment = 1
),

--------------------------------------------------
-- TRACKING ACTIVITY
--------------------------------------------------

TrackingActivity AS
(
    SELECT

        ShipmentId,

        COUNT_BIG(*) AS TotalTrackingEvents,

        MAX(EventAt)
            AS LatestTrackingEventAt,

        SUM(CAST(IsDeliveryAttempt AS BIGINT))
            AS TotalDeliveryAttempts,

        SUM(CAST(IsFailureEvent AS BIGINT))
            AS TotalFailureEvents

    FROM dbo.vw_ShipmentTrackingHistory

    GROUP BY ShipmentId
),

--------------------------------------------------
-- OPERATIONAL METRICS
--------------------------------------------------

OperationalMetrics AS
(
    SELECT

        S.*,

        COALESCE(T.TotalTrackingEvents, 0)
            AS TotalTrackingEvents,

        T.LatestTrackingEventAt,

        COALESCE(T.TotalDeliveryAttempts, 0)
            AS TotalDeliveryAttempts,

        COALESCE(T.TotalFailureEvents, 0)
            AS TotalFailureEvents,

        --------------------------------------------------
        -- TIME SPENT IN CURRENT STATUS
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            S.CurrentStatusStartedAt,
            @CurrentDateTime

        ) AS CurrentStatusAgeSeconds,

        --------------------------------------------------
        -- TIME SINCE LAST TRACKING EVENT
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            T.LatestTrackingEventAt,
            @CurrentDateTime

        ) AS TrackingInactivitySeconds,

        --------------------------------------------------
        -- TIME SINCE DISPATCH
        --------------------------------------------------

        DATEDIFF_BIG
        (
            SECOND,
            S.ShippedAt,
            @CurrentDateTime

        ) AS TransitAgeSeconds,

        --------------------------------------------------
        -- UNDELIVERED PRODUCT QUANTITY
        --------------------------------------------------

        CASE

            WHEN S.ShipmentStatus = 'RETURNING'
                THEN 0

            WHEN S.TotalQuantity > S.TotalDeliveredQuantity

                THEN
                    S.TotalQuantity
                    - S.TotalDeliveredQuantity

            ELSE 0

        END AS PendingFulfillmentQuantity

    FROM ActiveShipmentData AS S

    LEFT JOIN TrackingActivity AS T
        ON S.ShipmentId = T.ShipmentId
),

--------------------------------------------------
-- RISK FLAGS
--------------------------------------------------

RiskFlags AS
(
    SELECT

        *,

        --------------------------------------------------
        -- OVERDUE DELIVERY
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus <> 'RETURNING'
                 AND OverdueDays > 0
                THEN 1

            ELSE 0

        END AS IsOverdue,

        --------------------------------------------------
        -- APPROACHING DELIVERY DEADLINE
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus <> 'RETURNING'

                 AND DaysUntilDeliveryDeadline
                     BETWEEN 0 AND 1

                THEN 1

            ELSE 0

        END AS IsDeadlineApproaching,

        --------------------------------------------------
        -- PREPARATION DELAY
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus IN
            (
                'PENDING',
                'PREPARING',
                'READY_TO_SHIP'
            )

            AND CurrentStatusAgeSeconds >= 86400

                THEN 1

            ELSE 0

        END AS HasPreparationDelay,

        --------------------------------------------------
        -- TRACKING INACTIVITY
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus IN
            (
                'SHIPPED',
                'IN_TRANSIT',
                'OUT_FOR_DELIVERY'
            )

            AND TrackingInactivitySeconds >= 172800

                THEN 1

            ELSE 0

        END AS HasTrackingInactivity,

        --------------------------------------------------
        -- MISSING TRACKING HISTORY
        --------------------------------------------------

        CASE

            WHEN TotalTrackingEvents = 0
                THEN 1

            ELSE 0

        END AS HasMissingTrackingHistory,

        --------------------------------------------------
        -- MISSING DELIVERY ESTIMATE
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus <> 'RETURNING'

                 AND EstimatedDeliveryEndDate IS NULL

                THEN 1

            ELSE 0

        END AS HasMissingDeliveryEstimate,

        --------------------------------------------------
        -- DELIVERY FAILURE
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus = 'DELIVERY_FAILED'
                THEN 1

            ELSE 0

        END AS HasDeliveryFailure,

        --------------------------------------------------
        -- REPEATED DELIVERY FAILURES
        --------------------------------------------------

        CASE

            WHEN TotalFailureEvents >= 2
                THEN 1

            ELSE 0

        END AS HasRepeatedDeliveryFailures,

        --------------------------------------------------
        -- LAST MILE DELIVERY DELAY
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus = 'OUT_FOR_DELIVERY'

                 AND CurrentStatusAgeSeconds >= 86400

                THEN 1

            ELSE 0

        END AS HasLastMileDelay,

        --------------------------------------------------
        -- RETURN PROCESS DELAY
        --------------------------------------------------

        CASE

            WHEN ShipmentStatus = 'RETURNING'

                 AND CurrentStatusAgeSeconds >= 259200

                THEN 1

            ELSE 0

        END AS HasReturnProcessingDelay

    FROM OperationalMetrics
),

--------------------------------------------------
-- WEIGHTED RISK SCORING
--------------------------------------------------

RiskScores AS
(
    SELECT

        *,

        --------------------------------------------------
        -- DELIVERY DEADLINE RISK
        --------------------------------------------------

        CASE

            WHEN IsOverdue = 1 AND OverdueDays >= 3
                THEN 40

            WHEN IsOverdue = 1
                THEN 30

            WHEN IsDeadlineApproaching = 1
                THEN 15

            ELSE 0

        END AS DeadlineRiskScore,

        --------------------------------------------------
        -- PREPARATION RISK
        --------------------------------------------------

        HasPreparationDelay * 20
            AS PreparationRiskScore,

        --------------------------------------------------
        -- TRACKING RISK
        --------------------------------------------------

        CASE

            WHEN HasMissingTrackingHistory = 1
                THEN 15

            WHEN HasTrackingInactivity = 1
                THEN 20

            ELSE 0

        END AS TrackingRiskScore,

        --------------------------------------------------
        -- DELIVERY FAILURE RISK
        --------------------------------------------------

        HasDeliveryFailure * 50
            AS DeliveryFailureRiskScore,

        HasRepeatedDeliveryFailures * 15
            AS RepeatedFailureRiskScore,

        --------------------------------------------------
        -- LAST MILE RISK
        --------------------------------------------------

        HasLastMileDelay * 25
            AS LastMileRiskScore,

        --------------------------------------------------
        -- RETURN PROCESSING RISK
        --------------------------------------------------

        HasReturnProcessingDelay * 35
            AS ReturnProcessingRiskScore,

        --------------------------------------------------
        -- MISSING DATA RISK
        --------------------------------------------------

        HasMissingDeliveryEstimate * 10
            AS MissingEstimateRiskScore

    FROM RiskFlags
),

--------------------------------------------------
-- TOTAL RISK SCORE
--------------------------------------------------

TotalRiskScores AS
(
    SELECT

        *,

        DeadlineRiskScore
        + PreparationRiskScore
        + TrackingRiskScore
        + DeliveryFailureRiskScore
        + RepeatedFailureRiskScore
        + LastMileRiskScore
        + ReturnProcessingRiskScore
        + MissingEstimateRiskScore

            AS RawRiskScore

    FROM RiskScores
),

--------------------------------------------------
-- NORMALIZED RISK SCORES
--------------------------------------------------

NormalizedRiskScores AS
(
    SELECT

        *,

        CASE

            WHEN RawRiskScore > 100
                THEN 100

            ELSE RawRiskScore

        END AS ShipmentRiskScore

    FROM TotalRiskScores
),

--------------------------------------------------
-- RISK CLASSIFICATION
--------------------------------------------------

RiskClassification AS
(
    SELECT

        *,

        CASE

            WHEN HasDeliveryFailure = 1
                 OR ShipmentRiskScore >= 75

                THEN 'CRITICAL'

            WHEN ShipmentRiskScore >= 50
                THEN 'HIGH'

            WHEN ShipmentRiskScore >= 25
                THEN 'MEDIUM'

            WHEN ShipmentRiskScore > 0
                THEN 'LOW'

            ELSE 'NO_DETECTED_RISK'

        END AS ShipmentRiskLevel,

        --------------------------------------------------
        -- PRIMARY RISK REASON
        --------------------------------------------------

        CASE

            WHEN HasDeliveryFailure = 1
                THEN 'DELIVERY_FAILED'

            WHEN HasReturnProcessingDelay = 1
                THEN 'RETURN_PROCESSING_DELAY'

            WHEN IsOverdue = 1
                THEN 'DELIVERY_OVERDUE'

            WHEN HasLastMileDelay = 1
                THEN 'LAST_MILE_DELAY'

            WHEN HasPreparationDelay = 1
                THEN 'PREPARATION_DELAY'

            WHEN HasMissingTrackingHistory = 1
                THEN 'MISSING_TRACKING_HISTORY'

            WHEN HasTrackingInactivity = 1
                THEN 'TRACKING_INACTIVITY'

            WHEN IsDeadlineApproaching = 1
                THEN 'DEADLINE_APPROACHING'

            WHEN HasRepeatedDeliveryFailures = 1
                THEN 'REPEATED_DELIVERY_FAILURES'

            WHEN HasMissingDeliveryEstimate = 1
                THEN 'MISSING_DELIVERY_ESTIMATE'

            ELSE 'NO_DETECTED_ISSUE'

        END AS PrimaryRiskReason

    FROM NormalizedRiskScores
),

--------------------------------------------------
-- OPERATIONAL PRIORITY RANKING
--------------------------------------------------

RiskRankings AS
(
    SELECT

        *,

        ROW_NUMBER() OVER
        (
            ORDER BY

                CASE ShipmentRiskLevel

                    WHEN 'CRITICAL' THEN 1
                    WHEN 'HIGH' THEN 2
                    WHEN 'MEDIUM' THEN 3
                    WHEN 'LOW' THEN 4
                    ELSE 5

                END,

                ShipmentRiskScore DESC,
                OverdueDays DESC,
                ShipmentAgeSeconds DESC,
                ShipmentId

        ) AS OperationalPriorityRank

    FROM RiskClassification
)

--------------------------------------------------
-- FINAL SHIPMENT RISK REPORT
--------------------------------------------------

SELECT

    OperationalPriorityRank,

    --------------------------------------------------
    -- SHIPMENT INFORMATION
    --------------------------------------------------

    ShipmentId,
    ShipmentNumber,
    ShipmentStatus,
    TrackingNumber,

    OrderNumber,
    OrderStatus,
    CustomerId,

    CarrierName,
    MethodName,
    ServiceType,
    ShippingScope,
    WarehouseName,

    CurrencyCode,

    --------------------------------------------------
    -- PRODUCT EXPOSURE
    --------------------------------------------------

    TotalQuantity,
    TotalShippedQuantity,
    TotalDeliveredQuantity,
    TotalReturnedQuantity,
    RemainingShipmentQuantity,
    PendingFulfillmentQuantity,

    CASE

        WHEN ShipmentRiskScore > 0
            THEN PendingFulfillmentQuantity

        ELSE 0

    END AS AtRiskProductQuantity,

    --------------------------------------------------
    -- FINANCIAL EXPOSURE
    --------------------------------------------------

    ShippingCharge,
    ActualShippingCost,

    IsCashOnDelivery,
    CashOnDeliveryAmount,

    --------------------------------------------------
    -- TIME METRICS
    --------------------------------------------------

    CAST
    (
        ShipmentAgeSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS ShipmentAgeHours,

    CAST
    (
        CurrentStatusAgeSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS CurrentStatusAgeHours,

    CAST
    (
        TransitAgeSeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS TransitAgeHours,

    CAST
    (
        TrackingInactivitySeconds / 3600.0
        AS DECIMAL(19, 2)

    ) AS TrackingInactivityHours,

    --------------------------------------------------
    -- DELIVERY DEADLINE
    --------------------------------------------------

    EstimatedDeliveryStartDate,
    EstimatedDeliveryEndDate,

    DaysUntilDeliveryDeadline,
    OverdueDays,

    --------------------------------------------------
    -- TRACKING METRICS
    --------------------------------------------------

    TotalTrackingEvents,
    TotalDeliveryAttempts,
    TotalFailureEvents,

    LatestTrackingEventAt,

    --------------------------------------------------
    -- RISK FLAGS
    --------------------------------------------------

    IsOverdue,
    IsDeadlineApproaching,

    HasPreparationDelay,
    HasTrackingInactivity,
    HasMissingTrackingHistory,
    HasMissingDeliveryEstimate,

    HasDeliveryFailure,
    HasRepeatedDeliveryFailures,
    HasLastMileDelay,
    HasReturnProcessingDelay,

    --------------------------------------------------
    -- RISK SCORE COMPONENTS
    --------------------------------------------------

    DeadlineRiskScore,
    PreparationRiskScore,
    TrackingRiskScore,
    DeliveryFailureRiskScore,
    RepeatedFailureRiskScore,
    LastMileRiskScore,
    ReturnProcessingRiskScore,
    MissingEstimateRiskScore,

    --------------------------------------------------
    -- FINAL RISK ASSESSMENT
    --------------------------------------------------

    ShipmentRiskScore,
    ShipmentRiskLevel,
    PrimaryRiskReason,

    DeliveryFailureReason,
    ReturnReason,

    --------------------------------------------------
    -- RECOMMENDED OPERATIONAL ACTION
    --------------------------------------------------

    CASE

        WHEN HasDeliveryFailure = 1
            THEN 'CONTACT_CARRIER_AND_CUSTOMER'

        WHEN HasReturnProcessingDelay = 1
            THEN 'INVESTIGATE_RETURN_PROGRESS'

        WHEN IsOverdue = 1
            THEN 'INVESTIGATE_DELIVERY_DELAY'

        WHEN HasLastMileDelay = 1
            THEN 'CONTACT_LAST_MILE_CARRIER'

        WHEN HasPreparationDelay = 1
            THEN 'EXPEDITE_WAREHOUSE_PROCESSING'

        WHEN HasMissingTrackingHistory = 1
            THEN 'REVIEW_TRACKING_HISTORY'

        WHEN HasTrackingInactivity = 1
            THEN 'REQUEST_CARRIER_TRACKING_UPDATE'

        WHEN IsDeadlineApproaching = 1
            THEN 'MONITOR_DELIVERY_DEADLINE'

        WHEN HasRepeatedDeliveryFailures = 1
            THEN 'REVIEW_DELIVERY_ATTEMPTS'

        WHEN HasMissingDeliveryEstimate = 1
            THEN 'UPDATE_DELIVERY_ESTIMATE'

        ELSE 'CONTINUE_NORMAL_MONITORING'

    END AS RecommendedAction,

    --------------------------------------------------
    -- REPORT INFORMATION
    --------------------------------------------------

    CreatedAt,
    CurrentStatusStartedAt,
    UpdatedAt,

    @CurrentDateTime AS ReportGeneratedAt

FROM RiskRankings

ORDER BY OperationalPriorityRank;
GO