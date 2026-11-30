-- ============================================================
-- POSTGRESQL STATISTICS
-- ANALYZE, PLANNER STATISTICS AND CARDINALITY ESTIMATION
-- ============================================================
--
-- Requirements:
-- PostgreSQL 14 or later.
--
-- Demonstrates:
-- 1. Table and column statistics.
-- 2. ANALYZE and automatic statistics maintenance.
-- 3. pg_class and pg_statistic inspection.
-- 4. pg_stats inspection.
-- 5. Null fractions and distinct-value estimates.
-- 6. Most Common Values and histograms.
-- 7. Extended statistics: dependencies, ndistinct and MCV.
-- 8. Cardinality estimation and EXPLAIN.
-- 9. Join estimation.
-- 10. Statistics targets.
-- 11. Statistics staleness and refresh.
-- 12. Query performance diagnostics.
--
-- Execute the script in a database where the executing role
-- has permission to create the schema and associated objects.
--
-- ============================================================
-- 1. SCHEMA AND RESET
-- ============================================================

DROP SCHEMA IF EXISTS pg_statistics_lab CASCADE;

CREATE SCHEMA pg_statistics_lab;

SET search_path TO pg_statistics_lab, public;

-- ============================================================
-- 2. DOMAIN TABLES
-- ============================================================

CREATE TABLE customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    region TEXT NOT NULL,

    customer_type TEXT NOT NULL,

    credit_limit NUMERIC(12, 2) NOT NULL,

    customer_score INTEGER,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT customers_region_check
        CHECK (
            region IN ('North', 'South', 'East', 'West')
        ),

    CONSTRAINT customers_type_check
        CHECK (
            customer_type IN ('Retail', 'Corporate')
        ),

    CONSTRAINT customers_credit_limit_check
        CHECK (credit_limit >= 0),

    CONSTRAINT customers_score_check
        CHECK (
            customer_score IS NULL OR
            customer_score BETWEEN 0 AND 100
        )
);

CREATE TABLE orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    customer_id BIGINT NOT NULL,

    amount NUMERIC(12, 2) NOT NULL,

    order_status TEXT NOT NULL,

    order_date DATE NOT NULL DEFAULT CURRENT_DATE,

    CONSTRAINT orders_customer_fk
        FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id),

    CONSTRAINT orders_amount_check
        CHECK (amount >= 0),

    CONSTRAINT orders_status_check
        CHECK (
            order_status IN (
                'Completed',
                'Pending',
                'Cancelled'
            )
        )
);

CREATE TABLE query_workload (
    workload_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    query_name TEXT NOT NULL UNIQUE,

    target_table TEXT NOT NULL,

    predicate_description TEXT NOT NULL,

    expected_frequency INTEGER NOT NULL DEFAULT 1,

    CONSTRAINT workload_frequency_check
        CHECK (expected_frequency > 0)
);

-- ============================================================
-- 3. INDEXES
-- ============================================================

-- Indexes support the actual access patterns.
-- They do not automatically improve every query.

CREATE INDEX idx_customers_region
    ON customers(region);

CREATE INDEX idx_customers_type
    ON customers(customer_type);

CREATE INDEX idx_customers_score
    ON customers(customer_score);

CREATE INDEX idx_orders_customer
    ON orders(customer_id);

CREATE INDEX idx_orders_status
    ON orders(order_status);

CREATE INDEX idx_orders_amount
    ON orders(amount);

CREATE INDEX idx_orders_date
    ON orders(order_date);

-- ============================================================
-- 4. SAMPLE DATA
-- ============================================================

INSERT INTO customers (
    region,
    customer_type,
    credit_limit,
    customer_score,
    created_at
)
SELECT
    CASE
        WHEN n % 4 = 0 THEN 'North'
        WHEN n % 4 = 1 THEN 'South'
        WHEN n % 4 = 2 THEN 'East'
        ELSE 'West'
    END,

    CASE
        WHEN n % 4 IN (0, 3) THEN 'Corporate'
        ELSE 'Retail'
    END,

    CASE
        WHEN n % 4 = 0 THEN 50000
        WHEN n % 4 = 1 THEN 10000
        WHEN n % 4 = 2 THEN 20000
        ELSE 30000
    END,

    CASE
        WHEN n % 10 = 0 THEN NULL
        ELSE n % 101
    END,

    TIMESTAMPTZ '2025-01-01 00:00:00+00'
        + n * INTERVAL '1 minute'

