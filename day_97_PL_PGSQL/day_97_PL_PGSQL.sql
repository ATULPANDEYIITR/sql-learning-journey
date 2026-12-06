/*
===============================================================================
PL/pgSQL: VARIABLES, CONTROL FLOW, IF, LOOP, AND EXCEPTIONS
===============================================================================

Scenario:
Warehouse inventory and customer order processing.

Concepts implemented:
1. PL/pgSQL variables and declarations.
2. Assignment using :=.
3. IF / ELSIF / ELSE.
4. CASE expressions.
5. LOOP, WHILE, and FOR.
6. EXIT and CONTINUE.
7. RAISE NOTICE, WARNING, and EXCEPTION.
8. Exception conditions and SQLSTATE.
9. Exception blocks and subtransaction rollback.
10. Functions, procedures, triggers, and transactions.

Run using PostgreSQL 15 or later.
The script recreates its demonstration schema.
*/

DROP SCHEMA IF EXISTS plpgsql_lab CASCADE;

CREATE SCHEMA plpgsql_lab;

SET search_path TO plpgsql_lab, public;

-- ============================================================================
-- 1. DOMAIN TABLES
-- ============================================================================

CREATE TABLE products (
    product_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_name VARCHAR(100) NOT NULL UNIQUE,
    stock_quantity INTEGER NOT NULL CHECK (stock_quantity >= 0),
    unit_price NUMERIC(12, 2) NOT NULL CHECK (unit_price >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE customer_orders (
    order_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_name VARCHAR(100) NOT NULL,
    order_status VARCHAR(20) NOT NULL DEFAULT 'PENDING'
        CHECK (
            order_status IN (
                'PENDING',
                'PROCESSING',
                'COMPLETED',
                'REJECTED'
            )
        ),
    total_amount NUMERIC(14, 2) NOT NULL DEFAULT 0
        CHECK (total_amount >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at TIMESTAMPTZ
);

CREATE TABLE order_items (
    item_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id INTEGER NOT NULL
        REFERENCES customer_orders(order_id) ON DELETE CASCADE,
    product_id INTEGER NOT NULL
        REFERENCES products(product_id),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    UNIQUE (order_id, product_id)
);

CREATE TABLE audit_log (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id INTEGER,
    event_type VARCHAR(30) NOT NULL,
    details TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_orders_status
    ON customer_orders(order_status);

CREATE INDEX idx_order_items_order
    ON order_items(order_id);

CREATE INDEX idx_audit_order
    ON audit_log(order_id, created_at DESC);

-- ============================================================================
-- 2. TRIGGER: AUTOMATICALLY UPDATE PRODUCT TIMESTAMP
-- ============================================================================

CREATE OR REPLACE FUNCTION update_product_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := CURRENT_TIMESTAMP;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_product_timestamp
BEFORE UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION update_product_timestamp();

-- ============================================================================
-- 3. BASIC PL/pgSQL VARIABLES AND ASSIGNMENT
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_variables(
    p_quantity INTEGER,
    p_unit_price NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_quantity INTEGER;
    v_unit_price NUMERIC(12, 2);
    v_total NUMERIC(14, 2);
    v_tax NUMERIC(14, 2);
BEGIN
    -- Parameters are validated before calculations.
    IF p_quantity IS NULL OR p_quantity < 0 THEN
        RAISE EXCEPTION 'Quantity must be non-negative.'
            USING ERRCODE = '22023';
    END IF;

    IF p_unit_price IS NULL OR p_unit_price < 0 THEN
        RAISE EXCEPTION 'Unit price must be non-negative.'
            USING ERRCODE = '22023';
    END IF;

    v_quantity := p_quantity;
    v_unit_price := p_unit_price;

    v_total := v_quantity * v_unit_price;
    v_tax := ROUND(v_total * 0.18, 2);

    RAISE NOTICE 'Quantity: %', v_quantity;
    RAISE NOTICE 'Unit price: %', v_unit_price;
    RAISE NOTICE 'Subtotal: %', v_total;
    RAISE NOTICE 'Tax: %', v_tax;

    RETURN v_total + v_tax;
END;
$$;

-- ============================================================================
-- 4. IF, ELSIF, ELSE
-- ============================================================================

CREATE OR REPLACE FUNCTION classify_inventory(
    p_stock INTEGER
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_status TEXT;
BEGIN
    IF p_stock IS NULL THEN
        RAISE EXCEPTION 'Stock cannot be NULL.'
            USING ERRCODE = '22004';

    ELSIF p_stock < 0 THEN
        RAISE EXCEPTION 'Stock cannot be negative.'
            USING ERRCODE = '22023';

    ELSIF p_stock = 0 THEN
        v_status := 'OUT_OF_STOCK';

    ELSIF p_stock <= 5 THEN
        v_status := 'CRITICAL';

    ELSIF p_stock <= 20 THEN
        v_status := 'LOW';

    ELSE
        v_status := 'AVAILABLE';
    END IF;

    RETURN v_status;
END;
$$;

-- ============================================================================
-- 5. CASE CONTROL FLOW
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_discount(
    p_order_amount NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_discount NUMERIC(5, 2);
BEGIN
    IF p_order_amount IS NULL OR p_order_amount < 0 THEN
        RAISE EXCEPTION 'Invalid order amount.'
            USING ERRCODE = '22023';
    END IF;

    CASE
        WHEN p_order_amount >= 100000 THEN
            v_discount := 15;

        WHEN p_order_amount >= 50000 THEN
            v_discount := 10;

        WHEN p_order_amount >= 10000 THEN
            v_discount := 5;

        ELSE
            v_discount := 0;
    END CASE;

    RETURN v_discount;
END;
$$;

-- ============================================================================
-- 6. BASIC LOOP, EXIT, AND CONTINUE
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_basic_loop()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_counter INTEGER := 0;
    v_total INTEGER := 0;
BEGIN
    LOOP
        v_counter := v_counter + 1;

        IF v_counter > 10 THEN
            EXIT;
        END IF;

        -- Skip even numbers.
        IF v_counter % 2 = 0 THEN
            CONTINUE;
        END IF;

        v_total := v_total + v_counter;

        RAISE NOTICE 'Processing number: %', v_counter;
    END LOOP;

    RAISE NOTICE 'Final total: %', v_total;

    RETURN v_total;
END;
$$;

-- ============================================================================
-- 7. WHILE LOOP
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_while_loop(
    p_limit INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_counter INTEGER := 1;
    v_total INTEGER := 0;
BEGIN
    IF p_limit IS NULL OR p_limit < 0 OR p_limit > 100000 THEN
        RAISE EXCEPTION 'Limit must be between 0 and 100000.'
            USING ERRCODE = '22023';
    END IF;

    WHILE v_counter <= p_limit LOOP
        v_total := v_total + v_counter;
        v_counter := v_counter + 1;
    END LOOP;

    RETURN v_total;
END;
$$;

-- ============================================================================
-- 8. FOR LOOP
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_for_loop(
    p_start INTEGER,
    p_end INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_counter INTEGER;
    v_total INTEGER := 0;
BEGIN
    IF p_start IS NULL OR p_end IS NULL THEN
        RAISE EXCEPTION 'Loop boundaries cannot be NULL.'
            USING ERRCODE = '22004';
    END IF;

    IF p_end < p_start OR p_end - p_start > 100000 THEN
        RAISE EXCEPTION 'Invalid loop boundaries.'
            USING ERRCODE = '22023';
    END IF;

    FOR v_counter IN p_start..p_end LOOP
        v_total := v_total + v_counter;
    END LOOP;

    RETURN v_total;
END;
$$;

-- ============================================================================
-- 9. NESTED LOOP
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_nested_loop()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_outer INTEGER;
    v_inner INTEGER;
    v_count INTEGER := 0;
BEGIN
    FOR v_outer IN 1..3 LOOP

        FOR v_inner IN 1..3 LOOP

            IF v_outer = v_inner THEN
                CONTINUE;
            END IF;

            v_count := v_count + 1;

            RAISE NOTICE 'Outer: %, Inner: %',
                v_outer, v_inner;

        END LOOP;

    END LOOP;

    RETURN v_count;
END;
$$;

-- ============================================================================
-- 10. EXCEPTION HANDLING AND SQLSTATE
-- ============================================================================

CREATE OR REPLACE FUNCTION demonstrate_exceptions(
    p_dividend NUMERIC,
    p_divisor NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_result NUMERIC;
    v_error_state TEXT;
    v_error_message TEXT;
BEGIN
    IF p_dividend IS NULL OR p_divisor IS NULL THEN
        RAISE EXCEPTION 'Arguments cannot be NULL.'
            USING ERRCODE = '22004';
    END IF;

    IF p_divisor = 0 THEN
        RAISE EXCEPTION 'Division by zero.'
            USING ERRCODE = '22012';
    END IF;

    v_result := p_dividend / p_divisor;

    RETURN v_result;

EXCEPTION
    WHEN division_by_zero THEN
        GET STACKED DIAGNOSTICS
            v_error_state = RETURNED_SQLSTATE,
            v_error_message = MESSAGE_TEXT;

        RAISE NOTICE 'SQLSTATE: %', v_error_state;
        RAISE NOTICE 'ERROR: %', v_error_message;

        RETURN NULL;

    WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS
            v_error_state = RETURNED_SQLSTATE,
            v_error_message = MESSAGE_TEXT;

        RAISE NOTICE 'Unexpected SQLSTATE: %', v_error_state;
        RAISE NOTICE 'Unexpected error: %', v_error_message;

        RAISE;
END;
$$;

-- ============================================================================
-- 11. INVENTORY AUDIT TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION audit_order_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.order_status IS DISTINCT FROM OLD.order_status THEN

        INSERT INTO audit_log (
            order_id,
            event_type,
            details
        )
        VALUES (
            NEW.order_id,
            'STATUS_CHANGE',
            FORMAT(
                'Order status changed from %s to %s',
                OLD.order_status,
                NEW.order_status
            )
        );

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_order_status_audit
AFTER UPDATE OF order_status ON customer_orders
FOR EACH ROW
EXECUTE FUNCTION audit_order_status();

-- ============================================================================
-- 12. ORDER PROCESSING PROCEDURE
-- ============================================================================

CREATE OR REPLACE PROCEDURE process_order(
    IN p_order_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_order customer_orders%ROWTYPE;
    v_item RECORD;
    v_available_stock INTEGER;
    v_total NUMERIC(14, 2) := 0;
    v_processed_items INTEGER := 0;
BEGIN
    -- Lock the order to prevent concurrent processing.
    SELECT *
    INTO v_order
    FROM customer_orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist.', p_order_id
            USING ERRCODE = 'P0002';
    END IF;

    IF v_order.order_status <> 'PENDING' THEN
        RAISE EXCEPTION 'Order % is not pending.', p_order_id
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE customer_orders
    SET order_status = 'PROCESSING'
    WHERE order_id = p_order_id;

    /*
     * The following BEGIN ... EXCEPTION block creates a subtransaction.
     * If an item fails, all inventory updates made inside this block
     * are rolled back before the exception handler runs.
     */
    BEGIN

        -- FOR LOOP processes the order items.
        FOR v_item IN
            SELECT
                product_id,
                quantity
            FROM order_items
            WHERE order_id = p_order_id
            ORDER BY item_id
        LOOP

            -- SELECT FOR UPDATE prevents concurrent stock modification.
            SELECT stock_quantity, unit_price
            INTO v_available_stock, v_item.unit_price
            FROM products
            WHERE product_id = v_item.product_id
            FOR UPDATE;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'Product % does not exist.',
                    v_item.product_id
                    USING ERRCODE = 'P0001';
            END IF;

            IF v_available_stock < v_item.quantity THEN
                RAISE EXCEPTION
                    'Insufficient stock for product %. Required: %, Available: %',
                    v_item.product_id,
                    v_item.quantity,
                    v_available_stock
                    USING ERRCODE = 'P0001';
            END IF;

            -- Update inventory only after validation.
            UPDATE products
            SET stock_quantity = stock_quantity - v_item.quantity
            WHERE product_id = v_item.product_id;

            v_total := v_total +
                (v_item.quantity * v_item.unit_price);

            v_processed_items := v_processed_items + 1;

        END LOOP;

        IF v_processed_items = 0 THEN
            RAISE EXCEPTION 'Order contains no processable items.'
                USING ERRCODE = 'P0001';
        END IF;

        UPDATE customer_orders
        SET
            order_status = 'COMPLETED',
            total_amount = ROUND(v_total, 2),
            processed_at = CURRENT_TIMESTAMP
        WHERE order_id = p_order_id;

        INSERT INTO audit_log (
            order_id,
            event_type,
            details
        )
        VALUES (
            p_order_id,
            'ORDER_COMPLETED',
            FORMAT(
                'Processed %s items. Total: %s',
                v_processed_items,
                ROUND(v_total, 2)
            )
        );

        RAISE NOTICE 'Order % completed. Total: %',
            p_order_id, ROUND(v_total, 2);

    EXCEPTION
        WHEN SQLSTATE 'P0001' THEN

            -- Inventory changes inside the protected block are rolled back.
            GET STACKED DIAGNOSTICS
                v_item.error_message = MESSAGE_TEXT;

            UPDATE customer_orders
            SET
                order_status = 'REJECTED',
                total_amount = 0,
                processed_at = CURRENT_TIMESTAMP
            WHERE order_id = p_order_id;

            INSERT INTO audit_log (
                order_id,
                event_type,
                details
            )
            VALUES (
                p_order_id,
                'ORDER_REJECTED',
                v_item.error_message
            );

            RAISE WARNING 'Order % rejected: %',
                p_order_id, v_item.error_message;

        WHEN OTHERS THEN

            -- Unexpected errors are not silently converted to rejection.
            RAISE;
    END;

END;
$$;

-- ============================================================================
-- 13. SAMPLE DATA
-- ============================================================================

INSERT INTO products (
    product_name,
    stock_quantity,
    unit_price
)
VALUES
    ('Laptop', 10, 55000.00),
    ('Keyboard', 20, 1500.00),
    ('Mouse', 30, 700.00);

INSERT INTO customer_orders (customer_name)
VALUES
    ('Customer A'),
    ('Customer B'),
    ('Customer C');

INSERT INTO order_items (
    order_id,
    product_id,
    quantity
)
VALUES
    (1, 1, 2),
    (1, 2, 3),
    (2, 1, 50),
    (2, 3, 2),
    (3, 2, 2),
    (3, 3, 4);

-- ============================================================================
-- 14. TRANSACTIONAL ORDER EXECUTION
-- ============================================================================

BEGIN;

CALL process_order(1);

COMMIT;

BEGIN;

CALL process_order(2);

COMMIT;

BEGIN;

CALL process_order(3);

COMMIT;

-- ============================================================================
-- 15. CONTROL FLOW TESTS
-- ============================================================================

SELECT demonstrate_variables(5, 100);

SELECT classify_inventory(0);
SELECT classify_inventory(3);
SELECT classify_inventory(15);
SELECT classify_inventory(100);

SELECT calculate_discount(120000);
SELECT calculate_discount(60000);
SELECT calculate_discount(5000);

SELECT demonstrate_basic_loop();

SELECT demonstrate_while_loop(10);

SELECT demonstrate_for_loop(1, 10);

SELECT demonstrate_nested_loop();

SELECT demonstrate_exceptions(100, 5);

SELECT demonstrate_exceptions(100, 0);

-- ============================================================================
-- 16. RETRIEVAL AND VALIDATION
-- ============================================================================

SELECT
    product_id,
    product_name,
    stock_quantity,
    classify_inventory(stock_quantity) AS inventory_status,
    unit_price
FROM products
ORDER BY product_id;

SELECT
    order_id,
    customer_name,
    order_status,
    total_amount,
    created_at,
    processed_at
FROM customer_orders
ORDER BY order_id;

-- Detect orders without line items.
SELECT o.order_id, o.customer_name
FROM customer_orders o
WHERE NOT EXISTS (
    SELECT 1
    FROM order_items i
    WHERE i.order_id = o.order_id
);

-- ============================================================================
-- 17. AGGREGATION USING CTE
-- ============================================================================

WITH order_summary AS (
    SELECT
        o.order_id,
        o.customer_name,
        o.order_status,
        COUNT(i.item_id) AS item_count,
        COALESCE(SUM(i.quantity), 0) AS total_quantity,
        o.total_amount
    FROM customer_orders o
    LEFT JOIN order_items i
        ON i.order_id = o.order_id
    GROUP BY
        o.order_id,
        o.customer_name,
        o.order_status,
        o.total_amount
)
SELECT
    order_id,
    customer_name,
    order_status,
    item_count,
    total_quantity,
    total_amount
FROM order_summary
ORDER BY order_id;

-- ============================================================================
-- 18. INVENTORY REPORT VIEW
-- ============================================================================

CREATE OR REPLACE VIEW inventory_report AS
SELECT
    product_id,
    product_name,
    stock_quantity,
    unit_price,
    CASE
        WHEN stock_quantity = 0 THEN 'OUT_OF_STOCK'
        WHEN stock_quantity <= 5 THEN 'CRITICAL'
        WHEN stock_quantity <= 20 THEN 'LOW'
        ELSE 'AVAILABLE'
    END AS stock_status
FROM products;

SELECT * FROM inventory_report;

-- ============================================================================
-- 19. AUDIT REPORT
-- ============================================================================

SELECT
    audit_id,
    order_id,
    event_type,
    details,
    created_at
FROM audit_log
ORDER BY audit_id;

-- ============================================================================
-- 20. ADDITIONAL TRANSACTION AND EXCEPTION TEST
-- ============================================================================

BEGIN;

DO $$
DECLARE
    v_initial_stock INTEGER;
    v_current_stock INTEGER;
    v_counter INTEGER := 1;
BEGIN
    SELECT stock_quantity
    INTO v_initial_stock
    FROM plpgsql_lab.products
    WHERE product_name = 'Mouse'
    FOR UPDATE;

    -- Demonstrate WHILE and IF.
    WHILE v_counter <= 3 LOOP

        IF v_counter = 2 THEN
            RAISE NOTICE 'Skipping iteration %', v_counter;
            v_counter := v_counter + 1;
            CONTINUE;
        END IF;

        RAISE NOTICE 'Executing iteration %', v_counter;

        v_counter := v_counter + 1;
    END LOOP;

    SELECT stock_quantity
    INTO v_current_stock
    FROM plpgsql_lab.products
    WHERE product_name = 'Mouse';

    IF v_current_stock < 0 THEN
        RAISE EXCEPTION 'Inventory integrity failure.';
    ELSE
        RAISE NOTICE 'Inventory integrity verified.';
    END IF;

    RAISE NOTICE 'Initial stock: %', v_initial_stock;
    RAISE NOTICE 'Current stock: %', v_current_stock;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'SQLSTATE: %', SQLSTATE;
        RAISE NOTICE 'ERROR: %', SQLERRM;
        RAISE;
END;
$$;

COMMIT;

-- ============================================================================
-- 21. FINAL STATUS REPORT
-- ============================================================================

SELECT
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (
        WHERE order_status = 'COMPLETED'
    ) AS completed_orders,
    COUNT(*) FILTER (
        WHERE order_status = 'REJECTED'
    ) AS rejected_orders,
    COUNT(*) FILTER (
        WHERE order_status = 'PENDING'
    ) AS pending_orders,
    COALESCE(
        SUM(total_amount) FILTER (
            WHERE order_status = 'COMPLETED'
        ),
        0
    ) AS completed_revenue
FROM customer_orders;

SELECT
    product_name,
    stock_quantity,
    unit_price
FROM products
ORDER BY product_id;

RAISE NOTICE 'PL/pgSQL demonstration completed.';
