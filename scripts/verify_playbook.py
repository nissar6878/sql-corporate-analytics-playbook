#!/usr/bin/env python3
"""Loads CSV datasets into in-memory SQLite and executes real SQL checks
for every corporate analytics problem in the playbook."""
from __future__ import annotations

import csv
import sqlite3
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"


def load_csv(conn: sqlite3.Connection, table: str, csv_name: str, num_cols: set[str]) -> int:
    path = DATA / csv_name
    if not path.is_file():
        raise FileNotFoundError(path)
    with path.open(encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        rows = list(reader)
        if not rows:
            raise ValueError(f"Empty CSV: {csv_name}")
        cols = list(rows[0].keys())
    col_defs = ", ".join(f'"{c}" {"REAL" if c in num_cols else "TEXT"}' for c in cols)
    conn.execute(f'CREATE TABLE "{table}" ({col_defs})')
    placeholders = ", ".join("?" for _ in cols)
    values = [
        [float(r[c]) if c in num_cols else r[c] for c in cols]
        for r in rows
    ]
    conn.executemany(f'INSERT INTO "{table}" VALUES ({placeholders})', values)
    return len(rows)


def main() -> None:
    conn = sqlite3.connect(":memory:")
    c_n = load_csv(conn, "customers", "customers.csv", {"credit_limit_usd", "is_active"})
    o_n = load_csv(conn, "orders", "orders.csv", {"gross_amount_usd", "discount_pct", "net_amount_usd", "cost_amount_usd"})
    a_n = load_csv(conn, "ap_invoices", "ap_invoices.csv", {"amount_usd"})
    i_n = load_csv(conn, "inventory_sku", "inventory_sku.csv", {"unit_cost_usd", "qty_on_hand", "avg_daily_demand", "lead_time_days", "safety_stock_qty"})
    print(f"Loaded SQLite tables: customers={c_n}, orders={o_n}, ap_invoices={a_n}, inventory_sku={i_n}")

    assert c_n == 120 and o_n == 2400 and a_n == 500 and i_n == 80, "Unexpected row count"

    # 1. Completed revenue check
    comp_cnt, net_rev, profit = conn.execute("""
        SELECT COUNT(*), ROUND(SUM(net_amount_usd), 2), ROUND(SUM(net_amount_usd - cost_amount_usd), 2)
        FROM orders WHERE order_status = 'Completed'
    """).fetchone()
    print(f"Completed Orders={comp_cnt}, NetRev=${net_rev:,.2f}, GrossProfit=${profit:,.2f}")
    assert comp_cnt > 1500 and net_rev > 0

    # 2. Churned / inactive accounts (>120 days since last completed order as of 2026-12-20)
    churn_cnt = conn.execute("""
        WITH LastOrd AS (
            SELECT c.customer_id, MAX(o.order_date) AS last_dt
            FROM customers c
            LEFT JOIN orders o ON o.customer_id = c.customer_id AND o.order_status = 'Completed'
            GROUP BY c.customer_id
        )
        SELECT COUNT(*) FROM LastOrd
        WHERE last_dt IS NULL OR (julianday('2026-12-20') - julianday(last_dt)) >= 120
    """).fetchone()[0]
    print(f"Dormant/Churned Accounts (120+ d)={churn_cnt}")
    assert churn_cnt > 0

    # 3. RFM segmentation check (NTILE(5))
    rfm_rows = conn.execute("""
        WITH M AS (
            SELECT
                c.customer_id,
                (julianday('2026-12-20') - julianday(MAX(o.order_date))) AS recency,
                COUNT(DISTINCT o.order_id) AS freq,
                SUM(o.net_amount_usd) AS mon
            FROM customers c
            INNER JOIN orders o ON o.customer_id = c.customer_id AND o.order_status = 'Completed'
            GROUP BY c.customer_id
        ),
        S AS (
            SELECT *,
                NTILE(5) OVER (ORDER BY recency DESC) AS r,
                NTILE(5) OVER (ORDER BY freq ASC)     AS f,
                NTILE(5) OVER (ORDER BY mon ASC)      AS m
            FROM M
        )
        SELECT
            CASE
                WHEN r >= 4 AND f >= 4 AND m >= 4 THEN 'Champions'
                WHEN r >= 3 AND f >= 3 AND m >= 3 THEN 'Loyal Customers'
                WHEN r <= 2 AND m >= 4            THEN 'At-Risk High Value'
                WHEN r >= 4 AND f <= 2            THEN 'Recent / Promising'
                WHEN r <= 2 AND f <= 2            THEN 'Hibernating / Lost'
                ELSE 'Needs Attention'
            END AS seg,
            COUNT(*)
        FROM S GROUP BY seg
    """).fetchall()
    print("RFM Segments:", dict(rfm_rows))
    assert sum(v for _, v in rfm_rows) >= 100

    # 4. AP Fraud: Exact duplicates
    dup_cnt, dup_amt = conn.execute("""
        WITH R AS (
            SELECT *, ROW_NUMBER() OVER (
                PARTITION BY vendor_id, invoice_number, amount_usd
                ORDER BY invoice_date, ap_invoice_id
            ) AS rk FROM ap_invoices
        )
        SELECT COUNT(*), ROUND(COALESCE(SUM(amount_usd), 0), 2) FROM R WHERE rk > 1
    """).fetchone()
    print(f"Exact Duplicate AP Invoices={dup_cnt}, Exposure=${dup_amt:,.2f}")
    assert dup_cnt == 10, f"Expected 10 exact duplicates, got {dup_cnt}"

    # 5. AP Fraud: Split-PO evasion pairs
    split_cnt, split_amt = conn.execute("""
        SELECT COUNT(*), ROUND(COALESCE(SUM(a.amount_usd + b.amount_usd), 0), 2)
        FROM ap_invoices a
        INNER JOIN ap_invoices b
            ON a.vendor_id = b.vendor_id
           AND a.approver_id = b.approver_id
           AND a.ap_invoice_id < b.ap_invoice_id
           AND ABS(julianday(a.invoice_date) - julianday(b.invoice_date)) <= 1
        WHERE a.amount_usd BETWEEN 5000 AND 9999.99
          AND b.amount_usd BETWEEN 5000 AND 9999.99
          AND (a.amount_usd + b.amount_usd) >= 10000
    """).fetchone()
    print(f"Split-PO Pairs={split_cnt}, Combined=${split_amt:,.2f}")
    assert split_cnt >= 6, f"Expected >= 6 split pairs, got {split_cnt}"

    # 6. AP Fraud: Round-dollar weekend invoices
    wkd_cnt, wkd_amt = conn.execute("""
        SELECT COUNT(*), ROUND(COALESCE(SUM(amount_usd), 0), 2)
        FROM ap_invoices
        WHERE amount_usd >= 5000
          AND CAST(amount_usd AS INT) = amount_usd
          AND (CAST(amount_usd AS INT) % 1000) = 0
          AND strftime('%w', invoice_date) IN ('0', '6')
    """).fetchone()
    print(f"Round-Dollar Weekend Invoices={wkd_cnt}, Exposure=${wkd_amt:,.2f}")
    assert wkd_cnt == 8, f"Expected 8 weekend round invoices, got {wkd_cnt}"

    # 7. Inventory stockout & dead stock
    stockout_cnt = conn.execute("""
        SELECT COUNT(*) FROM inventory_sku
        WHERE qty_on_hand <= (avg_daily_demand * lead_time_days) + safety_stock_qty
          AND (julianday('2026-12-20') - julianday(last_sale_date)) < 90
    """).fetchone()[0]
    dead_cnt, dead_val = conn.execute("""
        SELECT COUNT(*), ROUND(SUM(qty_on_hand * unit_cost_usd), 2)
        FROM inventory_sku
        WHERE (julianday('2026-12-20') - julianday(last_sale_date)) >= 120
    """).fetchone()
    print(f"Inventory Stockout Risk={stockout_cnt} SKUs, Dead Stock={dead_cnt} SKUs (${dead_val:,.2f})")
    assert stockout_cnt > 0 and dead_cnt > 0

    # 8. Verify all 7 SQL Server scripts exist & are non-empty
    sql_files = sorted((ROOT / "sql_server").glob("*.sql"))
    assert len(sql_files) == 7, f"Expected 7 SQL files, found {len(sql_files)}"
    for sf in sql_files:
        assert sf.stat().st_size > 1000, f"SQL script too small: {sf.name}"

    # 9. Validate SVG XML
    for svg in sorted((ROOT / "docs" / "images").glob("*.svg")):
        ET.parse(svg)

    print("ALL SQL PLAYBOOK VERIFICATION CHECKS PASSED!")


if __name__ == "__main__":
    main()
