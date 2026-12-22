# SQL Server Query Performance Tuning Checklist

Quick reference guide used in production code reviews and technical interviews:

| Anti-Pattern | Why It Hurts | Enterprise Fix |
| :--- | :--- | :--- |
| `WHERE YEAR(order_date) = 2026` | Non-SARGable function blocks B-tree index seek | `WHERE order_date >= '2026-01-01' AND order_date < '2027-01-01'` |
| `SELECT * FROM large_fact` | Breaks covering indexes & wastes I/O + memory | Select only required columns + use `INCLUDE (...)` |
| Correlated subquery per row | Re-evaluates inner query thousands/millions of times | Rewrite using `SUM() OVER`, `LAG`, or pre-aggregated CTE |
| Row-by-row `CURSOR` updates | High transaction log overhead & locking | Set-based `UPDATE ... FROM` or `MERGE` inside batch transactions |
| Unindexed foreign keys / filters | Causes costly Table Scans & Key Lookups | Filtered covering index (`WHERE order_status = 'Completed'`) |
| Blindly trusting execution time | Cache state hides logical read cost | Measure `SET STATISTICS IO, TIME ON` & inspect Actual Execution Plan |
