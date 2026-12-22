/* ============================================================================
   02_rfm_customer_segmentation.sql
   Corporate Problem : Sales and Marketing spend equal effort across low-margin
                       one-time buyers and high-value VIP accounts.
   SQL Techniques    : NTILE(5) window quintiles, CTE chaining, dynamic action
                       segment classification.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

DECLARE @AsOfDate DATE = '2026-12-20';

WITH CustomerMetrics AS (
    SELECT
        c.customer_id,
        c.customer_name,
        c.customer_tier,
        c.region,
        DATEDIFF(DAY, MAX(o.order_date), @AsOfDate) AS recency_days,
        COUNT(DISTINCT o.order_id)                  AS frequency_orders,
        SUM(o.net_amount_usd)                       AS monetary_usd
    FROM analytics.customers c
    INNER JOIN analytics.orders o
        ON o.customer_id = c.customer_id
       AND o.order_status = 'Completed'
    GROUP BY c.customer_id, c.customer_name, c.customer_tier, c.region
),
Scored AS (
    SELECT
        *,
        -- Lower recency_days is BETTER -> ORDER BY DESC assigns 5 to most recent
        NTILE(5) OVER (ORDER BY recency_days DESC)   AS r_score,
        NTILE(5) OVER (ORDER BY frequency_orders ASC) AS f_score,
        NTILE(5) OVER (ORDER BY monetary_usd ASC)    AS m_score
    FROM CustomerMetrics
),
Segmented AS (
    SELECT
        *,
        CONCAT(r_score, f_score, m_score) AS rfm_code,
        CASE
            WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Loyal Customers'
            WHEN r_score <= 2 AND m_score >= 4                  THEN 'At-Risk High Value'
            WHEN r_score >= 4 AND f_score <= 2                  THEN 'Recent / Promising'
            WHEN r_score <= 2 AND f_score <= 2                  THEN 'Hibernating / Lost'
            ELSE 'Needs Attention'
        END AS rfm_segment
    FROM Scored
)
-- Executive Segment Summary
SELECT
    rfm_segment,
    COUNT(*)                            AS customer_count,
    ROUND(AVG(recency_days * 1.0), 1)   AS avg_recency_days,
    ROUND(AVG(frequency_orders * 1.0), 1) AS avg_orders,
    SUM(monetary_usd)                   AS total_revenue_usd,
    ROUND(100.0 * SUM(monetary_usd) / SUM(SUM(monetary_usd)) OVER (), 1) AS rev_share_pct
FROM Segmented
GROUP BY rfm_segment
ORDER BY total_revenue_usd DESC;
GO
