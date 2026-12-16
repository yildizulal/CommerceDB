USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- TEST: Discount & Coupon Integrity Audit
--------------------------------------------------

SET NOCOUNT ON;

DECLARE @AuditResults TABLE
(
    CheckId INT IDENTITY(1,1),

    CheckCategory NVARCHAR(100),

    CheckName NVARCHAR(200),

    ViolationCount BIGINT
);

--------------------------------------------------
-- 01. CAMPAIGN AND COUPON RELATIONSHIPS
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Coupons must reference coupon campaigns',
    COUNT_BIG(*)
FROM dbo.Coupons AS C
INNER JOIN dbo.Discounts AS D
    ON C.DiscountId = D.DiscountId
WHERE D.ApplicationType <> 'COUPON';


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Automatic discounts must not reference coupons',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts
WHERE ApplicationType = 'AUTOMATIC'
  AND CouponId IS NOT NULL;


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Coupon discounts must reference coupons',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts
WHERE ApplicationType = 'COUPON'
  AND CouponId IS NULL;


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Coupon must belong to referenced campaign',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Coupons AS C
    ON OD.CouponId = C.CouponId
WHERE OD.DiscountId <> C.DiscountId;


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Coupon usage customer must match order customer',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.Orders AS O
    ON CU.OrderId = O.OrderId
WHERE CU.CustomerId <> O.CustomerId;


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Coupon usage must match exact discount reference',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
LEFT JOIN dbo.OrderDiscounts AS OD
    ON CU.OrderDiscountId = OD.OrderDiscountId
   AND CU.OrderId = OD.OrderId
   AND CU.DiscountId = OD.DiscountId
   AND CU.CouponId = OD.CouponId
WHERE OD.OrderDiscountId IS NULL;


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Every coupon discount must have a usage record',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
WHERE OD.ApplicationType = 'COUPON'
  AND NOT EXISTS
  (
      SELECT 1
      FROM dbo.CouponUsages AS CU
      WHERE CU.OrderDiscountId = OD.OrderDiscountId
  );


INSERT INTO @AuditResults
SELECT
    'RELATIONSHIPS',
    'Automatic discounts must not have coupon usage',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.CouponUsages AS CU
    ON OD.OrderDiscountId = CU.OrderDiscountId
WHERE OD.ApplicationType = 'AUTOMATIC';

--------------------------------------------------
-- 02. DISCOUNT LIFECYCLE
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Applied discounts must belong to pending orders',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Orders AS O
    ON OD.OrderId = O.OrderId
WHERE OD.DiscountStatus = 'APPLIED'
  AND O.OrderStatus <> 'PENDING';


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Confirmed discounts require confirmed orders',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Orders AS O
    ON OD.OrderId = O.OrderId
WHERE OD.DiscountStatus = 'CONFIRMED'
  AND
  (
      O.ConfirmedAt IS NULL
      OR O.OrderStatus IN ('PENDING', 'CANCELLED')
  );


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Cancelled orders must not retain active discounts',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Orders AS O
    ON OD.OrderId = O.OrderId
WHERE O.OrderStatus = 'CANCELLED'
  AND OD.DiscountStatus IN ('APPLIED', 'CONFIRMED');


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Released discounts require release source',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts
WHERE DiscountStatus = 'RELEASED'
  AND ReleaseSource IS NULL;


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Active discounts must not have release source',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts
WHERE DiscountStatus IN ('APPLIED', 'CONFIRMED')
  AND ReleaseSource IS NOT NULL;


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Manually removed discounts must not be confirmed',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts
WHERE ReleaseSource = 'MANUAL_REMOVAL'
  AND ConfirmedAt IS NOT NULL;


INSERT INTO @AuditResults
SELECT
    'DISCOUNT LIFECYCLE',
    'Cancellation releases require cancelled orders',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Orders AS O
    ON OD.OrderId = O.OrderId
WHERE OD.ReleaseSource = 'ORDER_CANCELLATION'
  AND O.OrderStatus <> 'CANCELLED';

