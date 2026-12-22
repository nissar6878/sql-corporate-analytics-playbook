# SQL Corporate Analytics Playbook

![SQL Server](https://img.shields.io/badge/SQL%20Server-T--SQL-0F4C81?style=flat-square&logo=microsoftsqlserver&logoColor=white)
![Azure SQL](https://img.shields.io/badge/Azure%20SQL-Compatible-0078D4?style=flat-square&logo=microsoftazure&logoColor=white)
![CI Verified](https://img.shields.io/badge/Data%20%26%20SQL-CI%20Verified-059669?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-0EA5A4?style=flat-square)

A focused, production-style **SQL Server (T-SQL) portfolio repository** solving **6 real corporate analytics, internal audit, data engineering, and performance tuning problems**—backed by deterministic B2B datasets and automated CI verification using SQLite.

![SQL Corporate Analytics Playbook Overview](docs/images/sql_playbook_overview.svg)

---

## Verified Findings (Executed in CI Against Real CSV Data)

Every metric below is executed and asserted automatically by [`scripts/verify_playbook.py`](scripts/verify_playbook.py) in GitHub Actions:

| Problem Module | Corporate Risk / Question | Verified Finding |
| :--- | :--- | :--- |
| **`01_cohort_retention_churn.sql`** | Which accounts silently stopped buying? | **28 dormant/churned accounts** (120+ days inactive of 120) |
| **`02_rfm_customer_segmentation.sql`** | Where should Sales focus retention budget? | **6 dynamic RFM segments** using `NTILE(5)` scoring |
| **`03_financial_variance_yoy_mom.sql`** | Monthly YoY/MoM variance & YTD run rate | **`$13,576,341`** net revenue · **`$6,106,316`** gross profit (`45.0%` GM) |
| **`04_fraud_and_duplicate_detection.sql`** | Duplicate vendor payouts & split-PO evasion | **10 exact duplicates** (`$108,877`) · **6 split-PO pairs** (`$116,653`) · **8 weekend round-dollar** (`$86,000`) |
| **`04` (Bonus: Inventory Risk)** | Stockout exposure vs. trapped working capital | **49 SKUs** below reorder point · **8 dead-stock SKUs** (`$439,667` trapped) |
| **`05_scd_type2_customer_history.sql`** | Preserving customer tier/credit history | Atomic **SHA2_256 hash-diff SCD Type 2** stored procedure |
| **`06_query_performance_tuning.sql`** | Why dashboards time out on large tables | SARGable seeks, covering indexes, window refactors & **DMV diagnostics** |

---

## Repository Structure

```text
sql-corporate-analytics-playbook/
├── sql_server/
│   ├── 00_schema_and_indexes.sql            # DDL, constraints & filtered covering indexes
│   ├── 01_cohort_retention_churn.sql        # Retention matrix + 120+ day churn alerts
│   ├── 02_rfm_customer_segmentation.sql     # NTILE(5) RFM value segmentation
│   ├── 03_financial_variance_yoy_mom.sql    # LAG(1/12), running YTD, rolling 3M average
│   ├── 04_fraud_and_duplicate_detection.sql # Duplicate AP, split-PO, weekend round-dollar + inventory
│   ├── 05_scd_type2_customer_history.sql    # Atomic expire-and-insert SCD Type 2 SP
│   └── 06_query_performance_tuning.sql      # Before/after SARGability + DMV queries
├── data/
│   ├── generate_sql_datasets.ps1            # Deterministic generator (seed 20261223)
│   ├── customers.csv                        # 120 B2B accounts
│   ├── orders.csv                           # 2,400 orders (2024–2026)
│   ├── ap_invoices.csv                      # 500 AP invoices with embedded anomalies
│   └── inventory_sku.csv                    # 80 warehouse SKUs
├── docs/
│   ├── PERFORMANCE_TUNING_GUIDE.md
│   └── images/sql_playbook_overview.svg
├── scripts/verify_playbook.py               # Automated SQLite execution & assertion test
└── .github/workflows/ci.yml                 # GitHub Actions pipeline
```

---

## Quick Start

1. **SQL Server / Azure SQL:** Run `sql_server/00_schema_and_indexes.sql`, load `data/*.csv` into the matching tables, then execute `01` through `06` in SSMS or Azure Data Studio.
2. **Verify locally (zero SQL Server required):**
   ```bash
   python scripts/verify_playbook.py
   ```
   *(Loads all 4 CSVs into an in-memory SQLite database and runs SQL checks for every problem.)*

> **Note:** Synthetic corporate datasets were generated deterministically for reproducible portfolio demonstration. SQL Server T-SQL scripts are structured for SQL Server 2019+/Azure SQL; automated CI verifies equivalent analytical logic in SQLite.

---

## Related Portfolio Projects
- **[enterprise-o2c-revenue-leakage-sql-powerbi](https://github.com/nissar6878/enterprise-o2c-revenue-leakage-sql-powerbi)** — End-to-end real-time SQL Server & Power BI capstone
- **[power-platform-data-quality-governance](https://github.com/nissar6878/power-platform-data-quality-governance)** — Automated validation & governance pipeline

## Author
**Nissar F** — Senior BI Developer  
- GitHub: [@nissar6878](https://github.com/nissar6878)
- Resume: [nissar6878/Resume](https://github.com/nissar6878/Resume)

## License
Distributed under the [MIT License](LICENSE).
