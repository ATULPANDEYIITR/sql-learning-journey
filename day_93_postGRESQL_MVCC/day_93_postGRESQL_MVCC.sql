/*
===============================================================================
POSTGRESQL MVCC: MULTI-VERSION CONCURRENCY CONTROL
===============================================================================

Requirements:
    PostgreSQL 13+

This script demonstrates actual PostgreSQL MVCC behavior through:
    - Transaction IDs
    - xmin and xmax system columns
    - Snapshot inspection
    - Tuple visibility
    - Transaction isolation
    - Concurrent transaction experiments
    - UPDATE and DELETE version creation
    - Transaction rollback
    - Vacuum and dead tuple statistics
    - Relational constraints and indexes
    - PL/pgSQL functions and procedures
    - Reporting and validation

IMPORTANT:
    Execute this script in a dedicated learning database.
    The concurrency experiments require two independent database sessions.
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS mvcc_lab;

CREATE TABLE IF NOT EXISTS mvcc_lab.accounts (
    account_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_number VARCHAR(30) NOT NULL UNIQUE,
    account_holder VARCHAR(100) NOT NULL,
    balance NUMERIC(15, 2) NOT NULL
        CHECK (balance >= 0),
    account_status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE'
        CHECK (account_status IN ('ACTIVE', 'FROZEN', 'CLOSED')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS mvcc_lab.transaction_log (
    log_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id BIGINT REFERENCES mvcc_lab.accounts(account_id),
    operation VARCHAR(20) NOT NULL
        CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    transaction_id BIGINT NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    old_balance NUMERIC(15, 2),
    new_balance NUMERIC(15, 2)
);

CREATE INDEX IF NOT EXISTS idx_accounts_status
    ON mvcc_lab.accounts(account_status);

CREATE INDEX IF NOT EXISTS idx_transaction_log_account
    ON mvcc_lab.transaction_log(account_id, recorded_at DESC);

CREATE INDEX IF NOT EXISTS idx_transaction_log_xid
    ON mvcc_lab.transaction_log(transaction_id);

COMMENT ON TABLE mvcc_lab.accounts IS
'Account records used to demonstrate PostgreSQL MVCC.';

COMMENT ON COLUMN mvcc_lab.accounts.account_id IS
'Logical primary key; distinct from physical tuple identifiers.';

COMMIT;


/*
===============================================================================
1. INITIAL DATA
===============================================================================
*/

INSERT INTO mvcc_lab.accounts (
    account_number,
    account_holder,
    balance
)
VALUES
    ('ACC-1001', 'Alice', 5000.00),
    ('ACC-1002', 'Bob', 7500.00),
    ('ACC-1003', 'Charlie', 3000.00),
    ('ACC-1004', 'Diana', 10000.00)
ON CONFLICT (account_number) DO NOTHING;


/*
===============================================================================
2. INSPECT PHYSICAL TUPLE METADATA
===============================================================================

xmin: inserting transaction ID.
xmax: deleting or updating transaction ID.
ctid: physical tuple location.

These system columns expose implementation metadata.
They are not application-level primary keys.

A zero xmax commonly indicates no current deletion marker.
*/

SELECT
    account_id,
    account_number,
    account_holder,
    balance,
    xmin::text AS inserting_xid,
    xmax::text AS deleting_xid,
    ctid AS physical_tuple_location,
    tableoid::regclass AS physical_relation
FROM mvcc_lab.accounts
ORDER BY account_id;


/*
===============================================================================
3. TRANSACTION IDENTIFIERS AND SNAPSHOTS
===============================================================================
*/

SELECT
    txid_current() AS current_transaction_id,
    pg_current_xact_id() AS current_xid8,
    pg_current_snapshot() AS current_mvcc_snapshot,
    pg_snapshot_xmin(pg_current_snapshot()) AS snapshot_xmin,
    pg_snapshot_xmax(pg_current_snapshot()) AS snapshot_xmax,
    pg_snapshot_xip(pg_current_snapshot()) AS in_progress_transactions;


