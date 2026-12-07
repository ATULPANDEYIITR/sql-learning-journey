# Stored Procedures and Procedural Database Logic

## 1. Introduction

Stored procedures are named database programs containing executable SQL statements and procedural logic. They are stored in the database and invoked when an application or database user needs a defined operation.

A stored procedure can combine several database operations into one controlled execution unit.

Examples include:

- Creating customer orders.
- Processing inventory reservations.
- Executing financial transactions.
- Generating operational reports.
- Validating business rules.
- Managing employee records.
- Processing recurring administrative operations.
- Coordinating multiple database modifications.

The central implementation mechanism is `CREATE PROCEDURE`, which defines the procedure, and `CALL`, which executes it.

The implementations in this repository use an inventory and order-processing system to demonstrate procedural database concepts across Python, JavaScript, C++17, Java 17 and PostgreSQL.

## 2. Stored Procedure Fundamentals

A stored procedure is a reusable database object that contains executable statements.

Its definition establishes:

- A procedure name.
- Input parameters.
- Output parameters, where applicable.
- Procedural statements.
- Variable declarations.
- Control-flow conditions.
- Database operations.
- Exception-handling rules.

A PostgreSQL procedure is created using `CREATE PROCEDURE`.

Its execution is initiated using `CALL`.

The general lifecycle is:

`CREATE PROCEDURE → Store Definition → CALL → Execute Statements → Commit or Rollback`

A procedure can be called repeatedly without rewriting its internal SQL statements.

### 2.1 CREATE PROCEDURE

`CREATE PROCEDURE` registers a procedure in the database.

The procedure definition includes its name, parameters, language and executable body.

PostgreSQL supports procedural languages such as PL/pgSQL.

PL/pgSQL extends SQL with:

- Variables.
- Conditional statements.
- Loops.
- Exception handling.
- Records.
- Cursors.
- Control-flow statements.
- Database interaction.

### 2.2 CALL

`CALL` executes an existing stored procedure.

A procedure can receive parameters and perform multiple database operations.

For example, an order reservation procedure can:

1. Retrieve an order.
2. Validate its current status.
3. Check product availability.
4. Lock relevant inventory records.
5. Decrease inventory quantities.
6. Record inventory movements.
7. Update the order status.
8. Record execution details.

The caller invokes one database operation while the procedure coordinates its internal statements.

### 2.3 Parameters

PostgreSQL supports three principal parameter modes.

| Parameter | Purpose |
|---|---|
| IN | Receives a value from the caller |
| OUT | Returns a value to the caller |
| INOUT | Receives a value and returns its modified value |

`IN` parameters are appropriate for identifiers, quantities and business inputs.

`OUT` parameters are useful for returning calculated values or execution information.

`INOUT` parameters support operations that transform an input value and return the result.

The SQL implementation demonstrates all three modes.

## 3. Procedural Database Logic

Procedural database logic combines SQL operations with programming constructs.

### 3.1 Variables

Variables temporarily hold values during procedure execution.

They are useful for:

- Customer identifiers.
- Product quantities.
- Inventory availability.
- Order statuses.
- Calculated totals.
- Error information.

PL/pgSQL declares variables inside the `DECLARE` section.

### 3.2 Conditional Statements

`IF`, `ELSIF` and `ELSE` implement conditional execution.

For example, an inventory reservation procedure must distinguish between sufficient and insufficient inventory.

The corresponding logic is:

- If available stock satisfies the requested quantity, continue.
- Otherwise, raise an exception.
- Do not complete the reservation when the stock requirement fails.

`CASE` provides another mechanism for evaluating multiple conditions.

### 3.3 Loops

Loops execute statements repeatedly.

Common PL/pgSQL constructs include:

- `LOOP`
- `WHILE`
- `FOR`

A `FOR` loop is useful when processing multiple order items.

The inventory procedure uses record-based iteration to process product rows in a deterministic order.

### 3.4 Exception Handling

Exceptions represent execution failures.

PL/pgSQL uses `EXCEPTION` blocks to catch errors and control failure handling.

Examples include:

- Invalid identifiers.
- Missing records.
- Insufficient inventory.
- Invalid order states.
- Constraint violations.
- Permission failures.

Exception handling must preserve data consistency. A failed multi-operation procedure should not leave partially completed business operations.

