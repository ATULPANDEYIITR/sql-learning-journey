/*
===============================================================================
POSTGRESQL VACUUM AND MAINTENANCE
===============================================================================

Topics:
1. Multi-Version Concurrency Control (MVCC)
2. Tuple versions and transaction visibility
3. Dead tuples
4. VACUUM
5. VACUUM FULL
6. VACUUM FREEZE
7. ANALYZE
8. VACUUM ANALYZE
9. Autovacuum configuration
10. Transaction ID wraparound protection
11. Maintenance monitoring and reporting

Target: PostgreSQL 15+
Run using psql with a role permitted to create the schema and objects.

IMPORTANT:
VACUUM and VACUUM FULL cannot execute inside an explicit transaction block.
The actual maintenance statements near the end of this script must be
executed as standalone statements.

This script creates an isolated demonstration schema.
It does not modify PostgreSQL system catalogs.
===============================================================================
*/


/* ============================================================================
   1. DATABASE SCHEMA
   ============================================================================ */

CREATE SCHEMA IF NOT EXISTS maintenance_lab;

SET search_path TO maintenance_lab, public;


/* ============================================================================
   2. DOMAIN TABLES
   ============================================================================ */

CREATE TABLE IF NOT EXISTS repositories (
    repository_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_name VARCHAR(150) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE IF NOT EXISTS maintenance_targets (
    target_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    repository_id BIGINT NOT NULL
        REFERENCES repositories(repository_id),

    table_name TEXT NOT NULL UNIQUE,

    vacuum_threshold INTEGER NOT NULL DEFAULT 50
        CHECK (vacuum_threshold >= 0),

    vacuum_scale_factor NUMERIC(5,4) NOT NULL DEFAULT 0.2000
        CHECK (
            vacuum_scale_factor >= 0
            AND vacuum_scale_factor <= 1
        ),

    analyze_threshold INTEGER NOT NULL DEFAULT 50
        CHECK (analyze_threshold >= 0),

    analyze_scale_factor NUMERIC(5,4) NOT NULL DEFAULT 0.1000
        CHECK (
            analyze_scale_factor >= 0
            AND analyze_scale_factor <= 1
        ),

    freeze_max_age BIGINT NOT NULL DEFAULT 200000000
        CHECK (freeze_max_age > 0),

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS employees (
    employee_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    employee_code VARCHAR(30) NOT NULL UNIQUE,

    employee_name VARCHAR(150) NOT NULL,

    salary NUMERIC(14,2) NOT NULL
        CHECK (salary >= 0),

    department VARCHAR(100) NOT NULL,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_employees_department
    ON employees(department);

CREATE INDEX IF NOT EXISTS idx_employees_updated_at
    ON employees(updated_at);


/* ============================================================================
   3. MAINTENANCE EXECUTION AUDIT
   ============================================================================ */

CREATE TABLE IF NOT EXISTS maintenance_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    target_id BIGINT
        REFERENCES maintenance_targets(target_id),

    operation VARCHAR(30) NOT NULL
        CHECK (
            operation IN (
                'VACUUM',
                'ANALYZE',
                'VACUUM_ANALYZE',
                'VACUUM_FULL',
                'FREEZE'
            )
        ),

    execution_status VARCHAR(20) NOT NULL
        CHECK (
            execution_status IN (
                'STARTED',
                'COMPLETED',
                'FAILED'
            )
        ),

    live_tuples BIGINT NOT NULL DEFAULT 0
        CHECK (live_tuples >= 0),

    dead_tuples BIGINT NOT NULL DEFAULT 0
        CHECK (dead_tuples >= 0),

    removed_tuples BIGINT NOT NULL DEFAULT 0
        CHECK (removed_tuples >= 0),

    execution_started_at TIMESTAMPTZ NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    execution_finished_at TIMESTAMPTZ,

    execution_details JSONB NOT NULL DEFAULT '{}'::jsonb,

    CHECK (
        execution_finished_at IS NULL
        OR execution_finished_at >= execution_started_at
    )
);

CREATE INDEX IF NOT EXISTS idx_maintenance_audit_target_date
    ON maintenance_audit(target_id, execution_started_at DESC);

CREATE INDEX IF NOT EXISTS idx_maintenance_audit_status
    ON maintenance_audit(execution_status);


/* ============================================================================
   4. MVCC DEMONSTRATION TABLE
   ============================================================================ */

CREATE TABLE IF NOT EXISTS mvcc_orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_reference VARCHAR(40) NOT NULL UNIQUE,

    customer_name VARCHAR(150) NOT NULL,

    order_amount NUMERIC(14,2) NOT NULL
        CHECK (order_amount >= 0),

    order_status VARCHAR(20) NOT NULL DEFAULT 'PENDING'
        CHECK (
            order_status IN (
                'PENDING',
                'PROCESSING',
                'COMPLETED',
                'CANCELLED'
            )
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_mvcc_orders_status
    ON mvcc_orders(order_status);


/* ============================================================================
   5. UPDATE TRIGGER
   ============================================================================ */

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_orders_updated_at ON mvcc_orders;

CREATE TRIGGER trg_orders_updated_at
BEFORE UPDATE ON mvcc_orders
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

DROP TRIGGER IF EXISTS trg_employees_updated_at ON employees;

CREATE TRIGGER trg_employees_updated_at
BEFORE UPDATE ON employees
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();


/* ============================================================================
   6. SAMPLE REPOSITORY AND MAINTENANCE CONFIGURATION
   ============================================================================ */

INSERT INTO repositories(repository_name)
VALUES
    ('employee-management'),
    ('order-processing')
ON CONFLICT (repository_name) DO NOTHING;

INSERT INTO maintenance_targets (
    repository_id,
    table_name,
    vacuum_threshold,
    vacuum_scale_factor,
    analyze_threshold,
    analyze_scale_factor,
    freeze_max_age
)
SELECT
    repository_id,
    'employees',
    50,
    0.20,
    50,
    0.10,
    200000000
FROM repositories
WHERE repository_name = 'employee-management'
ON CONFLICT (table_name) DO NOTHING;

INSERT INTO maintenance_targets (
    repository_id,
    table_name,
    vacuum_threshold,
    vacuum_scale_factor,
    analyze_threshold,
    analyze_scale_factor,
    freeze_max_age
)
SELECT
    repository_id,
    'mvcc_orders',
    100,
    0.15,
    50,
    0.10,
    200000000
FROM repositories
WHERE repository_name = 'order-processing'
ON CONFLICT (table_name) DO NOTHING;


/* ============================================================================
   7. SAMPLE BUSINESS DATA
   ============================================================================ */

INSERT INTO employees (
    employee_code,
    employee_name,
    salary,
    department
)
SELECT
    'EMP-' || LPAD(i::TEXT, 4, '0'),
    'Employee ' || i,
    30000 + i * 1500,
    CASE
        WHEN i % 3 = 0 THEN 'ENGINEERING'
        WHEN i % 3 = 1 THEN 'OPERATIONS'
        ELSE 'FINANCE'
    END
FROM generate_series(1, 100) AS i
ON CONFLICT (employee_code) DO NOTHING;

INSERT INTO mvcc_orders (
    order_reference,
    customer_name,
    order_amount,
    order_status
)
SELECT
    'ORD-' || LPAD(i::TEXT, 5, '0'),
    'Customer ' || i,
    i * 250.00,
    CASE
        WHEN i % 4 = 0 THEN 'COMPLETED'
        WHEN i % 4 = 1 THEN 'PENDING'
        WHEN i % 4 = 2 THEN 'PROCESSING'
        ELSE 'CANCELLED'
    END
FROM generate_series(1, 200) AS i
ON CONFLICT (order_reference) DO NOTHING;


/* ============================================================================
   8. MVCC EXPERIMENT: UPDATE AND DELETE
   ============================================================================

   PostgreSQL UPDATE and DELETE normally create new tuple versions or
   mark existing versions as obsolete.

   These operations do not necessarily remove old physical tuple versions
   immediately because concurrent transactions may still need them.
   ============================================================================ */

BEGIN;

UPDATE mvcc_orders
SET order_amount = order_amount * 1.10
WHERE order_id BETWEEN 1 AND 50;

DELETE FROM mvcc_orders
WHERE order_id BETWEEN 51 AND 60;

COMMIT;


/* Additional changes create more obsolete versions. */

BEGIN;

UPDATE employees
SET salary = salary * 1.05
WHERE employee_id BETWEEN 1 AND 40;

DELETE FROM employees
WHERE employee_id BETWEEN 91 AND 95;

COMMIT;


/* ============================================================================
   9. MVCC AND DEAD TUPLE OBSERVATION
   ============================================================================ */

SELECT
    schemaname,
    relname AS table_name,
    n_live_tup AS estimated_live_tuples,
    n_dead_tup AS estimated_dead_tuples,
    n_tup_ins AS inserted_tuples,
    n_tup_upd AS updated_tuples,
    n_tup_del AS deleted_tuples,
    last_vacuum,
    last_autovacuum,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'maintenance_lab'
ORDER BY relname;


/* ============================================================================
   10. VACUUM THRESHOLD EVALUATION
   ============================================================================

   Simplified dead-tuple threshold:

   vacuum_threshold =
       vacuum_base_threshold
       + vacuum_scale_factor * estimated_live_tuples

   This models a basic update/delete vacuum trigger.

   PostgreSQL also has insert-triggered vacuuming, per-table overrides,
   cost-based delay, worker availability, and anti-wraparound safeguards.
   ============================================================================ */

CREATE OR REPLACE VIEW vacuum_policy_evaluation AS
SELECT
    target.target_id,
    target.table_name,

    COALESCE(stat.n_live_tup, 0) AS estimated_live_tuples,

    COALESCE(stat.n_dead_tup, 0) AS estimated_dead_tuples,

    target.vacuum_threshold,

    target.vacuum_scale_factor,

    (
        target.vacuum_threshold
        +
        target.vacuum_scale_factor
        * COALESCE(stat.n_live_tup, 0)
    ) AS calculated_vacuum_threshold,

    CASE
        WHEN COALESCE(stat.n_dead_tup, 0) >
            (
                target.vacuum_threshold
                +
                target.vacuum_scale_factor
                * COALESCE(stat.n_live_tup, 0)
            )
        THEN TRUE
        ELSE FALSE
    END AS vacuum_recommended,

    target.analyze_threshold,

    target.analyze_scale_factor,

    (
        target.analyze_threshold
        +
        target.analyze_scale_factor
        * COALESCE(stat.n_live_tup, 0)
    ) AS calculated_analyze_threshold

FROM maintenance_targets AS target

LEFT JOIN pg_stat_user_tables AS stat
    ON stat.schemaname = 'maintenance_lab'
    AND stat.relname = target.table_name

WHERE target.enabled = TRUE;

SELECT *
FROM vacuum_policy_evaluation
ORDER BY table_name;


/* ============================================================================
   11. TRANSACTION ID AND FREEZE MONITORING
   ============================================================================

   relfrozenxid tracks the transaction ID horizon associated with
   freezing old tuples.

   Age must be monitored to prevent transaction ID wraparound.
   ============================================================================ */

SELECT
    schemaname,
    relname,
    age(relfrozenxid) AS transaction_id_age,
    current_setting('autovacuum_freeze_max_age')::BIGINT
        AS configured_freeze_max_age,
    CASE
        WHEN age(relfrozenxid) >
            current_setting('autovacuum_freeze_max_age')::BIGINT * 0.80
        THEN 'URGENT'
        WHEN age(relfrozenxid) >
            current_setting('autovacuum_freeze_max_age')::BIGINT * 0.50
        THEN 'WARNING'
        ELSE 'NORMAL'
    END AS freeze_health
FROM pg_stat_user_tables
WHERE schemaname = 'maintenance_lab'
ORDER BY age(relfrozenxid) DESC;


/* ============================================================================
   12. LONG-RUNNING TRANSACTION MONITORING
   ============================================================================ */

SELECT
    pid,
    usename,
    application_name,
    state,
    xact_start,
    clock_timestamp() - xact_start AS transaction_duration,
    backend_xid,
    backend_xmin,
    wait_event_type,
    wait_event,
    LEFT(query, 150) AS query_sample
FROM pg_stat_activity
WHERE xact_start IS NOT NULL
  AND pid <> pg_backend_pid()
ORDER BY xact_start;


/* ============================================================================
   13. TABLE AND INDEX STORAGE INFORMATION
   ============================================================================ */

SELECT
    schemaname,
    relname AS table_name,
    pg_size_pretty(
        pg_relation_size(
            quote_ident(schemaname) || '.' || quote_ident(relname)
        )
    ) AS table_size,
    pg_size_pretty(
        pg_indexes_size(
            quote_ident(schemaname) || '.' || quote_ident(relname)
        )
    ) AS indexes_size,
    pg_size_pretty(
        pg_total_relation_size(
            quote_ident(schemaname) || '.' || quote_ident(relname)
        )
    ) AS total_size
FROM pg_stat_user_tables
WHERE schemaname = 'maintenance_lab'
ORDER BY pg_total_relation_size(
    quote_ident(schemaname) || '.' || quote_ident(relname)
) DESC;


/* ============================================================================
   14. MAINTENANCE AUDIT FUNCTION
   ============================================================================ */

CREATE OR REPLACE FUNCTION record_maintenance(
    p_table_name TEXT,
    p_operation TEXT,
    p_status TEXT,
    p_live_tuples BIGINT DEFAULT 0,
    p_dead_tuples BIGINT DEFAULT 0,
    p_removed_tuples BIGINT DEFAULT 0,
    p_details JSONB DEFAULT '{}'::JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_target_id BIGINT;
    v_audit_id BIGINT;
BEGIN
    IF p_table_name IS NULL OR p_table_name = '' THEN
        RAISE EXCEPTION 'Table name is required';
    END IF;

    IF p_live_tuples < 0
       OR p_dead_tuples < 0
       OR p_removed_tuples < 0 THEN
        RAISE EXCEPTION 'Tuple counts cannot be negative';
    END IF;

    SELECT target_id
    INTO v_target_id
    FROM maintenance_targets
    WHERE table_name = p_table_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Maintenance target not registered: %',
            p_table_name;
    END IF;

    INSERT INTO maintenance_audit (
        target_id,
        operation,
        execution_status,
        live_tuples,
        dead_tuples,
        removed_tuples,
        execution_details,
        execution_finished_at
    )
    VALUES (
        v_target_id,
        p_operation,
        p_status,
        p_live_tuples,
        p_dead_tuples,
        p_removed_tuples,
        COALESCE(p_details, '{}'::JSONB),
        CASE
            WHEN p_status IN ('COMPLETED', 'FAILED')
            THEN CURRENT_TIMESTAMP
            ELSE NULL
        END
    )
    RETURNING audit_id INTO v_audit_id;

    RETURN v_audit_id;
END;
$$;


/* ============================================================================
   15. MAINTENANCE ELIGIBILITY FUNCTION
   ============================================================================ */

CREATE OR REPLACE FUNCTION evaluate_vacuum_eligibility(
    p_table_name TEXT
)
RETURNS TABLE (
    table_name TEXT,
    live_tuples BIGINT,
    dead_tuples BIGINT,
    vacuum_limit NUMERIC,
    vacuum_due BOOLEAN,
    analyze_limit NUMERIC
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_policy maintenance_targets%ROWTYPE;
    v_live BIGINT;
    v_dead BIGINT;
BEGIN
    SELECT *
    INTO v_policy
    FROM maintenance_targets
    WHERE maintenance_targets.table_name =
        p_table_name
      AND enabled = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'No active maintenance policy for %',
            p_table_name;
    END IF;

    SELECT
        COALESCE(stat.n_live_tup, 0),
        COALESCE(stat.n_dead_tup, 0)
    INTO v_live, v_dead
    FROM (
        SELECT p_table_name AS relation_name
    ) AS requested

    LEFT JOIN pg_stat_user_tables AS stat
        ON stat.schemaname = 'maintenance_lab'
       AND stat.relname = requested.relation_name;

    RETURN QUERY
    SELECT
        p_table_name,
        v_live,
        v_dead,
        (
            v_policy.vacuum_threshold
            + v_policy.vacuum_scale_factor * v_live
        ),
        (
            v_dead >
            v_policy.vacuum_threshold
            + v_policy.vacuum_scale_factor * v_live
        ),
        (
            v_policy.analyze_threshold
            + v_policy.analyze_scale_factor * v_live
        );
END;
$$;

SELECT *
FROM evaluate_vacuum_eligibility('mvcc_orders');


/* ============================================================================
   16. MAINTENANCE REPORTING VIEW
   ============================================================================ */

CREATE OR REPLACE VIEW maintenance_health_report AS
SELECT
    target.table_name,

    COALESCE(stat.n_live_tup, 0) AS live_tuples,

    COALESCE(stat.n_dead_tup, 0) AS dead_tuples,

    CASE
        WHEN COALESCE(stat.n_live_tup, 0)
             + COALESCE(stat.n_dead_tup, 0) = 0
        THEN 0
        ELSE ROUND(
            COALESCE(stat.n_dead_tup, 0)::NUMERIC
            /
            (
                COALESCE(stat.n_live_tup, 0)
                + COALESCE(stat.n_dead_tup, 0)
            ),
            4
        )
    END AS dead_tuple_ratio,

    stat.last_vacuum,
    stat.last_autovacuum,
    stat.last_analyze,
    stat.last_autoanalyze,

    age(stat.relfrozenxid) AS xid_age,

    pg_total_relation_size(
        format(
            '%I.%I',
            stat.schemaname,
            stat.relname
        )::REGCLASS
    ) AS total_relation_bytes

FROM maintenance_targets AS target

JOIN pg_stat_user_tables AS stat
    ON stat.schemaname = 'maintenance_lab'
   AND stat.relname = target.table_name

WHERE target.enabled = TRUE;

SELECT *
FROM maintenance_health_report;


/* ============================================================================
   17. MAINTENANCE AUDIT SAMPLE RECORDS
   ============================================================================ */

SELECT record_maintenance(
    'mvcc_orders',
    'VACUUM_ANALYZE',
    'COMPLETED',
    190,
    10,
    10,
    '{"source":"manual demonstration","method":"VACUUM ANALYZE"}'
);

SELECT record_maintenance(
    'employees',
    'ANALYZE',
    'COMPLETED',
    95,
    5,
    0,
    '{"source":"statistics refresh"}'
);

SELECT
    audit_id,
    operation,
    execution_status,
    live_tuples,
    dead_tuples,
    removed_tuples,
    execution_details,
    execution_started_at,
    execution_finished_at
FROM maintenance_audit
ORDER BY audit_id;


/* ============================================================================
   18. AGGREGATE REPORTING
   ============================================================================ */

SELECT
    operation,
    execution_status,
    COUNT(*) AS executions,
    SUM(live_tuples) AS observed_live_tuples,
    SUM(dead_tuples) AS observed_dead_tuples,
    SUM(removed_tuples) AS total_removed_tuples
FROM maintenance_audit
GROUP BY operation, execution_status
ORDER BY operation, execution_status;


/* ============================================================================
   19. TABLE STATISTICS AND QUERY PLANNER ANALYSIS
   ============================================================================ */

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    department,
    COUNT(*) AS employee_count,
    AVG(salary) AS average_salary
FROM employees
WHERE department = 'ENGINEERING'
GROUP BY department;


/* ============================================================================
   20. CONFIGURATION INSPECTION
   ============================================================================ */

SELECT
    name,
    setting,
    unit,
    context,
    source
FROM pg_settings
WHERE name IN (
    'autovacuum',
    'autovacuum_analyze_scale_factor',
    'autovacuum_analyze_threshold',
    'autovacuum_freeze_max_age',
    'autovacuum_max_workers',
    'autovacuum_naptime',
    'autovacuum_vacuum_cost_delay',
    'autovacuum_vacuum_cost_limit',
    'autovacuum_vacuum_scale_factor',
    'autovacuum_vacuum_threshold',
    'maintenance_work_mem',
    'vacuum_cost_delay',
    'vacuum_cost_limit'
)
ORDER BY name;


/* ============================================================================
   21. PER-TABLE AUTOVACUUM CONFIGURATION
   ============================================================================

   Storage parameters are configured on the actual PostgreSQL relation.
   The values below are examples for the demonstration tables.
   ============================================================================ */

ALTER TABLE employees SET (
    autovacuum_enabled = true,
    autovacuum_vacuum_threshold = 50,
    autovacuum_vacuum_scale_factor = 0.10,
    autovacuum_analyze_threshold = 50,
    autovacuum_analyze_scale_factor = 0.05,
    autovacuum_vacuum_cost_limit = 1000
);

ALTER TABLE mvcc_orders SET (
    autovacuum_enabled = true,
    autovacuum_vacuum_threshold = 100,
    autovacuum_vacuum_scale_factor = 0.15,
    autovacuum_analyze_threshold = 50,
    autovacuum_analyze_scale_factor = 0.05
);


/* ============================================================================
   22. PROCEDURE FOR MAINTENANCE AUDIT WORKFLOW
   ============================================================================

   This procedure records an operational decision.
   It does not execute VACUUM internally because VACUUM cannot run
   inside an ordinary transaction block.
   ============================================================================ */

CREATE OR REPLACE PROCEDURE log_maintenance_decision(
    p_table_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_result RECORD;
BEGIN
    SELECT *
    INTO v_result
    FROM evaluate_vacuum_eligibility(p_table_name);

    INSERT INTO maintenance_audit (
        target_id,
        operation,
        execution_status,
        live_tuples,
        dead_tuples,
        execution_details
    )
    SELECT
        target_id,
        CASE
            WHEN v_result.vacuum_due
            THEN 'VACUUM'
            ELSE 'ANALYZE'
        END,
        'STARTED',
        v_result.live_tuples,
        v_result.dead_tuples,
        jsonb_build_object(
            'vacuum_due', v_result.vacuum_due,
            'vacuum_limit', v_result.vacuum_limit,
            'analyze_limit', v_result.analyze_limit
        )
    FROM maintenance_targets
    WHERE table_name = p_table_name;

END;
$$;

CALL log_maintenance_decision('mvcc_orders');


/* ============================================================================
   23. ACTUAL POSTGRESQL MAINTENANCE OPERATIONS
   ============================================================================

   These are real PostgreSQL commands, not simulated operations.

   Execute them as standalone statements.
   Do not wrap them in BEGIN / COMMIT.

   VACUUM:
       Reclaims space occupied by removable dead tuples for reuse.
       It normally does not shrink the physical relation file.

   ANALYZE:
       Collects planner statistics.

   VACUUM ANALYZE:
       Performs vacuuming and statistics collection.

   VACUUM FREEZE:
       Aggressively freezes eligible old tuples.

   VACUUM FULL:
       Rewrites the table and can return space to the operating system.
       It requires an ACCESS EXCLUSIVE lock and additional disk space.
   ============================================================================ */

VACUUM (VERBOSE, ANALYZE) maintenance_lab.employees;

VACUUM (VERBOSE, ANALYZE) maintenance_lab.mvcc_orders;

VACUUM (VERBOSE, FREEZE) maintenance_lab.employees;


/* ============================================================================
   24. POST-MAINTENANCE VALIDATION
   ============================================================================ */

SELECT
    schemaname,
    relname,
    n_live_tup,
    n_dead_tup,
    last_vacuum,
    last_autovacuum,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'maintenance_lab'
ORDER BY relname;

SELECT *
FROM maintenance_health_report;

SELECT *
FROM vacuum_policy_evaluation;


/* ============================================================================
   25. OPTIONAL SPACE RECLAMATION

   Execute separately when a table rewrite is justified.

   VACUUM FULL requires an ACCESS EXCLUSIVE lock.
   It can block readers and writers and needs temporary disk space.

   Do not run routinely as a replacement for standard VACUUM.

   Uncomment only when the operational impact has been assessed.

   VACUUM (FULL, ANALYZE, VERBOSE) maintenance_lab.employees;
   ============================================================================ */


/* ============================================================================
   26. MAINTENANCE AUDIT HISTORY
   ============================================================================ */

SELECT
    audit.audit_id,
    target.table_name,
    audit.operation,
    audit.execution_status,
    audit.live_tuples,
    audit.dead_tuples,
    audit.removed_tuples,
    audit.execution_started_at,
    audit.execution_finished_at,
    audit.execution_details
FROM maintenance_audit AS audit
JOIN maintenance_targets AS target
    ON target.target_id = audit.target_id
ORDER BY audit.execution_started_at DESC;


/* ============================================================================
   27. OPERATIONAL NOTES

   1. MVCC:
      PostgreSQL maintains multiple tuple versions to support concurrent
      transactions and snapshot visibility.

   2. Dead tuples:
      Obsolete tuple versions cannot be reclaimed until they are no
      longer potentially visible to active transactions.

   3. VACUUM:
      Makes removable tuple space reusable within the relation and
      performs visibility-map and freezing-related maintenance.

   4. VACUUM FULL:
      Rewrites a relation, requires an ACCESS EXCLUSIVE lock, and
      can return disk space to the operating system.

   5. ANALYZE:
      Samples table data and updates planner statistics. It does not
      remove dead tuples.

   6. VACUUM ANALYZE:
      Combines physical tuple maintenance with statistics collection.

   7. Autovacuum:
      Performs automatic maintenance based on thresholds, transaction
      age, configuration, worker availability and cost controls.

   8. Long-running transactions:
      Can retain old visibility horizons and prevent tuple reclamation.

   9. Transaction ID freezing:
      Prevents transaction ID wraparound by preserving visibility
      information for sufficiently old tuple versions.

   10. Statistics:
       pg_stat_user_tables reports estimated tuple counts, not exact
       physical tuple inventories.

   11. Monitoring:
       Check pg_stat_activity, pg_stat_user_tables, relfrozenxid,
       pg_settings and relation sizes.

   12. Production:
       Do not use VACUUM FULL as routine maintenance.
       Investigate long-running transactions and replication slots
       when vacuum cannot advance its cleanup horizon.

   ============================================================================ */