FROM generate_series(1, 1000) AS n;

INSERT INTO orders (
    customer_id,
    amount,
    order_status,
    order_date
)
SELECT
    ((n - 1) % 1000) + 1,

    ROUND(
        (
            100 +
            (n * 137.0) % 49900
        )::NUMERIC,
        2
    ),

    CASE
        WHEN n % 10 < 7 THEN 'Completed'
        WHEN n % 10 < 9 THEN 'Pending'
        ELSE 'Cancelled'
    END,

    DATE '2025-01-01' + (n % 365)

FROM generate_series(1, 5000) AS n;

INSERT INTO query_workload (
    query_name,
    target_table,
    predicate_description,
    expected_frequency
)
VALUES
(
    'customers_by_region',
    'customers',
    'region = North',
    100
),
(
    'customers_by_type',
    'customers',
    'customer_type = Corporate',
    80
),
(
    'orders_by_status',
    'orders',
    'order_status = Completed',
    150
),
(
    'high_value_orders',
    'orders',
    'amount > 25000',
    50
),
(
    'customer_order_join',
    'customers and orders',
    'customer_id equality join',
    200
);

-- ============================================================
-- 5. ANALYZE
-- ============================================================

-- ANALYZE samples table data and updates planner statistics.
-- It does not create indexes or change table contents.

ANALYZE customers;

ANALYZE orders;

ANALYZE query_workload;

-- A complete schema-level analysis can also be performed:
-- ANALYZE pg_statistics_lab;

-- ============================================================
-- 6. BASIC TABLE STATISTICS
-- ============================================================

-- pg_class contains relation-level estimates.
-- reltuples and relpages are estimates, not guaranteed exact values.

SELECT
    schemaname,
    relname AS table_name,
    n_live_tup AS live_row_estimate,
    n_dead_tup AS dead_row_estimate,
    last_analyze,
    last_autoanalyze,
    analyze_count,
    autoanalyze_count
FROM pg_stat_user_tables
WHERE schemaname = 'pg_statistics_lab'
ORDER BY relname;

SELECT
    c.relname AS table_name,
    c.reltuples AS estimated_rows,
    c.relpages AS estimated_pages,
    c.relkind
FROM pg_class c
JOIN pg_namespace n
    ON n.oid = c.relnamespace
WHERE n.nspname = 'pg_statistics_lab'
  AND c.relkind = 'r'
ORDER BY c.relname;

-- ============================================================
-- 7. COLUMN STATISTICS
-- ============================================================

-- pg_stats is the preferred readable statistics view.
-- Some columns may be unavailable for columns without suitable data.

SELECT
    tablename,
    attname AS column_name,
    null_frac,
    n_distinct,
    avg_width,
    correlation,
    most_common_vals,
    most_common_freqs,
    histogram_bounds
FROM pg_stats
WHERE schemaname = 'pg_statistics_lab'
  AND tablename IN ('customers', 'orders')
ORDER BY tablename, attname;

-- ============================================================
-- 8. INTERPRETING DISTINCT-VALUE ESTIMATES
-- ============================================================

-- Positive n_distinct values represent an estimated absolute
-- number of distinct values.
--
-- Negative n_distinct values represent a fraction of table rows.
-- For example, -1 indicates approximately one distinct value
-- per row.
--
-- The following query converts the estimate into an approximate
-- absolute distinct count.

SELECT
    tablename,
    attname,
    n_distinct,
    CASE
        WHEN n_distinct < 0
            THEN ROUND(
                ABS(n_distinct) *
                GREATEST(c.reltuples, 0)
            )
        ELSE ROUND(n_distinct)
    END AS estimated_distinct_values,
    null_frac
FROM pg_stats s
JOIN pg_class c
    ON c.relname = s.tablename
JOIN pg_namespace n
    ON n.oid = c.relnamespace
WHERE s.schemaname = 'pg_statistics_lab'
  AND n.nspname = 'pg_statistics_lab'
ORDER BY s.tablename, s.attname;

-- ============================================================
-- 9. ANALYZE STATISTICS TARGET
-- ============================================================

-- A higher target can provide more detailed MCV and histogram
-- information at the cost of additional ANALYZE work and storage.

ALTER TABLE customers
    ALTER COLUMN region SET STATISTICS 500;

ALTER TABLE customers
    ALTER COLUMN customer_type SET STATISTICS 500;

