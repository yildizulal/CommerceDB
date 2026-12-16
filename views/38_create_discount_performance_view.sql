USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- VIEW: Discount Performance
--------------------------------------------------

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dbo.vw_DiscountPerformance
AS

WITH DiscountPerformance AS
(
    SELECT

        OD.DiscountId,
        OD.CurrencyCode,

        --------------------------------------------------
        -- 01. USAGE COUNTS
        --------------------------------------------------

        COUNT_BIG(*) AS TotalApplicationCount,

        COUNT(DISTINCT OD.OrderId)
            AS TotalOrderCount,

        COUNT(DISTINCT O.CustomerId)
            AS TotalCustomerCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.DiscountStatus = 'APPLIED'
                THEN 1
            END
        ) AS AppliedCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.DiscountStatus = 'CONFIRMED'
                THEN 1
            END
        ) AS ConfirmedCount,

        COUNT_BIG
        (
            CASE
                WHEN OD.DiscountStatus = 'RELEASED'
                THEN 1
            END
        ) AS ReleasedCount,

        --------------------------------------------------
        -- 02. HISTORICAL DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM(OD.EligibleAmount)
            AS TotalEligibleAmount,

        SUM(OD.ProductDiscountAmount)
            AS TotalProductDiscountAmount,

        SUM(OD.ShippingDiscountAmount)
            AS TotalShippingDiscountAmount,

        SUM(OD.TotalDiscountAmount)
            AS TotalHistoricalDiscountAmount,

        --------------------------------------------------
        -- 03. APPLIED DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'APPLIED'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS AppliedDiscountAmount,

        --------------------------------------------------
        -- 04. CONFIRMED DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN OD.ProductDiscountAmount

                ELSE 0

            END
        ) AS ConfirmedProductDiscountAmount,

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN OD.ShippingDiscountAmount

                ELSE 0

            END
        ) AS ConfirmedShippingDiscountAmount,

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS ConfirmedDiscountAmount,

        --------------------------------------------------
        -- 05. MANUALLY REMOVED DISCOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'RELEASED'

                 AND OD.ReleaseSource = 'MANUAL_REMOVAL'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS ManuallyRemovedDiscountAmount,

        --------------------------------------------------
        -- 06. CANCELLED ORDER DISCOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'RELEASED'

                 AND OD.ReleaseSource = 'ORDER_CANCELLATION'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS CancellationReleasedDiscountAmount,

        --------------------------------------------------
        -- 07. ACTIVE DISCOUNT AMOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus IN
                (
                    'APPLIED',
                    'CONFIRMED'
                )

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS ActiveDiscountAmount,

        --------------------------------------------------
        -- 08. COMPLETED ORDER DISCOUNTS
        --------------------------------------------------

        SUM
        (
            CASE

                WHEN OD.DiscountStatus = 'CONFIRMED'

                 AND O.OrderStatus = 'COMPLETED'

                THEN OD.TotalDiscountAmount

                ELSE 0

            END
        ) AS CompletedOrderDiscountAmount,

        --------------------------------------------------
        -- 09. AVERAGE DISCOUNT AMOUNTS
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
        -- 10. APPLICATION DATES
        --------------------------------------------------

        MIN(OD.AppliedAt)
            AS FirstApplicationAt,

        MAX(OD.AppliedAt)
            AS LastApplicationAt,

        MAX(OD.ConfirmedAt)
            AS LastConfirmationAt

    FROM dbo.OrderDiscounts AS OD

    INNER JOIN dbo.Orders AS O

        ON OD.OrderId = O.OrderId

    GROUP BY

        OD.DiscountId,
        OD.CurrencyCode
)

