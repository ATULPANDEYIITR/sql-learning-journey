/*
    ANALYTICAL SQL
    Cohort Analysis, Retention, Conversion Rates and Segmentation

    Database: PostgreSQL 14+
    Execute using psql:
        psql -U postgres -d analytics_db -f analytics.sql

    This script is transaction-safe and repeatable.
*/

BEGIN;

-- ============================================================
-- 1. DATABASE STRUCTURE
-- ============================================================

CREATE TABLE IF NOT EXISTS users (
    user_id BIGINT PRIMARY KEY,
    signup_date DATE NOT NULL,
    country VARCHAR(100) NOT NULL,
    acquisition_channel VARCHAR(50) NOT NULL,
    device_type VARCHAR(30) NOT NULL,

    CONSTRAINT valid_user_id CHECK (user_id > 0),
    CONSTRAINT valid_country CHECK (length(trim(country)) > 0),
    CONSTRAINT valid_channel CHECK (
        length(trim(acquisition_channel)) > 0
    ),
    CONSTRAINT valid_device CHECK (
        length(trim(device_type)) > 0
    )
);

CREATE TABLE IF NOT EXISTS events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(user_id)
        ON DELETE CASCADE,
    event_type VARCHAR(30) NOT NULL,
    event_date DATE NOT NULL,
    revenue NUMERIC(14, 2) NOT NULL DEFAULT 0,

    CONSTRAINT valid_event_type CHECK (
        event_type IN ('signup', 'active', 'purchase')
    ),
    CONSTRAINT valid_revenue CHECK (revenue >= 0)
);

CREATE INDEX IF NOT EXISTS idx_events_user_date
    ON events(user_id, event_date);

CREATE INDEX IF NOT EXISTS idx_events_type_date
    ON events(event_type, event_date);

CREATE INDEX IF NOT EXISTS idx_users_signup_date
    ON users(signup_date);

CREATE INDEX IF NOT EXISTS idx_users_channel
    ON users(acquisition_channel);

-- ============================================================
-- 2. SAMPLE DATA
-- ============================================================

INSERT INTO users (
    user_id,
    signup_date,
    country,
    acquisition_channel,
    device_type
)
VALUES
    (1, '2026-01-01', 'India', 'Organic', 'Mobile'),
    (2, '2026-01-01', 'USA', 'Paid', 'Desktop'),
    (3, '2026-01-02', 'India', 'Referral', 'Mobile'),
    (4, '2026-01-02', 'UK', 'Organic', 'Desktop'),
    (5, '2026-01-03', 'USA', 'Paid', 'Mobile'),
    (6, '2026-01-03', 'India', 'Organic', 'Desktop'),
    (7, '2026-01-04', 'UK', 'Referral', 'Mobile'),
    (8, '2026-01-04', 'India', 'Paid', 'Mobile')
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO events (
    user_id,
    event_type,
    event_date,
    revenue
)
SELECT
    sample.user_id,
    sample.event_type,
    sample.event_date::DATE,
    sample.revenue
FROM (
    VALUES
        (1, 'signup',   '2026-01-01', 0.00),
        (1, 'active',   '2026-01-01', 0.00),
        (1, 'active',   '2026-01-02', 0.00),
        (1, 'purchase', '2026-01-03', 120.00),

        (2, 'signup',   '2026-01-01', 0.00),
        (2, 'active',   '2026-01-01', 0.00),
        (2, 'purchase', '2026-01-02', 200.00),

        (3, 'signup',   '2026-01-02', 0.00),
        (3, 'active',   '2026-01-02', 0.00),
        (3, 'active',   '2026-01-03', 0.00),
        (3, 'purchase', '2026-01-04', 80.00),

        (4, 'signup',   '2026-01-02', 0.00),
        (4, 'active',   '2026-01-03', 0.00),

        (5, 'signup',   '2026-01-03', 0.00),
        (5, 'active',   '2026-01-03', 0.00),
        (5, 'purchase', '2026-01-05', 150.00),

        (6, 'signup',   '2026-01-03', 0.00),
        (6, 'active',   '2026-01-04', 0.00),

        (7, 'signup',   '2026-01-04', 0.00),
        (7, 'active',   '2026-01-04', 0.00),

        (8, 'signup',   '2026-01-04', 0.00),
        (8, 'active',   '2026-01-05', 0.00),
        (8, 'purchase', '2026-01-06', 300.00)
) AS sample(user_id, event_type, event_date, revenue)
WHERE NOT EXISTS (
    SELECT 1
    FROM events existing
    WHERE existing.user_id = sample.user_id
      AND existing.event_type = sample.event_type
      AND existing.event_date = sample.event_date::DATE
);