## 4. Procedures, Functions and SQL Statements

These database mechanisms have different purposes.

| Mechanism | Main purpose |
|---|---|
| SQL statement | Performs an individual database operation |
| Stored procedure | Executes a named procedural operation |
| Function | Computes and returns a value |
| Trigger | Automatically executes in response to a database event |
| View | Provides a reusable query representation |

### 4.1 Stored Procedures

Procedures are appropriate for operations that perform business workflows.

Examples:

- Reserve inventory.
- Process payments.
- Approve transactions.
- Generate operational records.
- Update multiple related tables.

PostgreSQL procedures are invoked through `CALL`.

### 4.2 Functions

Functions return values and can be used in SQL expressions.

The PostgreSQL implementation includes `calculate_order_total`, which calculates the monetary value of an order.

It is invoked through a SQL expression rather than `CALL`.

### 4.3 Triggers

Triggers execute automatically when a specified database event occurs.

The SQL implementation uses a trigger to prevent inserting or updating order items when the associated order is no longer pending.

This separates automatic integrity enforcement from manually invoked business procedures.

### 4.4 Important Distinction

A stored procedure is not automatically a transaction boundary.

PostgreSQL executes procedure statements within the transaction context established by the caller.

A procedure can contain transaction-control statements under specific invocation conditions, but transaction control is restricted inside explicit transaction blocks and certain nested execution contexts.

The supplied procedures leave transaction ownership to the caller and rely on PostgreSQL's transactional execution behavior.

## 5. Transaction Management

Transactions protect database consistency when several statements form one business operation.

The main transaction commands are:

| Command | Purpose |
|---|---|
| BEGIN | Starts a transaction |
| COMMIT | Permanently applies transaction changes |
| ROLLBACK | Reverses uncommitted changes |
| SAVEPOINT | Establishes a rollback point |
| ROLLBACK TO SAVEPOINT | Reverses changes after a savepoint |

Consider an order containing three products.

Inventory reservation must not succeed for only two products when the third product is unavailable.

The operation should either complete for all requested products or fail without leaving partial inventory modifications.

### 5.1 Atomicity

Atomicity means that a transaction is treated as one indivisible operation.

For the inventory example:

- All inventory reservations succeed.
- Or all changes made by the failed transaction are reversed.

### 5.2 Consistency

Consistency means that database constraints and business rules remain valid after a transaction.

Examples include:

- Stock cannot become negative.
- Order quantities must be positive.
- Product references must exist.
- Shipped orders cannot be cancelled through the implemented workflow.

### 5.3 Isolation

Isolation controls how concurrent transactions interact.

Two users may attempt to reserve the same product simultaneously.

Without appropriate locking, both transactions could incorrectly rely on the same available stock.

PostgreSQL provides row-level locking through `SELECT ... FOR UPDATE`.

The reservation procedure locks inventory records before modifying them.

### 5.4 Durability

Durability ensures committed changes survive normal database restart and recovery conditions, subject to the database's configured durability guarantees.

## 6. Realistic Business Workflow

The implementation models an inventory-based order-processing system.

Its principal database entities are:

| Entity | Responsibility |
|---|---|
| Customers | Stores customer information |
| Products | Stores inventory and pricing |
| Orders | Stores customer orders and their statuses |
| Order Items | Stores product quantities within orders |
| Inventory Movements | Records inventory operations |
| Procedure Audit | Records procedure execution outcomes |

The operational relationship is:

`Customer → Order → Order Items → Products`

Inventory processing adds:

`Products → Inventory Movements`

Procedural execution adds:

`CALL → Validation → Database Changes → Audit`

### 6.1 Creating an Order

The `create_order` procedure:

- Validates the customer identifier.
- Checks whether the customer exists.
- Checks customer activation status.
- Creates a pending order.
- Returns the generated order identifier.

### 6.2 Adding Order Items

The `add_order_item` procedure:

- Validates product and quantity.
- Checks the order status.
- Checks product availability as an active catalogue item.
- Records the product price.
- Adds or increases the requested quantity.
- Recalculates the order total.

The database trigger independently enforces the rule that order items can only be modified while an order is pending.

### 6.3 Reserving Inventory

The `reserve_inventory` procedure:

- Locks the order.
- Confirms that the order is pending.
- Checks that the order contains items.
- Locks inventory rows.
- Validates available quantities.
- Decreases product stock.
- Records reservation movements.
- Changes the order status to reserved.

The procedure locks products in ascending identifier order to reduce the possibility of deadlocks between concurrent reservations.

### 6.4 Shipping an Order

The `ship_order` procedure:

- Locks the order.
- Verifies its reserved status.
- Records shipment movements.
- Changes the order status to shipped.

Inventory is not decreased again during shipment because the reservation already reduced the available stock.

### 6.5 Cancelling an Order

The `cancel_order` procedure accepts pending and reserved orders.

For a pending order, it changes the status to cancelled.

For a reserved order, it:

- Restores the reserved quantities.
- Records release movements.
- Changes the status to cancelled.

Shipped orders cannot be cancelled using this procedure.

## 7. Python Implementation

The Python implementation uses `sqlite3` to model database procedures with executable database transactions.

It contains:

- `Database` for schema creation and connection management.
- `StoredProcedureEngine` for procedural operations.
- `OrderItem` for typed order-item representation.
- `ProcedureResult` for operation results.
- Custom exceptions for validation, inventory and state failures.
- Audit records for procedure execution.

The implementation uses SQLite transactions and `BEGIN IMMEDIATE` to acquire a write reservation before modifying data.

This is useful for demonstrating transactional behavior in a single-process database simulation.

### 7.1 Transaction Handling

Each public procedure controls its transaction.

The implementation follows:

`BEGIN → Validate → Modify → Audit → COMMIT`

When an exception occurs:

`BEGIN → Validate → Failure → ROLLBACK`

The failed operation does not leave partially modified inventory.

### 7.2 Parameterized Queries

The Python implementation uses parameterized SQL statements.

This prevents untrusted values from being interpreted as executable SQL.

### 7.3 Testing

The script includes assertions for:

- Missing products.
- Insufficient inventory.
- Transaction rollback.
- Invalid cancellation.
- Inventory preservation following failure.

### 7.4 Limitations

SQLite does not implement PostgreSQL stored procedures or PL/pgSQL.

The Python implementation therefore models procedural database behavior rather than creating native PostgreSQL procedures.

SQLite also has different concurrency and locking characteristics from PostgreSQL.

## 8. JavaScript Implementation

The JavaScript implementation models procedural execution through asynchronous operations and event-driven processing.

It uses Node.js standard-library capabilities.

The main components are:

| Component | Responsibility |
|---|---|
| DatabaseState | Holds database-like state |
| AsyncMutex | Serializes concurrent operations |
| EventBus | Publishes procedure execution events |
| StoredProcedureEngine | Executes business operations |
| ProcedureError | Represents execution failures |
| AuthorizationError | Represents permission violations |

### 8.1 Asynchronous Execution

JavaScript uses `async` and `await` to coordinate procedure execution.

A procedure returns a Promise that resolves when the operation completes or rejects when execution fails.

### 8.2 Event-Driven Monitoring

The event bus publishes:

- `procedure:start`
- `procedure:success`
- `procedure:failure`

These events separate execution from monitoring.

A production application could use similar events to update monitoring systems, operational dashboards or execution logs.

### 8.3 Idempotency

An idempotency key identifies a request that should not create duplicate orders when the same request is submitted again.

The implementation stores the original result against the key.

Repeated requests with the same key return the original result.

The demonstration is an in-memory model. Production systems should persist idempotency records and enforce uniqueness transactionally.

### 8.4 Concurrency

The mutex serializes operations in the JavaScript process.

This prevents concurrent operations from modifying the same in-memory state simultaneously.

It does not replace database transactions or database row locking in a distributed production system.

## 9. C++17 Implementation

The C++ implementation focuses on domain modeling and strong exception safety.

It provides an execution engine that manages:

- Products.
- Orders.
- Order items.
- Inventory movements.
- Audit records.
- Procedure authorization.
- Transaction snapshots.

### 9.1 Domain Types

The implementation uses structures and enumerations.

`Product` represents inventory information.

`Order` represents the order state and its items.

`OrderStatus` restricts the possible order states.

`MovementType` distinguishes reservation, shipment and release operations.

### 9.2 Transaction Snapshots