--------------------------------------------------
-- 03. COUPON LIFECYCLE
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'COUPON LIFECYCLE',
    'Reserved coupons require applied discounts',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.OrderDiscounts AS OD
    ON CU.OrderDiscountId = OD.OrderDiscountId
WHERE CU.UsageStatus = 'RESERVED'
  AND OD.DiscountStatus <> 'APPLIED';


INSERT INTO @AuditResults
SELECT
    'COUPON LIFECYCLE',
    'Used coupons require confirmed discounts',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.OrderDiscounts AS OD
    ON CU.OrderDiscountId = OD.OrderDiscountId
WHERE CU.UsageStatus = 'USED'
  AND OD.DiscountStatus <> 'CONFIRMED';


INSERT INTO @AuditResults
SELECT
    'COUPON LIFECYCLE',
    'Released coupons require released discounts',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.OrderDiscounts AS OD
    ON CU.OrderDiscountId = OD.OrderDiscountId
WHERE CU.UsageStatus = 'RELEASED'
  AND OD.DiscountStatus <> 'RELEASED';


INSERT INTO @AuditResults
SELECT
    'COUPON LIFECYCLE',
    'Discount and coupon statuses must match',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.OrderDiscounts AS OD
    ON CU.OrderDiscountId = OD.OrderDiscountId
WHERE
    (OD.DiscountStatus = 'APPLIED'
        AND CU.UsageStatus <> 'RESERVED')

    OR

    (OD.DiscountStatus = 'CONFIRMED'
        AND CU.UsageStatus <> 'USED')

    OR

    (OD.DiscountStatus = 'RELEASED'
        AND CU.UsageStatus <> 'RELEASED');


INSERT INTO @AuditResults
SELECT
    'COUPON LIFECYCLE',
    'Cancelled orders must not retain active coupons',
    COUNT_BIG(*)
FROM dbo.CouponUsages AS CU
INNER JOIN dbo.Orders AS O
    ON CU.OrderId = O.OrderId
WHERE O.OrderStatus = 'CANCELLED'
  AND CU.UsageStatus IN ('RESERVED', 'USED');

--------------------------------------------------
-- 04. DUPLICATE ACTIVE APPLICATIONS
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'DUPLICATE APPLICATIONS',
    'Duplicate active campaigns on same order',
    COUNT_BIG(*)
FROM
(
    SELECT OrderId, DiscountId
    FROM dbo.OrderDiscounts
    WHERE DiscountStatus IN ('APPLIED', 'CONFIRMED')
    GROUP BY OrderId, DiscountId
    HAVING COUNT_BIG(*) > 1
) AS X;


INSERT INTO @AuditResults
SELECT
    'DUPLICATE APPLICATIONS',
    'Duplicate active coupons on same order',
    COUNT_BIG(*)
FROM
(
    SELECT OrderId, CouponId
    FROM dbo.OrderDiscounts
    WHERE DiscountStatus IN ('APPLIED', 'CONFIRMED')
      AND CouponId IS NOT NULL
    GROUP BY OrderId, CouponId
    HAVING COUNT_BIG(*) > 1
) AS X;


INSERT INTO @AuditResults
SELECT
    'DUPLICATE APPLICATIONS',
    'Duplicate active application order positions',
    COUNT_BIG(*)
FROM
(
    SELECT OrderId, ApplicationOrder
    FROM dbo.OrderDiscounts
    WHERE DiscountStatus IN ('APPLIED', 'CONFIRMED')
    GROUP BY OrderId, ApplicationOrder
    HAVING COUNT_BIG(*) > 1
) AS X;

--------------------------------------------------
-- 05. GLOBAL USAGE LIMITS
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'USAGE LIMITS',
    'Campaign global usage limit exceeded',
    COUNT_BIG(*)
FROM dbo.Discounts AS D
CROSS APPLY
(
    SELECT COUNT_BIG(*) AS ActiveUsageCount
    FROM dbo.OrderDiscounts AS OD
    WHERE OD.DiscountId = D.DiscountId
      AND OD.DiscountStatus IN ('APPLIED', 'CONFIRMED')
) AS U
WHERE D.MaximumUsageCount IS NOT NULL
  AND U.ActiveUsageCount > D.MaximumUsageCount;


