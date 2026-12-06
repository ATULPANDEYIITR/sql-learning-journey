# PL/pgSQL: Variables, Control Flow, IF, LOOP, and Exceptions

## 1. Technical Scope

PL/pgSQL is PostgreSQL's procedural programming language. It extends SQL with variables, conditional statements, iterative processing, exception handling, and reusable program units.

It supports procedural operations close to the data. Instead of retrieving every record into an external application, a database operation can validate information, evaluate conditions, process records, and handle failures within PostgreSQL.

This project implements a warehouse order-processing system to demonstrate these mechanisms.

The five implementations provide different perspectives:

| File | Engineering perspective |
|---|---|
| Python | Object-oriented workflow simulation and rollback |
| JavaScript | Event-driven processing and asynchronous execution |
| C++17 | Explicit state management and inventory consistency |
| Java 17 | Enterprise domain modeling and service architecture |
| PostgreSQL | Database-native procedural processing using PL/pgSQL |

## 2. PL/pgSQL Program Structure

A PL/pgSQL block normally contains three sections:

- Declaration section: Defines variables, constants, records, and other local objects.
- Execution section: Contains executable SQL statements and procedural instructions.
- Exception section: Handles errors raised during execution.

The general structure is:

    DECLARE
        variable_name data_type;
    BEGIN
        executable_statements;
    EXCEPTION
        WHEN condition THEN
            error_handling_statements;
    END;

`DECLARE` is optional when no local variables are required. `BEGIN` and `END` define the executable block.

A PL/pgSQL block can appear inside a function, procedure, trigger function, or anonymous `DO` statement.

## 3. Variables and Data Types

Variables store values used during procedural execution.

Example declarations:

| Declaration | Purpose |
|---|---|
| `v_quantity INTEGER;` | Stores a whole number |
| `v_price NUMERIC(12,2);` | Stores a monetary amount |
| `v_status TEXT;` | Stores textual information |
| `v_order customer_orders%ROWTYPE;` | Stores an entire table row |
| `v_item RECORD;` | Stores a dynamically shaped query result |
| `v_counter INTEGER := 1;` | Declares and initializes a variable |

The prefix `v_` is a naming convention for local variables. PostgreSQL does not require this convention.

### Assignment

PL/pgSQL uses `:=` for procedural assignment.

Example:

`v_total := v_quantity * v_price;`

SQL statements can also assign query results through `SELECT INTO`.

Example:

`SELECT stock_quantity INTO v_available FROM products WHERE product_id = 101;`

`SELECT INTO` in PL/pgSQL assigns a query result to a variable. It is different from SQL's table-creation form of `SELECT INTO`.

### Special variable attributes

`%TYPE` derives a variable's data type from a table column.

`%ROWTYPE` declares a variable with the structure of an entire table row.

These attributes reduce duplication and help maintain consistency when table definitions change.

## 4. Conditional Control Flow

Conditional statements determine which operations execute.

### IF

`IF` executes a statement block when its condition evaluates to TRUE.

Example:

`IF v_stock = 0 THEN`

The corresponding block can reject an order when inventory is unavailable.

### ELSIF

`ELSIF` evaluates another condition when the preceding condition is not TRUE.

Example inventory classifications:

| Stock quantity | Classification |
|---:|---|
| 0 | OUT_OF_STOCK |
| 1–5 | CRITICAL |
| 6–20 | LOW |
| Above 20 | AVAILABLE |

The `classify_inventory()` function implements these rules.

### ELSE

`ELSE` provides the alternative execution path when none of the preceding conditions is TRUE.

### NULL behavior

SQL uses three-valued logic:

- TRUE
- FALSE
- UNKNOWN

A comparison involving NULL commonly evaluates to UNKNOWN.

Consequently, a condition such as `v_quantity = 0` does not detect NULL.

Use `IS NULL`, `IS NOT NULL`, or explicit input validation when NULL values must be handled.

### CASE

`CASE` provides structured conditional selection.

The project uses it to calculate discounts based on order value.

`CASE` is useful when several mutually exclusive conditions determine a result.

## 5. Iterative Control Flow

Loops repeatedly execute statements.

PL/pgSQL supports several loop structures.

### Basic LOOP

`LOOP` continues indefinitely until an `EXIT` statement terminates it.

