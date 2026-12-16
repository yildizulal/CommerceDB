-- CommerceDB v1.0.0 | Fresh installation only
-- Run in SSMS SQLCMD Mode or sqlcmd from the repository root.
-- Never run against an existing CommerceDB database.
:ON ERROR EXIT

SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

USE master;
GO
IF DB_ID(N'CommerceDB') IS NOT NULL
    THROW 59001, 'CommerceDB already exists. Use a separate SQL Server instance for a fresh installation.', 1;
GO

-- Database
:r "database\01_create_database.sql"
GO

-- Initial schema
:r "tables\01_create_users.sql"
GO
:r "tables\02_create_roles.sql"
GO
:r "tables\03_create_user_roles.sql"
GO
:r "tables\04_create_customers.sql"
GO
:r "tables\05_create_customer_addresses.sql"
GO
:r "tables\06_create_categories.sql"
GO
:r "tables\07_create_brands.sql"
GO
:r "tables\08_create_products.sql"
GO
:r "tables\09_create_product_images.sql"
GO
:r "tables\10_create_warehouses.sql"
GO
:r "tables\11_create_inventory.sql"
GO
:r "tables\12_create_inventory_movements.sql"
GO
:r "tables\13_create_stock_transfers.sql"
GO
:r "tables\14_create_stock_transfer_items.sql"
GO
:r "tables\15_create_orders.sql"
GO
:r "tables\16_create_order_items.sql"
GO
:r "tables\17_create_order_status_history.sql"
GO
:r "tables\18_create_order_addresses.sql"
GO
:r "tables\19_create_order_indexes.sql"
GO
:r "tables\20_create_payment_methods.sql"
GO
:r "tables\21_create_payments.sql"
GO
:r "tables\22_create_payment_transactions.sql"
GO
:r "tables\23_create_refunds.sql"
GO
:r "tables\24_create_payment_indexes.sql"
GO
:r "tables\25_create_shipping_carriers.sql"
GO
:r "tables\26_create_shipping_methods.sql"
GO
:r "tables\27_create_shipments.sql"
GO
:r "tables\28_create_shipment_items.sql"
GO
:r "tables\29_create_shipment_tracking_history.sql"
GO
:r "tables\30_create_shipping_indexes.sql"
GO
:r "tables\31_update_order_return_statuses.sql"
GO
:r "tables\32_create_discounts.sql"
GO
:r "tables\33_create_discount_products.sql"
GO
:r "tables\34_create_discount_categories.sql"
GO
:r "tables\35_create_discount_brands.sql"
GO
:r "tables\36_create_coupons.sql"
GO
:r "tables\37_create_coupon_customers.sql"
GO
:r "tables\38_create_order_discounts.sql"
GO
:r "tables\39_create_coupon_usages.sql"
GO
:r "tables\40_create_discount_indexes.sql"
GO
:r "tables\41_create_order_discount_items.sql"
GO

-- Additional indexes
:r "indexes\01_customer_address_indexes.sql"
GO

-- Initial seed data before financial migration
:r "seeds\01_seed_roles.sql"
GO
:r "seeds\02_seed_users.sql"
GO
:r "seeds\03_seed_user_roles.sql"
GO
:r "seeds\04_seed_customers.sql"
GO
:r "seeds\05_seed_customer_addresses.sql"
GO
:r "seeds\06_seed_categories.sql"
GO
:r "seeds\07_seed_brands.sql"
GO
:r "seeds\08_seed_products.sql"
GO
:r "seeds\09_seed_product_images.sql"
GO
:r "seeds\10_seed_warehouses.sql"
GO
:r "seeds\11_seed_inventory.sql"
GO
:r "seeds\12_seed_inventory_movements.sql"
GO
:r "seeds\13_seed_stock_transfers.sql"
GO
:r "seeds\14_seed_stock_transfer_items.sql"
GO
:r "seeds\15_seed_orders.sql"
GO
:r "seeds\16_seed_order_items.sql"
GO
:r "seeds\17_seed_order_addresses.sql"
GO
:r "seeds\18_seed_order_status_history.sql"
GO