INSERT INTO @AuditResults
SELECT
    'USAGE LIMITS',
    'Coupon global usage limit exceeded',
    COUNT_BIG(*)
FROM dbo.Coupons AS C
CROSS APPLY
(
    SELECT COUNT_BIG(*) AS ActiveUsageCount
    FROM dbo.CouponUsages AS CU
    WHERE CU.CouponId = C.CouponId
      AND CU.UsageStatus IN ('RESERVED', 'USED')
) AS U
WHERE C.MaximumUsageCount IS NOT NULL
  AND U.ActiveUsageCount > C.MaximumUsageCount;

--------------------------------------------------
-- 06. CUSTOMER USAGE LIMITS
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'CUSTOMER LIMITS',
    'Campaign customer usage limit exceeded',
    COUNT_BIG(*)
FROM
(
    SELECT
        OD.DiscountId,
        O.CustomerId
    FROM dbo.OrderDiscounts AS OD
    INNER JOIN dbo.Orders AS O
        ON OD.OrderId = O.OrderId
    INNER JOIN dbo.Discounts AS D
        ON OD.DiscountId = D.DiscountId
    WHERE OD.DiscountStatus IN ('APPLIED', 'CONFIRMED')
      AND D.MaximumUsagePerCustomer IS NOT NULL
    GROUP BY
        OD.DiscountId,
        O.CustomerId,
        D.MaximumUsagePerCustomer
    HAVING COUNT_BIG(*) > D.MaximumUsagePerCustomer
) AS X;


INSERT INTO @AuditResults
SELECT
    'CUSTOMER LIMITS',
    'Coupon customer usage limit exceeded',
    COUNT_BIG(*)
FROM
(
    SELECT
        CU.CouponId,
        CU.CustomerId
    FROM dbo.CouponUsages AS CU
    INNER JOIN dbo.Coupons AS C
        ON CU.CouponId = C.CouponId
    WHERE CU.UsageStatus IN ('RESERVED', 'USED')
      AND C.MaximumUsagePerCustomer IS NOT NULL
    GROUP BY
        CU.CouponId,
        CU.CustomerId,
        C.MaximumUsagePerCustomer
    HAVING COUNT_BIG(*) > C.MaximumUsagePerCustomer
) AS X;

--------------------------------------------------
-- 07. CURRENCY CONSISTENCY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'CURRENCY',
    'Discount currency must match order currency',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.Orders AS O
    ON OD.OrderId = O.OrderId
WHERE OD.CurrencyCode COLLATE Latin1_General_100_BIN2
      <>
      O.CurrencyCode COLLATE Latin1_General_100_BIN2;

--------------------------------------------------
-- 08. DISCOUNT ALLOCATION INTEGRITY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Allocation must belong to same order',
    COUNT_BIG(*)
FROM dbo.OrderDiscountItems AS ODI
INNER JOIN dbo.OrderDiscounts AS OD
    ON ODI.OrderDiscountId = OD.OrderDiscountId
INNER JOIN dbo.OrderItems AS OI
    ON ODI.OrderItemId = OI.OrderItemId
WHERE ODI.OrderId <> OD.OrderId
   OR ODI.OrderId <> OI.OrderId;


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Allocated amount must not exceed eligible amount',
    COUNT_BIG(*)
FROM dbo.OrderDiscountItems
WHERE AllocatedDiscountAmount <= 0
   OR AllocatedDiscountAmount > EligibleAmount;


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Eligible quantity must not exceed order quantity',
    COUNT_BIG(*)
FROM dbo.OrderDiscountItems AS ODI
INNER JOIN dbo.OrderItems AS OI
    ON ODI.OrderItemId = OI.OrderItemId
WHERE ODI.EligibleQuantity <= 0
   OR ODI.EligibleQuantity > OI.Quantity;


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Shipping discounts must not have product allocations',
    COUNT_BIG(*)
FROM dbo.OrderDiscounts AS OD
INNER JOIN dbo.OrderDiscountItems AS ODI
    ON OD.OrderDiscountId = ODI.OrderDiscountId
