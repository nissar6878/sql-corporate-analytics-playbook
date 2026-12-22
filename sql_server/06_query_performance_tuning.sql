/* ============================================================================
   06_query_performance_tuning.sql
   Corporate Problem : Executive dashboards time out on multi-million-row
                       fact tables due to non-SARGable predicates, SELECT *,
                       correlated subqueries, and missing covering indexes.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

/* --- PATTERN 1: Non-SARGable Date Filter -> Index Seek Range Scan --- */

-- ❌ BEFORE (Forces full table/index SCAN — cannot seek index on order_date)
SELECT order_id, customer_id, net_amount_usd
FROM analytics.orders
WHERE YEAR(order_date) = 2026
  AND MONTH(order_date) = 10;

-- ✅ AFTER (SARGable half-open range -> uses ix_orders_completed_date SEEK)
SELECT order_id, customer_id, net_amount_usd
FROM analytics.orders
WHERE order_status = 'Completed'
  AND order_date >= '2026-10-01'
  AND order_date <  '2026-11-01';


/* --- PATTERN 2: Correlated Subquery -> Single-Pass Window Function --- */

-- ❌ BEFORE (Executes inner aggregation repeatedly per row)
SELECT
    o.order_id,
    o.customer_id,
    o.net_amount_usd,
    (SELECT SUM(o2.net_amount_usd)
     FROM analytics.orders o2
     WHERE o2.customer_id = o.customer_id
       AND o2.order_status = 'Completed') AS cust_total_rev
FROM analytics.orders o
WHERE o.order_status = 'Completed';

-- ✅ AFTER (One pass using SUM() OVER)
SELECT
    o.order_id,
    o.customer_id,
    o.net_amount_usd,
    SUM(o.net_amount_usd) OVER (PARTITION BY o.customer_id) AS cust_total_rev
FROM analytics.orders o
WHERE o.order_status = 'Completed';


/* --- PATTERN 3: Production DMV Diagnostic — Top 10 Slowest Cached Queries --- */
SELECT TOP 10
    qs.execution_count,
    CAST(qs.total_elapsed_time / 1000.0 AS DECIMAL(18,2))              AS total_ms,
    CAST((qs.total_elapsed_time / qs.execution_count) / 1000.0 AS DECIMAL(18,2)) AS avg_ms,
    qs.total_logical_reads,
    SUBSTRING(
        st.text,
        (qs.statement_start_offset / 2) + 1,
        ((CASE qs.statement_end_offset
              WHEN -1 THEN DATALENGTH(st.text)
              ELSE qs.statement_end_offset
          END - qs.statement_start_offset) / 2) + 1
    ) AS query_text
FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
ORDER BY avg_ms DESC;


/* --- PATTERN 4: Missing Index Recommendations DMV --- */
SELECT TOP 10
    OBJECT_NAME(mid.object_id, mid.database_id) AS table_name,
    migs.avg_user_impact,
    migs.user_seeks,
    mid.equality_columns,
    mid.inequality_columns,
    mid.included_columns
FROM sys.dm_db_missing_index_group_stats migs
INNER JOIN sys.dm_db_missing_index_groups mig  ON mig.index_group_handle = migs.group_handle
INNER JOIN sys.dm_db_missing_index_details mid ON mid.index_handle = mig.index_handle
WHERE mid.database_id = DB_ID()
ORDER BY migs.avg_user_impact * migs.user_seeks DESC;
GO
