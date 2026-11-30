/*
 * ADVANCED QUERY TUNING
 *
 * PostgreSQL 14+
 *
 * Demonstrates:
 * - Relational workload modeling
 * - Slow query identification
 * - EXPLAIN and EXPLAIN ANALYZE
 * - Index design
 * - Composite and covering indexes
 * - Partial indexes
 * - Extended statistics
 * - Table statistics and ANALYZE
 * - Query rewrites
 * - Join optimization
 * - Workload monitoring
 * - Execution bottleneck reporting
 *
 * Execute using psql against a PostgreSQL database.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS query_tuning;

SET search_path TO query_tuning, public;

CREATE TABLE IF NOT EXISTS customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    region VARCHAR(30) NOT NULL,
    customer_segment VARCHAR(30) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_region CHECK (
        region IN ('NORTH', 'SOUTH', 'EAST', 'WEST')
    ),

    CONSTRAINT valid_segment CHECK (
        customer_segment IN ('STANDARD', 'PREMIUM', 'ENTERPRISE')
    )
);

CREATE TABLE IF NOT EXISTS products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_name VARCHAR(150) NOT NULL,
    category VARCHAR(80) NOT NULL,
    unit_price NUMERIC(12, 2) NOT NULL,

    CONSTRAINT positive_product_price CHECK (unit_price >= 0)
);

CREATE TABLE IF NOT EXISTS orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id BIGINT NOT NULL,
    order_date TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL,
    total_amount NUMERIC(14, 2) NOT NULL,
    payment_method VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_order_customer
        FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id),

    CONSTRAINT valid_order_status CHECK (
        status IN (
            'PENDING',
            'PAID',
            'SHIPPED',
            'CANCELLED'
        )
    ),

    CONSTRAINT valid_order_amount CHECK (total_amount >= 0)
);

CREATE TABLE IF NOT EXISTS order_items (
    item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id BIGINT NOT NULL,
    product_id BIGINT NOT NULL,
    quantity INTEGER NOT NULL,
    unit_price NUMERIC(12, 2) NOT NULL,

    CONSTRAINT fk_item_order
        FOREIGN KEY (order_id)
        REFERENCES orders(order_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_item_product
        FOREIGN KEY (product_id)
        REFERENCES products(product_id),

    CONSTRAINT valid_quantity CHECK (quantity > 0),
    CONSTRAINT valid_item_price CHECK (unit_price >= 0)
);

CREATE TABLE IF NOT EXISTS query_execution_log (
    execution_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    query_fingerprint VARCHAR(100) NOT NULL,
    query_name VARCHAR(150) NOT NULL,
    execution_time_ms NUMERIC(14, 3) NOT NULL,
    rows_returned BIGINT NOT NULL,
    buffer_reads BIGINT NOT NULL DEFAULT 0,
    temp_blocks_written BIGINT NOT NULL DEFAULT 0,
    execution_status VARCHAR(20) NOT NULL,
    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_execution_time CHECK (
        execution_time_ms >= 0
    ),

    CONSTRAINT valid_execution_rows CHECK (
        rows_returned >= 0
    ),

    CONSTRAINT valid_buffer_reads CHECK (
        buffer_reads >= 0
    ),

    CONSTRAINT valid_temp_blocks CHECK (
        temp_blocks_written >= 0
    ),

    CONSTRAINT valid_execution_status CHECK (
        execution_status IN ('SUCCESS', 'FAILED')
    )
);

CREATE TABLE IF NOT EXISTS tuning_recommendations (
    recommendation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    query_fingerprint VARCHAR(100) NOT NULL,
    severity VARCHAR(20) NOT NULL,
    category VARCHAR(100) NOT NULL,
    description TEXT NOT NULL,
    recommendation TEXT NOT NULL,
    resolved BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_recommendation_severity CHECK (
        severity IN ('INFO', 'WARNING', 'HIGH', 'CRITICAL')
    )
);

/*
 * Deterministic test data.
 */

INSERT INTO customers (
    customer_name,
    email,
    region,
    customer_segment,
    active
)
SELECT
    'Customer ' || n,
    'customer' || n || '@example.test',
    (
        ARRAY['NORTH', 'SOUTH', 'EAST', 'WEST']
    )[1 + ((n - 1) % 4)],
    (
        ARRAY['STANDARD', 'PREMIUM', 'ENTERPRISE']
    )[1 + ((n - 1) % 3)],
    n % 5 <> 0