Example:

    LOOP
        v_counter := v_counter + 1;

        IF v_counter > 10 THEN
            EXIT;
        END IF;
    END LOOP;

A terminating condition is essential to prevent an infinite loop.

### WHILE LOOP

`WHILE` executes its statements while a condition remains TRUE.

Example:

    WHILE v_counter <= 10 LOOP
        v_total := v_total + v_counter;
        v_counter := v_counter + 1;
    END LOOP;

The condition is evaluated before each iteration. A false initial condition results in zero iterations.

### FOR LOOP

A numeric FOR loop automatically manages its iteration variable.

Example:

    FOR v_counter IN 1..10 LOOP
        v_total := v_total + v_counter;
    END LOOP;

A query-driven FOR loop processes database records:

    FOR v_item IN
        SELECT product_id, quantity
        FROM order_items
        WHERE order_id = 1
    LOOP
        RAISE NOTICE 'Product: %', v_item.product_id;
    END LOOP;

The iteration variable is automatically assigned each query result.

This approach is particularly useful for processing records without manually implementing cursor navigation.

### EXIT and CONTINUE

`EXIT` terminates a loop.

`CONTINUE` skips the remainder of the current iteration and proceeds to the next iteration.

A conditional form can be used:

`EXIT WHEN v_counter > 10;`

`CONTINUE WHEN v_counter % 2 = 0;`

Nested loops can use labeled blocks when the program needs to terminate an outer loop from an inner loop.

## 6. Exceptions and Error Handling

Exception handling allows a PL/pgSQL block to respond to execution failures.

Common PostgreSQL error conditions include:

| Condition | SQLSTATE | Meaning |
|---|---|---|
| `division_by_zero` | 22012 | Division by zero |
| `not_null_violation` | 23502 | NULL violates a NOT NULL constraint |
| `foreign_key_violation` | 23503 | Foreign key constraint failure |
| `unique_violation` | 23505 | Duplicate unique value |
| `check_violation` | 23514 | CHECK constraint failure |
| `invalid_parameter_value` | 22023 | Invalid parameter |
| `no_data_found` | P0002 | No row found in a strict query |
| `too_many_rows` | P0003 | Multiple rows returned by a strict query |

### EXCEPTION

A typical exception handler:

    BEGIN
        -- Executable statements.

    EXCEPTION
        WHEN division_by_zero THEN
            RAISE NOTICE 'Division by zero detected';

        WHEN OTHERS THEN
            RAISE;
    END;

`WHEN OTHERS` catches most errors that do not have a more specific matching handler. It does not catch every possible termination condition, including query cancellation and assertion failure.

Specific handlers should normally precede general handlers.

### RAISE

PL/pgSQL provides several message and error levels.

| Level | Purpose |
|---|---|
| DEBUG | Diagnostic information |
| LOG | Server logging |
| NOTICE | Informational message |
| WARNING | Warning message |
| EXCEPTION | Raises an error |

Example:

`RAISE NOTICE 'Order ID: %', v_order_id;`

`RAISE EXCEPTION` terminates the current execution path unless an enclosing exception handler catches it.

### SQLSTATE

PostgreSQL assigns standardized error codes to database errors.

Custom errors can specify an error code:

    RAISE EXCEPTION 'Insufficient inventory'
        USING ERRCODE = 'P0001';

The exception handler can then match that code.

### SQLERRM and GET STACKED DIAGNOSTICS

`SQLERRM` provides the current exception message inside an exception handler.

`SQLSTATE` provides its error code.

`GET STACKED DIAGNOSTICS` retrieves additional information about the active exception, including:

- `MESSAGE_TEXT`
- `RETURNED_SQLSTATE`
- `PG_EXCEPTION_DETAIL`
- `PG_EXCEPTION_HINT`
- `PG_EXCEPTION_CONTEXT`

These facilities support structured debugging and operational logging.

## 7. Exception Blocks and Transaction Behavior

One of the most important PL/pgSQL mechanisms is the relationship between exception handling and transaction processing.

A PL/pgSQL block containing an `EXCEPTION` clause behaves like a subtransaction.

If an exception occurs inside that block:

1. Changes made within the protected block are rolled back.
2. Control moves to the matching exception handler.
3. The handler can execute additional SQL statements.
4. The outer transaction can continue if the exception is handled.

The warehouse procedure uses this mechanism.

### Order-processing transaction

