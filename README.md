# CommerceDB

**Relational database engineering for an e-commerce platform**

![SQL Server](https://img.shields.io/badge/SQL_Server-2025-CC2927?style=flat-square)
![T-SQL](https://img.shields.io/badge/Language-T--SQL-0078D4?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)
![Installation](https://img.shields.io/badge/Clean_installation-Passed-brightgreen?style=flat-square)

CommerceDB is a SQL Server portfolio project that models the operational and financial workflows of an e-commerce business, from product catalog and warehouse inventory to order fulfillment, payments, refunds, shipping, discounts and coupons.

The project demonstrates relational data modeling, advanced T-SQL, transactional business logic, database integrity, financial reconciliation, analytical reporting and reproducible database installation. It is a standalone database project, not a storefront or a production payment-processing application.

## Contents

[Database statistics](#database-at-a-glance) · [Architecture](#system-architecture) · [Modules](#core-modules) · [Engineering](#database-engineering) · [ER diagrams](#entity-relationship-diagrams) · [Analytics](#advanced-sql-analytics) · [Installation](#installation) · [Validation](#testing-and-validation) · [Structure](#project-structure) · [Screenshots](#reporting-screenshots) · [Limitations](#project-limitations)

## Database at a glance

| Metric | Count | Metric | Count |
| --- | ---: | --- | ---: |
| SQL scripts | 248 | Tables | 36 |
| Stored procedures | 59 | Views | 45 |
| Indexes | 158 | Computed columns | 21 |
| Primary keys | 36 | Foreign keys | 78 |
| Unique constraints | 41 | Check constraints | 269 |
| Default constraints | 131 | Total constraints | 555 |
| Advanced analytical scripts | 35 | Test and audit scripts | 22 |
| ER diagrams | 8 | Report screenshots | 9 |

Index totals include constraint-backed indexes. Constraint totals include primary keys, foreign keys, unique, check and default constraints. Script counts include the installation entry point and schema migrations.

## Technology stack

| Technology | Purpose |
| --- | --- |
| SQL Server 2025 Express (17.x) | Relational database engine and tested environment |
| Transact-SQL (T-SQL) | Schema, stored procedures, views, analytics and validation |
| SQL Server Management Studio (SSMS) | Development, execution, diagrams and inspection |
| SQLCMD | Automated fresh installation |
| Git & GitHub | Version control and documentation |

## System architecture

The database separates persistent entities, transactional operations and analytical reporting. Foreign keys connect the operational modules; stored procedures coordinate state changes and views expose reporting data.

```mermaid
flowchart TD
    U[Users, Roles and Customers] --> O[Orders and Order Items]
    C[Categories, Brands and Products] --> I[Inventory and Warehouses]
    C --> O
    I <--> O
    I --> T[Stock Transfers and Movement Ledger]
    D[Discounts and Coupons] --> O
    O --> P[Payments and Refunds]
    O --> S[Shipments and Tracking]
    O --> R[Reporting Views and Analytics]
    P --> R
    S --> R
    I --> R
    D --> R
```

This is a conceptual module diagram; the detailed entity relationships are documented below.

## Core modules

| Module | Capabilities |
| --- | --- |
| Users and customers | User-role relationships, customer profiles, loyalty points and customer addresses |
| Product catalog | Hierarchical categories, brands, SKUs, product pricing and images |
| Inventory and warehouses | Multi-warehouse stock, reservations, available quantities, movement history and replenishment thresholds |
| Stock transfers | Approval, dispatch, receiving and cancellation workflows between warehouses |
| Orders | Order creation, line items, address snapshots, confirmation, processing, fulfillment, cancellation and returns |
| Payments and refunds | Payment methods, authorization, capture, split payments, retries, transaction history and refund workflows |
| Shipping | Carriers, methods, shipment items, tracking, delivery, cancellation and return workflows |
| Discounts and coupons | Product, category, brand, order and shipping promotions; eligibility, usage limits, allocation and release tracking |
| Reporting | Operational dashboards, financial summaries, performance analysis and integrity indicators |

## Database engineering

### Relational modeling and integrity

- Primary and foreign keys enforce entity identity and relationships.
- Composite foreign keys protect cross-entity consistency, including order-level discount allocations and payment transaction relationships.
- Unique constraints prevent duplicate business keys and invalid duplicate relationships.
- Check constraints enforce valid statuses, quantities, monetary amounts and lifecycle consistency.
- Persisted computed columns represent derived values such as available inventory, order totals and net payment amounts.
- Indexes support business-key lookups, relationships and reporting access patterns.

### Transactions and business rules

Stored procedures implement multi-step operations using explicit transactions, error handling and rollback logic. Selected workflows use update locks, consistent lock ordering and application locks to coordinate concurrent operations.

Examples include reserving inventory when confirming orders, recording stock movements during fulfillment, validating payment and refund capacity, preventing incompatible shipment transitions and coordinating campaign confirmation or release with order lifecycle changes.

The movement ledger, order status history, payment transactions and shipment tracking history provide traceability for operational changes. These mechanisms support consistency but do not constitute a formal proof of concurrency safety under every workload.

### Financial integration

The financial model distinguishes base product discounts from campaign discounts and base shipping charges from shipping discounts. Monetary values use fixed-precision decimal types. Discount allocations distribute campaign savings across eligible order lines, with deterministic cent-level rounding in the application procedures.

Order, payment, shipping and discount reporting views expose consistency indicators to help identify discrepancies across modules. Historical cancellation and manual discount removal are distinguished so that released promotions are interpreted appropriately in financial reporting.

## Entity relationship diagrams

The diagrams document the database structure at system and module level.

### Database overview

![Database overview](diagrams/01_database_overview.png)

<details>
<summary>Users and customers</summary>

![Users and customers ERD](diagrams/02_users_customers_erd.png)

</details>
<details>
<summary>Product catalog</summary>

![Product catalog ERD](diagrams/03_product_catalog_erd.png)

</details>
<details>
<summary>Inventory and warehouses</summary>

![Inventory and warehouse ERD](diagrams/04_inventory_warehouse_erd.png)

</details>
<details>
<summary>Order management</summary>

![Order management ERD](diagrams/05_order_management_erd.png)

</details>
<details>
<summary>Payments and refunds</summary>

![Payment and refund ERD](diagrams/06_payment_refund_erd.png)

</details>
<details>
<summary>Shipping management</summary>

![Shipping management ERD](diagrams/07_shipping_management_erd.png)

</details>
<details>
<summary>Discounts and coupons</summary>

![Discount and coupon ERD](diagrams/08_discount_coupon_erd.png)

</details>

## Advanced SQL analytics

The repository contains 35 advanced analytical scripts across five domains, plus two introductory query scripts. The analyses demonstrate joins, aggregation, common table expressions, ranking and window functions, conditional calculations and business-oriented reporting.

| Domain | Example analyses | Scripts |
| --- | --- | ---: |
| [Inventory](queries/advanced_inventory/) | ABC analysis, movement trends, replenishment priority, slow-moving inventory, profitability and warehouse imbalance | 7 |
| [Orders](queries/advanced_orders/) | Sales performance, RFM analysis, product rankings, order funnel, fulfillment and returns | 7 |
| [Payments](queries/advanced_payments/) | Method performance, failures, collection, refund reasons, cash flow and operational risk | 7 |
| [Shipping](queries/advanced_shipping/) | Carrier rankings, delivery time, cost optimization, delay risk and returns | 7 |
| [Discounts and coupons](queries/) | Campaign rankings, coupon usage, customer behavior, product impact, trends and capacity monitoring | 7 |

Selected examples:

- [ABC inventory analysis](queries/advanced_inventory/01_abc_inventory_analysis.sql)
- [Customer RFM analysis](queries/advanced_orders/02_customer_rfm_analysis.sql)
- [Payment cash flow analysis](queries/advanced_payments/06_payment_cash_flow_analysis.sql)
- [Shipment delay risk analysis](queries/advanced_shipping/04_shipment_delay_risk_analysis.sql)
- [Discount management dashboard](queries/35_discount_management_dashboard.sql)

## Installation

### Prerequisites

- SQL Server 2025 Express or a compatible SQL Server environment (the verified installation used SQL Server 2025 Express on Windows).
- SQLCMD installed and available in the terminal.
- A login with permission to create a database and its objects.
- A dedicated development or test instance without an existing database named `CommerceDB`.

### 1. Clone the repository

```powershell
git clone https://github.com/yildizulal/CommerceDB.git
cd CommerceDB
```

### 2. Verify the target instance

Replace `SQLEXPRESS` with the name of your intended test instance.

```powershell
sqlcmd -S "localhost\SQLEXPRESS" -E -C -d master -Q "SELECT @@SERVERNAME AS ServerName, DB_ID(N'CommerceDB') AS CommerceDB_ID;"
```

Confirm the server name and ensure `CommerceDB_ID` is `NULL` before continuing.

### 3. Run the installation

From the repository root:

```powershell
sqlcmd -S "localhost\SQLEXPRESS" -E -C -d master -I -b -i ".\install.sql"
$LASTEXITCODE
```

The installer creates the database, schema, indexes, stored procedures, views and demonstration data in dependency order. A successful SQLCMD run returns exit code `0`.

`-E` uses Windows authentication, `-I` enables quoted identifiers, `-b` returns a failure exit code on SQL errors, and `-C` trusts the server certificate. The latter is intended here for the local development environment; use properly validated certificates for remote or production connections.

> **Important:** `install.sql` is a fresh-install script, not an upgrade or reset script. It rejects an existing CommerceDB database. If installation fails, inspect the error and use a separate clean test environment before retrying. Never delete an existing database containing valuable data.

### 4. Explore the database

Connect to the installed database using SSMS and execute:

```sql
USE CommerceDB;
GO

SELECT TOP (10) * FROM dbo.vw_InventoryOverview;
SELECT TOP (10) * FROM dbo.vw_OrderOverview;
SELECT * FROM dbo.vw_DiscountCompanySummary;
```

Explore the [views](views/), [queries](queries/) and [tests](tests/) directories for additional examples. Review test scripts before executing them because some exercise state-changing operations.

## Testing and validation

The project was developed and validated on SQL Server Express. A separate SQL Server instance was used to verify a fresh installation rather than relying solely on the original development database.

| Validation | Recorded result |
| --- | --- |
| Fresh SQLCMD installation | Passed — exit code 0 |
| Installed database object counts | 10/10 passed |
| Selected seed data counts | 10/10 passed |
| Installed financial consistency indicators | 10/10 passed, zero reported violations |
| Development database view execution | 45/45 views passed |
| Development database financial consistency indicators | 10/10 passed |
| Development database integrity checks | No reported errors |

Selected seed data includes 18 products, 6 warehouses, 22 orders, 12 payments, 9 shipments, 15 discounts, 12 coupons, 12 order discount records, 10 discount allocation records and 5 coupon usage records.

These are recorded development and installation checks, not an automated CI certification or exhaustive test coverage claim. The repository includes constraint tests, lifecycle tests and domain-specific integrity audits.

## Project structure

```text
CommerceDB/
├── database/       # Database creation (1 SQL script)
├── tables/         # Table definitions and migrations (46)
├── indexes/        # Additional indexes (1)
├── procedures/     # Transactional business logic (59)
├── views/          # Operational and financial reporting (45)
├── seeds/          # Demonstration data and scenarios (36)
├── queries/        # Basic and advanced analytics (37)
├── tests/          # Tests and integrity audits (22)
├── diagrams/       # Entity relationship diagrams (8)
├── screenshots/    # Reporting and validation screenshots (9)
├── install.sql     # Automated fresh-install entry point
├── .gitignore
├── LICENSE
└── README.md
```

## Reporting screenshots

The screenshots below illustrate development database reports and validation results using demonstration data.

### Database statistics

![Database statistics](screenshots/01_database_statistics.png)

### Inventory dashboard

![Inventory dashboard](screenshots/03_inventory_dashboard.png)

### Order financial summary

![Order financial summary](screenshots/04_order_financial_summary.png)

<details>
<summary>Additional reports and validation screenshots</summary>

#### Seed data summary
![Seed data summary](screenshots/02_seed_data_summary.png)

#### Payment dashboard
![Payment dashboard](screenshots/05_payment_dashboard.png)

#### Shipping dashboard
![Shipping dashboard](screenshots/06_shipping_dashboard.png)

#### Discount dashboard
![Discount dashboard](screenshots/07_discount_dashboard.png)

#### Financial integrity
![Financial integrity](screenshots/08_financial_integrity.png)

#### View validation
![View validation](screenshots/09_view_validation.png)

</details>

## Project limitations

CommerceDB is an educational and professional portfolio database, not a production-ready commerce platform.

- No web storefront, application API, real payment gateway or carrier integration is included. Payment and shipping workflows model database-side operations.
- Currency codes support multiple currencies, but no exchange-rate conversion engine is provided. Order editing and campaign application use TRY-based demonstration rules, including a simplified tax rate and shipping thresholds.
- Complex mixed-delivery returns, reservation recovery and automatic refund coordination require further development. Partial-return reporting estimates are not equivalent to actual settled refunds.
- Some historical campaign reporting depends on current campaign currency configuration; changing that configuration can affect historical reporting coverage.
- Legacy analytical scripts may use base financial measures rather than campaign-adjusted measures. Interpret each report according to its definitions.
- Production deployment would require additional security review, authorization design, performance and concurrency testing, backup and recovery planning, and integration testing.

## Author and license

Developed by **Zülal Yıldız** — [GitHub profile](https://github.com/yildizulal).

CommerceDB is released under the [MIT License](LICENSE).

The project was created to demonstrate practical SQL Server database design, transactional T-SQL development and analytical reporting across interconnected business domains.
