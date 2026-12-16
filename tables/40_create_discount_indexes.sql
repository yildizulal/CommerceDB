USE CommerceDB;
GO

--------------------------------------------------
-- MODULE: Discount & Coupon Management
-- SCRIPT: Discount and Coupon Indexes
--------------------------------------------------

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

--------------------------------------------------
-- 01. ACTIVE DISCOUNT LOOKUP
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_Discounts_ActiveLookup

ON dbo.Discounts
(
    CurrencyCode,
    ApplicationType,
    StartDate
)

INCLUDE
(
    EndDate,
    DiscountType,
    DiscountScope,
    DiscountValue,
    MinimumOrderAmount,
    MaximumDiscountAmount,
    MaximumUsageCount,
    MaximumUsagePerCustomer,
    Priority,
    IsStackable
)

WHERE IsActive = 1;

GO

--------------------------------------------------
-- 02. DISCOUNT SCOPE AND PRIORITY
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_Discounts_Scope_Priority

ON dbo.Discounts
(
    DiscountScope,
    IsActive,
    Priority
)

INCLUDE
(
    DiscountCode,
    DiscountName,
    DiscountType,
    ApplicationType,
    CurrencyCode,
    StartDate,
    EndDate
);

GO

--------------------------------------------------
-- 03. PRODUCT DISCOUNT LOOKUP
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_DiscountProducts_ProductId

ON dbo.DiscountProducts
(
    ProductId,
    DiscountId
);

GO

--------------------------------------------------
-- 04. CATEGORY DISCOUNT LOOKUP
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_DiscountCategories_CategoryId

ON dbo.DiscountCategories
(
    CategoryId,
    DiscountId
)

INCLUDE
(
    IncludeSubcategories
);

GO

--------------------------------------------------
-- 05. BRAND DISCOUNT LOOKUP
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_DiscountBrands_BrandId

ON dbo.DiscountBrands
(
    BrandId,
    DiscountId
);

GO

--------------------------------------------------
-- 06. COUPONS BY DISCOUNT
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_Coupons_DiscountId

ON dbo.Coupons
(
    DiscountId,
    IsActive
)

INCLUDE
(
    CouponCode,
    CouponName,
    StartDate,
    EndDate,
    MaximumUsageCount,
    MaximumUsagePerCustomer,
    IsCustomerRestricted,
    IsFirstOrderOnly
);

GO

--------------------------------------------------
-- 07. ACTIVE COUPON VALIDITY
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_Coupons_ActiveValidity

ON dbo.Coupons
(
    StartDate,
    EndDate
)

INCLUDE
(
    DiscountId,
    CouponCode,
    MaximumUsageCount,
    MaximumUsagePerCustomer,
    IsCustomerRestricted,
    IsFirstOrderOnly
)

WHERE IsActive = 1;

GO

--------------------------------------------------
-- 08. CUSTOMER COUPON AUTHORIZATION
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_CouponCustomers_ActiveCustomer

ON dbo.CouponCustomers
(
    CustomerId,
    CouponId
)

INCLUDE
(
    AssignedAt
)

WHERE IsActive = 1;

GO

--------------------------------------------------
-- 09. ORDER DISCOUNT LOOKUP
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_OrderDiscounts_OrderId_Status

ON dbo.OrderDiscounts
(
    OrderId,
    DiscountStatus,
    ApplicationOrder
)

INCLUDE
(
    DiscountId,
    CouponId,
    DiscountType,
    DiscountScope,
    CurrencyCode,
    ProductDiscountAmount,
    ShippingDiscountAmount,
    TotalDiscountAmount
);

GO

--------------------------------------------------
-- 10. DISCOUNT USAGE AND PERFORMANCE
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_OrderDiscounts_DiscountId_Status

ON dbo.OrderDiscounts
(
    DiscountId,
    DiscountStatus,
    AppliedAt
)