The processing workflow is:

    PENDING
       |
       v
    PROCESSING
       |
       v
    Validate order items
       |
       +------ Insufficient stock
       |              |
       |              v
       |         Rollback inventory
       |              |
       |              v
       |           REJECTED
       |
       +------ All items valid
                      |
                      v
                Update inventory
                      |
                      v
                   COMPLETED

The procedure first locks the order row.

It then processes each order item inside an exception-protected block.

If an inventory check fails, the inventory updates within that block are rolled back. The exception handler updates the order status to REJECTED and records the reason.

This prevents partially processed orders.

### Important transaction distinction

A function cannot independently commit or roll back the transaction that invokes it.

A procedure can perform transaction control in permitted calling contexts, subject to PostgreSQL restrictions.

The supplied procedure does not commit independently. Its caller controls the transaction using `BEGIN` and `COMMIT`.

Exception-protected blocks also create subtransaction boundaries. Transaction control cannot be performed inside such protected blocks.

## 8. Functions, Procedures, and Triggers

These database objects support different responsibilities.

| Object | Main purpose |
|---|---|
| Function | Returns a value or a set of records |
| Procedure | Executes a database operation |
| Trigger function | Executes automatically in response to a database event |
| Anonymous DO block | Executes a temporary procedural block |

### Functions

The project implements functions for:

- Variable calculations.
- Inventory classification.
- Discount calculation.
- Basic LOOP operations.
- WHILE and FOR operations.
- Nested loops.
- Exception demonstrations.

Functions can be invoked through SQL expressions.

Example:

`SELECT classify_inventory(10);`

### Procedures

`process_order()` implements a multi-step business operation.

It validates an order, checks stock, updates product quantities, calculates the total, and records the outcome.

A procedure is invoked using `CALL`.

Example:

`CALL process_order(1);`

### Triggers

The project implements two triggers.

`trg_product_timestamp` updates the product modification timestamp.

`trg_order_status_audit` records order-status changes.

Triggers support automatic integrity and auditing behavior without requiring each application operation to duplicate the same logic.

## 9. Database Design and Relationships

The PostgreSQL implementation contains four primary tables.

| Table | Responsibility |
|---|---|
| `products` | Product details, inventory, and prices |
| `customer_orders` | Customer orders and processing states |
| `order_items` | Individual products and quantities in an order |
| `audit_log` | Processing events and status changes |

The relationships are:

    PRODUCTS
       |
       | 1:N
       |
    ORDER_ITEMS
       |
       | N:1
       |
    CUSTOMER_ORDERS
       |
       | 1:N
       |
    AUDIT_LOG

The actual audit table stores an order identifier without a foreign key so that historical events can remain available independently of order deletion.

Primary keys uniquely identify records. Foreign keys maintain referential integrity. CHECK constraints reject invalid stock quantities, prices, order totals, and item quantities.

Indexes support common retrieval patterns, including order-status filtering, item lookup, and audit-history retrieval.

## 10. Processing and Validation Rules

The warehouse system applies these rules:

- Product identifiers must be unique.
- Product quantities cannot be negative.
- Prices cannot be negative.
- Orders must contain at least one item.
- Order quantities must be positive.
- Every ordered product must exist.
- Only PENDING orders can be processed.
- Inventory must be sufficient for every order item.
- Successful processing updates all relevant inventory quantities.
- Failed stock validation rejects the order without retaining partial inventory updates.
- Completed and rejected orders cannot be processed again through the procedure.

The validation phase is separated from the execution phase. This reduces unnecessary updates when an order is already known to be invalid.

Row-level locking protects inventory from concurrent modifications during order processing.

## 11. Implementation Perspectives

### Python

The Python program uses dataclasses to represent products, orders, order items, and audit records.

A dictionary provides efficient product and order lookup.

A snapshot of inventory supports rollback when a processing operation fails.

The implementation also demonstrates file persistence through JSON.

### JavaScript

The JavaScript implementation uses `Map` for indexed entity storage and `Set` to prevent duplicate concurrent processing of the same order.

`EventEmitter` separates business processing from audit notifications.

Asynchronous processing demonstrates how application-level operations can be coordinated through promises and error propagation.

The in-memory rollback mechanism is a simulation, not a replacement for database transaction isolation.

### C++17

The C++ program models domain entities through structures and classes.

