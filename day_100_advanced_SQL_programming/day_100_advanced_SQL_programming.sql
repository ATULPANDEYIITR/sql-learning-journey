-- ============================================================
-- ADVANCED SQL PROGRAMMING
-- PostgreSQL 15+
--
-- Topics:
-- 1. Dynamic SQL using EXECUTE
-- 2. Safe identifier handling with format() and %I
-- 3. Parameter binding with USING
-- 4. Exception handling
-- 5. Reusable functions and procedures
-- 6. Transaction management
-- 7. Audit logging
-- 8. Dynamic reporting
-- 9. Validation and security
-- 10. Performance-oriented indexing
--
-- Execute using:
-- psql -v ON_ERROR_STOP=1 -d your_database -f advanced_sql.sql
--
-- ============================================================

CREATE SCHEMA IF NOT EXISTS advanced_sql;

SET search_path TO advanced_sql, public;

-- ============================================================
-- 1. DOMAIN TABLES
-- ============================================================

CREATE TABLE IF NOT EXISTS departments (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS employees (
    employee_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    salary NUMERIC(14, 2) NOT NULL CHECK (salary >= 0),
    department_id BIGINT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_employee_department
        FOREIGN KEY (department_id)
        REFERENCES departments(department_id)
        ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_employee_department
    ON employees(department_id);

CREATE INDEX IF NOT EXISTS idx_employee_active_salary
    ON employees(active, salary DESC);

CREATE INDEX IF NOT EXISTS idx_employee_created_at
    ON employees(created_at DESC);

-- ============================================================
-- 2. QUERY CONFIGURATION
-- ============================================================

CREATE TABLE IF NOT EXISTS query_definitions (
    query_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    query_name VARCHAR(100) NOT NULL UNIQUE,
    target_table VARCHAR(100) NOT NULL,
    operation VARCHAR(20) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT NOT NULL,

    CONSTRAINT valid_operation
        CHECK (operation IN ('SELECT', 'INSERT', 'UPDATE', 'DELETE'))
);

INSERT INTO query_definitions (
    query_name,
    target_table,
    operation,
    description
)
VALUES
(
    'employee_department_report',
    'employees',
    'SELECT',
    'Retrieve employees by department.'
),
(
    'employee_salary_update',
    'employees',
    'UPDATE',
    'Update employee salary.'
),
(
    'employee_active_search',
    'employees',
    'SELECT',
    'Retrieve active employees.'
)
ON CONFLICT (query_name) DO NOTHING;

-- ============================================================
-- 3. EXECUTION AUDIT
-- ============================================================

CREATE TABLE IF NOT EXISTS execution_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    query_name VARCHAR(100) NOT NULL,
    operation VARCHAR(20) NOT NULL,
    execution_status VARCHAR(20) NOT NULL,
    affected_rows BIGINT NOT NULL DEFAULT 0,
    error_code TEXT,
    error_message TEXT,
    execution_duration_ms NUMERIC(14, 3),
    executed_by TEXT NOT NULL DEFAULT SESSION_USER,
    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_audit_status
        CHECK (
            execution_status IN (
                'SUCCESS',
                'FAILED',
                'ROLLED_BACK'
            )
        )
);

CREATE INDEX IF NOT EXISTS idx_audit_execution_time
    ON execution_audit(executed_at DESC);

CREATE INDEX IF NOT EXISTS idx_audit_status
    ON execution_audit(execution_status, executed_at DESC);

-- ============================================================
-- 4. DATABASE OBJECT ALLOWLIST
--
-- Dynamic identifiers must be validated independently from
-- parameter values.
-- ============================================================

CREATE TABLE IF NOT EXISTS allowed_query_objects (
    object_name TEXT NOT NULL,
    column_name TEXT NOT NULL,
    selectable BOOLEAN NOT NULL DEFAULT TRUE,
    sortable BOOLEAN NOT NULL DEFAULT FALSE,
    writable BOOLEAN NOT NULL DEFAULT FALSE,

    PRIMARY KEY(object_name, column_name)
);

INSERT INTO allowed_query_objects (
    object_name,
    column_name,
    selectable,
    sortable,
    writable
)
VALUES
('employees', 'employee_id', TRUE, TRUE, FALSE),
('employees', 'employee_name', TRUE, TRUE, TRUE),
('employees', 'email', TRUE, FALSE, TRUE),
('employees', 'salary', TRUE, TRUE, TRUE),
('employees', 'department_id', TRUE, TRUE, TRUE),
('employees', 'active', TRUE, FALSE, TRUE),
('departments', 'department_id', TRUE, TRUE, FALSE),
('departments', 'department_name', TRUE, TRUE, TRUE),
('departments', 'active', TRUE, FALSE, TRUE)
ON CONFLICT DO NOTHING;

-- ============================================================
-- 5. UPDATED_AT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_employee_updated_at
ON employees;

CREATE TRIGGER trg_employee_updated_at
BEFORE UPDATE ON employees
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

-- ============================================================
-- 6. REUSABLE AUDIT FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION record_execution(
    p_query_name TEXT,
    p_operation TEXT,
    p_status TEXT,
    p_affected_rows BIGINT DEFAULT 0,
    p_error_code TEXT DEFAULT NULL,
    p_error_message TEXT DEFAULT NULL,
    p_duration_ms NUMERIC DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_audit_id BIGINT;
BEGIN
    INSERT INTO execution_audit (
        query_name,
        operation,
        execution_status,
        affected_rows,
        error_code,
        error_message,
        execution_duration_ms
    )
    VALUES (
        p_query_name,
        p_operation,
        p_status,
        p_affected_rows,
        p_error_code,
        LEFT(p_error_message, 2000),
        p_duration_ms
    )
    RETURNING audit_id INTO v_audit_id;

    RETURN v_audit_id;
END;
$$;

-- ============================================================
-- 7. SAFE DYNAMIC SELECT FUNCTION
--
-- Demonstrates:
-- format('%I', identifier)
-- EXECUTE ... USING parameter
-- Identifier allowlisting
-- Dynamic ordering
-- Exception handling
-- ============================================================

CREATE OR REPLACE FUNCTION dynamic_employee_search(
    p_table_name TEXT,
    p_filter_column TEXT,
    p_filter_value TEXT,
    p_order_column TEXT DEFAULT 'employee_id',
    p_descending BOOLEAN DEFAULT FALSE,
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    employee_id BIGINT,
    employee_name VARCHAR(150),
    email VARCHAR(255),
    salary NUMERIC(14, 2),
    department_id BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, advanced_sql
AS $$
DECLARE
    v_sql TEXT;
    v_start TIMESTAMPTZ := clock_timestamp();
    v_duration NUMERIC;
    v_rows BIGINT;
    v_direction TEXT;
BEGIN
    IF p_table_name IS NULL
       OR p_table_name <> 'employees' THEN
        RAISE EXCEPTION 'Unauthorized table.'
            USING ERRCODE = '42501';
    END IF;

    IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
        RAISE EXCEPTION 'Limit must be between 1 and 1000.'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM advanced_sql.allowed_query_objects
        WHERE object_name = p_table_name
          AND column_name = p_filter_column
          AND selectable = TRUE
    ) THEN
        RAISE EXCEPTION 'Unauthorized filter column: %',
            p_filter_column
            USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM advanced_sql.allowed_query_objects
        WHERE object_name = p_table_name
          AND column_name = p_order_column
          AND sortable = TRUE
    ) THEN
        RAISE EXCEPTION 'Unauthorized sort column: %',
            p_order_column
            USING ERRCODE = '42501';
    END IF;

    v_direction := CASE
        WHEN p_descending THEN 'DESC'
        ELSE 'ASC'
    END;

    v_sql := format(
        'SELECT
            employee_id,
            employee_name,
            email,
            salary,
            department_id
         FROM advanced_sql.%I
         WHERE %I::TEXT = $1
         ORDER BY %I %s
         LIMIT $2',
        p_table_name,
        p_filter_column,
        p_order_column,
        v_direction
    );

    RETURN QUERY EXECUTE v_sql
        USING p_filter_value, p_limit;

    GET DIAGNOSTICS v_rows = ROW_COUNT;

    v_duration :=
        EXTRACT(EPOCH FROM (
            clock_timestamp() - v_start
        )) * 1000;

    PERFORM advanced_sql.record_execution(
        'dynamic_employee_search',
        'SELECT',
        'SUCCESS',
        v_rows,
        NULL,
        NULL,
        v_duration
    );

EXCEPTION
    WHEN OTHERS THEN
        v_duration :=
            EXTRACT(EPOCH FROM (
                clock_timestamp() - v_start
            )) * 1000;

        PERFORM advanced_sql.record_execution(
            'dynamic_employee_search',
            'SELECT',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM,
            v_duration
        );

        RAISE;
END;
$$;

-- ============================================================
-- 8. DYNAMIC AGGREGATION FUNCTION
--
-- Reusable department salary analysis.
-- ============================================================

CREATE OR REPLACE FUNCTION dynamic_department_report(
    p_group_column TEXT,
    p_minimum_salary NUMERIC DEFAULT 0
)
RETURNS TABLE (
    group_value TEXT,
    employee_count BIGINT,
    average_salary NUMERIC,
    maximum_salary NUMERIC
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, advanced_sql
AS $$
DECLARE
    v_sql TEXT;
BEGIN
    IF p_minimum_salary < 0 THEN
        RAISE EXCEPTION 'Minimum salary cannot be negative.'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM advanced_sql.allowed_query_objects
        WHERE object_name = 'employees'
          AND column_name = p_group_column
          AND selectable = TRUE
    ) THEN
        RAISE EXCEPTION 'Invalid aggregation column.'
            USING ERRCODE = '42501';
    END IF;

    v_sql := format(
        'SELECT
            %I::TEXT,
            COUNT(*)::BIGINT,
            ROUND(AVG(salary), 2),
            ROUND(MAX(salary), 2)
         FROM advanced_sql.employees
         WHERE active = TRUE
           AND salary >= $1
         GROUP BY %I
         ORDER BY COUNT(*) DESC',
        p_group_column,
        p_group_column
    );

    RETURN QUERY EXECUTE v_sql
        USING p_minimum_salary;

EXCEPTION
    WHEN OTHERS THEN
        PERFORM advanced_sql.record_execution(
            'dynamic_department_report',
            'SELECT',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE;
END;
$$;

-- ============================================================
-- 9. REUSABLE SALARY UPDATE FUNCTION
--
-- Demonstrates UPDATE ... RETURNING and exception handling.
-- ============================================================

CREATE OR REPLACE FUNCTION update_employee_salary(
    p_employee_id BIGINT,
    p_percentage NUMERIC
)
RETURNS TABLE (
    updated_employee_id BIGINT,
    old_salary NUMERIC,
    new_salary NUMERIC
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, advanced_sql
AS $$
DECLARE
    v_start TIMESTAMPTZ := clock_timestamp();
    v_rows BIGINT;
    v_duration NUMERIC;
BEGIN
    IF p_employee_id <= 0 THEN
        RAISE EXCEPTION 'Invalid employee identifier.'
            USING ERRCODE = '22023';
    END IF;

    IF p_percentage < 0 OR p_percentage > 100 THEN
        RAISE EXCEPTION 'Percentage must be between 0 and 100.'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    UPDATE advanced_sql.employees AS e
    SET salary = ROUND(
        e.salary * (1 + p_percentage / 100),
        2
    )
    WHERE e.employee_id = p_employee_id
      AND e.active = TRUE
    RETURNING
        e.employee_id,
        ROUND(
            e.salary / (1 + p_percentage / 100),
            2
        ),
        e.salary;

    GET DIAGNOSTICS v_rows = ROW_COUNT;

    v_duration :=
        EXTRACT(EPOCH FROM (
            clock_timestamp() - v_start
        )) * 1000;

    PERFORM advanced_sql.record_execution(
        'update_employee_salary',
        'UPDATE',
        'SUCCESS',
        v_rows,
        NULL,
        NULL,
        v_duration
    );

EXCEPTION
    WHEN OTHERS THEN
        PERFORM advanced_sql.record_execution(
            'update_employee_salary',
            'UPDATE',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE;
END;
$$;

-- ============================================================
-- 10. REUSABLE DYNAMIC INSERT PROCEDURE
--
-- Identifiers are validated.
-- Data values are passed through USING.
-- ============================================================

CREATE OR REPLACE PROCEDURE insert_employee_dynamic(
    p_table_name TEXT,
    p_name TEXT,
    p_email TEXT,
    p_salary NUMERIC,
    p_department_id BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, advanced_sql
AS $$
DECLARE
    v_sql TEXT;
    v_employee_id BIGINT;
BEGIN
    IF p_table_name <> 'employees' THEN
        RAISE EXCEPTION 'Unauthorized insert target.'
            USING ERRCODE = '42501';
    END IF;

    IF p_name IS NULL OR LENGTH(TRIM(p_name)) = 0 THEN
        RAISE EXCEPTION 'Employee name is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_email IS NULL
       OR p_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
    THEN
        RAISE EXCEPTION 'Invalid email address.'
            USING ERRCODE = '22023';
    END IF;

    IF p_salary IS NULL OR p_salary < 0 THEN
        RAISE EXCEPTION 'Invalid salary.'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM advanced_sql.departments
        WHERE department_id = p_department_id
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'Department is unavailable.'
            USING ERRCODE = '23503';
    END IF;

    v_sql := format(
        'INSERT INTO advanced_sql.%I
            (employee_name, email, salary, department_id)
         VALUES ($1, $2, $3, $4)
         RETURNING employee_id',
        p_table_name
    );

    EXECUTE v_sql
        INTO v_employee_id
        USING
            TRIM(p_name),
            LOWER(TRIM(p_email)),
            p_salary,
            p_department_id;

    PERFORM advanced_sql.record_execution(
        'insert_employee_dynamic',
        'INSERT',
        'SUCCESS',
        1
    );

    RAISE NOTICE 'Employee inserted. ID: %', v_employee_id;

EXCEPTION
    WHEN unique_violation THEN
        PERFORM advanced_sql.record_execution(
            'insert_employee_dynamic',
            'INSERT',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE EXCEPTION 'Employee email already exists.'
            USING ERRCODE = '23505';

    WHEN foreign_key_violation THEN
        PERFORM advanced_sql.record_execution(
            'insert_employee_dynamic',
            'INSERT',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE;

    WHEN OTHERS THEN
        PERFORM advanced_sql.record_execution(
            'insert_employee_dynamic',
            'INSERT',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE;
END;
$$;

-- ============================================================
-- 11. TRANSACTION-CONTROLLED PROCEDURE
--
-- PostgreSQL procedures can manage transactions when called
-- in an eligible top-level CALL context.
--
-- This procedure deliberately does not issue COMMIT or ROLLBACK.
-- The caller controls the transaction boundary.
-- ============================================================

CREATE OR REPLACE PROCEDURE process_salary_adjustment(
    p_employee_id BIGINT,
    p_percentage NUMERIC
)
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_updated BIGINT;
BEGIN
    IF p_percentage < 0 OR p_percentage > 100 THEN
        RAISE EXCEPTION 'Invalid salary adjustment percentage.';
    END IF;

    UPDATE advanced_sql.employees
    SET salary = ROUND(
        salary * (1 + p_percentage / 100),
        2
    )
    WHERE employee_id = p_employee_id
      AND active = TRUE;

    GET DIAGNOSTICS v_updated = ROW_COUNT;

    IF v_updated = 0 THEN
        RAISE EXCEPTION
            'No active employee found for ID %',
            p_employee_id;
    END IF;

    PERFORM advanced_sql.record_execution(
        'process_salary_adjustment',
        'UPDATE',
        'SUCCESS',
        v_updated
    );

EXCEPTION
    WHEN OTHERS THEN
        PERFORM advanced_sql.record_execution(
            'process_salary_adjustment',
            'UPDATE',
            'FAILED',
            0,
            SQLSTATE,
            SQLERRM
        );

        RAISE;
END;
$$;

-- ============================================================
-- 12. REUSABLE QUERY EXECUTION VIEW
-- ============================================================

CREATE OR REPLACE VIEW execution_summary AS
SELECT
    query_name,
    operation,
    execution_status,
    COUNT(*) AS execution_count,
    SUM(affected_rows) AS total_affected_rows,
    ROUND(
        AVG(execution_duration_ms),
        3
    ) AS average_duration_ms,
    MAX(executed_at) AS last_execution
FROM execution_audit
GROUP BY
    query_name,
    operation,
    execution_status;

-- ============================================================
-- 13. REPORTING FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION get_query_performance_report()
RETURNS TABLE (
    query_name VARCHAR,
    total_executions BIGINT,
    successful_executions BIGINT,
    failed_executions BIGINT,
    average_duration_ms NUMERIC
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        a.query_name::VARCHAR,
        COUNT(*)::BIGINT,
        COUNT(*) FILTER (
            WHERE a.execution_status = 'SUCCESS'
        )::BIGINT,
        COUNT(*) FILTER (
            WHERE a.execution_status = 'FAILED'
        )::BIGINT,
        ROUND(
            AVG(a.execution_duration_ms),
            3
        )
    FROM advanced_sql.execution_audit a
    GROUP BY a.query_name
    ORDER BY COUNT(*) DESC;
$$;

-- ============================================================
-- 14. SAMPLE DATA
-- ============================================================

INSERT INTO departments(department_name)
VALUES
    ('Engineering'),
    ('Security'),
    ('Research'),
    ('Operations')
ON CONFLICT (department_name) DO NOTHING;

INSERT INTO employees(
    employee_name,
    email,
    salary,
    department_id
)
SELECT
    sample.employee_name,
    sample.email,
    sample.salary,
    department.department_id
FROM (
    VALUES
        ('Aarav Sharma', 'aarav@example.com', 85000::NUMERIC, 'Engineering'),
        ('Meera Singh', 'meera@example.com', 105000::NUMERIC, 'Engineering'),
        ('Kabir Verma', 'kabir@example.com', 92000::NUMERIC, 'Security'),
        ('Ananya Rao', 'ananya@example.com', 120000::NUMERIC, 'Research'),
        ('Rohan Gupta', 'rohan@example.com', 75000::NUMERIC, 'Operations')
) AS sample(employee_name, email, salary, department_name)
JOIN departments department
    ON department.department_name = sample.department_name
ON CONFLICT (email) DO NOTHING;

-- ============================================================
-- 15. EXECUTION EXAMPLES
-- ============================================================

-- Example A: Dynamic SELECT using safe identifiers and bound values.

SELECT *
FROM dynamic_employee_search(
    'employees',
    'department_id',
    '1',
    'salary',
    TRUE,
    20
);

-- Example B: Dynamic department aggregation.

SELECT *
FROM dynamic_department_report(
    'department_id',
    50000
);

-- Example C: Salary update with RETURNING.

SELECT *
FROM update_employee_salary(
    (
        SELECT employee_id
        FROM employees
        WHERE email = 'aarav@example.com'
    ),
    10
);

-- Example D: Dynamic INSERT.

CALL insert_employee_dynamic(
    'employees',
    'Ishita Kapoor',
    'ishita@example.com',
    88000,
    (
        SELECT department_id
        FROM departments
        WHERE department_name = 'Security'
    )
);

-- Example E: Transaction-controlled processing.

BEGIN;

CALL process_salary_adjustment(
    (
        SELECT employee_id
        FROM employees
        WHERE email = 'meera@example.com'
    ),
    5
);

COMMIT;

-- Example F: Transaction rollback demonstration.

BEGIN;

SAVEPOINT before_invalid_operation;

DO $$
BEGIN
    BEGIN
        UPDATE advanced_sql.employees
        SET salary = -100
        WHERE employee_id = -1;

        RAISE EXCEPTION 'Simulated business failure.';

    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE
                'Operation failed: % (%)',
                SQLERRM,
                SQLSTATE;

            RAISE;
    END;
END;
$$;

-- The preceding DO block raises an error. In an interactive
-- session, rollback the failed transaction explicitly.
-- This statement is intended as a separate recovery command:
-- ROLLBACK;

-- ============================================================
-- 16. RETRIEVAL QUERIES
-- ============================================================

-- Active employee retrieval.

SELECT
    employee_id,
    employee_name,
    salary,
    department_id
FROM employees
WHERE active = TRUE
ORDER BY salary DESC;

-- Department-level aggregation.

SELECT
    d.department_name,
    COUNT(e.employee_id) AS employee_count,
    ROUND(AVG(e.salary), 2) AS average_salary,
    SUM(e.salary) AS total_salary
FROM departments d
LEFT JOIN employees e
    ON e.department_id = d.department_id
   AND e.active = TRUE
GROUP BY d.department_id, d.department_name
ORDER BY total_salary DESC NULLS LAST;

-- CTE-based salary classification.

WITH salary_classification AS (
    SELECT
        employee_id,
        employee_name,
        salary,
        CASE
            WHEN salary >= 100000 THEN 'HIGH'
            WHEN salary >= 80000 THEN 'MEDIUM'
            ELSE 'STANDARD'
        END AS salary_category
    FROM employees
    WHERE active = TRUE
)
SELECT
    salary_category,
    COUNT(*) AS employee_count,
    ROUND(AVG(salary), 2) AS average_salary
FROM salary_classification
GROUP BY salary_category
ORDER BY average_salary DESC;

-- ============================================================
-- 17. EXCEPTION AND EXECUTION REPORTS
-- ============================================================

SELECT *
FROM execution_summary
ORDER BY last_execution DESC;

SELECT *
FROM get_query_performance_report();

SELECT
    audit_id,
    query_name,
    execution_status,
    error_code,
    error_message,
    executed_at
FROM execution_audit
WHERE execution_status = 'FAILED'
ORDER BY executed_at DESC;

-- ============================================================
-- 18. QUERY DEFINITION RETRIEVAL
-- ============================================================

SELECT
    query_name,
    target_table,
    operation,
    enabled,
    description
FROM query_definitions
WHERE enabled = TRUE
ORDER BY query_name;

-- ============================================================
-- 19. VALIDATION REPORT
-- ============================================================

SELECT
    'NEGATIVE SALARIES' AS validation,
    COUNT(*) AS invalid_records
FROM employees
WHERE salary < 0

UNION ALL

SELECT
    'INVALID EMAILS',
    COUNT(*)
FROM employees
WHERE email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'

UNION ALL

SELECT
    'MISSING DEPARTMENTS',
    COUNT(*)
FROM employees e
LEFT JOIN departments d
    ON d.department_id = e.department_id
WHERE d.department_id IS NULL;

-- ============================================================
-- 20. DYNAMIC QUERY PLANNING
--
-- EXPLAIN ANALYZE can be used to inspect actual execution.
-- Use only trusted, validated statements.
-- ============================================================

EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    employee_id,
    employee_name,
    salary
FROM employees
WHERE active = TRUE
  AND salary >= 90000
ORDER BY salary DESC;

-- ============================================================
-- END OF ADVANCED SQL PROGRAMMING SCRIPT
-- ============================================================