-- ============================================================
-- 3. DATA QUALITY CHECKS
-- ============================================================

DO $$
DECLARE
    invalid_count BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO invalid_count
    FROM events e
    LEFT JOIN users u ON u.user_id = e.user_id
    WHERE u.user_id IS NULL
       OR e.event_date IS NULL
       OR e.revenue < 0;

    IF invalid_count > 0 THEN
        RAISE EXCEPTION
            'Data validation failed: % invalid events',
            invalid_count;
    END IF;
END $$;

-- ============================================================
-- 4. MONTHLY COHORT ANALYSIS
-- ============================================================

CREATE OR REPLACE VIEW monthly_cohort_analysis AS
WITH user_cohorts AS (
    SELECT
        user_id,
        DATE_TRUNC('month', signup_date)::DATE AS cohort_month
    FROM users
),
monthly_activity AS (
    SELECT DISTINCT
        user_id,
        DATE_TRUNC('month', event_date)::DATE AS activity_month
    FROM events
    WHERE event_type = 'active'
),
cohort_sizes AS (
    SELECT
        cohort_month,
        COUNT(*) AS cohort_size
    FROM user_cohorts
    GROUP BY cohort_month
),
cohort_activity AS (
    SELECT
        c.cohort_month,
        (
            EXTRACT(YEAR FROM AGE(
                a.activity_month,
                c.cohort_month
            )) * 12
            +
            EXTRACT(MONTH FROM AGE(
                a.activity_month,
                c.cohort_month
            ))
        )::INTEGER AS cohort_period,
        COUNT(DISTINCT a.user_id) AS retained_users
    FROM user_cohorts c
    JOIN monthly_activity a
        ON a.user_id = c.user_id
    WHERE a.activity_month >= c.cohort_month
    GROUP BY c.cohort_month, cohort_period
)
SELECT
    a.cohort_month,
    a.cohort_period,
    s.cohort_size,
    a.retained_users,
    ROUND(
        100.0 * a.retained_users
        / NULLIF(s.cohort_size, 0),
        2
    ) AS retention_percentage
FROM cohort_activity a
JOIN cohort_sizes s USING (cohort_month);

SELECT *
FROM monthly_cohort_analysis
ORDER BY cohort_month, cohort_period;

-- ============================================================
-- 5. DAILY RETENTION ANALYSIS
-- ============================================================

CREATE OR REPLACE VIEW daily_retention_analysis AS
WITH first_activity AS (
    SELECT
        user_id,
        MIN(event_date) AS cohort_date
    FROM events
    WHERE event_type = 'active'
    GROUP BY user_id
),
cohort_sizes AS (
    SELECT
        cohort_date,
        COUNT(*) AS cohort_size
    FROM first_activity
    GROUP BY cohort_date
),
daily_activity AS (
    SELECT DISTINCT
        user_id,
        event_date
    FROM events
    WHERE event_type = 'active'
),
retained_users AS (
    SELECT
        f.cohort_date,
        (a.event_date - f.cohort_date)::INTEGER AS day_number,
        COUNT(DISTINCT a.user_id) AS active_users
    FROM first_activity f
    JOIN daily_activity a
        ON a.user_id = f.user_id
    WHERE a.event_date >= f.cohort_date
    GROUP BY f.cohort_date, day_number
)
SELECT
    r.cohort_date,
    r.day_number,
    s.cohort_size,
    r.active_users,
    ROUND(
        100.0 * r.active_users / NULLIF(s.cohort_size, 0),
        2
    ) AS retention_percentage
FROM retained_users r
JOIN cohort_sizes s USING (cohort_date);

SELECT *
FROM daily_retention_analysis
ORDER BY cohort_date, day_number;

-- ============================================================
-- 6. CONVERSION FUNNEL ANALYSIS
-- ============================================================

CREATE OR REPLACE VIEW conversion_funnel_analysis AS
WITH user_funnel AS (
    SELECT
        u.user_id,
        BOOL_OR(e.event_type = 'signup') AS signed_up,
        BOOL_OR(e.event_type = 'active') AS activated,
        BOOL_OR(e.event_type = 'purchase') AS purchased
    FROM users u
    LEFT JOIN events e ON e.user_id = u.user_id
    GROUP BY u.user_id
),
totals AS (
    SELECT
        COUNT(*) AS total_users,
        COUNT(*) FILTER (WHERE signed_up) AS signups,
        COUNT(*) FILTER (WHERE activated) AS activated_users,
        COUNT(*) FILTER (WHERE purchased) AS purchasing_users
    FROM user_funnel
)
SELECT
    total_users,
    signups,
    activated_users,
    purchasing_users,

    ROUND(
        100.0 * activated_users / NULLIF(signups, 0),
        2
    ) AS signup_to_activation_percentage,

    ROUND(
        100.0 * purchasing_users / NULLIF(signups, 0),
        2
    ) AS signup_to_purchase_percentage,

    ROUND(
        100.0 * purchasing_users / NULLIF(activated_users, 0),
        2
    ) AS activation_to_purchase_percentage