-- Financial migrations
:r "tables\42_update_order_discount_financials.sql"
GO
:r "tables\43_add_discount_financial_constraints.sql"
GO
:r "tables\44_add_coupon_usage_relationship_constraints.sql"
GO
:r "tables\45_add_discount_release_tracking.sql"
GO
:r "tables\46_add_discount_release_consistency_constraint.sql"
GO

-- Discount lifecycle dependencies
:r "procedures\58_confirm_order_discounts.sql"
GO
:r "procedures\59_release_order_discounts.sql"
GO

-- Stored procedures
:r "procedures\01_approve_stock_transfer.sql"
GO
:r "procedures\02_ship_stock_transfer.sql"
GO
:r "procedures\03_receive_stock_transfer.sql"
GO
:r "procedures\04_cancel_stock_transfer.sql"
GO
:r "procedures\05_create_order.sql"
GO
:r "procedures\06_add_order_item.sql"
GO
:r "procedures\07_remove_order_item.sql"
GO
:r "procedures\08_set_order_addresses.sql"
GO
:r "procedures\09_confirm_order.sql"
GO
:r "procedures\10_process_order.sql"
GO
:r "procedures\11_ship_order.sql"
GO
:r "procedures\12_deliver_order.sql"
GO
:r "procedures\13_complete_order.sql"
GO
:r "procedures\14_cancel_order.sql"
GO
:r "procedures\15_return_order.sql"
GO
:r "procedures\16_create_payment.sql"
GO
:r "procedures\17_authorize_payment.sql"
GO
:r "procedures\18_capture_payment.sql"
GO
:r "procedures\19_complete_direct_payment.sql"
GO
:r "procedures\20_fail_payment.sql"
GO
:r "procedures\21_cancel_payment.sql"
GO
:r "procedures\22_request_refund.sql"
GO
:r "procedures\23_approve_refund.sql"
GO
:r "procedures\24_process_refund.sql"
GO
:r "procedures\25_complete_refund.sql"
GO
:r "procedures\26_fail_refund.sql"
GO
:r "procedures\27_reject_refund.sql"
GO
:r "procedures\28_cancel_refund.sql"
GO
:r "procedures\29_create_shipment.sql"
GO
:r "procedures\30_add_shipment_item.sql"
GO
:r "procedures\31_remove_shipment_item.sql"
GO
:r "procedures\32_prepare_shipment.sql"
GO
:r "procedures\33_mark_shipment_ready.sql"
GO
:r "procedures\34_ship_shipment.sql"
GO
:r "procedures\35_update_shipment_tracking.sql"
GO
:r "procedures\36_mark_shipment_in_transit.sql"
GO
:r "procedures\37_mark_shipment_out_for_delivery.sql"
GO
:r "procedures\38_deliver_shipment.sql"
GO
:r "procedures\39_fail_shipment_delivery.sql"
GO
:r "procedures\40_cancel_shipment.sql"
GO
:r "procedures\41_initiate_shipment_return.sql"
GO
:r "procedures\42_complete_shipment_return.sql"
GO
:r "procedures\43_create_discount.sql"
GO
:r "procedures\44_update_discount.sql"
GO
:r "procedures\45_set_discount_status.sql"
GO
:r "procedures\46_assign_discount_product.sql"
GO
:r "procedures\47_assign_discount_category.sql"
GO
:r "procedures\48_assign_discount_brand.sql"
GO
:r "procedures\49_create_coupon.sql"
GO
:r "procedures\50_update_coupon.sql"
GO
:r "procedures\51_assign_coupon_customer.sql"
GO
:r "procedures\52_validate_coupon.sql"
GO
:r "procedures\53_get_eligible_discounts.sql"
GO
:r "procedures\54_calculate_order_discount.sql"
GO
:r "procedures\55_apply_order_discount.sql"
GO
:r "procedures\56_apply_coupon.sql"
GO
:r "procedures\57_remove_order_discount.sql"
GO