ALTER TABLE orders
    ALTER COLUMN amount SET STATISTICS 500;

ALTER TABLE orders
    ALTER COLUMN order_status SET STATISTICS 500;

ANALYZE customers;

ANALYZE orders;

SELECT
    tablename,
    attname,
    null_frac,
    n_distinct,
    most_common_vals,
    most_common_freqs
FROM pg_stats
WHERE schemaname = 'pg_statistics_lab'
  AND (
      (tablename = 'customers' AND
       attname IN ('region', 'customer_type'))
      OR
      (tablename = 'orders' AND
       attname IN ('amount', 'order_status'))
  )
ORDER BY tablename, attname;

-- ============================================================
-- 10. EXTENDED STATISTICS
-- ============================================================

-- Single-column statistics cannot fully describe relationships
-- between multiple columns.
--
-- The customer data deliberately correlates region and type.

CREATE STATISTICS customers_region_type_dependencies
    (dependencies)
ON region, customer_type
FROM customers;

CREATE STATISTICS customers_region_type_ndistinct
    (ndistinct)
ON region, customer_type
FROM customers;

CREATE STATISTICS customers_region_type_mcv
    (mcv)
ON region, customer_type
FROM customers;

ANALYZE customers;

-- pg_statistic_ext describes the extended-statistics definitions.

SELECT
    statistics_name,
    statistics_owner,
    tablename,
    attnames,
    kinds
FROM pg_stats_ext
WHERE schemaname = 'pg_statistics_lab'
ORDER BY statistics_name;

-- The internal extended statistics catalog contains serialized
-- statistics data. pg_stats_ext provides a readable representation.

SELECT
    statistics_name,
    tablename,
    attnames,
    dependencies,
    n_distinct,
    most_common_vals,
    most_common_freqs
FROM pg_stats_ext
WHERE schemaname = 'pg_statistics_lab';

-- ============================================================
-- 11. CARDINALITY ESTIMATION
-- ============================================================

-- EXPLAIN displays estimated row counts without executing
-- the query.

EXPLAIN
SELECT *
FROM customers
WHERE region = 'North';

EXPLAIN
SELECT *
FROM orders
WHERE amount > 25000;

EXPLAIN
SELECT *
FROM orders
WHERE order_status = 'Completed';

EXPLAIN
SELECT
    c.customer_id,
    c.region,
    o.order_id,
    o.amount
FROM customers c
JOIN orders o
    ON o.customer_id = c.customer_id
WHERE c.region = 'North';

-- EXPLAIN ANALYZE executes the query and reports actual rows.
-- It should be used carefully for expensive production queries.

EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT *
FROM customers
WHERE region = 'North';

EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM orders
WHERE amount > 25000;

-- ============================================================
-- 12. ESTIMATED VS ACTUAL ROWS
-- ============================================================

-- EXPLAIN ANALYZE displays both estimated and actual row counts.
-- The following helper query demonstrates exact actual counts
-- for a known workload.

CREATE VIEW actual_workload_counts AS

SELECT
    'customers_by_region'::TEXT AS query_name,
    COUNT(*)::BIGINT AS actual_rows
FROM customers
WHERE region = 'North'

UNION ALL

SELECT
    'customers_by_type',
    COUNT(*)::BIGINT
FROM customers
WHERE customer_type = 'Corporate'

UNION ALL

SELECT
    'orders_by_status',
    COUNT(*)::BIGINT
FROM orders
WHERE order_status = 'Completed'

UNION ALL

SELECT
    'high_value_orders',
    COUNT(*)::BIGINT
FROM orders
WHERE amount > 25000;

SELECT *
FROM actual_workload_counts
ORDER BY query_name;

-- ============================================================
-- 13. SELECTIVITY CALCULATION
-- ============================================================

-- Actual selectivity is the fraction of rows satisfying a predicate.
-- This is a diagnostic calculation, not a replacement for the
-- PostgreSQL optimizer's internal estimation process.

CREATE VIEW workload_selectivity AS

SELECT
    'customers_region_north' AS predicate,
    COUNT(*) AS total_rows,
    COUNT(*) FILTER (
        WHERE region = 'North'
    ) AS matching_rows,
    ROUND(
        COUNT(*) FILTER (
            WHERE region = 'North'
        )::NUMERIC /
        NULLIF(COUNT(*), 0),
        6
    ) AS actual_selectivity
FROM customers

