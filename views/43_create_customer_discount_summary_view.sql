USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Customer Discount Summary
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_CustomerDiscountSummary
AS

WITH CustomerDiscountSummary AS
(
    SELECT

        OD.CustomerId,
        OD.CurrencyCode,

        --------------------------------------------------
        -- 01. DISCOUNT USAGE COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalDiscountApplicationCount,

        COUNT(DISTINCT OD.DiscountId)
            AS DistinctDiscountCount,

        COUNT(DISTINCT OD.OrderId)
            AS HistoricalDiscountedOrderCount,

        COUNT
        (
            DISTINCT CASE

                WHEN OD.IsActiveDiscount = 1

                THEN OD.OrderId

            END
        ) AS ActiveDiscountedOrderCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.ApplicationType = 'AUTOMATIC'

                THEN 1

            END
        ) AS AutomaticDiscountCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.ApplicationType = 'COUPON'

                THEN 1

            END
        ) AS CouponDiscountCount,

        --------------------------------------------------
        -- 02. DISCOUNT STATUS COUNTS
        --------------------------------------------------

        COUNT_BIG
        (
            CASE

                WHEN OD.DiscountStatus = 'APPLIED'

                THEN 1

            END
        ) AS AppliedDiscountCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN 1

            END
        ) AS ConfirmedDiscountCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.DiscountStatus = 'RELEASED'

                THEN 1

            END
        ) AS ReleasedDiscountCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.ReleaseSource = 'MANUAL_REMOVAL'

                THEN 1

            END
        ) AS ManualRemovalCount,

        COUNT_BIG
        (
            CASE

                WHEN OD.ReleaseSource = 'ORDER_CANCELLATION'

                THEN 1

            END
        ) AS CancellationReleaseCount,

        --------------------------------------------------
        -- 03. HISTORICAL DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM(OD.TotalDiscountAmount)
            AS TotalHistoricalDiscountAmount,

        SUM(OD.ActiveDiscountAmount)
            AS TotalActiveDiscountAmount,

        SUM(OD.ConfirmedDiscountAmount)
            AS TotalConfirmedDiscountAmount,

        SUM(OD.ManuallyRemovedDiscountAmount)
            AS TotalManuallyRemovedDiscountAmount,

        SUM(OD.CancellationReleasedDiscountAmount)
            AS TotalCancellationReleasedDiscountAmount,

        SUM(OD.OrderFinancialDiscountAmount)
            AS TotalFinancialDiscountAmount,

        --------------------------------------------------
        -- 04. ACTIVE SAVINGS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.IsActiveDiscount = 1

                THEN OD.ProductDiscountAmount

                ELSE 0

            END
        ) AS ActiveProductSavings,

        SUM
        (
            CASE

                WHEN OD.IsActiveDiscount = 1

                THEN OD.ShippingDiscountAmount

                ELSE 0

            END
        ) AS ActiveShippingSavings,

        --------------------------------------------------
        -- 05. COMPLETED ORDER SAVINGS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                 AND OD.OrderStatus = 'COMPLETED'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS CompletedOrderSavings,

        --------------------------------------------------
        -- 06. AUTOMATIC AND COUPON SAVINGS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.ApplicationType = 'AUTOMATIC'

                 AND OD.IsActiveDiscount = 1

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS ActiveAutomaticDiscountAmount,

        SUM
        (
            CASE

                WHEN OD.ApplicationType = 'COUPON'

                 AND OD.IsActiveDiscount = 1

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS ActiveCouponDiscountAmount,

        --------------------------------------------------
        -- 07. DISCOUNT PERFORMANCE
        --------------------------------------------------

        AVG
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN OD.TotalDiscountAmount

            END
        ) AS AverageConfirmedDiscountAmount,

        MAX
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN OD.TotalDiscountAmount

            END
        ) AS MaximumConfirmedDiscountAmount,

        --------------------------------------------------
        -- 08. DISCOUNT HISTORY
        --------------------------------------------------

        MIN(OD.AppliedAt)
            AS FirstDiscountApplicationAt,

        MAX(OD.AppliedAt)
            AS LastDiscountApplicationAt,

        MAX(OD.ConfirmedAt)
            AS LastDiscountConfirmationAt,

        MAX(OD.ReleasedAt)
            AS LastDiscountReleaseAt

    FROM dbo.vw_OrderDiscountDetails AS OD

    GROUP BY

        OD.CustomerId,
        OD.CurrencyCode
),

