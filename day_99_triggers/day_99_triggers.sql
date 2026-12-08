-- ============================================================
-- DATABASE TRIGGERS: BEFORE, AFTER, INSTEAD OF
-- PostgreSQL 15+
--
-- Demonstrates:
-- 1. BEFORE ROW triggers
-- 2. AFTER ROW triggers
-- 3. AFTER STATEMENT triggers
-- 4. INSTEAD OF triggers on views
-- 5. Trigger functions
-- 6. OLD and NEW records
-- 7. Conditional triggers
-- 8. Transaction rollback
-- 9. Trigger reporting
-- 10. Validation and auditing
--
-- Execute using psql:
-- psql -v ON_ERROR_STOP=1 -d your_database -f database_triggers.sql
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS trigger_lab;

SET search_path TO trigger_lab, public;

-- ------------------------------------------------------------
-- CLEANUP
-- ------------------------------------------------------------

DROP VIEW IF EXISTS product_catalog CASCADE;

DROP TABLE IF EXISTS statement_log CASCADE;
DROP TABLE IF EXISTS product_audit CASCADE;
DROP TABLE IF EXISTS products CASCADE;

DROP FUNCTION IF EXISTS
    validate_product() CASCADE;

DROP FUNCTION IF EXISTS
    audit_product() CASCADE;

DROP FUNCTION IF EXISTS
    log_product_statement() CASCADE;

DROP FUNCTION IF EXISTS
    catalog_insert() CASCADE;

DROP FUNCTION IF EXISTS
    catalog_update() CASCADE;

DROP FUNCTION IF EXISTS
    catalog_delete() CASCADE;

-- ------------------------------------------------------------
-- BASE TABLE
-- ------------------------------------------------------------

CREATE TABLE products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    product_name VARCHAR(120) NOT NULL,

    category VARCHAR(50) NOT NULL,

    price NUMERIC(12, 2) NOT NULL,

    quantity INTEGER NOT NULL DEFAULT 0,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT products_name_not_empty
        CHECK (LENGTH(BTRIM(product_name)) > 0),

    CONSTRAINT products_price_positive
        CHECK (price > 0),

    CONSTRAINT products_quantity_nonnegative
        CHECK (quantity >= 0),

    CONSTRAINT products_category_valid
        CHECK (
            category IN (
                'HARDWARE',
                'NETWORK',
                'STORAGE',
                'SOFTWARE'
            )
        )
);

CREATE INDEX idx_products_category
    ON products(category);

CREATE INDEX idx_products_updated_at
    ON products(updated_at DESC);

-- ------------------------------------------------------------
-- AUDIT TABLE
-- ------------------------------------------------------------

CREATE TABLE product_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    product_id BIGINT NOT NULL,

    operation VARCHAR(10) NOT NULL,

    old_record JSONB,

    new_record JSONB,

    database_user TEXT NOT NULL DEFAULT CURRENT_USER,

    transaction_id BIGINT NOT NULL DEFAULT txid_current(),

    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT product_audit_operation_valid
        CHECK (
            operation IN (
                'INSERT',
                'UPDATE',
                'DELETE'
            )
        )
);

CREATE INDEX idx_product_audit_product
    ON product_audit(product_id, changed_at DESC);

CREATE INDEX idx_product_audit_operation
    ON product_audit(operation, changed_at DESC);

CREATE INDEX idx_product_audit_new_record
    ON product_audit USING GIN(new_record);

-- ------------------------------------------------------------
-- STATEMENT EXECUTION LOG
-- ------------------------------------------------------------