Before a procedure executes, the engine creates a snapshot of its current state.

If execution succeeds, the modified state is retained.

If an exception occurs, the previous snapshot is restored.

This illustrates transaction rollback in an in-memory application.

### 9.3 Procedure Authorization

The engine checks the caller's role before executing a procedure.

For example:

- Order managers create and cancel orders.
- Inventory managers reserve stock.
- Shipping managers ship reserved orders.
- Administrators can execute all defined operations.

### 9.4 Engineering Trade-offs

Copying the complete state provides a simple rollback mechanism but becomes expensive as the database grows.

Its cost increases with the amount of stored state.

A production implementation would use a database transaction log or another efficient transactional storage mechanism rather than copying the complete database before every operation.

The C++ implementation is an execution model, not a PostgreSQL procedure server.

## 10. Java 17 Enterprise Implementation

The Java implementation emphasizes enterprise application architecture.

It separates:

- Domain entities.
- Procedure contracts.
- Execution policies.
- Transaction management.
- Business services.
- Audit records.
- Typed execution results.

### 10.1 Domain Modeling

The implementation defines records for:

- Procedure results.
- Order items.
- Inventory movements.
- Audit entries.
- Order reports.

Records provide concise data carriers.

Immutable order-item records reduce the possibility of accidental modification during execution.

### 10.2 Procedure Interface

The `Procedure<T>` interface represents a typed procedural operation.

The transaction manager accepts an operation and executes it against the database state.

This separates transaction orchestration from individual business procedures.

### 10.3 Transaction Manager

The transaction manager:

1. Creates a state snapshot.
2. Allocates an execution identifier.
3. Executes the operation.
4. Records successful execution.
5. Restores the previous state when an exception occurs.
6. Records failure information.

### 10.4 State Transitions

The order entity explicitly validates status transitions.

| Current state | Permitted next state |
|---|---|
| PENDING | RESERVED |
| PENDING | CANCELLED |
| RESERVED | SHIPPED |
| RESERVED | CANCELLED |
| SHIPPED | None |
| CANCELLED | None |

The model prevents invalid transitions from being performed through the service.

### 10.5 Enterprise Security

The procedure policy checks whether a role can invoke a particular operation.

In a production system, authorization should also be enforced at the database level.

Application-level checks alone cannot protect database objects from unauthorized access through other database clients.

## 11. PostgreSQL Implementation

PostgreSQL provides native stored procedure support through PL/pgSQL.

The SQL implementation creates the `procedure_lab` schema and defines the complete order-processing database.

### 11.1 Schema Design

The principal tables are:

- `products`
- `customers`
- `orders`
- `order_items`
- `inventory_movements`
- `procedure_audit`
- `procedure_execution_log`

Primary keys uniquely identify records.

Foreign keys maintain relationships.

Unique constraints prevent duplicate product names and duplicate product entries within the same order.

Check constraints prevent invalid quantities, negative prices and unsupported statuses.

### 11.2 Native Stored Procedures

The script defines the following procedures:

| Procedure | Operation |
|---|---|
| `create_order` | Creates a customer order |
| `add_order_item` | Adds or increases an order item |
| `reserve_inventory` | Reserves available inventory |
| `ship_order` | Records shipment |
| `cancel_order` | Cancels an eligible order |
| `calculate_order_total_procedure` | Returns a calculated total through INOUT |
| `get_inventory_summary` | Returns product details through OUT parameters |

Each procedure contains actual PL/pgSQL logic.

### 11.3 Functions

`calculate_order_total` is a database function.

It returns the calculated monetary value of an order.

The `add_order_item` procedure uses the function to update the order total.

This demonstrates how procedures and functions can cooperate within one database architecture.

### 11.4 Triggers

The `prevent_invalid_order_item` trigger function executes automatically before order-item insertion or modification.

It prevents changes to orders that are no longer pending.

The trigger provides database-level integrity enforcement independently of the application invoking the procedure.

### 11.5 Row-Level Locking

The reservation procedure uses `FOR UPDATE`.

This locks the selected inventory rows until the transaction ends.

When two transactions attempt to reserve the same inventory, PostgreSQL coordinates access through its locking system.

The procedure also orders product processing by identifier to reduce deadlock risk.

### 11.6 Exception Handling