CustomerCouponSummary AS
(
    SELECT

        CU.CustomerId,
        CU.CurrencyCode,

        --------------------------------------------------
        -- 09. COUPON USAGE COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalCouponUsageCount,

        COUNT(DISTINCT CU.CouponId)
            AS DistinctCouponCount,

        COUNT_BIG
        (
            CASE

                WHEN CU.UsageStatus = 'RESERVED'

                THEN 1

            END
        ) AS ReservedCouponCount,

        COUNT_BIG
        (
            CASE

                WHEN CU.UsageStatus = 'USED'

                THEN 1

            END
        ) AS UsedCouponCount,

        COUNT_BIG
        (
            CASE

                WHEN CU.UsageStatus = 'RELEASED'

                THEN 1

            END
        ) AS ReleasedCouponCount,

        COUNT_BIG
        (
            CASE

                WHEN CU.WasEverUsed = 1

                THEN 1

            END
        ) AS EverUsedCouponCount,

        --------------------------------------------------
        -- 10. COUPON USAGE HISTORY
        --------------------------------------------------

        MIN(CU.ReservedAt)
            AS FirstCouponReservationAt,

        MAX(CU.ReservedAt)
            AS LastCouponReservationAt,

        MAX(CU.UsedAt)
            AS LastCouponUsageAt

    FROM dbo.vw_CouponUsageDetails AS CU

    GROUP BY

        CU.CustomerId,
        CU.CurrencyCode
),

CustomerCouponAssignments AS
(
    SELECT

        CC.CustomerId,
        D.CurrencyCode,

        COUNT_BIG(*) AS AssignedCouponCount,

        COUNT_BIG
        (
            CASE

                WHEN CC.IsActive = 1

                THEN 1

            END
        ) AS ActiveAssignedCouponCount

    FROM dbo.CouponCustomers AS CC

    INNER JOIN dbo.Coupons AS C

        ON CC.CouponId = C.CouponId

    INNER JOIN dbo.Discounts AS D

        ON C.DiscountId = D.DiscountId

    GROUP BY

        CC.CustomerId,
        D.CurrencyCode
),

CustomerCurrencies AS
    (
        SELECT
            CustomerId,
            CurrencyCode COLLATE Latin1_General_100_BIN2
                AS CurrencyCode
        FROM dbo.Orders

        UNION

        SELECT
            CustomerId,
            CurrencyCode COLLATE Latin1_General_100_BIN2
        FROM CustomerDiscountSummary

        UNION

        SELECT
            CustomerId,
            CurrencyCode COLLATE Latin1_General_100_BIN2
        FROM CustomerCouponSummary

        UNION

        SELECT
            CustomerId,
            CurrencyCode COLLATE Latin1_General_100_BIN2
        FROM CustomerCouponAssignments
    )