SELECT

    --------------------------------------------------
    -- 11. CAMPAIGN INFORMATION
    --------------------------------------------------

    D.DiscountId,
    D.DiscountCode,
    D.DiscountName,

    D.DiscountType,
    D.DiscountScope,
    D.ApplicationType,

    D.CurrencyCode,
    D.DiscountValue,

    D.IsActive,
    D.StartDate,
    D.EndDate,

    --------------------------------------------------
    -- 12. USAGE PERFORMANCE
    --------------------------------------------------

    ISNULL(DP.TotalApplicationCount, 0)
        AS TotalApplicationCount,

    ISNULL(DP.TotalOrderCount, 0)
        AS TotalOrderCount,

    ISNULL(DP.TotalCustomerCount, 0)
        AS TotalCustomerCount,

    ISNULL(DP.AppliedCount, 0)
        AS AppliedCount,

    ISNULL(DP.ConfirmedCount, 0)
        AS ConfirmedCount,

    ISNULL(DP.ReleasedCount, 0)
        AS ReleasedCount,

    --------------------------------------------------
    -- 13. FINANCIAL PERFORMANCE
    --------------------------------------------------

    ISNULL(DP.TotalEligibleAmount, 0)
        AS TotalEligibleAmount,

    ISNULL(DP.TotalProductDiscountAmount, 0)
        AS TotalProductDiscountAmount,

    ISNULL(DP.TotalShippingDiscountAmount, 0)
        AS TotalShippingDiscountAmount,

    ISNULL(DP.TotalHistoricalDiscountAmount, 0)
        AS TotalHistoricalDiscountAmount,

    ISNULL(DP.AppliedDiscountAmount, 0)
        AS AppliedDiscountAmount,

    ISNULL(DP.ConfirmedProductDiscountAmount, 0)
        AS ConfirmedProductDiscountAmount,

    ISNULL(DP.ConfirmedShippingDiscountAmount, 0)
        AS ConfirmedShippingDiscountAmount,

    ISNULL(DP.ConfirmedDiscountAmount, 0)
        AS ConfirmedDiscountAmount,

    ISNULL(DP.ManuallyRemovedDiscountAmount, 0)
        AS ManuallyRemovedDiscountAmount,

    ISNULL(DP.CancellationReleasedDiscountAmount, 0)
        AS CancellationReleasedDiscountAmount,

    ISNULL(DP.ActiveDiscountAmount, 0)
        AS ActiveDiscountAmount,

    ISNULL(DP.CompletedOrderDiscountAmount, 0)
        AS CompletedOrderDiscountAmount,

    --------------------------------------------------
    -- 14. PERFORMANCE METRICS
    --------------------------------------------------

    CAST
    (
        DP.AverageConfirmedDiscountAmount
        AS DECIMAL(19,2)
    ) AS AverageConfirmedDiscountAmount,

    DP.MaximumConfirmedDiscountAmount,

    CAST
    (
        CAST(ISNULL(DP.ConfirmedCount, 0)
            AS DECIMAL(28,6))

        / NULLIF
        (
            DP.TotalApplicationCount,
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS ConfirmationRate,

    CAST
    (
        CAST(ISNULL(DP.ReleasedCount, 0)
            AS DECIMAL(28,6))

        / NULLIF
        (
            DP.TotalApplicationCount,
            0
        )

        * 100

        AS DECIMAL(7,2)

    ) AS ReleaseRate,

    --------------------------------------------------
    -- 15. APPLICATION HISTORY
    --------------------------------------------------

    DP.FirstApplicationAt,
    DP.LastApplicationAt,
    DP.LastConfirmationAt

FROM dbo.Discounts AS D

LEFT JOIN DiscountPerformance AS DP

    ON D.DiscountId = DP.DiscountId

   AND D.CurrencyCode = DP.CurrencyCode;
GO

--------------------------------------------------
-- VIEW VERIFICATION
--------------------------------------------------

SELECT

    DiscountCode,
    DiscountScope,
    CurrencyCode,

    TotalApplicationCount,

    AppliedCount,
    ConfirmedCount,
    ReleasedCount,

    TotalHistoricalDiscountAmount,

    AppliedDiscountAmount,
    ConfirmedDiscountAmount,

    ManuallyRemovedDiscountAmount,
    CancellationReleasedDiscountAmount,

    ActiveDiscountAmount,

    ConfirmationRate,
    ReleaseRate

FROM dbo.vw_DiscountPerformance

ORDER BY

    TotalHistoricalDiscountAmount DESC,

    DiscountId;
GO