UNION ALL

SELECT
    'orders_amount_above_25000',
    COUNT(*),
    COUNT(*) FILTER (
        WHERE amount > 25000
    ),
    ROUND(
        COUNT(*) FILTER (
            WHERE amount > 25000
        )::NUMERIC /
        NULLIF(COUNT(*), 0),
        6
    )
FROM orders;

SELECT *
FROM workload_selectivity;

-- ============================================================
-- 14. JOIN CARDINALITY AND GROUP ESTIMATES
-- ============================================================

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    c.region,
    COUNT(*) AS order_count,
    AVG(o.amount) AS average_amount
FROM customers c
JOIN orders o
    ON c.customer_id = o.customer_id
GROUP BY c.region;

-- Exact join cardinality for comparison.

SELECT COUNT(*) AS actual_join_rows
FROM customers c
JOIN orders o
    ON c.customer_id = o.customer_id;

-- ============================================================
-- 15. STATISTICS AND QUERY PLANS
-- ============================================================

-- The optimizer selects among available plans using estimated
-- cardinalities, costs, access paths and configuration.
--
-- The following examples expose plan differences.

EXPLAIN
SELECT *
FROM orders
WHERE order_status = 'Completed';

EXPLAIN
SELECT *
FROM orders
WHERE order_id BETWEEN 100 AND 300;

EXPLAIN
SELECT *
FROM orders
WHERE amount BETWEEN 10000 AND 20000;

EXPLAIN
SELECT
    c.customer_id,
    o.amount
FROM customers c
JOIN orders o
    ON c.customer_id = o.customer_id
WHERE c.region = 'West'
  AND o.order_status = 'Completed';

-- ============================================================
-- 16. STATISTICS REFRESH AFTER DATA MODIFICATION
-- ============================================================

-- A data change does not automatically guarantee an immediate
-- statistics refresh.

INSERT INTO customers (
    region,
    customer_type,
    credit_limit,
    customer_score
)
VALUES
    ('North', 'Corporate', 90000, 98),
    ('North', 'Corporate', 95000, 99),
    ('North', 'Corporate', 100000, NULL);

-- Inspect the latest ANALYZE timestamps.

SELECT
    relname,
    n_live_tup,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'pg_statistics_lab'
  AND relname = 'customers';

-- Explicit refresh.

ANALYZE customers;

SELECT
    tablename,
    attname,
    null_frac,
    n_distinct,
    most_common_vals,
    most_common_freqs
FROM pg_stats
WHERE schemaname = 'pg_statistics_lab'
  AND tablename = 'customers'
ORDER BY attname;

-- ============================================================
-- 17. AUTOMATIC ANALYZE CONFIGURATION INSPECTION
-- ============================================================

SHOW autovacuum;

SHOW autovacuum_analyze_threshold;

SHOW autovacuum_analyze_scale_factor;

SHOW default_statistics_target;

-- PostgreSQL uses table modifications and configured thresholds
-- to determine when automatic analysis should be considered.
--
-- Automatic ANALYZE is asynchronous and is not an immediate
-- guarantee that the newest data has been analyzed.

