USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- QUERY: Discount Capacity Monitoring
--------------------------------------------------

SET NOCOUNT ON;

DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

DECLARE @CapacityWarningPercentage DECIMAL(5,2) = 80.00;

DECLARE @ReservationWarningHours INT = 24;

DECLARE @ExpirationWarningDays INT = 7;

--------------------------------------------------
-- 01. CAMPAIGN USAGE SUMMARY
--------------------------------------------------

;WITH CampaignUsage AS
(
    SELECT

        DiscountId,

        COUNT_BIG(*) AS HistoricalUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'APPLIED'
                THEN 1
            END
        ) AS ReservedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN DiscountStatus IN
                (
                    'APPLIED',
                    'CONFIRMED'
                )
                THEN 1
            END
        ) AS ActiveUsageCount,

        COUNT_BIG
        (
            CASE

                WHEN DiscountStatus = 'APPLIED'

                 AND AppliedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN 1

            END
        ) AS LongPendingReservationCount

    FROM dbo.OrderDiscounts

    GROUP BY DiscountId
),

--------------------------------------------------
-- 02. COUPON USAGE SUMMARY
--------------------------------------------------

CouponUsage AS
(
    SELECT

        CouponId,

        COUNT_BIG(*) AS HistoricalUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'RESERVED'
                THEN 1
            END
        ) AS ReservedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'USED'
                THEN 1
            END
        ) AS ConfirmedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedUsageCount,

        COUNT_BIG
        (
            CASE
                WHEN UsageStatus IN
                (
                    'RESERVED',
                    'USED'
                )
                THEN 1
            END
        ) AS ActiveUsageCount,

        COUNT_BIG
        (
            CASE

                WHEN UsageStatus = 'RESERVED'

                 AND ReservedAt <= DATEADD
                 (
                     HOUR,
                     -@ReservationWarningHours,
                     @Now
                 )

                THEN 1

            END
        ) AS LongPendingReservationCount

    FROM dbo.CouponUsages

    GROUP BY CouponId
),

--------------------------------------------------
-- 03. CAMPAIGN CUSTOMER USAGE
--------------------------------------------------

CampaignCustomerUsage AS
(
    SELECT

        OD.DiscountId,
        O.CustomerId,

        COUNT_BIG(*) AS CustomerActiveUsageCount

    FROM dbo.OrderDiscounts AS OD

    INNER JOIN dbo.Orders AS O

        ON OD.OrderId = O.OrderId

    WHERE OD.DiscountStatus IN
    (
        'APPLIED',
        'CONFIRMED'
    )

    GROUP BY

        OD.DiscountId,
        O.CustomerId
),

--------------------------------------------------
-- 04. COUPON CUSTOMER USAGE
--------------------------------------------------

CouponCustomerUsage AS
(
    SELECT

        CouponId,
        CustomerId,

        COUNT_BIG(*) AS CustomerActiveUsageCount

    FROM dbo.CouponUsages

    WHERE UsageStatus IN
    (
        'RESERVED',
        'USED'
    )

    GROUP BY

        CouponId,
        CustomerId
),

--------------------------------------------------
-- 05. CAMPAIGN CUSTOMER LIMIT SUMMARY
--------------------------------------------------

CampaignCustomerLimits AS
(
    SELECT

        U.DiscountId,

        COUNT_BIG(*) AS ActiveCustomerCount,

        MAX(U.CustomerActiveUsageCount)
            AS HighestCustomerUsageCount,

        COUNT_BIG
        (
            CASE

                WHEN D.MaximumUsagePerCustomer IS NOT NULL

                 AND U.CustomerActiveUsageCount
                     >= D.MaximumUsagePerCustomer

                THEN 1

            END
        ) AS CustomersAtUsageLimit,

        COUNT_BIG
        (
            CASE

                WHEN D.MaximumUsagePerCustomer IS NOT NULL

                 AND U.CustomerActiveUsageCount
                     > D.MaximumUsagePerCustomer

                THEN 1

            END
        ) AS CustomersOverUsageLimit

    FROM CampaignCustomerUsage AS U

    INNER JOIN dbo.Discounts AS D

        ON U.DiscountId = D.DiscountId

    GROUP BY U.DiscountId
),

