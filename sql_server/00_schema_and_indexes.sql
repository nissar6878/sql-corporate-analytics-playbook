/* ============================================================================
   00_schema_and_indexes.sql
   Purpose : Schema DDL, PK/FK constraints, filtered & covering indexes for the
             SQL Corporate Analytics Playbook.
   Engine  : Microsoft SQL Server 2019+ / Azure SQL Database
   Author  : Nissar F (@nissar6878)
   ============================================================================ */

IF DB_ID(N'CorporateAnalytics_SQL') IS NULL
    CREATE DATABASE CorporateAnalytics_SQL;
GO
USE CorporateAnalytics_SQL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'analytics')
    EXEC(N'CREATE SCHEMA analytics AUTHORIZATION dbo;');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'audit')
    EXEC(N'CREATE SCHEMA audit AUTHORIZATION dbo;');
GO

-- 1. Customers (with SCD Type 2 ready table below in 05_scd_type2_customer_history.sql)
CREATE TABLE analytics.customers (
    customer_id       VARCHAR(10)     PRIMARY KEY,
    customer_name     NVARCHAR(150)   NOT NULL,
    region            NVARCHAR(40)    NOT NULL,
    industry          NVARCHAR(60)    NOT NULL,
    customer_tier     VARCHAR(20)     NOT NULL,
    credit_limit_usd  DECIMAL(18,2)   NOT NULL,
    signup_date       DATE            NOT NULL,
    is_active         BIT             NOT NULL DEFAULT 1
);

-- 2. Orders
CREATE TABLE analytics.orders (
    order_id          VARCHAR(12)     PRIMARY KEY,
    customer_id       VARCHAR(10)     NOT NULL FOREIGN KEY REFERENCES analytics.customers(customer_id),
    order_date        DATE            NOT NULL,
    region            NVARCHAR(40)    NOT NULL,
    order_status      VARCHAR(20)     NOT NULL CHECK (order_status IN ('Completed','Refunded','Cancelled')),
    gross_amount_usd  DECIMAL(18,2)   NOT NULL CHECK (gross_amount_usd > 0),
    discount_pct      DECIMAL(7,4)    NOT NULL DEFAULT 0,
    net_amount_usd    DECIMAL(18,2)   NOT NULL CHECK (net_amount_usd > 0),
    cost_amount_usd   DECIMAL(18,2)   NOT NULL,
    channel           VARCHAR(30)     NOT NULL
);

-- Filtered covering index: speeds up completed-order revenue/RFM queries dramatically
CREATE INDEX ix_orders_completed_date
    ON analytics.orders (order_date, customer_id)
    INCLUDE (net_amount_usd, cost_amount_usd, region)
    WHERE order_status = 'Completed';

-- 3. Accounts Payable Invoices (Fraud & Duplicate Controls)
CREATE TABLE audit.ap_invoices (
    ap_invoice_id     VARCHAR(12)     PRIMARY KEY,
    vendor_id         VARCHAR(10)     NOT NULL,
    invoice_number    VARCHAR(40)     NOT NULL,
    invoice_date      DATE            NOT NULL,
    amount_usd        DECIMAL(18,2)   NOT NULL CHECK (amount_usd > 0),
    approver_id       VARCHAR(12)     NOT NULL,
    payment_status    VARCHAR(20)     NOT NULL,
    po_number         VARCHAR(30)     NOT NULL
);

CREATE INDEX ix_ap_vendor_date_amt
    ON audit.ap_invoices (vendor_id, invoice_date, amount_usd)
    INCLUDE (invoice_number, approver_id, payment_status);

-- 4. Inventory SKUs (Stockout & Dead-Stock Optimization)
CREATE TABLE analytics.inventory_sku (
    sku_id            VARCHAR(10)     PRIMARY KEY,
    sku_name          NVARCHAR(120)   NOT NULL,
    category          NVARCHAR(60)    NOT NULL,
    warehouse         VARCHAR(20)     NOT NULL,
    unit_cost_usd     DECIMAL(18,2)   NOT NULL,
    qty_on_hand       INT             NOT NULL,
    avg_daily_demand  DECIMAL(10,2)   NOT NULL,
    lead_time_days    INT             NOT NULL,
    safety_stock_qty  INT             NOT NULL,
    last_sale_date    DATE            NOT NULL
);
GO