FROM generate_series(1, 2000) AS n;

INSERT INTO products (
    product_name,
    category,
    unit_price
)
SELECT
    'Product ' || n,
    (
        ARRAY['COMPUTERS', 'NETWORKING', 'STORAGE', 'SOFTWARE']
    )[1 + ((n - 1) % 4)],
    (10 + n * 2.75)::NUMERIC(12, 2)
FROM generate_series(1, 100) AS n;

INSERT INTO orders (
    customer_id,
    order_date,
    status,
    total_amount,
    payment_method
)
SELECT
    1 + ((n - 1) % 2000),
    TIMESTAMPTZ '2025-01-01 00:00:00+00'
        + ((n % 365) || ' days')::INTERVAL,
    (
        ARRAY[
            'PENDING',
            'PAID',
            'SHIPPED',
            'CANCELLED'
        ]
    )[1 + ((n - 1) % 4)],
    (100 + (n % 5000) * 2.35)::NUMERIC(14, 2),
    (
        ARRAY['CARD', 'UPI', 'BANK_TRANSFER']
    )[1 + ((n - 1) % 3)]
FROM generate_series(1, 100000) AS n;

INSERT INTO order_items (
    order_id,
    product_id,
    quantity,
    unit_price
)
SELECT
    o.order_id,
    1 + ((o.order_id + item_number) % 100),
    1 + (o.order_id % 5)::INTEGER,
    p.unit_price
FROM orders o
CROSS JOIN generate_series(1, 3) AS item_number
JOIN products p
    ON p.product_id =
       1 + ((o.order_id + item_number) % 100);

/*
 * Baseline planner statistics.
 */

ANALYZE customers;
ANALYZE products;
ANALYZE orders;
ANALYZE order_items;

/*
 * Query 1: Slow-query candidate.
 *
 * The function applied to order_date prevents a conventional
 * B-tree index on order_date from directly serving this predicate.
 */

EXPLAIN (ANALYZE, BUFFERS, VERBOSE, SETTINGS)
SELECT
    order_id,
    customer_id,
    total_amount
FROM orders
WHERE DATE(order_date) = DATE '2025-06-15'
  AND status = 'PAID'
ORDER BY total_amount DESC;

/*
 * Query 2: Sargable date-range rewrite.
 *
 * Half-open ranges preserve timestamp precision and allow
 * direct range access through an appropriate B-tree index.
 */

EXPLAIN (ANALYZE, BUFFERS, VERBOSE, SETTINGS)
SELECT
    order_id,
    customer_id,
    total_amount
FROM orders
WHERE order_date >= TIMESTAMPTZ '2025-06-15 00:00:00+00'
  AND order_date < TIMESTAMPTZ '2025-06-16 00:00:00+00'
  AND status = 'PAID'
ORDER BY total_amount DESC;

/*
 * Index design.
 *
 * Composite index ordering is based on common equality and
 * range predicates in the demonstrated workload.
 */

CREATE INDEX IF NOT EXISTS idx_orders_status_date
ON orders (status, order_date);

CREATE INDEX IF NOT EXISTS idx_orders_customer_status
ON orders (customer_id, status);

CREATE INDEX IF NOT EXISTS idx_orders_date
ON orders (order_date);

CREATE INDEX IF NOT EXISTS idx_orders_paid_date
ON orders (order_date)
WHERE status = 'PAID';

CREATE INDEX IF NOT EXISTS idx_order_items_order_product
ON order_items (order_id, product_id);

CREATE INDEX IF NOT EXISTS idx_customers_region_active
ON customers (region, active);

CREATE INDEX IF NOT EXISTS idx_orders_covering
ON orders (status, order_date)
INCLUDE (customer_id, total_amount);

/*
 * Extended statistics help estimate correlated columns.
 *
 * Example: region and customer_segment may have a correlated
 * distribution in a real customer dataset.
 */

CREATE STATISTICS IF NOT EXISTS
    customer_region_segment_stats
    (DEPENDENCIES, MCV, NDISTINCT)
ON region, customer_segment
FROM customers;

CREATE STATISTICS IF NOT EXISTS
    order_status_payment_stats
    (DEPENDENCIES, MCV)
ON status, payment_method
FROM orders;

ANALYZE customers;
ANALYZE orders;
ANALYZE order_items;

/*
 * Query 3: Optimized monthly revenue aggregation.
 */

EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT
    c.region,
    COUNT(o.order_id) AS order_count,
    SUM(o.total_amount) AS total_revenue,
    AVG(o.total_amount) AS average_order_value
FROM customers c
JOIN orders o
    ON o.customer_id = c.customer_id
WHERE c.region = 'NORTH'
  AND c.active = TRUE
  AND o.status = 'PAID'
  AND o.order_date >= TIMESTAMPTZ '2025-06-01 00:00:00+00'
  AND o.order_date < TIMESTAMPTZ '2025-07-01 00:00:00+00'
GROUP BY c.region;

/*
 * Query 4: EXISTS avoids unnecessary duplicate rows from
 * one-to-many joins when only existence is required.
 */

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    c.customer_id,
    c.customer_name
FROM customers c
WHERE c.region = 'SOUTH'
  AND EXISTS (
      SELECT 1
      FROM orders o
      WHERE o.customer_id = c.customer_id
        AND o.status = 'PAID'
  );

/*
 * Query 5: Keyset pagination.
 *
 * Avoids increasingly expensive OFFSET scans for deep pages.
 */

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    order_id,
    order_date,
    total_amount
FROM orders
WHERE order_date < TIMESTAMPTZ '2025-12-01 00:00:00+00'
  AND order_id < 90000
ORDER BY order_date DESC, order_id DESC
LIMIT 50;

/*
 * Index suitable for the preceding keyset pagination pattern.
 */

CREATE INDEX IF NOT EXISTS idx_orders_keyset
ON orders (order_date DESC, order_id DESC);

/*
 * Query 6: Aggregation with a CTE.
 */

EXPLAIN (ANALYZE, BUFFERS)
WITH monthly_revenue AS (
    SELECT
        DATE_TRUNC('month', order_date) AS month,
        status,
        SUM(total_amount) AS revenue,
        COUNT(*) AS order_count
    FROM orders
    GROUP BY
        DATE_TRUNC('month', order_date),
        status
)
SELECT
    month,
    SUM(revenue) AS total_revenue,
    SUM(order_count) AS total_orders
FROM monthly_revenue
WHERE status IN ('PAID', 'SHIPPED')
GROUP BY month
ORDER BY month;

/*
 * Query monitoring function.
 *
 * Applications or monitoring jobs can insert measured
 * execution data using this function.
 */