--------------------------------------------------
-- 06. COUPON CUSTOMER LIMIT SUMMARY
--------------------------------------------------

CouponCustomerLimits AS
(
    SELECT

        U.CouponId,

        COUNT_BIG(*) AS ActiveCustomerCount,

        MAX(U.CustomerActiveUsageCount)
            AS HighestCustomerUsageCount,

        COUNT_BIG
        (
            CASE

                WHEN C.MaximumUsagePerCustomer IS NOT NULL

                 AND U.CustomerActiveUsageCount
                     >= C.MaximumUsagePerCustomer

                THEN 1

            END
        ) AS CustomersAtUsageLimit,

        COUNT_BIG
        (
            CASE

                WHEN C.MaximumUsagePerCustomer IS NOT NULL

                 AND U.CustomerActiveUsageCount
                     > C.MaximumUsagePerCustomer

                THEN 1

            END
        ) AS CustomersOverUsageLimit

    FROM CouponCustomerUsage AS U

    INNER JOIN dbo.Coupons AS C

        ON U.CouponId = C.CouponId

    GROUP BY U.CouponId
),

--------------------------------------------------
-- 07. CAMPAIGN CAPACITY BASE
--------------------------------------------------

CampaignCapacity AS
(
    SELECT

        D.DiscountId,

        D.DiscountCode,
        D.DiscountName,

        D.ApplicationType,

        D.CurrencyCode,

        D.IsActive,

        D.StartDate,
        D.EndDate,

        D.MaximumUsageCount,
        D.MaximumUsagePerCustomer,

        ISNULL(U.HistoricalUsageCount, 0)
            AS HistoricalUsageCount,

        ISNULL(U.ReservedUsageCount, 0)
            AS ReservedUsageCount,

        ISNULL(U.ConfirmedUsageCount, 0)
            AS ConfirmedUsageCount,

        ISNULL(U.ReleasedUsageCount, 0)
            AS ReleasedUsageCount,

        ISNULL(U.ActiveUsageCount, 0)
            AS ActiveUsageCount,

        ISNULL(U.LongPendingReservationCount, 0)
            AS LongPendingReservationCount,

        ISNULL(CL.ActiveCustomerCount, 0)
            AS ActiveCustomerCount,

        ISNULL(CL.HighestCustomerUsageCount, 0)
            AS HighestCustomerUsageCount,

        ISNULL(CL.CustomersAtUsageLimit, 0)
            AS CustomersAtUsageLimit,

        ISNULL(CL.CustomersOverUsageLimit, 0)
            AS CustomersOverUsageLimit,

        --------------------------------------------------
        -- REMAINING CAMPAIGN CAPACITY
        --------------------------------------------------

        CASE

            WHEN D.MaximumUsageCount IS NULL

                THEN NULL

            WHEN ISNULL(U.ActiveUsageCount, 0)
                 >= D.MaximumUsageCount

                THEN 0

            ELSE

                CAST(D.MaximumUsageCount AS BIGINT)
                    - ISNULL(U.ActiveUsageCount, 0)

        END AS RemainingUsageCount,

        --------------------------------------------------
        -- CAMPAIGN STATUS
        --------------------------------------------------

        CASE

            WHEN D.IsActive = 0

                THEN 'INACTIVE'

            WHEN D.StartDate > @Now

                THEN 'SCHEDULED'

            WHEN D.EndDate IS NOT NULL

             AND D.EndDate <= @Now

                THEN 'EXPIRED'

            ELSE 'ACTIVE'

        END AS CampaignStatus

    FROM dbo.Discounts AS D

    LEFT JOIN CampaignUsage AS U

        ON D.DiscountId = U.DiscountId

    LEFT JOIN CampaignCustomerLimits AS CL

        ON D.DiscountId = CL.DiscountId
),