-- ============================================================
-- 18. STATISTICS VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_table_statistics(
    p_schema TEXT,
    p_table TEXT
)
RETURNS TABLE (
    table_name TEXT,
    estimated_rows NUMERIC,
    live_rows BIGINT,
    statistics_timestamp TIMESTAMPTZ,
    statistics_available BOOLEAN
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        s.relname::TEXT,
        GREATEST(c.reltuples, 0)::NUMERIC,
        s.n_live_tup,
        GREATEST(
            s.last_analyze,
            s.last_autoanalyze
        ),
        (
            s.last_analyze IS NOT NULL OR
            s.last_autoanalyze IS NOT NULL
        )
    FROM pg_stat_user_tables s
    JOIN pg_class c
        ON c.relname = s.relname
    JOIN pg_namespace n
        ON n.oid = c.relnamespace
       AND n.oid = c.relnamespace
    WHERE s.schemaname = p_schema
      AND s.relname = p_table
      AND n.nspname = p_schema;
$$;

SELECT *
FROM validate_table_statistics(
    'pg_statistics_lab',
    'customers'
);

SELECT *
FROM validate_table_statistics(
    'pg_statistics_lab',
    'orders'
);

-- ============================================================
-- 19. STATISTICS HEALTH REPORT
-- ============================================================

CREATE VIEW statistics_health_report AS

SELECT
    s.schemaname,
    s.relname AS table_name,
    s.n_live_tup AS live_row_estimate,
    s.n_mod_since_analyze AS modifications_since_analyze,

    CASE
        WHEN s.last_analyze IS NULL
         AND s.last_autoanalyze IS NULL
            THEN 'NOT_ANALYZED'

        WHEN s.n_mod_since_analyze >
            GREATEST(50, s.n_live_tup * 0.10)
            THEN 'POSSIBLY_STALE'

        ELSE 'RECENTLY_ANALYZED'
    END AS health_status,

    s.last_analyze,
    s.last_autoanalyze

FROM pg_stat_user_tables s
WHERE s.schemaname = 'pg_statistics_lab';

SELECT *
FROM statistics_health_report
ORDER BY table_name;

-- This report uses an illustrative threshold.
-- PostgreSQL's actual autoanalyze triggering rules depend on
-- configuration, relation size and accumulated modifications.

-- ============================================================
-- 20. AGGREGATION AND DISTINCT VALUE REPORT
-- ============================================================

SELECT
    region,
    COUNT(*) AS customer_count,
    COUNT(DISTINCT customer_type) AS distinct_types,
    AVG(credit_limit) AS average_credit_limit
FROM customers
GROUP BY region
ORDER BY region;

SELECT
    order_status,
    COUNT(*) AS order_count,
    MIN(amount) AS minimum_amount,
    MAX(amount) AS maximum_amount,
    AVG(amount) AS average_amount
FROM orders
GROUP BY order_status
ORDER BY order_status;

-- ============================================================
-- 21. TRANSACTIONAL STATISTICS WORKFLOW
-- ============================================================

BEGIN;

-- Apply a controlled data change.
INSERT INTO orders (
    customer_id,
    amount,
    order_status
)
VALUES (
    1,
    75000,
    'Pending'
);

-- ANALYZE updates catalog statistics.
ANALYZE orders;

-- Verify that the row exists.
SELECT
    COUNT(*) AS customer_one_orders
FROM orders
WHERE customer_id = 1;

COMMIT;

-- ANALYZE is a utility command and updates statistics independently
-- of ordinary transactional row changes. It is not a substitute
-- for transaction-level consistency or a data rollback strategy.

-- ============================================================
-- 22. PLANNER COST CONFIGURATION INSPECTION
-- ============================================================

SHOW seq_page_cost;

SHOW random_page_cost;

SHOW cpu_tuple_cost;

SHOW cpu_index_tuple_cost;

SHOW cpu_operator_cost;

SHOW effective_cache_size;

-- These parameters influence planner cost calculations.
-- They do not directly change cardinality statistics.

-- ============================================================
-- 23. PERFORMANCE DIAGNOSTICS
-- ============================================================

-- Identify tables with significant modifications since ANALYZE.

SELECT
    relname,
    n_live_tup,
    n_mod_since_analyze,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'pg_statistics_lab'
ORDER BY n_mod_since_analyze DESC;

-- Inspect index sizes and usage counters.

SELECT
    indexrelname,
    idx_scan,
    idx_tup_read,
    idx_tup_fetch,
    pg_size_pretty(
        pg_relation_size(indexrelid)
    ) AS index_size
FROM pg_stat_user_indexes
WHERE schemaname = 'pg_statistics_lab'
ORDER BY idx_scan DESC;

-- Inspect relation sizes.

SELECT
    tablename,
    pg_size_pretty(
        pg_total_relation_size(
            format('%I.%I', schemaname, tablename)::REGCLASS
        )
    ) AS total_size
FROM pg_tables
WHERE schemaname = 'pg_statistics_lab'
ORDER BY tablename;

-- ============================================================
-- 24. FINAL STATISTICS AUDIT
-- ============================================================

SELECT
    tablename,
    attname,
    null_frac,
    n_distinct,
    correlation,
    most_common_vals IS NOT NULL AS has_mcv,
    histogram_bounds IS NOT NULL AS has_histogram
FROM pg_stats
WHERE schemaname = 'pg_statistics_lab'
ORDER BY tablename, attname;

SELECT
    schemaname,
    table_name,
    health_status,
    live_row_estimate,
    modifications_since_analyze
FROM statistics_health_report
ORDER BY table_name;

-- ============================================================
-- END OF POSTGRESQL STATISTICS LAB
-- ============================================================