The SQL script demonstrates exception handling using PL/pgSQL.

A nested exception block establishes a subtransaction.

When an error occurs inside that block, its database changes are rolled back before execution continues in the exception handler.

This is useful for controlled failure handling, although catching an exception should not conceal unexpected production failures.

### 11.7 Security

PostgreSQL supports two important procedure execution modes:

- `SECURITY INVOKER`
- `SECURITY DEFINER`

`SECURITY INVOKER` is the default. The procedure executes using the caller's privileges.

`SECURITY DEFINER` executes with the procedure owner's privileges.

Definer procedures require careful ownership, permission and `search_path` configuration.

The implementation demonstrates database roles and explicit `EXECUTE` grants.

## 12. Procedure Execution and Database Governance

A stored procedure centralizes a defined database operation, but it also introduces governance responsibilities.

Important controls include:

| Control | Purpose |
|---|---|
| Parameter validation | Rejects invalid input |
| Constraints | Protects data integrity |
| Foreign keys | Protects relationships |
| Transactions | Protects atomicity |
| Row-level locking | Coordinates concurrent modifications |
| Procedure permissions | Restricts execution |
| Audit records | Supports traceability |
| Exception handling | Controls failures |
| Indexes | Improves retrieval performance |

### 12.1 Auditability

The `procedure_audit` table records:

- Procedure name.
- Related order identifier.
- Execution status.
- Executing database user.
- Execution details.
- Execution timestamp.

This provides a basic record of business procedure execution.

In production, audit retention, access control, tamper resistance and sensitive-data handling must also be addressed.

### 12.2 Performance

Stored procedures can reduce application-to-database communication by combining multiple database operations.

Performance depends on:

- Query execution plans.
- Index selection.
- Row-lock duration.
- Transaction size.
- Data volume.
- Network communication.
- Procedure complexity.
- Concurrent workload.

A stored procedure is not automatically faster than equivalent application-side SQL.

Performance should be evaluated using actual execution plans and workload measurements.

## 13. Failure Conditions and Edge Cases

The implementations cover several important failure conditions.

| Condition | Expected behavior |
|---|---|
| Missing customer | Reject order creation |
| Missing product | Reject order item |
| Inactive product | Reject order item |
| Invalid quantity | Reject operation |
| Empty order | Reject inventory reservation |
| Insufficient stock | Roll back reservation |
| Duplicate product item | Aggregate or update quantity |
| Repeated order request | Return existing result when idempotency applies |
| Shipment before reservation | Reject shipment |
| Cancellation after shipment | Reject cancellation |
| Unauthorized procedure execution | Deny execution |
| Database constraint violation | Reject invalid modification |
| Concurrent inventory reservation | Coordinate through locking or serialization |

Failure handling should preserve the original business invariants.

## 14. Important Implementation Differences

The five source implementations demonstrate different engineering perspectives.

| Language | Main implementation focus | Database mechanism |
|---|---|---|
| Python | Workflow simulation | SQLite transactions |
| JavaScript | Asynchronous execution and events | In-memory transactional model |
| C++17 | State management and exception safety | Snapshot-based rollback |
| Java 17 | Enterprise service architecture | Transaction manager and policy objects |
| PostgreSQL | Native procedural database logic | PL/pgSQL procedures |

Only the PostgreSQL implementation creates native database procedures.

The other implementations demonstrate application-side models of procedural execution and transaction management.

## 15. Execution Environment

| Source file | Runtime or database | Execution |
|---|---|---|
| Python | Python 3.10+ | `python stored_procedures.py` |
| JavaScript | Node.js 18+ | `node stored_procedures.js` |
| C++17 | C++17 compiler | `g++ -std=c++17 -O2 main.cpp -o procedures` |
| Java 17 | JDK 17 | `javac StoredProcedureEnterprise.java` followed by `java StoredProcedureEnterprise` |
| PostgreSQL | PostgreSQL 15+ | `psql -U postgres -d your_database -f stored_procedures.sql` |

The Python, JavaScript, C++17 and Java 17 programs use standard-library capabilities.

The PostgreSQL script requires a database account with permission to create schemas, tables, procedures, functions and roles.

The PostgreSQL script recreates the `procedure_lab` schema and its contents. Existing objects inside that schema are removed when the script starts.