--------------------------------------------------
-- 08. COUPON CAPACITY BASE
--------------------------------------------------

CouponCapacity AS
(
    SELECT

        C.CouponId,

        C.CouponCode,
        C.CouponName,

        C.DiscountId,

        D.DiscountCode,
        D.CurrencyCode,

        C.IsActive,

        C.StartDate,
        C.EndDate,

        C.IsCustomerRestricted,
        C.IsFirstOrderOnly,

        C.MaximumUsageCount,
        C.MaximumUsagePerCustomer,

        ISNULL(U.HistoricalUsageCount, 0)
            AS HistoricalUsageCount,

        ISNULL(U.ReservedUsageCount, 0)
            AS ReservedUsageCount,

        ISNULL(U.ConfirmedUsageCount, 0)
            AS ConfirmedUsageCount,

        ISNULL(U.ReleasedUsageCount, 0)
            AS ReleasedUsageCount,

        ISNULL(U.ActiveUsageCount, 0)
            AS ActiveUsageCount,

        ISNULL(U.LongPendingReservationCount, 0)
            AS LongPendingReservationCount,

        ISNULL(CL.ActiveCustomerCount, 0)
            AS ActiveCustomerCount,

        ISNULL(CL.HighestCustomerUsageCount, 0)
            AS HighestCustomerUsageCount,

        ISNULL(CL.CustomersAtUsageLimit, 0)
            AS CustomersAtUsageLimit,

        ISNULL(CL.CustomersOverUsageLimit, 0)
            AS CustomersOverUsageLimit,

        D.CampaignStatus,

        D.RemainingUsageCount
            AS CampaignRemainingUsageCount,

        --------------------------------------------------
        -- REMAINING COUPON CAPACITY
        --------------------------------------------------

        CASE

            WHEN C.MaximumUsageCount IS NULL

                THEN NULL

            WHEN ISNULL(U.ActiveUsageCount, 0)
                 >= C.MaximumUsageCount

                THEN 0

            ELSE

                CAST(C.MaximumUsageCount AS BIGINT)
                    - ISNULL(U.ActiveUsageCount, 0)

        END AS RemainingUsageCount,

        --------------------------------------------------
        -- COUPON STATUS
        --------------------------------------------------

        CASE

            WHEN C.IsActive = 0

                THEN 'INACTIVE'

            WHEN C.StartDate > @Now

                THEN 'SCHEDULED'

            WHEN C.EndDate IS NOT NULL

             AND C.EndDate <= @Now

                THEN 'EXPIRED'

            ELSE 'ACTIVE'

        END AS CouponStatus,

        --------------------------------------------------
        -- EFFECTIVE EXPIRATION DATE
        --------------------------------------------------

        CASE

            WHEN C.EndDate IS NULL

                THEN D.EndDate

            WHEN D.EndDate IS NULL

                THEN C.EndDate

            WHEN C.EndDate <= D.EndDate

                THEN C.EndDate

            ELSE D.EndDate

        END AS EffectiveEndDate

    FROM dbo.Coupons AS C

    INNER JOIN CampaignCapacity AS D

        ON C.DiscountId = D.DiscountId

    LEFT JOIN CouponUsage AS U

        ON C.CouponId = U.CouponId

    LEFT JOIN CouponCustomerLimits AS CL

        ON C.CouponId = CL.CouponId
),

--------------------------------------------------
-- 09. UNIFIED CAPACITY REPORT
--------------------------------------------------