WHERE OD.DiscountScope = 'SHIPPING';


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Discount allocation total must match parent discount',
    COUNT_BIG(*)
FROM dbo.vw_OrderDiscountDetails
WHERE IsAllocationConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Invalid individual discount allocations',
    COUNT_BIG(*)
FROM dbo.vw_OrderDiscountItemDetails
WHERE IsAllocationValid = 0;


INSERT INTO @AuditResults
SELECT
    'ALLOCATION',
    'Order item campaign amount must match allocations',
    COUNT_BIG(*)
FROM dbo.OrderItems AS OI
OUTER APPLY
(
    SELECT
        SUM(ODI.AllocatedDiscountAmount)
            AS FinancialAllocationAmount
    FROM dbo.OrderDiscountItems AS ODI
    INNER JOIN dbo.OrderDiscounts AS OD
        ON ODI.OrderDiscountId = OD.OrderDiscountId
    WHERE ODI.OrderItemId = OI.OrderItemId
      AND
      (
          OD.DiscountStatus IN ('APPLIED', 'CONFIRMED')

          OR

          (
              OD.DiscountStatus = 'RELEASED'
              AND OD.ReleaseSource = 'ORDER_CANCELLATION'
          )
      )
) AS A
WHERE OI.CampaignDiscountAmount
      <> ISNULL(A.FinancialAllocationAmount, 0);

--------------------------------------------------
-- 09. ORDER FINANCIAL INTEGRITY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Product discount totals must be consistent',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE IsProductDiscountConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Shipping discount totals must be consistent',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE IsShippingDiscountConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Campaign savings must be consistent',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE IsCampaignSavingsConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Order financial totals must be consistent',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE IsOrderFinancialConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Order allocation totals must be consistent',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE IsAllocationConsistent = 0;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Shipping amount must match base minus discount',
    COUNT_BIG(*)
FROM dbo.Orders
WHERE ShippingAmount
      <> BaseShippingAmount - ShippingDiscountAmount;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Product campaign discount must not exceed base net',
    COUNT_BIG(*)
FROM dbo.OrderItems
WHERE CampaignDiscountAmount
      > LineSubtotal - DiscountAmount;


INSERT INTO @AuditResults
SELECT
    'FINANCIAL INTEGRITY',
    'Campaign impact on gross profit must be consistent',
    COUNT_BIG(*)
FROM dbo.OrderItems
WHERE LineGrossProfit - LineGrossProfitAfterCampaign
      <> CampaignDiscountAmount;

--------------------------------------------------
-- 10. CANCELLATION FINANCIAL HISTORY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'CANCELLATION HISTORY',
    'Cancelled order financial history must be preserved',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE OrderStatus = 'CANCELLED'
  AND TotalCampaignSavings <> FinancialCampaignSavings;


INSERT INTO @AuditResults
SELECT
    'CANCELLATION HISTORY',
    'Cancelled orders must have zero active savings',
    COUNT_BIG(*)
FROM dbo.vw_DiscountFinancialSummary
WHERE OrderStatus = 'CANCELLED'
  AND ActiveDiscountAmount <> 0;

--------------------------------------------------
-- 11. COMPANY FINANCIAL INTEGRITY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'COMPANY INTEGRITY',
    'Company discount financial totals must reconcile',
    COUNT_BIG(*)
FROM dbo.vw_DiscountCompanySummary
WHERE IsCompanyDiscountFinancialConsistent = 0;

--------------------------------------------------
-- 12. DATABASE CONSTRAINT INTEGRITY
--------------------------------------------------

INSERT INTO @AuditResults
SELECT
    'DATABASE CONSTRAINTS',
    'Discount module foreign keys must be enabled and trusted',
    COUNT_BIG(*)
FROM sys.foreign_keys
WHERE parent_object_id IN
(
    OBJECT_ID('dbo.Discounts'),
    OBJECT_ID('dbo.DiscountProducts'),
    OBJECT_ID('dbo.DiscountCategories'),
    OBJECT_ID('dbo.DiscountBrands'),
    OBJECT_ID('dbo.Coupons'),
    OBJECT_ID('dbo.CouponCustomers'),
    OBJECT_ID('dbo.OrderDiscounts'),
    OBJECT_ID('dbo.OrderDiscountItems'),
    OBJECT_ID('dbo.CouponUsages')
)
AND
(
    is_disabled = 1
    OR is_not_trusted = 1
);


