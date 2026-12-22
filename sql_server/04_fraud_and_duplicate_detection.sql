/* ============================================================================
   04_fraud_and_duplicate_detection.sql
   Corporate Problem : Internal Audit loses cash to duplicate vendor payouts,
                       split POs bypassing the $10,000 approval threshold, and
                       suspicious round-dollar weekend approvals.
   SQL Techniques    : ROW_NUMBER() deduplication, self-join range matching,
                       modulo checks, DATENAME weekend detection.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

-- 1. Exact Duplicate Vendor Invoices (same vendor + invoice_number + amount)
WITH RankedAP AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY vendor_id, invoice_number, amount_usd
            ORDER BY invoice_date ASC, ap_invoice_id ASC
        ) AS dup_rank
    FROM audit.ap_invoices
)
SELECT
    'EXACT_DUPLICATE' AS risk_rule,
    ap_invoice_id,
    vendor_id,
    invoice_number,
    invoice_date,
    amount_usd,
    approver_id,
    'Void & recover payment' AS recommended_action
FROM RankedAP
WHERE dup_rank > 1
ORDER BY amount_usd DESC;
GO

-- 2. Split-PO Threshold Evasion (same vendor, same approver, within 1 day,
--    each invoice < $10,000 but combined total >= $10,000)
SELECT
    'SPLIT_PO_EVASION'             AS risk_rule,
    a.vendor_id,
    a.approver_id,
    a.ap_invoice_id                AS first_invoice_id,
    b.ap_invoice_id                AS second_invoice_id,
    a.invoice_date                 AS first_date,
    b.invoice_date                 AS second_date,
    a.amount_usd                   AS first_amt,
    b.amount_usd                   AS second_amt,
    (a.amount_usd + b.amount_usd)  AS combined_total_usd
FROM audit.ap_invoices a
INNER JOIN audit.ap_invoices b
    ON  a.vendor_id     = b.vendor_id
    AND a.approver_id   = b.approver_id
    AND a.ap_invoice_id < b.ap_invoice_id
    AND ABS(DATEDIFF(DAY, a.invoice_date, b.invoice_date)) <= 1
WHERE a.amount_usd BETWEEN 5000 AND 9999.99
  AND b.amount_usd BETWEEN 5000 AND 9999.99
  AND (a.amount_usd + b.amount_usd) >= 10000
ORDER BY combined_total_usd DESC;
GO

-- 3. High-Value Round-Dollar Weekend Approvals (>= $5,000, divisible by 1,000)
SELECT
    'ROUND_WEEKEND_INVOICE' AS risk_rule,
    ap_invoice_id,
    vendor_id,
    invoice_number,
    invoice_date,
    DATENAME(WEEKDAY, invoice_date) AS invoice_day,
    amount_usd,
    approver_id
FROM audit.ap_invoices
WHERE amount_usd >= 5000
  AND (amount_usd % 1000) = 0
  AND DATENAME(WEEKDAY, invoice_date) IN ('Saturday', 'Sunday')
ORDER BY amount_usd DESC;
GO

-- 4. Inventory Stockout & Dead-Stock Cash Trap (Operational Risk Bonus)
DECLARE @AsOf DATE = '2026-12-20';
SELECT
    sku_id,
    sku_name,
    warehouse,
    qty_on_hand,
    avg_daily_demand,
    lead_time_days,
    ROUND(qty_on_hand / NULLIF(avg_daily_demand, 0), 1) AS days_of_supply,
    ROUND((avg_daily_demand * lead_time_days) + safety_stock_qty, 0) AS reorder_point,
    ROUND(qty_on_hand * unit_cost_usd, 2) AS stock_value_usd,
    CASE
        WHEN qty_on_hand <= (avg_daily_demand * lead_time_days) + safety_stock_qty
             AND DATEDIFF(DAY, last_sale_date, @AsOf) < 90
            THEN 'STOCKOUT RISK — Reorder Now'
        WHEN DATEDIFF(DAY, last_sale_date, @AsOf) >= 120
            THEN 'DEAD STOCK — Cash Trapped'
        ELSE 'Healthy'
    END AS inventory_status
FROM analytics.inventory_sku
WHERE (qty_on_hand <= (avg_daily_demand * lead_time_days) + safety_stock_qty AND DATEDIFF(DAY, last_sale_date, @AsOf) < 90)
   OR DATEDIFF(DAY, last_sale_date, @AsOf) >= 120
ORDER BY stock_value_usd DESC;
GO