CapacityReport AS
(
    SELECT

        'CAMPAIGN' AS EntityType,

        DiscountId AS EntityId,

        DiscountCode AS EntityCode,

        DiscountName AS EntityName,

        DiscountId,

        DiscountCode,

        CurrencyCode,

        CampaignStatus AS EntityStatus,

        CampaignStatus,

        MaximumUsageCount,
        MaximumUsagePerCustomer,

        HistoricalUsageCount,
        ReservedUsageCount,
        ConfirmedUsageCount,
        ReleasedUsageCount,
        ActiveUsageCount,

        RemainingUsageCount,

        RemainingUsageCount
            AS CampaignRemainingUsageCount,

        RemainingUsageCount
            AS EffectiveRemainingUsageCount,

        ActiveCustomerCount,

        HighestCustomerUsageCount,

        CustomersAtUsageLimit,

        CustomersOverUsageLimit,

        LongPendingReservationCount,

        CAST(NULL AS BIT)
            AS IsCustomerRestricted,

        CAST(NULL AS BIT)
            AS IsFirstOrderOnly,

        StartDate,

        EndDate AS EffectiveEndDate

    FROM CampaignCapacity

    UNION ALL

    SELECT

        'COUPON',

        CouponId,

        CouponCode,

        CouponName,

        DiscountId,

        DiscountCode,

        CurrencyCode,

        CouponStatus,

        CampaignStatus,

        MaximumUsageCount,
        MaximumUsagePerCustomer,

        HistoricalUsageCount,
        ReservedUsageCount,
        ConfirmedUsageCount,
        ReleasedUsageCount,
        ActiveUsageCount,

        RemainingUsageCount,

        CampaignRemainingUsageCount,

        CASE

            WHEN RemainingUsageCount IS NULL

                THEN CampaignRemainingUsageCount

            WHEN CampaignRemainingUsageCount IS NULL

                THEN RemainingUsageCount

            WHEN RemainingUsageCount
                 <= CampaignRemainingUsageCount

                THEN RemainingUsageCount

            ELSE CampaignRemainingUsageCount

        END,

        ActiveCustomerCount,

        HighestCustomerUsageCount,

        CustomersAtUsageLimit,

        CustomersOverUsageLimit,

        LongPendingReservationCount,

        IsCustomerRestricted,

        IsFirstOrderOnly,

        StartDate,

        EffectiveEndDate

    FROM CouponCapacity
),

--------------------------------------------------
-- 10. CAPACITY METRICS
--------------------------------------------------

CapacityMetrics AS
(
    SELECT

        CR.*,

        --------------------------------------------------
        -- CAPACITY UTILIZATION
        --------------------------------------------------

        CAST
        (
            CAST
            (
                ActiveUsageCount
                AS DECIMAL(28,6)
            )

            / NULLIF(MaximumUsageCount, 0)

            * 100

            AS DECIMAL(28,2)

        ) AS CapacityUtilizationPercentage,

        --------------------------------------------------
        -- RESERVATION SHARE
        --------------------------------------------------

        CAST
        (
            CAST
            (
                ReservedUsageCount
                AS DECIMAL(28,6)
            )

            / NULLIF(ActiveUsageCount, 0)

            * 100

            AS DECIMAL(7,2)

        ) AS ReservationSharePercentage,

        --------------------------------------------------
        -- GLOBAL LIMIT VIOLATION
        --------------------------------------------------

        CAST
        (
            CASE

                WHEN MaximumUsageCount IS NOT NULL

                 AND ActiveUsageCount > MaximumUsageCount

                    THEN 1

                ELSE 0

            END

            AS BIT

        ) AS IsGlobalUsageLimitExceeded,

        --------------------------------------------------
        -- CUSTOMER LIMIT VIOLATION
        --------------------------------------------------

        CAST
        (
            CASE

                WHEN CustomersOverUsageLimit > 0

                    THEN 1

                ELSE 0

            END

            AS BIT

        ) AS IsCustomerUsageLimitExceeded,

        --------------------------------------------------
        -- EXPIRATION MONITORING
        --------------------------------------------------

        DATEDIFF
        (
            DAY,
            @Now,
            EffectiveEndDate

        ) AS DaysUntilExpiration,

        CAST
        (
            CASE

                WHEN EffectiveEndDate > @Now

                 AND EffectiveEndDate <= DATEADD
                 (
                     DAY,
                     @ExpirationWarningDays,
                     @Now
                 )

                    THEN 1

                ELSE 0

            END

            AS BIT

        ) AS IsExpiringSoon

    FROM CapacityReport AS CR
),