CREATE OR REPLACE FUNCTION record_query_execution(
    p_fingerprint VARCHAR(100),
    p_query_name VARCHAR(150),
    p_execution_time_ms NUMERIC,
    p_rows_returned BIGINT,
    p_buffer_reads BIGINT DEFAULT 0,
    p_temp_blocks BIGINT DEFAULT 0,
    p_status VARCHAR(20) DEFAULT 'SUCCESS'
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_execution_id BIGINT;
BEGIN
    IF p_fingerprint IS NULL OR BTRIM(p_fingerprint) = '' THEN
        RAISE EXCEPTION 'Query fingerprint is required';
    END IF;

    IF p_query_name IS NULL OR BTRIM(p_query_name) = '' THEN
        RAISE EXCEPTION 'Query name is required';
    END IF;

    IF p_execution_time_ms < 0 OR p_rows_returned < 0 THEN
        RAISE EXCEPTION 'Invalid query execution measurements';
    END IF;

    IF p_buffer_reads < 0 OR p_temp_blocks < 0 THEN
        RAISE EXCEPTION 'Invalid I/O measurements';
    END IF;

    IF p_status NOT IN ('SUCCESS', 'FAILED') THEN
        RAISE EXCEPTION 'Invalid execution status';
    END IF;

    INSERT INTO query_execution_log (
        query_fingerprint,
        query_name,
        execution_time_ms,
        rows_returned,
        buffer_reads,
        temp_blocks_written,
        execution_status
    )
    VALUES (
        p_fingerprint,
        p_query_name,
        p_execution_time_ms,
        p_rows_returned,
        p_buffer_reads,
        p_temp_blocks,
        p_status
    )
    RETURNING execution_id INTO v_execution_id;

    RETURN v_execution_id;
END;
$$;

/*
 * Trigger-based recommendation validation.
 */

CREATE OR REPLACE FUNCTION validate_recommendation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF LENGTH(BTRIM(NEW.description)) < 10 THEN
        RAISE EXCEPTION
            'Recommendation description must contain at least 10 characters';
    END IF;

    IF LENGTH(BTRIM(NEW.recommendation)) < 10 THEN
        RAISE EXCEPTION
            'Recommendation action must contain at least 10 characters';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS recommendation_validation
ON tuning_recommendations;

CREATE TRIGGER recommendation_validation
BEFORE INSERT OR UPDATE
ON tuning_recommendations
FOR EACH ROW
EXECUTE FUNCTION validate_recommendation();

/*
 * Workload monitoring samples.
 */

SELECT record_query_execution(
    'orders_monthly_001',
    'Monthly paid orders',
    1250.500,
    15000,
    125000,
    3500,
    'SUCCESS'
);

SELECT record_query_execution(
    'regional_revenue_002',
    'Regional revenue',
    250.250,
    250,
    12000,
    0,
    'SUCCESS'
);

SELECT record_query_execution(
    'customer_history_003',
    'Customer history',
    1800.000,
    50000,
    180000,
    12000,
    'SUCCESS'
);

SELECT record_query_execution(
    'orders_monthly_001',
    'Monthly paid orders',
    2200.000,
    15000,
    160000,
    5000,
    'SUCCESS'
);

/*
 * Sample tuning recommendations.
 */

INSERT INTO tuning_recommendations (
    query_fingerprint,
    severity,
    category,
    description,
    recommendation
)
VALUES
(
    'orders_monthly_001',
    'HIGH',
    'INDEX OPTIMIZATION',
    'Monthly order query has high execution latency.',
    'Evaluate composite indexes on status and order date.'
),
(
    'customer_history_003',
    'CRITICAL',
    'CARDINALITY ESTIMATION',
    'Observed query execution has excessive buffer activity.',
    'Inspect execution plans and refresh table statistics.'
),
(
    'regional_revenue_002',
    'INFO',
    'MONITORING',
    'Regional revenue query completed within its observed latency target.',
    'Continue measuring execution time and buffer consumption.'
);

/*
 * Slow query ranking.
 *
 * Mean and maximum execution time expose consistently expensive
 * queries as well as individual latency spikes.
 */

CREATE OR REPLACE VIEW slow_query_summary AS
SELECT
    query_fingerprint,
    query_name,
    COUNT(*) AS execution_count,
    ROUND(AVG(execution_time_ms), 3) AS average_ms,
    ROUND(MAX(execution_time_ms), 3) AS maximum_ms,
    ROUND(
        PERCENTILE_CONT(0.95)
        WITHIN GROUP (ORDER BY execution_time_ms)::NUMERIC,
        3
    ) AS p95_ms,
    SUM(buffer_reads) AS total_buffer_reads,
    SUM(temp_blocks_written) AS total_temp_blocks,
    SUM(
        CASE
            WHEN execution_status = 'FAILED' THEN 1
            ELSE 0
        END
    ) AS failure_count
FROM query_execution_log
GROUP BY
    query_fingerprint,
    query_name;

/*
 * Retrieval and performance reporting.
 */

SELECT *
FROM slow_query_summary
ORDER BY average_ms DESC;

SELECT *
FROM slow_query_summary
ORDER BY p95_ms DESC;

SELECT
    query_name,
    execution_count,
    average_ms,
    p95_ms,
    total_buffer_reads,
    total_temp_blocks
FROM slow_query_summary
WHERE average_ms > 1000
   OR total_buffer_reads > 100000
ORDER BY average_ms DESC;

/*
 * Bottleneck identification.
 */

SELECT
    query_fingerprint,
    query_name,
    CASE
        WHEN average_ms >= 2000 THEN 'CRITICAL'
        WHEN average_ms >= 1000 THEN 'HIGH'
        WHEN average_ms >= 250 THEN 'MEDIUM'
        ELSE 'LOW'
    END AS latency_severity,
    average_ms,
    p95_ms,
    total_buffer_reads,
    total_temp_blocks
FROM slow_query_summary
ORDER BY average_ms DESC;

/*
 * Recommendation reporting.
 */

SELECT
    query_fingerprint,
    severity,
    category,
    description,
    recommendation,
    resolved,
    created_at
FROM tuning_recommendations
ORDER BY
    CASE severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'WARNING' THEN 3
        ELSE 4
    END,
    created_at DESC;

/*
 * Eligibility evaluation.
 *
 * This is an application-level tuning threshold, not a replacement
 * for PostgreSQL's optimizer or actual production measurements.
 */

SELECT
    query_fingerprint,
    query_name,
    average_ms,
    p95_ms,
    CASE
        WHEN average_ms >= 2000 THEN 'BLOCKED'
        WHEN p95_ms >= 1000 THEN 'REVIEW_REQUIRED'
        WHEN total_temp_blocks > 10000 THEN 'REVIEW_REQUIRED'
        ELSE 'ACCEPTABLE'
    END AS tuning_status
FROM slow_query_summary;

/*
 * Database statistics inspection.
 */

SELECT
    schemaname,
    relname,
    n_live_tup,
    n_dead_tup,
    last_analyze,
    last_autoanalyze,
    seq_scan,
    seq_tup_read,
    idx_scan,
    idx_tup_fetch
FROM pg_stat_user_tables
WHERE schemaname = 'query_tuning'
ORDER BY seq_tup_read DESC;

/*
 * Index usage analysis.
 *
 * Index scans and tuple fetches are workload-dependent.
 * Do not remove an index solely because its usage counter is low.
 */

SELECT
    schemaname,
    relname,
    indexrelname,
    idx_scan,
    idx_tup_read,
    idx_tup_fetch,
    pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM pg_stat_user_indexes
WHERE schemaname = 'query_tuning'
ORDER BY idx_scan DESC;

/*
 * Relation and index storage footprint.
 */

SELECT
    c.relname AS relation_name,
    pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size,
    pg_size_pretty(pg_relation_size(c.oid)) AS table_size,
    pg_size_pretty(pg_indexes_size(c.oid)) AS indexes_size
FROM pg_class c
JOIN pg_namespace n
    ON n.oid = c.relnamespace
WHERE n.nspname = 'query_tuning'
  AND c.relkind IN ('r', 'm')
ORDER BY pg_total_relation_size(c.oid) DESC;

/*
 * Transactional recommendation update.
 *
 * The row lock prevents conflicting concurrent updates.
 */

DO $$
DECLARE
    v_recommendation_id BIGINT;
BEGIN
    SELECT recommendation_id
    INTO v_recommendation_id
    FROM tuning_recommendations
    WHERE query_fingerprint = 'orders_monthly_001'
      AND resolved = FALSE
    ORDER BY recommendation_id
    LIMIT 1
    FOR UPDATE;

    IF v_recommendation_id IS NOT NULL THEN
        UPDATE tuning_recommendations
        SET resolved = TRUE
        WHERE recommendation_id = v_recommendation_id;
    END IF;
END;
$$;

/*
 * Invalid-case validation.
 *
 * Each subtransaction rolls back independently so the main
 * learning dataset remains available.
 */

DO $$
BEGIN
    BEGIN
        INSERT INTO orders (
            customer_id,
            order_date,
            status,
            total_amount,
            payment_method
        )
        VALUES (
            1,
            CURRENT_TIMESTAMP,
            'INVALID_STATUS',
            100,
            'CARD'
        );

        RAISE EXCEPTION
            'Invalid status test unexpectedly succeeded';

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'Invalid status correctly rejected';
        WHEN raise_exception THEN
            IF SQLERRM =
                'Invalid status test unexpectedly succeeded'
            THEN
                RAISE;
            END IF;
    END;

    BEGIN
        PERFORM record_query_execution(
            '',
            'Invalid query',
            100,
            10,
            0,
            0,
            'SUCCESS'
        );

        RAISE EXCEPTION
            'Invalid fingerprint test unexpectedly succeeded';

    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM =
                'Invalid fingerprint test unexpectedly succeeded'
            THEN
                RAISE;
            END IF;

            RAISE NOTICE 'Invalid fingerprint correctly rejected';
    END;
END;
$$;

/*
 * Final statistics refresh.
 */

ANALYZE customers;
ANALYZE products;
ANALYZE orders;
ANALYZE order_items;

COMMIT;

/*
 * Important operational note:
 *
 * EXPLAIN ANALYZE executes the statement.
 * Use caution with data-modifying statements.
 *
 * PostgreSQL planner cost is an estimate, not elapsed time.
 * Shared buffer reads and hits are not interchangeable with
 * physical disk operations.
 *
 * pg_stat_user_tables and pg_stat_user_indexes are cumulative
 * statistics and must be interpreted over a defined observation
 * interval.
 *
 * Production workloads can use pg_stat_statements, which requires
 * extension installation and appropriate server configuration.
 */