FROM totals;

SELECT *
FROM conversion_funnel_analysis;

-- ============================================================
-- 7. ACQUISITION CHANNEL SEGMENTATION
-- ============================================================

CREATE OR REPLACE VIEW acquisition_channel_segmentation AS
WITH user_metrics AS (
    SELECT
        u.user_id,
        u.acquisition_channel,
        COUNT(e.event_id) FILTER (
            WHERE e.event_type = 'active'
        ) AS activity_events,
        COUNT(e.event_id) FILTER (
            WHERE e.event_type = 'purchase'
        ) AS purchases,
        COALESCE(
            SUM(e.revenue) FILTER (
                WHERE e.event_type = 'purchase'
            ),
            0
        ) AS revenue
    FROM users u
    LEFT JOIN events e ON e.user_id = u.user_id
    GROUP BY u.user_id, u.acquisition_channel
)
SELECT
    acquisition_channel,
    COUNT(*) AS users,
    SUM(purchases) AS purchases,
    SUM(activity_events) AS activity_events,
    SUM(revenue) AS total_revenue,
    ROUND(
        SUM(revenue) / NULLIF(COUNT(*), 0),
        2
    ) AS revenue_per_user,
    ROUND(
        AVG(activity_events),
        2
    ) AS average_activity_events
FROM user_metrics
GROUP BY acquisition_channel;

SELECT *
FROM acquisition_channel_segmentation
ORDER BY total_revenue DESC;

-- ============================================================
-- 8. CUSTOMER VALUE SEGMENTATION
-- ============================================================

CREATE OR REPLACE VIEW customer_value_segmentation AS
WITH user_revenue AS (
    SELECT
        u.user_id,
        u.country,
        u.device_type,
        COALESCE(
            SUM(e.revenue) FILTER (
                WHERE e.event_type = 'purchase'
            ),
            0
        ) AS total_revenue
    FROM users u
    LEFT JOIN events e ON e.user_id = u.user_id
    GROUP BY
        u.user_id,
        u.country,
        u.device_type
)
SELECT
    user_id,
    country,
    device_type,
    total_revenue,
    CASE
        WHEN total_revenue >= 200 THEN 'High Value'
        WHEN total_revenue >= 100 THEN 'Medium Value'
        ELSE 'Low Value'
    END AS customer_segment
FROM user_revenue;

SELECT *
FROM customer_value_segmentation
ORDER BY total_revenue DESC, user_id;

-- ============================================================
-- 9. COUNTRY AND DEVICE SEGMENTATION
-- ============================================================

SELECT
    country,
    device_type,
    COUNT(DISTINCT u.user_id) AS users,
    COUNT(DISTINCT e.user_id) FILTER (
        WHERE e.event_type = 'purchase'
    ) AS purchasing_users,
    COALESCE(
        SUM(e.revenue) FILTER (
            WHERE e.event_type = 'purchase'
        ),
        0
    ) AS revenue,
    ROUND(
        COALESCE(
            SUM(e.revenue) FILTER (
                WHERE e.event_type = 'purchase'
            ),
            0
        ) / NULLIF(COUNT(DISTINCT u.user_id), 0),
        2
    ) AS revenue_per_user
FROM users u
LEFT JOIN events e ON e.user_id = u.user_id
GROUP BY country, device_type
ORDER BY revenue DESC;

-- ============================================================
-- 10. WINDOW FUNCTION: RUNNING REVENUE
-- ============================================================

WITH daily_revenue AS (
    SELECT
        event_date,
        SUM(revenue) AS revenue
    FROM events
    WHERE event_type = 'purchase'
    GROUP BY event_date
)
SELECT
    event_date,
    revenue,
    SUM(revenue) OVER (
        ORDER BY event_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS cumulative_revenue,
    AVG(revenue) OVER (
        ORDER BY event_date
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ) AS rolling_three_day_average
FROM daily_revenue
ORDER BY event_date;

-- ============================================================
-- 11. PERFORMANCE AND QUERY PLAN
-- ============================================================

ANALYZE users;
ANALYZE events;

EXPLAIN
SELECT
    user_id,
    COUNT(*) AS activity_count
FROM events
WHERE event_type = 'active'
GROUP BY user_id;

-- ============================================================
-- 12. TRANSACTION COMPLETION
-- ============================================================

COMMIT;
