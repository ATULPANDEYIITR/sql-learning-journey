/*
===============================================================================
STORED FUNCTIONS: POSTGRESQL FUNCTION DEVELOPMENT AND EXECUTION
===============================================================================

Demonstrates:
1. CREATE FUNCTION
2. Function parameters and parameter modes
3. Return types
4. Scalar functions
5. RETURNS TABLE
6. RETURNS SETOF
7. OUT and INOUT parameters
8. SQL-language functions
9. PL/pgSQL functions
10. Function execution with SELECT
11. Function composition
12. Exception handling
13. Function overloading
14. Function metadata
15. Procedures versus functions
16. Transactional execution
17. Security and privileges
18. Query optimization and indexes

Compatible with PostgreSQL 14+.

Run this script using psql or a PostgreSQL SQL client.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS stored_function_lab;

SET search_path TO stored_function_lab, public;

-- Remove demonstration objects when rerunning the script.
DROP VIEW IF EXISTS account_summary CASCADE;
DROP TABLE IF EXISTS transactions CASCADE;
DROP TABLE IF EXISTS accounts CASCADE;
DROP TABLE IF EXISTS function_audit CASCADE;

DROP FUNCTION IF EXISTS calculate_total(NUMERIC, INTEGER) CASCADE;
DROP FUNCTION IF EXISTS calculate_discount(NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS calculate_tax(NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS calculate_invoice(NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS classify_transaction(NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS calculate_balance(NUMERIC, NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS get_account_balance(INTEGER) CASCADE;
DROP FUNCTION IF EXISTS get_account_transactions(INTEGER) CASCADE;
DROP FUNCTION IF EXISTS get_account_summary() CASCADE;
DROP FUNCTION IF EXISTS transfer_funds(INTEGER, INTEGER, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS calculate_discounted_total(NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS calculate_with_tax(NUMERIC, NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS demonstrate_output_parameters(NUMERIC) CASCADE;
DROP FUNCTION IF EXISTS normalize_account_name(TEXT) CASCADE;
DROP PROCEDURE IF EXISTS record_account_transfer(INTEGER, INTEGER, NUMERIC) CASCADE;

-- ============================================================================
-- 1. RELATIONAL DATA MODEL
-- ============================================================================

CREATE TABLE accounts (
    account_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_name VARCHAR(100) NOT NULL,
    balance NUMERIC(14, 2) NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT account_name_not_empty
        CHECK (LENGTH(TRIM(account_name)) > 0),

    CONSTRAINT nonnegative_account_balance
        CHECK (balance >= 0)
);

CREATE TABLE transactions (
    transaction_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id INTEGER NOT NULL,
    amount NUMERIC(14, 2) NOT NULL,
    transaction_type VARCHAR(10) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_transaction_amount
        CHECK (amount > 0),

    CONSTRAINT valid_transaction_type
        CHECK (transaction_type IN ('CREDIT', 'DEBIT')),

    CONSTRAINT transaction_account_fk
        FOREIGN KEY (account_id)
        REFERENCES accounts(account_id)
        ON DELETE RESTRICT
);

CREATE INDEX idx_transactions_account
    ON transactions(account_id);

CREATE INDEX idx_transactions_created_at
    ON transactions(created_at DESC);

CREATE INDEX idx_transactions_type
    ON transactions(transaction_type);

CREATE TABLE function_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    function_name TEXT NOT NULL,
    execution_status TEXT NOT NULL,
    execution_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_execution_status
        CHECK (execution_status IN ('SUCCESS', 'FAILURE'))
);

CREATE INDEX idx_function_audit_name_date
    ON function_audit(function_name, executed_at DESC);

-- ============================================================================
-- 2. SAMPLE RECORDS
-- ============================================================================

INSERT INTO accounts (account_name, balance)
VALUES
    ('Operations Account', 100000.00),
    ('Research Account', 50000.00),
    ('Technology Account', 25000.00),
    ('Administration Account', 10000.00);

INSERT INTO transactions (
    account_id,
    amount,
    transaction_type
)
VALUES
    (1, 10000.00, 'CREDIT'),
    (1, 5000.00, 'DEBIT'),
    (2, 15000.00, 'CREDIT'),
    (3, 2500.00, 'DEBIT');

-- ============================================================================
-- 3. SQL-LANGUAGE SCALAR FUNCTION
-- ============================================================================

-- Parameters are IN by default.
-- The return type is NUMERIC.

CREATE OR REPLACE FUNCTION calculate_total(
    p_unit_price NUMERIC,
    p_quantity INTEGER
)
RETURNS NUMERIC
LANGUAGE SQL
IMMUTABLE
STRICT
PARALLEL SAFE
AS $function$
    SELECT ROUND(p_unit_price * p_quantity, 2);
$function$;

-- Execute:
-- SELECT calculate_total(250.00, 4);

-- ============================================================================
-- 4. PL/pgSQL FUNCTION WITH VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_discount(
    p_amount NUMERIC,
    p_percentage NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $function$
BEGIN
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Amount must be nonnegative'
            USING ERRCODE = '22023';
    END IF;

    IF p_percentage IS NULL
       OR p_percentage < 0
       OR p_percentage > 100 THEN
        RAISE EXCEPTION
            'Discount percentage must be between 0 and 100'
            USING ERRCODE = '22023';
    END IF;

    RETURN ROUND(
        p_amount * p_percentage / 100,
        2
    );
END;
$function$;

-- ============================================================================
-- 5. FUNCTION COMPOSITION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_tax(
    p_amount NUMERIC,
    p_tax_rate NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $function$
BEGIN
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Invalid amount';
    END IF;

    IF p_tax_rate IS NULL
       OR p_tax_rate < 0
       OR p_tax_rate > 100 THEN
        RAISE EXCEPTION 'Invalid tax rate';
    END IF;

    RETURN ROUND(
        p_amount * p_tax_rate / 100,
        2
    );
END;
$function$;

CREATE OR REPLACE FUNCTION calculate_invoice(
    p_amount NUMERIC,
    p_tax_rate NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE
    v_tax NUMERIC;
BEGIN
    v_tax := calculate_tax(
        p_amount,
        p_tax_rate
    );

    RETURN ROUND(p_amount + v_tax, 2);
END;
$function$;

-- ============================================================================
-- 6. FUNCTION WITH CONDITIONAL RETURN VALUES
-- ============================================================================

CREATE OR REPLACE FUNCTION classify_transaction(
    p_amount NUMERIC
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
STRICT
AS $function$
BEGIN
    IF p_amount < 0 THEN
        RAISE EXCEPTION 'Amount cannot be negative';
    ELSIF p_amount >= 100000 THEN
        RETURN 'HIGH_VALUE';
    ELSIF p_amount >= 10000 THEN
        RETURN 'MEDIUM_VALUE';
    ELSE
        RETURN 'STANDARD';
    END IF;
END;
$function$;

-- ============================================================================
-- 7. FUNCTION WITH MULTIPLE PARAMETERS
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_balance(
    p_opening_balance NUMERIC,
    p_credit NUMERIC,
    p_debit NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE
    v_closing_balance NUMERIC;
BEGIN
    IF p_opening_balance IS NULL
       OR p_credit IS NULL
       OR p_debit IS NULL THEN
        RAISE EXCEPTION 'All balance parameters are required';
    END IF;

    IF p_opening_balance < 0
       OR p_credit < 0
       OR p_debit < 0 THEN
        RAISE EXCEPTION 'Values cannot be negative';
    END IF;

    v_closing_balance :=
        p_opening_balance + p_credit - p_debit;

    IF v_closing_balance < 0 THEN
        RAISE EXCEPTION 'Insufficient balance';
    END IF;

    RETURN ROUND(v_closing_balance, 2);
END;
$function$;

-- ============================================================================
-- 8. FUNCTION WITH OUT PARAMETER
-- ============================================================================

-- OUT parameters become columns in the function result.

CREATE OR REPLACE FUNCTION demonstrate_output_parameters(
    IN p_amount NUMERIC,
    OUT p_tax NUMERIC,
    OUT p_total NUMERIC
)
LANGUAGE plpgsql
AS $function$
BEGIN
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Invalid amount';
    END IF;

    p_tax := ROUND(p_amount * 0.18, 2);
    p_total := p_amount + p_tax;
END;
$function$;

-- Execute:
-- SELECT * FROM demonstrate_output_parameters(1000);

-- ============================================================================
-- 9. FUNCTION WITH INOUT PARAMETER
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_with_tax(
    INOUT p_amount NUMERIC,
    IN p_tax_rate NUMERIC
)
LANGUAGE plpgsql
AS $function$
BEGIN
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Invalid amount';
    END IF;

    IF p_tax_rate IS NULL
       OR p_tax_rate < 0
       OR p_tax_rate > 100 THEN
        RAISE EXCEPTION 'Invalid tax rate';
    END IF;

    p_amount := ROUND(
        p_amount * (1 + p_tax_rate / 100),
        2
    );
END;
$function$;

-- Execute:
-- SELECT calculate_with_tax(1000, 18);

-- ============================================================================
-- 10. FUNCTION RETURNING A TABLE
-- ============================================================================

CREATE OR REPLACE FUNCTION get_account_transactions(
    p_account_id INTEGER
)
RETURNS TABLE (
    transaction_id BIGINT,
    amount NUMERIC,
    transaction_type VARCHAR,
    transaction_date TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $function$
BEGIN
    IF p_account_id IS NULL OR p_account_id <= 0 THEN
        RAISE EXCEPTION 'Invalid account ID';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM accounts
        WHERE account_id = p_account_id
    ) THEN
        RAISE EXCEPTION 'Account does not exist';
    END IF;

    RETURN QUERY
    SELECT
        t.transaction_id,
        t.amount,
        t.transaction_type::VARCHAR,
        t.created_at
    FROM transactions t
    WHERE t.account_id = p_account_id
    ORDER BY t.created_at DESC;
END;
$function$;

-- ============================================================================
-- 11. FUNCTION RETURNING SETOF RECORDS
-- ============================================================================

CREATE OR REPLACE FUNCTION get_account_summary()
RETURNS TABLE (
    account_id INTEGER,
    account_name VARCHAR,
    current_balance NUMERIC,
    transaction_count BIGINT
)
LANGUAGE SQL
STABLE
AS $function$
    SELECT
        a.account_id,
        a.account_name,
        a.balance,
        COUNT(t.transaction_id)
    FROM accounts a
    LEFT JOIN transactions t
        ON t.account_id = a.account_id
    GROUP BY
        a.account_id,
        a.account_name,
        a.balance
    ORDER BY a.account_id;
$function$;

-- ============================================================================
-- 12. FUNCTION WITH DATABASE LOOKUP
-- ============================================================================

CREATE OR REPLACE FUNCTION get_account_balance(
    p_account_id INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_balance NUMERIC;
BEGIN
    IF p_account_id IS NULL OR p_account_id <= 0 THEN
        RAISE EXCEPTION 'Invalid account ID';
    END IF;

    SELECT balance
    INTO v_balance
    FROM accounts
    WHERE account_id = p_account_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account % does not exist',
            p_account_id;
    END IF;

    RETURN v_balance;
END;
$function$;

-- ============================================================================
-- 13. NORMALIZATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION normalize_account_name(
    p_name TEXT
)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
STRICT
PARALLEL SAFE
AS $function$
    SELECT INITCAP(TRIM(p_name));
$function$;

-- ============================================================================
-- 14. TRANSACTIONAL FUNCTION
-- ============================================================================

-- PostgreSQL functions execute inside the calling transaction.
-- A function cannot independently COMMIT or ROLLBACK.
-- This function updates both accounts atomically.

CREATE OR REPLACE FUNCTION transfer_funds(
    p_source_account INTEGER,
    p_destination_account INTEGER,
    p_amount NUMERIC
)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
AS $function$
DECLARE
    v_source_balance NUMERIC;
BEGIN
    IF p_source_account IS NULL
       OR p_destination_account IS NULL
       OR p_source_account = p_destination_account THEN
        RAISE EXCEPTION 'Invalid source or destination account';
    END IF;

    IF p_amount IS NULL
       OR p_amount <= 0
       OR p_amount > 1000000000 THEN
        RAISE EXCEPTION 'Invalid transfer amount';
    END IF;

    -- Lock accounts in deterministic order to reduce deadlock risk.
    PERFORM account_id
    FROM accounts
    WHERE account_id IN (
        p_source_account,
        p_destination_account
    )
    ORDER BY account_id
    FOR UPDATE;

    IF (
        SELECT COUNT(*)
        FROM accounts
        WHERE account_id IN (
            p_source_account,
            p_destination_account
        )
    ) <> 2 THEN
        RAISE EXCEPTION 'One or both accounts do not exist';
    END IF;

    SELECT balance
    INTO v_source_balance
    FROM accounts
    WHERE account_id = p_source_account;

    IF v_source_balance < p_amount THEN
        RAISE EXCEPTION 'Insufficient funds';
    END IF;

    UPDATE accounts
    SET balance = balance - p_amount
    WHERE account_id = p_source_account;

    UPDATE accounts
    SET balance = balance + p_amount
    WHERE account_id = p_destination_account;

    INSERT INTO transactions (
        account_id,
        amount,
        transaction_type
    )
    VALUES
        (p_source_account, p_amount, 'DEBIT'),
        (p_destination_account, p_amount, 'CREDIT');

    RETURN 'TRANSFER_SUCCESSFUL';
END;
$function$;

-- ============================================================================
-- 15. DATABASE TRIGGER FOR AUDIT RECORDS
-- ============================================================================

CREATE OR REPLACE FUNCTION audit_account_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
BEGIN
    INSERT INTO function_audit (
        function_name,
        execution_status,
        execution_details
    )
    VALUES (
        'account_update_trigger',
        'SUCCESS',
        JSONB_BUILD_OBJECT(
            'account_id', NEW.account_id,
            'old_balance', OLD.balance,
            'new_balance', NEW.balance
        )
    );

    RETURN NEW;
END;
$function$;

CREATE TRIGGER trg_account_update_audit
AFTER UPDATE OF balance ON accounts
FOR EACH ROW
WHEN (OLD.balance IS DISTINCT FROM NEW.balance)
EXECUTE FUNCTION audit_account_update();

-- ============================================================================
-- 16. STORED PROCEDURE
-- ============================================================================

-- A procedure is invoked using CALL.
-- Unlike a function, a procedure can manage transactions in
-- appropriate top-level CALL execution contexts.

CREATE OR REPLACE PROCEDURE record_account_transfer(
    IN p_source INTEGER,
    IN p_destination INTEGER,
    IN p_amount NUMERIC
)
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_result TEXT;
BEGIN
    v_result := transfer_funds(
        p_source,
        p_destination,
        p_amount
    );

    RAISE NOTICE 'Procedure result: %', v_result;
END;
$procedure$;

-- ============================================================================
-- 17. FUNCTION EXECUTION AND RETRIEVAL
-- ============================================================================

-- Scalar function execution.
SELECT calculate_total(250.00, 4) AS order_total;

SELECT calculate_discount(1000.00, 10)
    AS discount_amount;

SELECT calculate_tax(1000.00, 18)
    AS tax_amount;

SELECT calculate_invoice(1000.00, 18)
    AS invoice_total;

SELECT classify_transaction(150000.00)
    AS transaction_category;

SELECT calculate_balance(50000, 15000, 10000)
    AS closing_balance;

-- OUT parameter execution.
SELECT *
FROM demonstrate_output_parameters(1000.00);

-- INOUT parameter execution.
SELECT calculate_with_tax(1000.00, 18);

-- Table-returning function.
SELECT *
FROM get_account_transactions(1);

-- Set-returning function.
SELECT *
FROM get_account_summary();

-- Database lookup function.
SELECT get_account_balance(1);

-- Text normalization.
SELECT normalize_account_name('   operations ACCOUNT   ');

-- ============================================================================
-- 18. FUNCTION COMPOSITION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_discounted_total(
    p_amount NUMERIC,
    p_discount NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE
    v_discount NUMERIC;
BEGIN
    v_discount := calculate_discount(
        p_amount,
        p_discount
    );

    RETURN ROUND(p_amount - v_discount, 2);
END;
$function$;

SELECT calculate_discounted_total(5000, 10);

-- ============================================================================
-- 19. FUNCTION OVERLOADING
-- ============================================================================

-- PostgreSQL allows functions with the same name
-- when their parameter signatures differ.

CREATE OR REPLACE FUNCTION describe_value(
    p_value INTEGER
)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
STRICT
AS $function$
    SELECT 'INTEGER: ' || p_value::TEXT;
$function$;

CREATE OR REPLACE FUNCTION describe_value(
    p_value TEXT
)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
STRICT
AS $function$
    SELECT 'TEXT: ' || p_value;
$function$;

SELECT describe_value(100);
SELECT describe_value('Stored Functions');

-- ============================================================================
-- 20. FUNCTION METADATA AND SYSTEM CATALOG
-- ============================================================================

SELECT
    n.nspname AS schema_name,
    p.proname AS function_name,
    pg_get_function_arguments(p.oid) AS parameters,
    pg_get_function_result(p.oid) AS return_type,
    l.lanname AS language,
    p.provolatile AS volatility,
    p.prosecdef AS security_definer
FROM pg_proc p
JOIN pg_namespace n
    ON n.oid = p.pronamespace
JOIN pg_language l
    ON l.oid = p.prolang
WHERE n.nspname = 'stored_function_lab'
ORDER BY p.proname;

-- ============================================================================
-- 21. FUNCTION EXECUTION AUDIT
-- ============================================================================

SELECT
    audit_id,
    function_name,
    execution_status,
    execution_details,
    executed_at
FROM function_audit
ORDER BY executed_at DESC;

-- ============================================================================
-- 22. AGGREGATION AND REPORTING
-- ============================================================================

SELECT
    account_id,
    account_name,
    current_balance,
    transaction_count
FROM get_account_summary()
WHERE current_balance >= 10000
ORDER BY current_balance DESC;

SELECT
    transaction_type,
    COUNT(*) AS transaction_count,
    SUM(amount) AS total_amount
FROM transactions
GROUP BY transaction_type;

-- ============================================================================
-- 23. TRANSACTIONAL WORKFLOW
-- ============================================================================

-- A failed function call aborts its current transaction unless
-- the error is handled with a savepoint or exception block.

SAVEPOINT before_transfer;

SELECT transfer_funds(
    1,
    2,
    1000.00
);

RELEASE SAVEPOINT before_transfer;

-- Demonstrate isolated failure handling using a savepoint.
SAVEPOINT before_invalid_transfer;

DO $block$
BEGIN
    BEGIN
        PERFORM transfer_funds(
            1,
            2,
            999999999.00
        );

    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Transfer rejected: %', SQLERRM;
    END;
END;
$block$;

RELEASE SAVEPOINT before_invalid_transfer;

-- ============================================================================
-- 24. FUNCTION SECURITY AND PERMISSIONS
-- ============================================================================

-- Functions normally execute with the caller's privileges.
-- SECURITY DEFINER changes that behavior and must be used carefully.
--
-- This demonstration function does not require elevated privileges.

REVOKE ALL ON FUNCTION get_account_balance(INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION transfer_funds(INTEGER, INTEGER, NUMERIC)
    FROM PUBLIC;

-- A production deployment should grant EXECUTE to a dedicated role:
--
-- GRANT USAGE ON SCHEMA stored_function_lab TO application_role;
-- GRANT EXECUTE ON FUNCTION
--     stored_function_lab.get_account_balance(INTEGER)
--     TO application_role;
--
-- GRANT EXECUTE ON FUNCTION
--     stored_function_lab.transfer_funds(INTEGER, INTEGER, NUMERIC)
--     TO application_role;
--
-- The application_role must be created by an authorized administrator.

-- ============================================================================
-- 25. FUNCTION PERFORMANCE INSPECTION
-- ============================================================================

EXPLAIN
SELECT *
FROM get_account_summary();

EXPLAIN
SELECT *
FROM transactions
WHERE account_id = 1
ORDER BY created_at DESC;

-- ============================================================================
-- 26. VALIDATION QUERIES
-- ============================================================================

-- Invalid account balance:
-- INSERT INTO accounts(account_name, balance)
-- VALUES ('Invalid Account', -100);

-- Invalid discount:
-- SELECT calculate_discount(1000, 150);

-- Invalid transfer:
-- SELECT transfer_funds(1, 1, 100);

-- Invalid account:
-- SELECT get_account_balance(999999);

-- ============================================================================
-- 27. FINAL DATA RETRIEVAL
-- ============================================================================

SELECT
    account_id,
    account_name,
    balance
FROM accounts
ORDER BY account_id;

SELECT
    transaction_id,
    account_id,
    amount,
    transaction_type
FROM transactions
ORDER BY transaction_id;

SELECT
    function_name,
    execution_status,
    executed_at
FROM function_audit
ORDER BY audit_id;

COMMIT;

/*
===============================================================================
IMPORTANT POSTGRESQL FUNCTION RULES
===============================================================================

1. CREATE FUNCTION defines a reusable database routine.

2. Parameters can be IN, OUT, or INOUT.

3. RETURNS declares the function's return type.

4. RETURNS TABLE declares named columns in the result.

5. RETURNS SETOF returns multiple values or records.

6. LANGUAGE SQL implements functions using SQL statements.

7. LANGUAGE plpgsql supports procedural statements, variables,
   conditionals, loops, and exception handling.

8. SELECT executes a function that returns a value.

9. CALL executes a stored procedure.

10. IMMUTABLE means the result depends only on its arguments.

11. STABLE means the result is consistent within a single statement.

12. VOLATILE allows results or database state to change between calls.

13. STRICT prevents execution when an input argument is NULL.

14. SECURITY DEFINER executes with the function owner's privileges.
    It requires careful ownership and search_path management.

15. Function errors propagate through the calling transaction unless
    explicitly handled.

16. SQL functions may be inlined by PostgreSQL when their structure
    and execution context permit it.

17. Appropriate indexes improve database lookup performance.

18. Function execution does not automatically guarantee efficient
    query plans. Examine actual workloads with EXPLAIN ANALYZE.

===============================================================================
*/
