/*
===============================================================================
STORED PROCEDURES: POSTGRESQL DATABASE IMPLEMENTATION
===============================================================================

PostgreSQL: 15+

Demonstrates:
1. CREATE PROCEDURE and CALL.
2. IN, OUT and INOUT parameter concepts.
3. PL/pgSQL variables and control structures.
4. IF, CASE, LOOP and exception handling.
5. Transactions and atomic database modifications.
6. Inventory reservation and release.
7. Procedure execution auditing.
8. SECURITY INVOKER and SECURITY DEFINER considerations.
9. Row-level locking and concurrency.
10. Functions versus procedures.
11. Validation and reporting.
12. Procedure permissions.

Execution:
    psql -U postgres -d your_database -f stored_procedures.sql

The script creates an isolated schema named procedure_lab.
*/

BEGIN;

DROP SCHEMA IF EXISTS procedure_lab CASCADE;

CREATE SCHEMA procedure_lab;

SET search_path TO procedure_lab, public;

-- ============================================================================
-- 1. DOMAIN TABLES
-- ============================================================================

CREATE TABLE products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_name VARCHAR(150) NOT NULL UNIQUE,
    stock INTEGER NOT NULL CHECK (stock >= 0),
    unit_price NUMERIC(14, 2) NOT NULL CHECK (unit_price >= 0),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id BIGINT NOT NULL REFERENCES customers(customer_id),
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING'
        CHECK (
            status IN (
                'PENDING',
                'RESERVED',
                'SHIPPED',
                'CANCELLED'
            )
        ),
    total_amount NUMERIC(16, 2) NOT NULL DEFAULT 0
        CHECK (total_amount >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE order_items (
    order_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id BIGINT NOT NULL REFERENCES orders(order_id),
    product_id BIGINT NOT NULL REFERENCES products(product_id),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(14, 2) NOT NULL CHECK (unit_price >= 0),
    UNIQUE (order_id, product_id)
);

CREATE TABLE inventory_movements (
    movement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products(product_id),
    order_id BIGINT NOT NULL REFERENCES orders(order_id),
    movement_type VARCHAR(20) NOT NULL
        CHECK (
            movement_type IN (
                'RESERVE',
                'SHIP',
                'RELEASE'
            )
        ),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE procedure_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    procedure_name VARCHAR(100) NOT NULL,
    order_id BIGINT,
    execution_status VARCHAR(20) NOT NULL
        CHECK (
            execution_status IN ('SUCCESS', 'FAILURE')
        ),
    executed_by TEXT NOT NULL DEFAULT CURRENT_USER,
    details TEXT NOT NULL,
    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE procedure_execution_log (
    execution_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    procedure_name VARCHAR(100) NOT NULL,
    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finished_at TIMESTAMPTZ,
    execution_status VARCHAR(20) NOT NULL DEFAULT 'RUNNING',
    execution_details TEXT
);

-- ============================================================================
-- 2. PERFORMANCE INDEXES
-- ============================================================================

CREATE INDEX idx_orders_customer
    ON orders(customer_id);

CREATE INDEX idx_orders_status_created
    ON orders(status, created_at DESC);

CREATE INDEX idx_order_items_order
    ON order_items(order_id);

CREATE INDEX idx_inventory_movements_product
    ON inventory_movements(product_id, created_at DESC);

CREATE INDEX idx_inventory_movements_order
    ON inventory_movements(order_id);

CREATE INDEX idx_procedure_audit_name_time
    ON procedure_audit(procedure_name, executed_at DESC);

-- ============================================================================
-- 3. DATABASE INTEGRITY TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION prevent_invalid_order_item()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = NEW.order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', NEW.order_id;
    END IF;

    IF v_status <> 'PENDING' THEN
        RAISE EXCEPTION
            'Items can only be added to pending orders';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_order_item
BEFORE INSERT OR UPDATE ON order_items
FOR EACH ROW
EXECUTE FUNCTION prevent_invalid_order_item();

-- ============================================================================
-- 4. ORDER TOTAL CALCULATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_order_total(
    p_order_id BIGINT
)
RETURNS NUMERIC(16, 2)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_total NUMERIC(16, 2);
BEGIN
    SELECT COALESCE(
        SUM(quantity * unit_price),
        0
    )
    INTO v_total
    FROM order_items
    WHERE order_id = p_order_id;

    RETURN v_total;
END;
$$;

-- ============================================================================
-- 5. PROCEDURE: CREATE ORDER
-- ============================================================================

CREATE OR REPLACE PROCEDURE create_order(
    IN p_customer_id BIGINT,
    INOUT p_order_id BIGINT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_customer_active BOOLEAN;
BEGIN
    IF p_customer_id IS NULL OR p_customer_id <= 0 THEN
        RAISE EXCEPTION 'Invalid customer identifier';
    END IF;

    SELECT active
    INTO v_customer_active
    FROM customers
    WHERE customer_id = p_customer_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer % does not exist', p_customer_id;
    END IF;

    IF NOT v_customer_active THEN
        RAISE EXCEPTION 'Customer is inactive';
    END IF;

    INSERT INTO orders(customer_id)
    VALUES (p_customer_id)
    RETURNING order_id INTO p_order_id;

    INSERT INTO procedure_audit(
        procedure_name,
        order_id,
        execution_status,
        details
    )
    VALUES (
        'create_order',
        p_order_id,
        'SUCCESS',
        'Order created.'
    );

    RAISE NOTICE 'Order % created', p_order_id;
END;
$$;

-- ============================================================================
-- 6. PROCEDURE: ADD ORDER ITEM
-- ============================================================================

CREATE OR REPLACE PROCEDURE add_order_item(
    IN p_order_id BIGINT,
    IN p_product_id BIGINT,
    IN p_quantity INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_price NUMERIC(14, 2);
    v_active BOOLEAN;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be positive';
    END IF;

    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    IF v_status <> 'PENDING' THEN
        RAISE EXCEPTION 'Order is not pending';
    END IF;

    SELECT unit_price, active
    INTO v_price, v_active
    FROM products
    WHERE product_id = p_product_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product does not exist';
    END IF;

    IF NOT v_active THEN
        RAISE EXCEPTION 'Product is inactive';
    END IF;

    INSERT INTO order_items(
        order_id,
        product_id,
        quantity,
        unit_price
    )
    VALUES (
        p_order_id,
        p_product_id,
        p_quantity,
        v_price
    )
    ON CONFLICT (order_id, product_id)
    DO UPDATE SET
        quantity = order_items.quantity + EXCLUDED.quantity;

    UPDATE orders
    SET
        total_amount = calculate_order_total(p_order_id),
        updated_at = CURRENT_TIMESTAMP
    WHERE order_id = p_order_id;

    INSERT INTO procedure_audit(
        procedure_name,
        order_id,
        execution_status,
        details
    )
    VALUES (
        'add_order_item',
        p_order_id,
        'SUCCESS',
        'Order item inserted or quantity increased.'
    );
END;
$$;

-- ============================================================================
-- 7. PROCEDURE: RESERVE INVENTORY
-- ============================================================================

CREATE OR REPLACE PROCEDURE reserve_inventory(
    IN p_order_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_status VARCHAR(20);
    v_item RECORD;
    v_available INTEGER;
BEGIN
    SELECT status
    INTO v_order_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;

    IF v_order_status <> 'PENDING' THEN
        RAISE EXCEPTION 'Only pending orders can be reserved';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM order_items
        WHERE order_id = p_order_id
    ) THEN
        RAISE EXCEPTION 'Cannot reserve an empty order';
    END IF;

    /*
     * Lock product rows in ascending product_id order.
     * This reduces deadlock risk when concurrent orders
     * reserve overlapping products.
     */

    FOR v_item IN
        SELECT
            oi.product_id,
            oi.quantity,
            p.stock,
            p.product_name
        FROM order_items oi
        JOIN products p
            ON p.product_id = oi.product_id
        WHERE oi.order_id = p_order_id
        ORDER BY oi.product_id
        FOR UPDATE OF p
    LOOP
        v_available := v_item.stock;

        IF v_available < v_item.quantity THEN
            RAISE EXCEPTION
                'Insufficient stock for product %. Available: %, required: %',
                v_item.product_name,
                v_available,
                v_item.quantity;
        END IF;
    END LOOP;

    /*
     * PostgreSQL executes CALL inside the surrounding transaction.
     * Any exception rolls back the complete CALL statement when
     * the caller does not catch it in an enclosing transaction.
     */

    FOR v_item IN
        SELECT product_id, quantity
        FROM order_items
        WHERE order_id = p_order_id
        ORDER BY product_id
    LOOP
        UPDATE products
        SET stock = stock - v_item.quantity
        WHERE product_id = v_item.product_id;

        INSERT INTO inventory_movements(
            product_id,
            order_id,
            movement_type,
            quantity
        )
        VALUES (
            v_item.product_id,
            p_order_id,
            'RESERVE',
            v_item.quantity
        );
    END LOOP;

    UPDATE orders
    SET
        status = 'RESERVED',
        updated_at = CURRENT_TIMESTAMP
    WHERE order_id = p_order_id;

    INSERT INTO procedure_audit(
        procedure_name,
        order_id,
        execution_status,
        details
    )
    VALUES (
        'reserve_inventory',
        p_order_id,
        'SUCCESS',
        'Inventory reserved successfully.'
    );

    RAISE NOTICE 'Inventory reserved for order %', p_order_id;
END;
$$;

-- ============================================================================
-- 8. PROCEDURE: SHIP ORDER
-- ============================================================================

CREATE OR REPLACE PROCEDURE ship_order(
    IN p_order_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    IF v_status <> 'RESERVED' THEN
        RAISE EXCEPTION 'Order must be reserved before shipping';
    END IF;

    INSERT INTO inventory_movements(
        product_id,
        order_id,
        movement_type,
        quantity
    )
    SELECT
        product_id,
        order_id,
        'SHIP',
        quantity
    FROM order_items
    WHERE order_id = p_order_id;

    UPDATE orders
    SET
        status = 'SHIPPED',
        updated_at = CURRENT_TIMESTAMP
    WHERE order_id = p_order_id;

    INSERT INTO procedure_audit(
        procedure_name,
        order_id,
        execution_status,
        details
    )
    VALUES (
        'ship_order',
        p_order_id,
        'SUCCESS',
        'Order shipment recorded.'
    );

    RAISE NOTICE 'Order % shipped', p_order_id;
END;
$$;

-- ============================================================================
-- 9. PROCEDURE: CANCEL ORDER
-- ============================================================================

CREATE OR REPLACE PROCEDURE cancel_order(
    IN p_order_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_item RECORD;
BEGIN
    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    IF v_status NOT IN ('PENDING', 'RESERVED') THEN
        RAISE EXCEPTION 'Order cannot be cancelled';
    END IF;

    IF v_status = 'RESERVED' THEN
        FOR v_item IN
            SELECT product_id, quantity
            FROM order_items
            WHERE order_id = p_order_id
            ORDER BY product_id
        LOOP
            UPDATE products
            SET stock = stock + v_item.quantity
            WHERE product_id = v_item.product_id;

            INSERT INTO inventory_movements(
                product_id,
                order_id,
                movement_type,
                quantity
            )
            VALUES (
                v_item.product_id,
                p_order_id,
                'RELEASE',
                v_item.quantity
            );
        END LOOP;
    END IF;

    UPDATE orders
    SET
        status = 'CANCELLED',
        updated_at = CURRENT_TIMESTAMP
    WHERE order_id = p_order_id;

    INSERT INTO procedure_audit(
        procedure_name,
        order_id,
        execution_status,
        details
    )
    VALUES (
        'cancel_order',
        p_order_id,
        'SUCCESS',
        'Order cancelled and reserved inventory released when applicable.'
    );
END;
$$;

-- ============================================================================
-- 10. PROCEDURE: INOUT PARAMETERS
-- ============================================================================

CREATE OR REPLACE PROCEDURE calculate_order_total_procedure(
    IN p_order_id BIGINT,
    INOUT p_total NUMERIC(16, 2)
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM orders
        WHERE order_id = p_order_id
    ) THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    p_total := calculate_order_total(p_order_id);
END;
$$;

-- ============================================================================
-- 11. PROCEDURE: OUT PARAMETER
-- ============================================================================

CREATE OR REPLACE PROCEDURE get_inventory_summary(
    IN p_product_id BIGINT,
    OUT p_product_name VARCHAR(150),
    OUT p_stock INTEGER,
    OUT p_unit_price NUMERIC(14, 2)
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT
        product_name,
        stock,
        unit_price
    INTO
        p_product_name,
        p_stock,
        p_unit_price
    FROM products
    WHERE product_id = p_product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product does not exist';
    END IF;
END;
$$;

-- ============================================================================
-- 12. REPORTING VIEW
-- ============================================================================

CREATE OR REPLACE VIEW order_summary AS
SELECT
    o.order_id,
    c.customer_name,
    o.status,
    COUNT(oi.order_item_id) AS item_count,
    COALESCE(SUM(oi.quantity), 0) AS total_quantity,
    o.total_amount,
    o.created_at
FROM orders o
JOIN customers c
    ON c.customer_id = o.customer_id
LEFT JOIN order_items oi
    ON oi.order_id = o.order_id
GROUP BY
    o.order_id,
    c.customer_name,
    o.status,
    o.total_amount,
    o.created_at;

-- ============================================================================
-- 13. SAMPLE DATA
-- ============================================================================

INSERT INTO customers(customer_name, email)
VALUES
    ('National Infrastructure Services', 'operations@example.org'),
    ('Regional Operations Division', 'regional@example.org'),
    ('Maintenance Department', 'maintenance@example.org');

INSERT INTO products(
    product_name,
    stock,
    unit_price
)
VALUES
    ('Industrial Sensor', 100, 2500.00),
    ('Network Controller', 40, 7500.00),
    ('Security Camera', 25, 4500.00),
    ('Power Supply', 60, 1200.00);

COMMIT;

-- ============================================================================
-- 14. EXECUTION: CREATE ORDER
-- ============================================================================

DO $$
DECLARE
    v_order_id BIGINT;
BEGIN
    CALL procedure_lab.create_order(
        1,
        v_order_id
    );

    RAISE NOTICE 'Generated order identifier: %', v_order_id;

    CALL procedure_lab.add_order_item(v_order_id, 1, 3);
    CALL procedure_lab.add_order_item(v_order_id, 2, 1);
    CALL procedure_lab.add_order_item(v_order_id, 4, 2);

    CALL procedure_lab.reserve_inventory(v_order_id);

    CALL procedure_lab.ship_order(v_order_id);
END;
$$;

-- ============================================================================
-- 15. EXECUTION: TEST CANCELLATION
-- ============================================================================

DO $$
DECLARE
    v_order_id BIGINT;
BEGIN
    CALL procedure_lab.create_order(3, v_order_id);

    CALL procedure_lab.add_order_item(v_order_id, 4, 5);

    CALL procedure_lab.reserve_inventory(v_order_id);

    CALL procedure_lab.cancel_order(v_order_id);

    RAISE NOTICE 'Order % cancelled successfully', v_order_id;
END;
$$;

-- ============================================================================
-- 16. FAILURE HANDLING AND ROLLBACK
-- ============================================================================

DO $$
DECLARE
    v_order_id BIGINT;
BEGIN
    CALL procedure_lab.create_order(2, v_order_id);

    CALL procedure_lab.add_order_item(v_order_id, 3, 1000);

    BEGIN
        CALL procedure_lab.reserve_inventory(v_order_id);

    EXCEPTION
        WHEN OTHERS THEN
            /*
             * PL/pgSQL exception blocks create subtransactions.
             * Changes performed inside the failed block are rolled back.
             */
            RAISE NOTICE
                'Expected reservation failure: %',
                SQLERRM;
    END;

    RAISE NOTICE
        'Order remains available for inspection: %',
        v_order_id;
END;
$$;

-- ============================================================================
-- 17. OUT PARAMETER EXECUTION
-- ============================================================================

CALL procedure_lab.get_inventory_summary(
    1,
    NULL,
    NULL,
    NULL
);

-- ============================================================================
-- 18. INOUT PARAMETER EXECUTION
-- ============================================================================

CALL procedure_lab.calculate_order_total_procedure(
    1,
    NULL
);

-- ============================================================================
-- 19. RETRIEVAL
-- ============================================================================

SELECT *
FROM procedure_lab.order_summary
ORDER BY order_id;

SELECT
    p.product_id,
    p.product_name,
    p.stock,
    p.unit_price,
    p.active
FROM procedure_lab.products p
ORDER BY p.product_id;

-- ============================================================================
-- 20. PROCEDURE VALIDATION
-- ============================================================================

SELECT
    order_id,
    status,
    total_amount,
    CASE
        WHEN status = 'PENDING' THEN 'AWAITING RESERVATION'
        WHEN status = 'RESERVED' THEN 'READY FOR SHIPPING'
        WHEN status = 'SHIPPED' THEN 'COMPLETED'
        WHEN status = 'CANCELLED' THEN 'CANCELLED'
    END AS processing_state
FROM procedure_lab.orders
ORDER BY order_id;

-- ============================================================================
-- 21. INVENTORY MOVEMENT AGGREGATION
-- ============================================================================

SELECT
    product_id,
    movement_type,
    COUNT(*) AS movement_count,
    SUM(quantity) AS total_quantity
FROM procedure_lab.inventory_movements
GROUP BY product_id, movement_type
ORDER BY product_id, movement_type;

-- ============================================================================
-- 22. PROCEDURE AUDIT REPORT
-- ============================================================================

SELECT
    procedure_name,
    execution_status,
    COUNT(*) AS execution_count
FROM procedure_lab.procedure_audit
GROUP BY procedure_name, execution_status
ORDER BY procedure_name, execution_status;

SELECT
    audit_id,
    procedure_name,
    order_id,
    execution_status,
    executed_by,
    details,
    executed_at
FROM procedure_lab.procedure_audit
ORDER BY audit_id;

-- ============================================================================
-- 23. COMMON TABLE EXPRESSION
-- ============================================================================

WITH order_statistics AS (
    SELECT
        status,
        COUNT(*) AS order_count,
        SUM(total_amount) AS total_value
    FROM procedure_lab.orders
    GROUP BY status
)
SELECT
    status,
    order_count,
    COALESCE(total_value, 0) AS total_value
FROM order_statistics
ORDER BY status;

-- ============================================================================
-- 24. PROCEDURE DEFINITION INSPECTION
-- ============================================================================

SELECT
    routine_name,
    routine_type,
    data_type
FROM information_schema.routines
WHERE specific_schema = 'procedure_lab'
ORDER BY routine_type, routine_name;

-- ============================================================================
-- 25. TRANSACTION HANDLING EXAMPLE
-- ============================================================================

/*
A transaction groups multiple procedure calls.

If any CALL fails, the transaction can be rolled back.

Run this section independently when testing interactive transactions:

BEGIN;
CALL procedure_lab.reserve_inventory(1);
CALL procedure_lab.ship_order(1);
COMMIT;

Do not execute the demonstration again against an already shipped order.
The following DO block demonstrates controlled transaction failure handling.
*/

DO $$
DECLARE
    v_order_id BIGINT;
BEGIN
    CALL procedure_lab.create_order(1, v_order_id);

    CALL procedure_lab.add_order_item(v_order_id, 1, 2);

    BEGIN
        CALL procedure_lab.reserve_inventory(v_order_id);
        CALL procedure_lab.ship_order(v_order_id);

        RAISE NOTICE 'Transactional workflow completed: %', v_order_id;

    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Workflow failed and changes were rolled back: %',
                SQLERRM;
    END;
END;
$$;

-- ============================================================================
-- 26. SECURITY AND PROCEDURE EXECUTION
-- ============================================================================

/*
PostgreSQL procedures use SECURITY INVOKER by default.

SECURITY DEFINER executes with the privileges of the procedure owner.
It must be used carefully.

For SECURITY DEFINER procedures:
- Set a trusted search_path.
- Avoid writable schemas in the search path.
- Grant EXECUTE only to authorized roles.
- Validate all caller-controlled parameters.
- Avoid dynamic SQL where static SQL is sufficient.
- Never concatenate untrusted input into executable SQL.
*/

CREATE ROLE procedure_lab_reader NOLOGIN;
CREATE ROLE procedure_lab_operator NOLOGIN;

GRANT USAGE ON SCHEMA procedure_lab
TO procedure_lab_reader, procedure_lab_operator;

GRANT SELECT ON
    procedure_lab.products,
    procedure_lab.customers,
    procedure_lab.orders,
    procedure_lab.order_items,
    procedure_lab.order_summary
TO procedure_lab_reader;

GRANT EXECUTE ON PROCEDURE
    procedure_lab.reserve_inventory(BIGINT)
TO procedure_lab_operator;

GRANT EXECUTE ON PROCEDURE
    procedure_lab.ship_order(BIGINT)
TO procedure_lab_operator;

-- ============================================================================
-- 27. FUNCTION VERSUS PROCEDURE INSPECTION
-- ============================================================================

SELECT
    routine_name,
    routine_type,
    data_type
FROM information_schema.routines
WHERE specific_schema = 'procedure_lab'
  AND routine_name IN (
      'calculate_order_total',
      'create_order',
      'reserve_inventory',
      'ship_order',
      'cancel_order'
  )
ORDER BY routine_name;

-- ============================================================================
-- END OF STORED PROCEDURE IMPLEMENTATION
-- ============================================================================