/*
===============================================================================
4. SNAPSHOT VISIBILITY INSPECTION
===============================================================================

pg_visible_in_snapshot determines whether an inserting transaction ID
belongs to a particular MVCC snapshot.

The snapshot and tuple metadata are observed independently.
*/

SELECT
    account_id,
    account_number,
    xmin::text AS inserting_xid,
    pg_visible_in_snapshot(
        xmin::text::xid8,
        pg_current_snapshot()
    ) AS xmin_visible_in_snapshot
FROM mvcc_lab.accounts
ORDER BY account_id;


/*
===============================================================================
5. AUDIT TRIGGER
===============================================================================
*/

CREATE OR REPLACE FUNCTION mvcc_lab.audit_account_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    affected_account_id BIGINT;
    previous_balance NUMERIC(15, 2);
    current_balance NUMERIC(15, 2);
    action_name VARCHAR(20);
BEGIN
    IF TG_OP = 'INSERT' THEN
        affected_account_id := NEW.account_id;
        previous_balance := NULL;
        current_balance := NEW.balance;
        action_name := 'INSERT';

    ELSIF TG_OP = 'UPDATE' THEN
        affected_account_id := NEW.account_id;
        previous_balance := OLD.balance;
        current_balance := NEW.balance;
        action_name := 'UPDATE';

        NEW.updated_at := clock_timestamp();

    ELSE
        affected_account_id := OLD.account_id;
        previous_balance := OLD.balance;
        current_balance := NULL;
        action_name := 'DELETE';
    END IF;

    INSERT INTO mvcc_lab.transaction_log (
        account_id,
        operation,
        transaction_id,
        old_balance,
        new_balance
    )
    VALUES (
        affected_account_id,
        action_name,
        txid_current(),
        previous_balance,
        current_balance
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS account_audit_trigger
ON mvcc_lab.accounts;

CREATE TRIGGER account_audit_trigger
AFTER INSERT OR UPDATE OR DELETE
ON mvcc_lab.accounts
FOR EACH ROW
EXECUTE FUNCTION mvcc_lab.audit_account_change();


/*
===============================================================================
6. VERSION CREATION THROUGH UPDATE
===============================================================================

PostgreSQL UPDATE normally creates a new tuple version.
The old version becomes obsolete when no active snapshot requires it.

An UPDATE does not simply overwrite the existing tuple in place.
*/

BEGIN;

UPDATE mvcc_lab.accounts
SET balance = balance + 500
WHERE account_number = 'ACC-1001';

SELECT
    account_number,
    balance,
    xmin::text AS inserting_xid,
    xmax::text AS deleting_xid,
    ctid
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1001';

COMMIT;


/*
===============================================================================
7. DELETE AND ROLLBACK
===============================================================================

A deletion performed by an uncommitted transaction is not automatically
visible as a committed deletion to other transactions.

This demonstration rolls back the deletion.
*/

BEGIN;

DELETE FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1004';

SELECT
    account_number,
    balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1004';

ROLLBACK;

SELECT
    account_number,
    balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1004';


/*
===============================================================================
8. READ COMMITTED ISOLATION
===============================================================================

Each SQL statement obtains a new snapshot.

Execute the following workflow using two independent sessions.

SESSION A:

BEGIN ISOLATION LEVEL READ COMMITTED;

SELECT balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1001';

-- Pause while Session B commits an update.

SELECT balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1001';

COMMIT;

SESSION B:

BEGIN;

UPDATE mvcc_lab.accounts
SET balance = balance + 100
WHERE account_number = 'ACC-1001';

COMMIT;

Expected:
Session A can see the newly committed balance in its second SELECT.
*/


/*
===============================================================================
9. REPEATABLE READ ISOLATION
===============================================================================

A transaction retains its snapshot throughout its execution.

SESSION A:

BEGIN ISOLATION LEVEL REPEATABLE READ;

SELECT balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1001';

-- Session B updates and commits.

SELECT balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1001';

COMMIT;

SESSION B:

BEGIN;

UPDATE mvcc_lab.accounts
SET balance = balance + 200
WHERE account_number = 'ACC-1001';

COMMIT;

Expected:
Session A continues to observe the balance from its original snapshot.

PostgreSQL Repeatable Read uses snapshot isolation and can reject
concurrent updates that would violate its transaction snapshot.
*/


/*
===============================================================================
10. CONCURRENT WRITE CONFLICT
===============================================================================

SESSION A:

BEGIN ISOLATION LEVEL REPEATABLE READ;

SELECT balance
FROM mvcc_lab.accounts
WHERE account_number = 'ACC-1002';

-- Wait for Session B to commit.

UPDATE mvcc_lab.accounts
SET balance = balance + 100
WHERE account_number = 'ACC-1002';

COMMIT;

SESSION B:

BEGIN;

UPDATE mvcc_lab.accounts
SET balance = balance + 200
WHERE account_number = 'ACC-1002';

COMMIT;

If Session B commits after Session A establishes its snapshot,
Session A's conflicting update can fail with SQLSTATE 40001.

The application should retry the complete transaction when appropriate.
*/


/*
===============================================================================
11. SERIALIZABLE ISOLATION
===============================================================================

PostgreSQL Serializable Snapshot Isolation detects dangerous dependency
structures and can abort transactions to prevent serialization anomalies.

SESSION A:

BEGIN ISOLATION LEVEL SERIALIZABLE;

SELECT SUM(balance)
FROM mvcc_lab.accounts
WHERE account_status = 'ACTIVE';

-- Perform a concurrent operation in Session B.

COMMIT;

SESSION B:

BEGIN ISOLATION LEVEL SERIALIZABLE;

UPDATE mvcc_lab.accounts
SET balance = balance + 100
WHERE account_number = 'ACC-1003';

COMMIT;

Serializable transactions may require application-level retries.
A serialization failure is not a database corruption event.
*/


/*
===============================================================================
12. TRANSACTION STATUS AND SNAPSHOT FUNCTIONS
===============================================================================
*/

SELECT
    pg_current_xact_id() AS current_transaction,
    pg_current_snapshot() AS snapshot,
    pg_snapshot_xmin(pg_current_snapshot()) AS oldest_snapshot_xid,
    pg_snapshot_xmax(pg_current_snapshot()) AS snapshot_upper_bound,
    pg_snapshot_xip(pg_current_snapshot()) AS active_xids;


/*
===============================================================================
13. REUSABLE ACCOUNT RETRIEVAL FUNCTION
===============================================================================
*/

CREATE OR REPLACE FUNCTION mvcc_lab.get_account(
    requested_account_number VARCHAR
)
RETURNS TABLE (
    account_id BIGINT,
    account_number VARCHAR,
    account_holder VARCHAR,
    balance NUMERIC,
    inserting_xid TEXT,
    deleting_xid TEXT,
    physical_location TID
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        a.account_id,
        a.account_number,
        a.account_holder,
        a.balance,
        a.xmin::text,
        a.xmax::text,
        a.ctid
    FROM mvcc_lab.accounts AS a
    WHERE a.account_number = requested_account_number;
$$;

SELECT *
FROM mvcc_lab.get_account('ACC-1001');


/*
===============================================================================
14. PROCEDURE: SAFE ACCOUNT CREDIT
===============================================================================
*/

CREATE OR REPLACE PROCEDURE mvcc_lab.credit_account(
    requested_account_number VARCHAR,
    credit_amount NUMERIC
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF credit_amount IS NULL OR credit_amount <= 0 THEN
        RAISE EXCEPTION 'Credit amount must be positive';
    END IF;

    UPDATE mvcc_lab.accounts
    SET balance = balance + credit_amount
    WHERE account_number = requested_account_number
      AND account_status = 'ACTIVE';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Account does not exist or is not active: %',
            requested_account_number;
    END IF;
END;
$$;

BEGIN;

CALL mvcc_lab.credit_account('ACC-1002', 250.00);

COMMIT;


/*
===============================================================================
15. TRANSACTION AUDIT REPORT
===============================================================================
*/

SELECT
    transaction_id,
    operation,
    COUNT(*) AS affected_records,
    MIN(recorded_at) AS first_operation,
    MAX(recorded_at) AS last_operation,
    SUM(COALESCE(new_balance, 0)) AS total_new_balance
FROM mvcc_lab.transaction_log
GROUP BY transaction_id, operation
ORDER BY transaction_id, operation;


/*
===============================================================================
16. CURRENT ACCOUNT VERSION REPORT
===============================================================================
*/

CREATE OR REPLACE VIEW mvcc_lab.account_version_report AS
SELECT
    account_id,
    account_number,
    account_holder,
    balance,
    account_status,
    xmin::text AS inserting_xid,
    xmax::text AS deleting_xid,
    ctid,
    created_at,
    updated_at
FROM mvcc_lab.accounts;

SELECT *
FROM mvcc_lab.account_version_report
ORDER BY account_id;


/*
===============================================================================
17. VALIDATION AND AGGREGATION
===============================================================================
*/

-- Account integrity.
SELECT
    COUNT(*) AS total_accounts,
    COUNT(*) FILTER (
        WHERE balance < 0
    ) AS invalid_balances,
    COUNT(*) FILTER (
        WHERE account_status = 'ACTIVE'
    ) AS active_accounts,
    SUM(balance) AS total_balance
FROM mvcc_lab.accounts;

-- Account status aggregation.
SELECT
    account_status,
    COUNT(*) AS account_count,
    SUM(balance) AS total_balance,
    AVG(balance) AS average_balance
FROM mvcc_lab.accounts
GROUP BY account_status
ORDER BY account_status;

-- Audit consistency.
SELECT
    operation,
    COUNT(*) AS operation_count
FROM mvcc_lab.transaction_log
GROUP BY operation;


/*
===============================================================================
18. PHYSICAL STORAGE STATISTICS
===============================================================================

n_live_tup and n_dead_tup are approximate statistics.
They are not an exact real-time count of MVCC-visible tuple versions.
*/

SELECT
    schemaname,
    relname,
    n_live_tup,
    n_dead_tup,
    n_tup_ins,
    n_tup_upd,
    n_tup_del,
    last_vacuum,
    last_autovacuum,
    vacuum_count,
    autovacuum_count
FROM pg_stat_user_tables
WHERE schemaname = 'mvcc_lab'
ORDER BY relname;


/*
===============================================================================
19. VACUUM AND ANALYZE
===============================================================================

VACUUM cannot remove tuple versions still needed by active snapshots.

VACUUM ANALYZE also updates planner statistics.

VACUUM must not be executed inside an explicit transaction block.
*/

VACUUM (VERBOSE, ANALYZE) mvcc_lab.accounts;

VACUUM (ANALYZE) mvcc_lab.transaction_log;


/*
===============================================================================
20. QUERY PLAN AND INDEX VALIDATION
===============================================================================
*/

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    account_number,
    account_holder,
    balance
FROM mvcc_lab.accounts
WHERE account_status = 'ACTIVE'
ORDER BY account_number;


/*
===============================================================================
21. VACUUM HORIZON AND TRANSACTION OBSERVABILITY
===============================================================================
*/

SELECT
    pid,
    usename,
    application_name,
    state,
    xact_start,
    query_start,
    backend_xid,
    backend_xmin,
    wait_event_type,
    wait_event
FROM pg_stat_activity
WHERE datname = current_database()
ORDER BY xact_start NULLS LAST;


/*
===============================================================================
22. FINAL MVCC REPORT
===============================================================================
*/

SELECT
    account_number,
    account_holder,
    balance,
    xmin::text AS xmin,
    xmax::text AS xmax,
    ctid
FROM mvcc_lab.accounts
ORDER BY account_number;

SELECT
    pg_current_snapshot() AS final_snapshot,
    pg_current_xact_id() AS reporting_transaction;

-- The laboratory schema is intentionally retained for inspection.
