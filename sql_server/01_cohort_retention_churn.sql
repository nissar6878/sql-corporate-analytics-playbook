/* ============================================================================
   01_cohort_retention_churn.sql
   Corporate Problem : Leadership sees total revenue growing but suspects new
                       customers are quietly churning within 2–4 months.
   SQL Techniques    : CTEs, DATEDIFF month indexing, conditional aggregation,
                       retention matrix %, inactive churn flagging.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

-- A. Monthly Cohort Retention Matrix (Months 0..5 after signup)
WITH CustomerCohort AS (
    SELECT
        customer_id,
        DATEFROMPARTS(YEAR(signup_date), MONTH(signup_date), 1) AS cohort_month
    FROM analytics.customers
),
OrderActivity AS (
    SELECT DISTINCT
        o.customer_id,
        cc.cohort_month,
        DATEDIFF(
            MONTH,
            cc.cohort_month,
            DATEFROMPARTS(YEAR(o.order_date), MONTH(o.order_date), 1)
        ) AS month_number
    FROM analytics.orders o
    INNER JOIN CustomerCohort cc ON cc.customer_id = o.customer_id
    WHERE o.order_status = 'Completed'
),
CohortSizes AS (
    SELECT
        cohort_month,
        COUNT(DISTINCT customer_id) AS cohort_customers
    FROM CustomerCohort
    GROUP BY cohort_month
)
SELECT
    FORMAT(cs.cohort_month, 'yyyy-MM')                                        AS cohort_month,
    cs.cohort_customers,
    COUNT(DISTINCT CASE WHEN oa.month_number = 0 THEN oa.customer_id END)     AS m0_active,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN oa.month_number = 1 THEN oa.customer_id END) / NULLIF(cs.cohort_customers, 0), 1) AS m1_ret_pct,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN oa.month_number = 2 THEN oa.customer_id END) / NULLIF(cs.cohort_customers, 0), 1) AS m2_ret_pct,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN oa.month_number = 3 THEN oa.customer_id END) / NULLIF(cs.cohort_customers, 0), 1) AS m3_ret_pct,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN oa.month_number = 4 THEN oa.customer_id END) / NULLIF(cs.cohort_customers, 0), 1) AS m4_ret_pct,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN oa.month_number = 5 THEN oa.customer_id END) / NULLIF(cs.cohort_customers, 0), 1) AS m5_ret_pct
FROM CohortSizes cs
LEFT JOIN OrderActivity oa ON oa.cohort_month = cs.cohort_month
GROUP BY cs.cohort_month, cs.cohort_customers
ORDER BY cs.cohort_month;
GO

-- B. Early Churn / Dormant Account Alert List (> 120 days since last order)
DECLARE @AsOfDate DATE = '2026-12-20';

SELECT
    c.customer_id,
    c.customer_name,
    c.customer_tier,
    c.region,
    MAX(o.order_date)                                  AS last_completed_order,
    DATEDIFF(DAY, MAX(o.order_date), @AsOfDate)        AS days_inactive,
    COUNT(o.order_id)                                  AS lifetime_orders,
    SUM(o.net_amount_usd)                              AS lifetime_revenue_usd,
    CASE
        WHEN DATEDIFF(DAY, MAX(o.order_date), @AsOfDate) >= 180 THEN 'Churned (180+ d)'
        WHEN DATEDIFF(DAY, MAX(o.order_date), @AsOfDate) >= 120 THEN 'High Churn Risk (120-179 d)'
        ELSE 'Active'
    END AS churn_status
FROM analytics.customers c
LEFT JOIN analytics.orders o
    ON o.customer_id = c.customer_id
   AND o.order_status = 'Completed'
GROUP BY c.customer_id, c.customer_name, c.customer_tier, c.region
HAVING MAX(o.order_date) IS NULL
    OR DATEDIFF(DAY, MAX(o.order_date), @AsOfDate) >= 120
ORDER BY lifetime_revenue_usd DESC;
GO