-- Reporting views
:r "views\01_vw_inventory_overview.sql"
GO
:r "views\02_vw_warehouse_stock_summary.sql"
GO
:r "views\03_vw_low_stock_products.sql"
GO
:r "views\04_vw_out_of_stock_products.sql"
GO
:r "views\05_vw_inventory_valuation.sql"
GO
:r "views\06_vw_stock_transfer_summary.sql"
GO
:r "views\07_vw_transit_stock.sql"
GO
:r "views\08_vw_inventory_movement_history.sql"
GO
:r "views\09_vw_company_stock_summary.sql"
GO
:r "views\10_vw_order_overview.sql"
GO
:r "views\11_vw_order_item_details.sql"
GO
:r "views\12_vw_customer_order_summary.sql"
GO
:r "views\13_vw_order_status_summary.sql"
GO
:r "views\14_vw_order_financial_summary.sql"
GO
:r "views\15_vw_order_fulfillment_summary.sql"
GO
:r "views\16_vw_order_status_history.sql"
GO
:r "views\17_vw_order_cancellation_return_summary.sql"
GO
:r "views\18_vw_company_order_summary.sql"
GO
:r "views\19_vw_payment_overview.sql"
GO
:r "views\20_vw_payment_transaction_history.sql"
GO
:r "views\21_vw_order_payment_summary.sql"
GO
:r "views\22_vw_payment_method_summary.sql"
GO
:r "views\23_vw_payment_status_summary.sql"
GO
:r "views\24_vw_refund_overview.sql"
GO
:r "views\25_vw_refund_status_summary.sql"
GO
:r "views\26_vw_payment_financial_summary.sql"
GO
:r "views\27_vw_company_payment_summary.sql"
GO
:r "views\28_vw_shipment_overview.sql"
GO
:r "views\29_vw_shipment_item_details.sql"
GO
:r "views\30_vw_shipment_tracking_history.sql"
GO
:r "views\31_vw_shipping_carrier_performance.sql"
GO
:r "views\32_vw_shipping_method_summary.sql"
GO
:r "views\33_vw_shipment_status_summary.sql"
GO
:r "views\34_vw_order_shipping_summary.sql"
GO
:r "views\35_vw_shipping_financial_summary.sql"
GO
:r "views\36_vw_company_shipping_summary.sql"
GO
:r "views\37_create_discount_overview_view.sql"
GO
:r "views\38_create_discount_performance_view.sql"
GO
:r "views\39_create_coupon_overview_view.sql"
GO
:r "views\40_create_coupon_usage_details_view.sql"
GO
:r "views\41_create_order_discount_details_view.sql"
GO
:r "views\42_create_order_discount_item_details_view.sql"
GO
:r "views\43_create_customer_discount_summary_view.sql"
GO
:r "views\44_create_discount_financial_summary_view.sql"
GO
:r "views\45_create_discount_company_summary_view.sql"
GO

-- Remaining seed data
:r "seeds\19_seed_order_lifecycle.sql"
GO
:r "seeds\20_seed_payment_methods.sql"
GO
:r "seeds\21_seed_payments.sql"
GO
:r "seeds\22_seed_payment_transactions.sql"
GO
:r "seeds\23_seed_refunds.sql"
GO
:r "seeds\24_seed_shipping_carriers.sql"
GO
:r "seeds\25_seed_shipping_methods.sql"
GO
:r "seeds\26_seed_shipments.sql"
GO
:r "seeds\27_seed_shipment_items.sql"
GO
:r "seeds\28_seed_shipment_tracking_history.sql"
GO
:r "seeds\29_seed_discounts.sql"
GO
:r "seeds\30_seed_discount_products.sql"
GO
:r "seeds\31_seed_discount_categories.sql"
GO
:r "seeds\32_seed_discount_brands.sql"
GO
:r "seeds\33_seed_coupons.sql"
GO
:r "seeds\34_seed_coupon_customers.sql"
GO
:r "seeds\35_seed_order_discounts.sql"
GO
:r "seeds\36_seed_coupon_usages.sql"
GO

USE CommerceDB;
GO
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0) <> 36
 OR (SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped = 0) <> 59
 OR (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped = 0) <> 45
 OR (SELECT COUNT_BIG(*) FROM dbo.Orders) <> 22
 OR (SELECT COUNT_BIG(*) FROM dbo.OrderDiscounts) <> 12
 OR (SELECT COUNT_BIG(*) FROM dbo.OrderDiscountItems) <> 10
 OR (SELECT COUNT_BIG(*) FROM dbo.CouponUsages) <> 5
    THROW 59002, 'Installation verification failed.', 1;
GO
PRINT 'CommerceDB installation counts verified successfully.';
GO