INSERT INTO @AuditResults
SELECT
    'DATABASE CONSTRAINTS',
    'Discount and order checks must be enabled and trusted',
    COUNT_BIG(*)
FROM sys.check_constraints
WHERE parent_object_id IN
(
    OBJECT_ID('dbo.Discounts'),
    OBJECT_ID('dbo.Coupons'),
    OBJECT_ID('dbo.CouponCustomers'),
    OBJECT_ID('dbo.OrderDiscounts'),
    OBJECT_ID('dbo.OrderDiscountItems'),
    OBJECT_ID('dbo.CouponUsages'),
    OBJECT_ID('dbo.Orders'),
    OBJECT_ID('dbo.OrderItems')
)
AND
(
    is_disabled = 1
    OR is_not_trusted = 1
);


INSERT INTO @AuditResults
SELECT
    'DATABASE INDEXES',
    'Discount module indexes must be enabled',
    COUNT_BIG(*)
FROM sys.indexes
WHERE object_id IN
(
    OBJECT_ID('dbo.Discounts'),
    OBJECT_ID('dbo.DiscountProducts'),
    OBJECT_ID('dbo.DiscountCategories'),
    OBJECT_ID('dbo.DiscountBrands'),
    OBJECT_ID('dbo.Coupons'),
    OBJECT_ID('dbo.CouponCustomers'),
    OBJECT_ID('dbo.OrderDiscounts'),
    OBJECT_ID('dbo.OrderDiscountItems'),
    OBJECT_ID('dbo.CouponUsages')
)
AND is_disabled = 1;

--------------------------------------------------
-- 13. DETAILED AUDIT RESULTS
--------------------------------------------------

SELECT

    CheckId,

    CheckCategory,

    CheckName,

    ViolationCount,

    CASE
        WHEN ViolationCount = 0 THEN 'PASSED'
        ELSE 'FAILED'
    END AS AuditStatus

FROM @AuditResults

ORDER BY CheckId;

--------------------------------------------------
-- 14. CATEGORY SUMMARY
--------------------------------------------------

SELECT

    CheckCategory,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE
            WHEN ViolationCount = 0 THEN 1
            ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE
            WHEN ViolationCount > 0 THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    SUM(ViolationCount) AS TotalViolations

FROM @AuditResults

GROUP BY CheckCategory

ORDER BY MIN(CheckId);

--------------------------------------------------
-- 15. FINAL AUDIT SUMMARY
--------------------------------------------------

SELECT

    'Discount & Coupon Integrity Audit'
        AS AuditName,

    COUNT(*) AS TotalChecks,

    SUM
    (
        CASE
            WHEN ViolationCount = 0 THEN 1
            ELSE 0
        END
    ) AS PassedChecks,

    SUM
    (
        CASE
            WHEN ViolationCount > 0 THEN 1
            ELSE 0
        END
    ) AS FailedChecks,

    SUM(ViolationCount) AS TotalViolations,

    CAST
    (
        100.0 *

        SUM
        (
            CASE
                WHEN ViolationCount = 0 THEN 1
                ELSE 0
            END
        )

        / NULLIF(COUNT(*), 0)

        AS DECIMAL(5,2)

    ) AS SuccessRate,

    CASE
        WHEN SUM(ViolationCount) = 0
            THEN 'ALL CHECKS PASSED'
        ELSE 'INTEGRITY ISSUES DETECTED'
    END AS OverallAuditStatus,

    SYSUTCDATETIME() AS AuditExecutedAt

FROM @AuditResults;

--------------------------------------------------
-- 16. FAILED CHECKS ONLY
--------------------------------------------------

SELECT

    CheckId,
    CheckCategory,
    CheckName,
    ViolationCount

FROM @AuditResults

WHERE ViolationCount > 0

ORDER BY CheckId;

GO