/* ============================================================================
   03_financial_variance_yoy_mom.sql
   Corporate Problem : CFO requires monthly revenue variance (MoM & YoY),
                       cumulative YTD totals, gross margin %, and rolling
                       3-month run rate from a single auditable SQL query.
   SQL Techniques    : LAG with offsets (1 and 12), rolling window frames
                       (ROWS BETWEEN), running YTD SUM() OVER, variance alerts.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

WITH MonthlyRev AS (
    SELECT
        YEAR(order_date)                                       AS yr,
        MONTH(order_date)                                      AS mo,
        DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1)  AS month_start,
        COUNT(DISTINCT order_id)                               AS completed_orders,
        SUM(net_amount_usd)                                    AS net_revenue_usd,
        SUM(net_amount_usd - cost_amount_usd)                  AS gross_profit_usd
    FROM analytics.orders
    WHERE order_status = 'Completed'
    GROUP BY YEAR(order_date), MONTH(order_date)
),
WithVariance AS (
    SELECT
        FORMAT(month_start, 'yyyy-MM')                                    AS year_month,
        yr,
        mo,
        completed_orders,
        net_revenue_usd,
        ROUND(100.0 * gross_profit_usd / NULLIF(net_revenue_usd, 0), 2)   AS gross_margin_pct,
        LAG(net_revenue_usd, 1)  OVER (ORDER BY month_start)              AS prev_month_rev,
        LAG(net_revenue_usd, 12) OVER (ORDER BY month_start)              AS prior_year_rev,
        SUM(net_revenue_usd)     OVER (PARTITION BY yr ORDER BY mo
                                       ROWS UNBOUNDED PRECEDING)          AS ytd_revenue_usd,
        ROUND(AVG(net_revenue_usd) OVER (ORDER BY month_start
                                         ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS rolling_3m_avg_rev
    FROM MonthlyRev
)
SELECT
    year_month,
    completed_orders,
    net_revenue_usd,
    gross_margin_pct,
    ROUND(100.0 * (net_revenue_usd - prev_month_rev) / NULLIF(prev_month_rev, 0), 2) AS mom_pct,
    ROUND(100.0 * (net_revenue_usd - prior_year_rev) / NULLIF(prior_year_rev, 0), 2) AS yoy_pct,
    ytd_revenue_usd,
    rolling_3m_avg_rev,
    CASE
        WHEN prior_year_rev IS NOT NULL AND net_revenue_usd < prior_year_rev * 0.90 THEN 'ALERT: >10% YoY Drop'
        WHEN prior_year_rev IS NOT NULL AND net_revenue_usd >= prior_year_rev * 1.15 THEN 'STRONG: >15% YoY Growth'
        ELSE 'Normal Variance'
    END AS variance_flag
FROM WithVariance
ORDER BY year_month;
GO