INCLUDE
(
    OrderId,
    CouponId,
    CurrencyCode,
    EligibleAmount,
    ProductDiscountAmount,
    ShippingDiscountAmount,
    TotalDiscountAmount,
    ConfirmedAt
);

GO

--------------------------------------------------
-- 11. COUPON DISCOUNT PERFORMANCE
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_OrderDiscounts_CouponId

ON dbo.OrderDiscounts
(
    CouponId,
    DiscountStatus,
    AppliedAt
)

INCLUDE
(
    OrderId,
    DiscountId,
    CurrencyCode,
    TotalDiscountAmount,
    ConfirmedAt
)

WHERE CouponId IS NOT NULL;

GO

--------------------------------------------------
-- 12. PREVENT DUPLICATE ACTIVE DISCOUNTS
--------------------------------------------------

CREATE UNIQUE NONCLUSTERED INDEX
    UX_OrderDiscounts_ActiveDiscount

ON dbo.OrderDiscounts
(
    OrderId,
    DiscountId
)

WHERE DiscountStatus IN
(
    'APPLIED',
    'CONFIRMED'
);

GO

--------------------------------------------------
-- 13. PREVENT DUPLICATE APPLICATION ORDER
--------------------------------------------------

CREATE UNIQUE NONCLUSTERED INDEX
    UX_OrderDiscounts_ActiveApplicationOrder

ON dbo.OrderDiscounts
(
    OrderId,
    ApplicationOrder
)

WHERE DiscountStatus IN
(
    'APPLIED',
    'CONFIRMED'
);

GO

--------------------------------------------------
-- 14. COUPON TOTAL USAGE LIMIT
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_CouponUsages_ConsumedUsage

ON dbo.CouponUsages
(
    CouponId,
    UsageStatus
)

INCLUDE
(
    CustomerId,
    OrderId,
    ReservedAt,
    UsedAt
)

WHERE UsageStatus IN
(
    'RESERVED',
    'USED'
);

GO

--------------------------------------------------
-- 15. COUPON CUSTOMER USAGE LIMIT
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_CouponUsages_CustomerUsage

ON dbo.CouponUsages
(
    CouponId,
    CustomerId,
    UsageStatus
)

INCLUDE
(
    OrderId,
    ReservedAt,
    UsedAt
)

WHERE UsageStatus IN
(
    'RESERVED',
    'USED'
);

GO

--------------------------------------------------
-- 16. ORDER COUPON USAGE HISTORY
--------------------------------------------------

CREATE NONCLUSTERED INDEX IX_CouponUsages_OrderId

ON dbo.CouponUsages
(
    OrderId,
    UsageStatus
)

INCLUDE
(
    CouponId,
    DiscountId,
    CustomerId,
    OrderDiscountId,
    ReservedAt,
    UsedAt,
    ReleasedAt
);

GO

--------------------------------------------------
-- 17. PREVENT DUPLICATE ACTIVE COUPON USAGE
--------------------------------------------------

CREATE UNIQUE NONCLUSTERED INDEX
    UX_CouponUsages_ActiveOrderCoupon

ON dbo.CouponUsages
(
    OrderId,
    CouponId
)

WHERE UsageStatus IN
(
    'RESERVED',
    'USED'
);

GO

PRINT 'Discount and Coupon indexes created successfully.';
GO

SELECT
    T.name AS TableName,
    I.name AS IndexName,
    I.type_desc AS IndexType,
    I.is_unique AS IsUnique,
    I.has_filter AS HasFilter,
    I.filter_definition AS FilterDefinition
FROM sys.indexes AS I
INNER JOIN sys.tables AS T
    ON I.object_id = T.object_id
WHERE T.name IN
(
    'Discounts',
    'DiscountProducts',
    'DiscountCategories',
    'DiscountBrands',
    'Coupons',
    'CouponCustomers',
    'OrderDiscounts',
    'CouponUsages'
)
AND I.is_primary_key = 0
AND I.is_unique_constraint = 0
AND I.index_id > 0
ORDER BY
    T.name,
    I.name;