CREATE TABLE statement_log (
    log_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    operation VARCHAR(10) NOT NULL,

    affected_rows BIGINT NOT NULL,

    executed_by TEXT NOT NULL DEFAULT CURRENT_USER,

    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ============================================================
-- BEFORE TRIGGER FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_product()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Normalize input before database storage.
    NEW.product_name := BTRIM(NEW.product_name);
    NEW.category := UPPER(BTRIM(NEW.category));

    IF NEW.product_name IS NULL
       OR NEW.product_name = '' THEN

        RAISE EXCEPTION
            'Product name cannot be empty'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.price IS NULL OR NEW.price <= 0 THEN
        RAISE EXCEPTION
            'Product price must be positive'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.quantity IS NULL OR NEW.quantity < 0 THEN
        RAISE EXCEPTION
            'Product quantity cannot be negative'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.category NOT IN (
        'HARDWARE',
        'NETWORK',
        'STORAGE',
        'SOFTWARE'
    ) THEN

        RAISE EXCEPTION
            'Unsupported product category: %',
            NEW.category
            USING ERRCODE = '23514';
    END IF;

    IF TG_OP = 'INSERT' THEN
        NEW.created_at := CURRENT_TIMESTAMP;
        NEW.updated_at := CURRENT_TIMESTAMP;

    ELSIF TG_OP = 'UPDATE' THEN

        IF NEW.product_id <> OLD.product_id THEN
            RAISE EXCEPTION
                'Changing the product primary key is prohibited';
        END IF;

        -- Preserve the original creation timestamp.
        NEW.created_at := OLD.created_at;

        -- Only update the modification timestamp when
        -- business fields actually change.
        IF ROW(
            NEW.product_name,
            NEW.category,
            NEW.price,
            NEW.quantity
        ) IS DISTINCT FROM ROW(
            OLD.product_name,
            OLD.category,
            OLD.price,
            OLD.quantity
        ) THEN
            NEW.updated_at := CURRENT_TIMESTAMP;
        ELSE
            NEW.updated_at := OLD.updated_at;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_products_before_insert
BEFORE INSERT ON products
FOR EACH ROW
EXECUTE FUNCTION validate_product();

CREATE TRIGGER trg_products_before_update
BEFORE UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION validate_product();

-- ============================================================
-- AFTER TRIGGER FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION audit_product()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN

        INSERT INTO product_audit (
            product_id,
            operation,
            old_record,
            new_record
        )
        VALUES (
            NEW.product_id,
            'INSERT',
            NULL,
            TO_JSONB(NEW)
        );

        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN

        -- Skip audit entries for unchanged business values.
        IF ROW(
            OLD.product_name,
            OLD.category,
            OLD.price,
            OLD.quantity
        ) IS DISTINCT FROM ROW(
            NEW.product_name,
            NEW.category,
            NEW.price,
            NEW.quantity
        ) THEN

            INSERT INTO product_audit (
                product_id,
                operation,
                old_record,
                new_record
            )
            VALUES (
                NEW.product_id,
                'UPDATE',
                TO_JSONB(OLD),
                TO_JSONB(NEW)
            );
        END IF;

        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN

        INSERT INTO product_audit (
            product_id,
            operation,
            old_record,
            new_record
        )
        VALUES (
            OLD.product_id,
            'DELETE',
            TO_JSONB(OLD),
            NULL
        );

        RETURN OLD;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_products_after_insert
AFTER INSERT ON products
FOR EACH ROW
EXECUTE FUNCTION audit_product();

CREATE TRIGGER trg_products_after_update
AFTER UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION audit_product();

CREATE TRIGGER trg_products_after_delete
AFTER DELETE ON products
FOR EACH ROW
EXECUTE FUNCTION audit_product();

-- ============================================================
-- AFTER STATEMENT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION log_product_statement()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    affected BIGINT;
BEGIN
    GET DIAGNOSTICS affected = ROW_COUNT;

    INSERT INTO statement_log (
        operation,
        affected_rows
    )
    VALUES (
        TG_OP,
        affected
    );

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_products_after_insert_statement
AFTER INSERT ON products
FOR EACH STATEMENT
EXECUTE FUNCTION log_product_statement();

CREATE TRIGGER trg_products_after_update_statement
AFTER UPDATE ON products
FOR EACH STATEMENT
EXECUTE FUNCTION log_product_statement();

CREATE TRIGGER trg_products_after_delete_statement
AFTER DELETE ON products
FOR EACH STATEMENT
EXECUTE FUNCTION log_product_statement();

-- ============================================================
-- VIEW
-- ============================================================

CREATE VIEW product_catalog AS
SELECT
    product_id,
    product_name,
    category,
    price,
    quantity,
    created_at,
    updated_at
FROM products;

-- ============================================================
-- INSTEAD OF INSERT
-- ============================================================

CREATE OR REPLACE FUNCTION catalog_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO products (
        product_name,
        category,
        price,
        quantity
    )
    VALUES (
        NEW.product_name,
        NEW.category,
        NEW.price,
        NEW.quantity
    )
    RETURNING
        product_id,
        product_name,
        category,
        price,
        quantity,
        created_at,
        updated_at
    INTO NEW;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_catalog_instead_insert
INSTEAD OF INSERT ON product_catalog
FOR EACH ROW
EXECUTE FUNCTION catalog_insert();

-- ============================================================
-- INSTEAD OF UPDATE
-- ============================================================

CREATE OR REPLACE FUNCTION catalog_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE products
    SET
        product_name = NEW.product_name,
        category = NEW.category,
        price = NEW.price,
        quantity = NEW.quantity
    WHERE product_id = OLD.product_id
    RETURNING
        product_id,
        product_name,
        category,
        price,
        quantity,
        created_at,
        updated_at
    INTO NEW;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Product % does not exist',
            OLD.product_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_catalog_instead_update
INSTEAD OF UPDATE ON product_catalog
FOR EACH ROW
EXECUTE FUNCTION catalog_update();

-- ============================================================
-- INSTEAD OF DELETE
-- ============================================================

CREATE OR REPLACE FUNCTION catalog_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM products
    WHERE product_id = OLD.product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Product % does not exist',
            OLD.product_id;
    END IF;

    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_catalog_instead_delete
INSTEAD OF DELETE ON product_catalog
FOR EACH ROW
EXECUTE FUNCTION catalog_delete();

-- ============================================================
-- SAMPLE DATA
-- ============================================================

INSERT INTO products (
    product_name,
    category,
    price,
    quantity
)
VALUES
    ('Enterprise Server', 'hardware', 125000, 10),
    ('Network Router', 'network', 35000, 20),
    ('SSD Storage Array', 'storage', 65000, 15),
    ('Database License', 'software', 45000, 30);

-- ============================================================
-- TEST 1: BEFORE UPDATE AND AFTER UPDATE
-- ============================================================

UPDATE products
SET
    price = 132000,
    quantity = 8
WHERE product_name = 'Enterprise Server';

-- ============================================================
-- TEST 2: CONDITIONAL AUDIT
-- ============================================================

-- No business-value change: no UPDATE audit record.
UPDATE products
SET price = price
WHERE product_name = 'Network Router';

-- ============================================================
-- TEST 3: INSTEAD OF INSERT
-- ============================================================

INSERT INTO product_catalog (
    product_name,
    category,
    price,
    quantity
)
VALUES (
    'Managed Switch',
    'network',
    42000,
    12
);

-- ============================================================
-- TEST 4: INSTEAD OF UPDATE
-- ============================================================

UPDATE product_catalog
SET
    price = 46000,
    quantity = 10
WHERE product_name = 'Managed Switch';

-- ============================================================
-- TEST 5: INSTEAD OF DELETE
-- ============================================================

DELETE FROM product_catalog
WHERE product_name = 'SSD Storage Array';

-- ============================================================
-- TEST 6: FAILURE HANDLING
-- Each subtransaction rolls back independently.
-- ============================================================

DO $$
BEGIN
    BEGIN
        INSERT INTO products (
            product_name,
            category,
            price,
            quantity
        )
        VALUES (
            'Invalid Product',
            'HARDWARE',
            -500,
            5
        );

        RAISE EXCEPTION
            'Expected invalid-price validation failure';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE
                'Invalid price correctly rejected';
    END;

    BEGIN
        INSERT INTO products (
            product_name,
            category,
            price,
            quantity
        )
        VALUES (
            '   ',
            'HARDWARE',
            1000,
            5
        );

        RAISE EXCEPTION
            'Expected empty-name validation failure';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE
                'Empty product name correctly rejected';
    END;

    BEGIN
        UPDATE products
        SET quantity = -10
        WHERE product_name = 'Enterprise Server';

        RAISE EXCEPTION
            'Expected negative-quantity validation failure';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE
                'Negative quantity correctly rejected';
    END;
END;
$$;

-- ============================================================
-- TEST 7: EXPLICIT TRANSACTION ROLLBACK
-- ============================================================

DO $$
BEGIN
    BEGIN
        INSERT INTO products (
            product_name,
            category,
            price,
            quantity
        )
        VALUES (
            'Temporary Device',
            'HARDWARE',
            10000,
            5
        );

        -- Deliberately cause a duplicate unique-key violation.
        INSERT INTO products (
            product_id,
            product_name,
            category,
            price,
            quantity
        )
        VALUES (
            1,
            'Duplicate Identifier',
            'HARDWARE',
            20000,
            10
        );

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE
                'Duplicate ID rejected; transaction rolled back';
    END;
END;
$$;

-- ============================================================
-- REPORT 1: CURRENT PRODUCT STATE
-- ============================================================

SELECT
    product_id,
    product_name,
    category,
    price,
    quantity,
    created_at,
    updated_at
FROM products
ORDER BY product_id;

-- ============================================================
-- REPORT 2: COMPLETE AUDIT HISTORY
-- ============================================================

SELECT
    audit_id,
    product_id,
    operation,
    old_record,
    new_record,
    database_user,
    transaction_id,
    changed_at
FROM product_audit
ORDER BY audit_id;

-- ============================================================
-- REPORT 3: OPERATION AGGREGATION
-- ============================================================

SELECT
    operation,
    COUNT(*) AS total_operations
FROM product_audit
GROUP BY operation
ORDER BY operation;

-- ============================================================
-- REPORT 4: PRICE CHANGE HISTORY
-- ============================================================

SELECT
    product_id,
    old_record ->> 'price' AS old_price,
    new_record ->> 'price' AS new_price,
    changed_at
FROM product_audit
WHERE operation = 'UPDATE'
ORDER BY changed_at DESC;

-- ============================================================
-- REPORT 5: STATEMENT TRIGGER EXECUTION
-- ============================================================

SELECT
    log_id,
    operation,
    affected_rows,
    executed_by,
    executed_at
FROM statement_log
ORDER BY log_id;

-- ============================================================
-- REPORT 6: TRIGGER CONFIGURATION
-- ============================================================

SELECT
    event_object_schema,
    event_object_table,
    trigger_name,
    action_timing,
    event_manipulation,
    action_orientation,
    action_statement
FROM information_schema.triggers
WHERE event_object_schema = 'trigger_lab'
ORDER BY
    event_object_table,
    trigger_name;

-- ============================================================
-- REPORT 7: ELIGIBILITY / VALIDATION REPORT
-- ============================================================

SELECT
    product_id,
    product_name,
    CASE
        WHEN price > 0
         AND quantity >= 0
         AND LENGTH(BTRIM(product_name)) > 0
        THEN 'VALID'
        ELSE 'INVALID'
    END AS validation_status
FROM products
ORDER BY product_id;

-- ============================================================
-- REPORT 8: AUDIT COUNTS PER PRODUCT
-- ============================================================

SELECT
    p.product_id,
    p.product_name,
    COUNT(a.audit_id) AS total_changes,
    COUNT(*) FILTER (
        WHERE a.operation = 'INSERT'
    ) AS insert_count,
    COUNT(*) FILTER (
        WHERE a.operation = 'UPDATE'
    ) AS update_count,
    COUNT(*) FILTER (
        WHERE a.operation = 'DELETE'
    ) AS delete_count
FROM products p
LEFT JOIN product_audit a
    ON a.product_id = p.product_id
GROUP BY
    p.product_id,
    p.product_name
ORDER BY p.product_id;

-- ============================================================
-- REPORT 9: COMMON TABLE EXPRESSION
-- ============================================================

WITH audit_summary AS (
    SELECT
        operation,
        COUNT(*) AS total
    FROM product_audit
    GROUP BY operation
)
SELECT
    operation,
    total,
    SUM(total) OVER () AS all_operations
FROM audit_summary
ORDER BY operation;

-- ============================================================
-- REPORT 10: TRIGGER FUNCTION DEFINITIONS
-- ============================================================

SELECT
    p.proname AS function_name,
    pg_get_functiondef(p.oid) AS function_definition
FROM pg_proc p
JOIN pg_namespace n
    ON n.oid = p.pronamespace
WHERE n.nspname = 'trigger_lab'
  AND p.prorettype = 'pg_catalog.trigger'::regtype
ORDER BY p.proname;

COMMIT;

-- ============================================================
-- END OF DATABASE TRIGGER DEMONSTRATION
-- ============================================================