SELECT

    --------------------------------------------------
    -- 11. CUSTOMER INFORMATION
    --------------------------------------------------

    C.CustomerId,
    C.UserId,
    C.LoyaltyPoints,

    CC.CurrencyCode,

    --------------------------------------------------
    -- 12. DISCOUNT USAGE SUMMARY
    --------------------------------------------------

    ISNULL(CDS.TotalDiscountApplicationCount, 0)
        AS TotalDiscountApplicationCount,

    ISNULL(CDS.DistinctDiscountCount, 0)
        AS DistinctDiscountCount,

    ISNULL(CDS.HistoricalDiscountedOrderCount, 0)
        AS HistoricalDiscountedOrderCount,

    ISNULL(CDS.ActiveDiscountedOrderCount, 0)
        AS ActiveDiscountedOrderCount,

    ISNULL(CDS.AutomaticDiscountCount, 0)
        AS AutomaticDiscountCount,

    ISNULL(CDS.CouponDiscountCount, 0)
        AS CouponDiscountCount,

    --------------------------------------------------
    -- 13. DISCOUNT STATUS SUMMARY
    --------------------------------------------------

    ISNULL(CDS.AppliedDiscountCount, 0)
        AS AppliedDiscountCount,

    ISNULL(CDS.ConfirmedDiscountCount, 0)
        AS ConfirmedDiscountCount,

    ISNULL(CDS.ReleasedDiscountCount, 0)
        AS ReleasedDiscountCount,

    ISNULL(CDS.ManualRemovalCount, 0)
        AS ManualRemovalCount,

    ISNULL(CDS.CancellationReleaseCount, 0)
        AS CancellationReleaseCount,

    --------------------------------------------------
    -- 14. COUPON USAGE SUMMARY
    --------------------------------------------------

    ISNULL(CCS.TotalCouponUsageCount, 0)
        AS TotalCouponUsageCount,

    ISNULL(CCS.DistinctCouponCount, 0)
        AS DistinctCouponCount,

    ISNULL(CCS.ReservedCouponCount, 0)
        AS ReservedCouponCount,

    ISNULL(CCS.UsedCouponCount, 0)
        AS UsedCouponCount,

    ISNULL(CCS.ReleasedCouponCount, 0)
        AS ReleasedCouponCount,

    ISNULL(CCS.EverUsedCouponCount, 0)
        AS EverUsedCouponCount,

    ISNULL(CCS.ReservedCouponCount, 0)
        + ISNULL(CCS.UsedCouponCount, 0)
        AS ActiveCouponUsageCount,

    --------------------------------------------------
    -- 15. COUPON ASSIGNMENTS
    --------------------------------------------------

    ISNULL(CCA.AssignedCouponCount, 0)
        AS AssignedCouponCount,

    ISNULL(CCA.ActiveAssignedCouponCount, 0)
        AS ActiveAssignedCouponCount,

    --------------------------------------------------
    -- 16. CUSTOMER DISCOUNT FINANCIALS
    --------------------------------------------------

    ISNULL(CDS.TotalHistoricalDiscountAmount, 0)
        AS TotalHistoricalDiscountAmount,

    ISNULL(CDS.TotalActiveDiscountAmount, 0)
        AS TotalActiveDiscountAmount,

    ISNULL(CDS.TotalConfirmedDiscountAmount, 0)
        AS TotalConfirmedDiscountAmount,

    ISNULL(CDS.TotalManuallyRemovedDiscountAmount, 0)
        AS TotalManuallyRemovedDiscountAmount,

    ISNULL(CDS.TotalCancellationReleasedDiscountAmount, 0)
        AS TotalCancellationReleasedDiscountAmount,

    ISNULL(CDS.TotalFinancialDiscountAmount, 0)
        AS TotalFinancialDiscountAmount,

    --------------------------------------------------
    -- 17. CUSTOMER SAVINGS
    --------------------------------------------------

    ISNULL(CDS.ActiveProductSavings, 0)
        AS ActiveProductSavings,

    ISNULL(CDS.ActiveShippingSavings, 0)
        AS ActiveShippingSavings,

    ISNULL(CDS.CompletedOrderSavings, 0)
        AS CompletedOrderSavings,

    ISNULL(CDS.ActiveAutomaticDiscountAmount, 0)
        AS ActiveAutomaticDiscountAmount,

    ISNULL(CDS.ActiveCouponDiscountAmount, 0)
        AS ActiveCouponDiscountAmount,

    --------------------------------------------------
    -- 18. CUSTOMER DISCOUNT METRICS
    --------------------------------------------------

    CAST
    (
        CDS.AverageConfirmedDiscountAmount
        AS DECIMAL(19,2)
    ) AS AverageConfirmedDiscountAmount,

    CDS.MaximumConfirmedDiscountAmount,

    CAST
    (
        CAST
        (
            ISNULL(CDS.ConfirmedDiscountCount, 0)
            AS DECIMAL(28,6)
        )

        / NULLIF(CDS.TotalDiscountApplicationCount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS DiscountConfirmationRate,

    CAST
    (
        CAST
        (
            ISNULL(CCS.UsedCouponCount, 0)
            AS DECIMAL(28,6)
        )

        / NULLIF(CCS.TotalCouponUsageCount, 0)

        * 100

        AS DECIMAL(7,2)

    ) AS CouponUsageConfirmationRate,

    --------------------------------------------------
    -- 19. CUSTOMER DISCOUNT HISTORY
    --------------------------------------------------

    CDS.FirstDiscountApplicationAt,
    CDS.LastDiscountApplicationAt,
    CDS.LastDiscountConfirmationAt,
    CDS.LastDiscountReleaseAt,

    CCS.FirstCouponReservationAt,
    CCS.LastCouponReservationAt,
    CCS.LastCouponUsageAt,

    --------------------------------------------------
    -- 20. AUDIT INFORMATION
    --------------------------------------------------

    C.CreatedAt AS CustomerCreatedAt,
    C.UpdatedAt AS CustomerUpdatedAt

FROM dbo.Customers AS C

LEFT JOIN CustomerCurrencies AS CC

    ON C.CustomerId = CC.CustomerId

LEFT JOIN CustomerDiscountSummary AS CDS

    ON C.CustomerId = CDS.CustomerId

   AND CC.CurrencyCode =
       CDS.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN CustomerCouponSummary AS CCS

    ON C.CustomerId = CCS.CustomerId

   AND CC.CurrencyCode =
       CCS.CurrencyCode COLLATE Latin1_General_100_BIN2

LEFT JOIN CustomerCouponAssignments AS CCA

    ON C.CustomerId = CCA.CustomerId

   AND CC.CurrencyCode =
       CCA.CurrencyCode COLLATE Latin1_General_100_BIN2;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    CustomerId,
    CurrencyCode,
    LoyaltyPoints,

    TotalDiscountApplicationCount,

    AutomaticDiscountCount,
    CouponDiscountCount,

    AppliedDiscountCount,
    ConfirmedDiscountCount,
    ReleasedDiscountCount,

    HistoricalDiscountedOrderCount,
    ActiveDiscountedOrderCount,

    TotalCouponUsageCount,

    ReservedCouponCount,
    UsedCouponCount,
    ReleasedCouponCount,

    AssignedCouponCount,
    ActiveAssignedCouponCount,

    TotalHistoricalDiscountAmount,
    TotalActiveDiscountAmount,
    TotalConfirmedDiscountAmount,

    ActiveProductSavings,
    ActiveShippingSavings,

    ActiveAutomaticDiscountAmount,
    ActiveCouponDiscountAmount,

    CompletedOrderSavings,

    DiscountConfirmationRate,
    CouponUsageConfirmationRate

FROM dbo.vw_CustomerDiscountSummary

ORDER BY

    CustomerId,
    CurrencyCode;
GO