--------------------------------------------------
-- 11. MONITORING PRIORITY
--------------------------------------------------

CapacityMonitoring AS
(
    SELECT

        CM.*,

        CASE

            WHEN IsGlobalUsageLimitExceeded = 1

              OR IsCustomerUsageLimitExceeded = 1

                THEN 1

            WHEN EntityStatus <> 'ACTIVE'

              OR CampaignStatus <> 'ACTIVE'

                THEN 2

            WHEN EffectiveRemainingUsageCount = 0

                THEN 3

            WHEN LongPendingReservationCount > 0

                THEN 4

            WHEN CapacityUtilizationPercentage
                 >= @CapacityWarningPercentage

                THEN 5

            WHEN IsExpiringSoon = 1

                THEN 6

            WHEN CustomersAtUsageLimit > 0

                THEN 7

            WHEN EffectiveRemainingUsageCount IS NULL

                THEN 9

            ELSE 8

        END AS MonitoringPriority

    FROM CapacityMetrics AS CM
)

--------------------------------------------------
-- 12. FINAL CAPACITY MONITORING REPORT
--------------------------------------------------

SELECT

    EntityType,

    EntityId,
    EntityCode,
    EntityName,

    DiscountId,
    DiscountCode,

    CurrencyCode,

    --------------------------------------------------
    -- AVAILABILITY
    --------------------------------------------------

    EntityStatus,
    CampaignStatus,

    IsCustomerRestricted,
    IsFirstOrderOnly,

    --------------------------------------------------
    -- USAGE ANALYTICS
    --------------------------------------------------

    HistoricalUsageCount,

    ReservedUsageCount,
    ConfirmedUsageCount,
    ReleasedUsageCount,

    ActiveUsageCount,

    ReservationSharePercentage,

    --------------------------------------------------
    -- CAPACITY ANALYTICS
    --------------------------------------------------

    MaximumUsageCount,

    RemainingUsageCount,

    CampaignRemainingUsageCount,

    EffectiveRemainingUsageCount,

    CapacityUtilizationPercentage,

    --------------------------------------------------
    -- CUSTOMER LIMIT ANALYTICS
    --------------------------------------------------

    MaximumUsagePerCustomer,

    ActiveCustomerCount,

    HighestCustomerUsageCount,

    CustomersAtUsageLimit,

    CustomersOverUsageLimit,

    --------------------------------------------------
    -- MONITORING INDICATORS
    --------------------------------------------------

    LongPendingReservationCount,

    IsGlobalUsageLimitExceeded,

    IsCustomerUsageLimitExceeded,

    --------------------------------------------------
    -- EXPIRATION ANALYTICS
    --------------------------------------------------

    StartDate,

    EffectiveEndDate,

    DaysUntilExpiration,

    IsExpiringSoon,

    --------------------------------------------------
    -- MONITORING CLASSIFICATION
    --------------------------------------------------

    MonitoringPriority,

    CASE MonitoringPriority

        WHEN 1 THEN 'LIMIT_VIOLATION'

        WHEN 2 THEN 'UNAVAILABLE'

        WHEN 3 THEN 'CAPACITY_EXHAUSTED'

        WHEN 4 THEN 'REVIEW_PENDING_RESERVATIONS'

        WHEN 5 THEN 'HIGH_CAPACITY_UTILIZATION'

        WHEN 6 THEN 'EXPIRING_SOON'

        WHEN 7 THEN 'CUSTOMER_LIMIT_REACHED'

        WHEN 8 THEN 'NORMAL'

        WHEN 9 THEN 'UNLIMITED_GLOBAL_CAPACITY'

    END AS MonitoringStatus,

    @Now AS ReportGeneratedAt

FROM CapacityMonitoring

ORDER BY

    MonitoringPriority,

    CurrencyCode,

    EntityType,

    EntityId;
GO