STL maps maintain product and order collections. Exceptions represent business failures.

Explicit snapshots provide rollback behavior, while enum-based states restrict the possible order classifications.

### Java 17

The Java implementation uses records for immutable order items and audit entries.

The service layer manages processing, while the audit interface separates event storage from business logic.

The order class enforces permitted state transitions. This prevents invalid transitions such as moving a completed order back to pending.

### PostgreSQL

The PostgreSQL implementation places the central workflow inside the database.

Its principal mechanisms are:

- PL/pgSQL variables for intermediate state.
- IF statements for validation.
- CASE for classification.
- LOOP structures for repeated operations.
- Exception blocks for error recovery.
- Procedures for multi-step processing.
- Functions for reusable calculations.
- Triggers for automatic auditing.
- Transactions and row locks for consistency.

## 12. Performance and Security Considerations

### Performance

- Use set-based SQL when multiple records can be processed through one statement.
- Use procedural loops when each record requires distinct business logic.
- Avoid unnecessary queries inside large loops.
- Add indexes based on actual retrieval patterns.
- Keep transaction durations short.
- Avoid excessive exception handling for normal conditional decisions.
- Use `EXPLAIN ANALYZE` to examine query execution plans.

A loop that executes a separate SQL statement for every row can be slower than one set-based operation because of repeated database execution overhead.

### Security

- Validate external input before database operations.
- Use constraints to enforce data integrity.
- Apply least-privilege database permissions.
- Use parameterized queries in application code.
- Avoid constructing dynamic SQL using untrusted input.
- Use `EXECUTE ... USING` when dynamic SQL is necessary.
- Restrict access to sensitive audit information.
- Do not expose internal database error details to unauthorized users.

PL/pgSQL functions and procedures execute with invoker privileges by default. Objects declared `SECURITY DEFINER` require particular care because they execute with the privileges of their owner.

## 13. Failure Conditions and Limitations

| Failure | Expected handling |
|---|---|
| Unknown product | Reject the invalid operation |
| Negative quantity | Input validation failure |
| Duplicate identifier | Unique constraint failure |
| Insufficient inventory | Roll back processing and reject the order |
| Division by zero | Handle the corresponding SQLSTATE |
| Missing order | Raise a controlled exception |
| Concurrent inventory changes | Use row-level locks |
| Unexpected database error | Propagate the error rather than silently treating it as a business rejection |

The Python, JavaScript, C++, and Java implementations simulate transaction rollback in application memory. They do not provide the full isolation guarantees of PostgreSQL.

The SQL demonstration uses a single database transaction for each order. Production systems may require additional controls for retries, deadlocks, idempotency, distributed operations, and external payment processing.

## 14. Execution and Verification

### Python

Run the script with Python 3:

`python plpgsql_variables.py`

It processes three sample orders and writes `warehouse_audit.json`.

### JavaScript

Run with Node.js:

`node plpgsql_variables.js`

The program demonstrates asynchronous processing and writes its audit information to `warehouse_audit.json`.

### C++17

Compile with:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic plpgsql_variables.cpp -o plpgsql_variables`

Execute with:

`./plpgsql_variables`

### Java 17

Compile with:

`javac Main.java`

Execute with:

`java Main`

### PostgreSQL

Execute the SQL script using `psql`:

`psql -U postgres -d postgres -f plpgsql_variables.sql`

The database account requires permission to create and modify the demonstration schema.

The script drops and recreates `plpgsql_lab`, so it must not be run against a schema containing production data.

## 15. Expected Results

The demonstration creates three orders.

| Order | Requested items | Expected status |
|---|---|---|
| 1001 | 2 laptops and 3 keyboards | COMPLETED |
| 1002 | 50 laptops and 2 mice | REJECTED |
| 1003 | 2 keyboards and 4 mice | COMPLETED |

The rejected order cannot reduce the available inventory because its processing changes are rolled back.

Expected final inventory:

| Product | Initial stock | Final stock |
|---|---:|---:|
| Laptop | 10 | 8 |
| Keyboard | 20 | 15 |
| Mouse | 30 | 26 |

Expected completed order totals:

- Order 1001: 114500.00
- Order 1003: 5800.00

The completed revenue is 120300.00.

These results demonstrate how procedural variables, conditional execution, iterative processing, and exception handling work together to maintain consistent business operations.
