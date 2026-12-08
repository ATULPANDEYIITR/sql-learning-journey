# Database Triggers: BEFORE, AFTER, INSTEAD OF and Trigger Functions

## Technical Scope

This project implements database trigger mechanisms through five independent technical perspectives:

| Implementation | Engineering perspective |
|---|---|
| Python | Relational workflow simulation using SQLite |
| JavaScript | Event-driven trigger registry and transactional execution |
| C++17 | Repository-style trigger execution engine |
| Java 17 | Enterprise trigger management and domain modeling |
| PostgreSQL | Native database triggers, PL/pgSQL functions, views and auditing |

The central subject is automatic execution of database logic in response to defined database events.

The implementations distinguish between trigger timing, triggering events, affected records, execution context, database state and transactional behavior.

## 1. Database Trigger Fundamentals

A database trigger is a database object associated with a table or view. It executes automatically when a specified database event occurs.

Common triggering events include:

- `INSERT`: A new row is inserted.
- `UPDATE`: An existing row is modified.
- `DELETE`: An existing row is removed.
- `TRUNCATE`: All rows are removed from a table without individual row deletion.

Triggers can enforce data validation, maintain derived values, record audit history, implement business rules and coordinate database operations.

A trigger is not normally called directly by an application. The database invokes it when the associated event occurs.

### Trigger execution model

The general execution flow is:

    Application SQL Statement
             |
             v
       Database Event
             |
             v
       Trigger Selection
             |
             v
       BEFORE Triggers
             |
             v
       Database Operation
             |
             v
       AFTER Triggers
             |
             v
       Transaction Commit
             |
             v
       Persistent Database State

For an operation on a view with an `INSTEAD OF` trigger, the trigger performs the underlying database operation instead of the original view operation.

## 2. Trigger Timing

Trigger timing determines when the database executes a trigger relative to the triggering operation.

### BEFORE triggers

A `BEFORE` trigger executes before the corresponding row operation is completed.

Typical applications include:

- Input validation.
- Data normalization.
- Automatic timestamp assignment.
- Preventing prohibited changes.
- Modifying values before storage.
- Enforcing business rules.

PostgreSQL example:

`CREATE TRIGGER validate_before_insert BEFORE INSERT ON products FOR EACH ROW EXECUTE FUNCTION validate_product();`

The associated trigger function receives the proposed row through `NEW`.

For an update operation, both `OLD` and `NEW` are available.

`OLD` represents the existing row, while `NEW` represents the proposed replacement row.

A `BEFORE ROW` trigger can modify `NEW` and return it to the database.

It can also return `NULL` to skip the operation for that row.

An exception aborts the current database operation.

### AFTER triggers

An `AFTER` trigger executes after the associated row operation has taken place.

Typical applications include:

- Audit history.
- Change tracking.
- Recording business events.
- Maintaining related records.
- Updating derived database information.
- Maintaining reporting structures.

An `AFTER` trigger can inspect the resulting row but cannot modify the original row by returning a replacement record.

The original operation and its trigger-generated database changes normally belong to the same transaction.

If an `AFTER` trigger fails, the triggering transaction can be rolled back.

Example:

`CREATE TRIGGER audit_after_update AFTER UPDATE ON products FOR EACH ROW EXECUTE FUNCTION audit_product();`

### INSTEAD OF triggers

An `INSTEAD OF` trigger replaces the normal operation on a view.

It is particularly useful when a view represents multiple underlying tables or exposes a restricted data interface.

Consider this relationship:

    Application
        |
        v
    product_catalog VIEW
        |
        v
    INSTEAD OF Trigger
        |
        v
    products TABLE
        |
        v
    BEFORE / AFTER Triggers

When an application inserts into the view, the `INSTEAD OF INSERT` trigger executes the actual insertion into the underlying table.

The application can work with a simplified interface without receiving direct access to the underlying table.

PostgreSQL supports `INSTEAD OF` triggers on views at row level.

SQLite also supports `INSTEAD OF` triggers on views.

A PostgreSQL view trigger must perform the intended underlying operation. The database does not automatically perform the original view modification.

## 3. Trigger Functions

A trigger function contains the executable logic associated with a trigger.

In PostgreSQL, trigger functions use the `RETURNS TRIGGER` declaration and are generally written in PL/pgSQL.

Example declaration:

`CREATE FUNCTION validate_product() RETURNS TRIGGER LANGUAGE plpgsql AS ...`

The function receives special trigger context variables.

| Variable | Meaning |
|---|---|
| `TG_NAME` | Name of the executing trigger |
| `TG_OP` | Operation that activated the trigger |
| `TG_TABLE_NAME` | Associated table |
| `TG_TABLE_SCHEMA` | Associated schema |
| `TG_LEVEL` | ROW or STATEMENT |
| `TG_WHEN` | BEFORE, AFTER or INSTEAD OF |
| `TG_ARGV` | Arguments supplied when defining the trigger |
| `NEW` | Proposed or resulting row, depending on timing |
| `OLD` | Existing or deleted row |

`NEW` and `OLD` are records rather than ordinary scalar variables.

Their availability depends on the triggering event.

| Event | OLD | NEW |
|---|---|---|
| INSERT | Not available | Available |
| UPDATE | Available | Available |
| DELETE | Available | Not available |

A trigger function can inspect `TG_OP` to use different logic for different operations.

Trigger functions can also use database operations, conditional statements, exception handling, loops and other PL/pgSQL features.

### Trigger function versus trigger

These are separate database objects.

A trigger function contains executable logic.

A trigger associates that function with a table or view, an event, a timing and an execution level.

The relationship is:

    Triggering Event
          |
          v
    Trigger Definition
          |
          v
    Trigger Function
          |
          v
    Database Logic

A single trigger function can be associated with multiple triggers, provided its implementation correctly handles their event contexts.

## 4. Row-Level and Statement-Level Triggers

PostgreSQL supports two major trigger execution levels.

### FOR EACH ROW

A row-level trigger executes separately for each affected row.

If an update changes 100 records, the associated row-level trigger can execute 100 times.

Characteristics:

- Provides access to `OLD` and `NEW` where applicable.
- Suitable for individual-record validation.
- Suitable for detailed audit records.
- Can make decisions based on individual row values.
- Execution overhead increases with affected row count.

### FOR EACH STATEMENT

A statement-level trigger executes once for the SQL statement, regardless of how many rows it affects.

Characteristics:

- Suitable for operation-level logging.
- Useful for statement-level controls.
- Reduces repeated execution overhead.
- Does not provide an individual `OLD` or `NEW` row.
- PostgreSQL statement triggers can use transition tables for appropriate `AFTER` triggers.

Example:

`CREATE TRIGGER log_product_statement AFTER UPDATE ON products FOR EACH STATEMENT EXECUTE FUNCTION log_product_statement();`

A single statement that updates 1,000 records activates a statement-level trigger once, rather than 1,000 times.

### Comparison

| Property | Row-level | Statement-level |
|---|---|---|
| Declaration | `FOR EACH ROW` | `FOR EACH STATEMENT` |
| Execution | Per affected row | Once per statement |
| OLD / NEW | Available where applicable | Not available as individual records |
| Typical purpose | Validation and auditing | Statement monitoring |
| Performance | More execution calls | Fewer execution calls |

PostgreSQL does not support `INSTEAD OF` statement-level triggers.

## 5. OLD and NEW Record Management

Understanding `OLD` and `NEW` is essential for correct trigger implementation.

Suppose a product has:

| Field | Existing value |
|---|---:|
| Product ID | 101 |
| Price | 50,000 |
| Quantity | 20 |

An update changes the price to 55,000 and quantity to 18.

The trigger receives:

- `OLD.price = 50000`
- `NEW.price = 55000`
- `OLD.quantity = 20`
- `NEW.quantity = 18`

The difference can be recorded in an audit table.

This supports:

- Historical comparisons.
- Change tracking.
- Financial reconciliation.
- Data correction investigations.
- Operational monitoring.

In the PostgreSQL implementation, `TO_JSONB(OLD)` and `TO_JSONB(NEW)` preserve complete row representations in the audit table.

JSONB provides flexible storage for historical records when the source table contains several different field types.

For long-term auditing, schema changes, sensitive fields, retention and access permissions must be managed explicitly.

## 6. Trigger Ordering and Conditional Execution

Multiple triggers can be associated with the same table and event.

PostgreSQL executes triggers of the same timing, event and level in alphabetical order by trigger name.

Trigger ordering is therefore not automatically determined by their creation order.

The JavaScript, C++17 and Java 17 implementations use explicit numerical priorities.

Their registry models:

    Trigger Registry
          |
          v
    Filter by Event
          |
          v
    Filter by Timing
          |
          v
    Evaluate Conditions
          |
          v
    Sort by Priority
          |
          v
    Execute Functions

Conditional execution prevents unnecessary trigger work.

A trigger can evaluate whether a meaningful business change occurred before creating an audit record.

The PostgreSQL implementation uses `IS DISTINCT FROM` to compare old and new values safely, including nullable values.

This avoids unnecessary audit entries when an update leaves business data unchanged.

PostgreSQL also supports trigger conditions through the `WHEN` clause.

Example:

`CREATE TRIGGER audit_price_change AFTER UPDATE ON products FOR EACH ROW WHEN (OLD.price IS DISTINCT FROM NEW.price) EXECUTE FUNCTION audit_product();`

## 7. Trigger Recursion and Cascading Effects

A trigger can execute SQL that activates other triggers.

For example:

    UPDATE products
         |
         v
    AFTER UPDATE Trigger
         |
         v
    UPDATE inventory
         |
         v
    Inventory Trigger
         |
         v
    UPDATE products
         |
         v
    Original Trigger Executes Again

This can produce recursion or unexpected cascading behavior.

Common risks include:

- Infinite trigger execution.
- Repeated audit entries.
- Circular updates.
- Unexpected transaction growth.
- Deadlocks.
- Excessive database load.

Controls include:

- Avoiding unnecessary modifications inside triggers.
- Using conditional execution.
- Designing clear dependency relationships.
- Preventing circular update paths.
- Applying appropriate recursion controls.
- Testing multi-trigger execution sequences.

PostgreSQL provides `pg_trigger_depth()` to inspect trigger nesting depth.

It should be used as a targeted safeguard rather than a substitute for correct trigger design.

SQLite provides the `recursive_triggers` configuration option, which controls recursive trigger behavior.

The Python implementation explicitly configures this option.

## 8. Transactional Behavior and Error Handling

Triggers execute within the transaction associated with the triggering operation.

This is an important property for data integrity.

Consider an insertion followed by an audit operation:

    BEGIN TRANSACTION
          |
          v
    INSERT INTO products
          |
          v
    BEFORE INSERT Trigger
          |
          v
    Product Inserted
          |
          v
    AFTER INSERT Trigger
          |
          v
    Audit Record Inserted
          |
          v
    COMMIT

If the audit trigger fails, the triggering transaction cannot normally commit successfully.

The product insertion and audit insertion are rolled back together.

This prevents a successful product insertion from being committed without its required transactional audit entry.

### Exception handling

PostgreSQL supports exception handling in PL/pgSQL.

The `RAISE EXCEPTION` statement terminates the current operation by raising an error.

Example:

`RAISE EXCEPTION 'Invalid product price';`

Applications should distinguish between:

- Validation failures.
- Unique constraint violations.
- Foreign-key violations.
- Missing records.
- Deadlocks.
- Serialization failures.
- Connection failures.
- Trigger implementation defects.

The SQL implementation demonstrates exception handling through nested PL/pgSQL blocks.

The Python, JavaScript, C++17 and Java implementations use exception-based validation and state restoration to demonstrate transactional behavior.

Their transaction mechanisms are simulations, not replacements for database-managed ACID transactions.

## 9. Implementation Architecture

### Python: SQLite relational simulation

The Python script uses the standard-library `sqlite3` module.

Its principal components are:

| Component | Responsibility |
|---|---|
| `Product` | Immutable product data model |
| `DatabaseManager` | Database connection and operations |
| BEFORE triggers | Validate proposed records |
| AFTER triggers | Record audit history |
| INSTEAD OF triggers | Redirect view operations |
| `product_audit` | Store historical changes |
| `trigger_events` | Record trigger execution |
| `run_tests()` | Verify expected behavior |

SQLite supports trigger definitions with `FOR EACH ROW` behavior.

The script demonstrates that SQLite does not support PostgreSQL-style `FOR EACH STATEMENT` triggers.

The script also uses parameterized SQL statements to prevent SQL injection through application-provided values.

### JavaScript: Event-driven trigger engine

The JavaScript implementation focuses on trigger registration and event execution.

Its architecture uses:

- `Trigger`: Defines an executable trigger.
- `TriggerRegistry`: Stores and orders trigger definitions.
- `Transaction`: Maintains a working database state.
- `TriggerDatabase`: Coordinates operations.
- `Promise`: Supports asynchronous trigger execution.
- `Map`: Provides efficient record lookup.
- `Set`: Prevents duplicate trigger registration.

The mutation queue serializes operations in this in-memory demonstration.

This prevents simultaneous simulated operations from overwriting one another.

The queue is not a distributed locking mechanism and does not provide cross-process transaction isolation.

### C++17: Trigger execution engine

The C++ implementation emphasizes explicit domain modeling and execution control.

Important structures include:

- `Product`
- `AuditRecord`
- `TriggerEvent`
- `Context`
- `Trigger`
- `TriggerRegistry`
- `RepositoryDatabase`

The trigger registry stores callback functions and orders them by priority.

The repository uses an in-memory hash map for product retrieval.

Expected lookup complexity is approximately O(1).

Trigger filtering is O(T), where T is the number of registered triggers.

Sorting the trigger registry during registration costs O(T log T).

The transaction simulation captures a snapshot of mutable state and restores it when an operation fails.

This approach is useful for demonstrating atomicity but becomes expensive as the database state grows.

### Java 17: Enterprise trigger architecture

The Java implementation uses explicit domain types and immutable records.

Its architecture includes:

- `Product` record.
- `AuditRecord` record.
- `TriggerEvent` record.
- `TriggerDefinition` record.
- `TriggerFunction` interface.
- `TriggerRegistry` class.
- `Transaction` class.
- `Repository` service.

The trigger interface separates trigger definitions from their implementation.

The registry supports execution conditions and priorities.

The transaction object maintains a working copy of repository state until successful commit.

The implementation also separates validation exceptions from general trigger execution failures.

This approach is suitable for demonstrating how enterprise applications can organize database-related business logic.

It does not replace native database triggers, transaction managers or concurrent database access controls.

## 10. PostgreSQL Implementation

The PostgreSQL script is the native relational implementation of the subject.

It creates a dedicated schema named `trigger_lab`.

### Relational structure

    trigger_lab
        |
        +---- products
        |       |
        |       +---- BEFORE INSERT
        |       |
        |       +---- BEFORE UPDATE
        |       |
        |       +---- AFTER INSERT
        |       |
        |       +---- AFTER UPDATE
        |       |
        |       +---- AFTER DELETE
        |
        +---- product_audit
        |
        +---- statement_log
        |
        +---- product_catalog VIEW
                |
                +---- INSTEAD OF INSERT
                |
                +---- INSTEAD OF UPDATE
                |
                +---- INSTEAD OF DELETE

### Database objects

| Object | Purpose |
|---|---|
| `products` | Stores current product information |
| `product_audit` | Stores historical database changes |
| `statement_log` | Records statement-level trigger execution |
| `product_catalog` | Exposes a view-based interface |
| `validate_product()` | Validates and normalizes records |
| `audit_product()` | Captures historical values |
| `log_product_statement()` | Records statement execution |
| `catalog_insert()` | Implements view insertion |
| `catalog_update()` | Implements view modification |
| `catalog_delete()` | Implements view deletion |

### Integrity controls

The product table contains:

- A primary key.
- Required product names.
- Positive-price constraints.
- Non-negative quantity constraints.
- Valid product categories.
- Automatically maintained timestamps.

The validation trigger normalizes names and categories before storage.

Database constraints remain necessary even when triggers perform validation.

Constraints provide direct declarative integrity enforcement and protect against invalid data from different application paths.

### Audit strategy

The audit table stores:

- Product identifier.
- Database operation.
- Previous record.
- New record.
- Database user.
- Transaction identifier.
- Timestamp.

The audit records are inserted by `AFTER` triggers.

A failed transaction also rolls back its transactional audit entries.

The audit table is indexed by product identifier and modification time to support historical retrieval.

The JSONB index supports queries involving fields inside stored record representations.

### Statement monitoring

The PostgreSQL implementation demonstrates `AFTER ... FOR EACH STATEMENT`.

It records statement execution independently of row-level auditing.

This distinction is important:

- Row-level auditing identifies individual record changes.
- Statement-level logging identifies SQL statement execution.

The statement log is not a substitute for detailed row-level history.

## 11. Performance Characteristics

Trigger execution introduces additional database work.

Its cost depends on the triggering operation, number of affected rows, trigger count, function complexity and additional SQL statements.

| Mechanism | Performance consideration |
|---|---|
| BEFORE validation | Adds work before each affected row is processed |
| AFTER auditing | Adds writes to the audit table |
| INSTEAD OF triggers | Adds redirection and underlying database operations |
| Row-level triggers | Execution grows with affected rows |
| Statement-level triggers | Executes once per statement |
| JSONB audit records | Flexible storage with additional indexing and storage costs |
| Trigger recursion | Can multiply execution work |
| Multiple triggers | Increase execution overhead |

For a bulk operation affecting N rows, a row-level trigger generally executes N times.

An AFTER statement-level trigger executes once.

Performance testing should include:

- Single-row operations.
- Large batch insertions.
- Bulk updates.
- Bulk deletion.
- Multiple triggers on the same table.
- Audit table growth.
- Concurrent transactions.
- Trigger-generated database operations.

The PostgreSQL indexes are designed for the demonstrated access patterns.

Indexes should not be added indiscriminately because every additional index increases write overhead.

## 12. Security Considerations

Database triggers execute automatically, which makes their security configuration important.

### SQL injection

Application queries should use parameterized statements.

The Python and other application implementations use structured values rather than concatenating user-controlled SQL.

### Privileges

Database permissions should restrict:

- Direct access to sensitive tables.
- Audit record modification.
- Trigger modification.
- Function execution.
- Schema modification.
- Unauthorized view access.

A view can provide a controlled interface, but an `INSTEAD OF` trigger does not automatically make the underlying data secure.

Access controls must be configured separately.

### Trigger function privileges

PostgreSQL trigger functions normally execute with the privileges of the invoking role unless configured otherwise.

A `SECURITY DEFINER` function executes with its owner's privileges.

Such functions require careful ownership and `search_path` configuration to prevent privilege escalation.

### Audit integrity

An ordinary audit table is not inherently tamper-proof.

A sufficiently privileged database user may modify or delete its records.

Stronger audit requirements may require:

- Restricted table privileges.
- Separate audit ownership.
- Independent audit storage.
- Controlled retention.
- External log collection.
- Administrative activity monitoring.

### Sensitive information

Storing complete `OLD` and `NEW` records can expose confidential fields.

Audit schemas should store only the information required for legitimate monitoring and compliance purposes.

## 13. Common Trigger Failure Modes

| Failure | Cause | Control |
|---|---|---|
| Infinite recursion | Triggers repeatedly activate themselves | Remove circular operations and control recursion |
| Duplicate audit entries | Unconditional auditing | Compare OLD and NEW values |
| Invalid records | Missing validation | Use BEFORE triggers and constraints |
| Unexpected rollback | Trigger exception | Apply controlled exception handling |
| Slow bulk operations | Excessive row-level trigger work | Review trigger complexity |
| Deadlock | Conflicting transaction lock order | Establish consistent lock ordering |
| Incorrect view update | Missing underlying operation | Implement complete INSTEAD OF logic |
| Missing audit records | Incorrect trigger configuration | Verify trigger definitions and privileges |
| Timestamp inconsistency | Uncontrolled timestamp modification | Centralize timestamp management |
| Excessive audit storage | Unbounded history retention | Apply explicit retention policies |

## 14. Database Trigger Testing

The five implementations demonstrate different forms of trigger verification.

The main test cases include:

| Test case | Expected behavior |
|---|---|
| Valid insertion | Record inserted and audited |
| Invalid product name | Operation rejected |
| Negative price | Operation rejected |
| Negative quantity | Operation rejected |
| Valid update | Existing record modified |
| Invalid update | Existing record preserved |
| View insertion | INSTEAD OF trigger performs insertion |
| View update | INSTEAD OF trigger performs modification |
| View deletion | INSTEAD OF trigger performs deletion |
| Duplicate identifier | Unique constraint or registry rejects duplicate |
| Missing identifier | Operation reports missing record |
| Failed transaction | Database state and transactional audit restored |
| Unchanged business values | Conditional audit avoids unnecessary entry |

Testing should also verify that an audit entry contains the correct `OLD` and `NEW` values.

Trigger tests must check both successful execution and failure behavior.

## 15. Important PostgreSQL and SQLite Differences

The implementations use SQLite for the Python example and PostgreSQL for the native SQL example.

Their trigger capabilities are not identical.

| Feature | PostgreSQL | SQLite |
|---|---|---|
| BEFORE triggers | Yes | Yes |
| AFTER triggers | Yes | Yes |
| INSTEAD OF triggers | Yes, on views | Yes, on views |
| Row-level triggers | Yes | Yes |
| Statement-level triggers | Yes | No |
| Transition tables | Supported for applicable AFTER triggers | No equivalent |
| Trigger functions | Dedicated trigger functions | SQL statements in trigger bodies |
| PL/pgSQL | Supported | Not supported |
| OLD and NEW | Trigger records | Trigger references |
| RETURN NEW | Used by applicable PostgreSQL row triggers | Not supported as a trigger return mechanism |
| Trigger arguments | Supported through trigger definitions | No equivalent mechanism |

SQLite's `BEFORE` trigger behavior has specific limitations. In particular, modifying or deleting the row targeted by a `BEFORE UPDATE` or `BEFORE DELETE` trigger can produce undefined results.

For that reason, the Python implementation uses `BEFORE` triggers primarily for validation and `AFTER` triggers for auditing.

PostgreSQL provides a more extensive trigger programming model, including statement-level triggers and transition tables.

## 16. Practical Applications

Database triggers are useful when a rule must execute consistently across multiple database access paths.

Typical applications include:

- Financial transaction auditing.
- Inventory quantity validation.
- Employee record history.
- Database change monitoring.
- Data normalization.
- Historical price tracking.
- Compliance record creation.
- Maintaining derived database values.
- Restricting modifications through database views.
- Detecting prohibited data changes.

Triggers should not be used indiscriminately.

Business logic that is difficult to understand when distributed across several triggers can become difficult to maintain.

Rules that can be enforced with ordinary constraints should generally use constraints.

Complex workflows may be better handled by explicit application services or database procedures when automatic event-driven execution is not required.

A trigger should have a clearly defined responsibility, predictable execution behavior and tested failure conditions.

## 17. Technical Terminology

| Term | Definition |
|---|---|
| Trigger | Database object that executes automatically on a defined event |
| Trigger function | Executable function associated with a trigger |
| Trigger event | Database operation that activates a trigger |
| Trigger timing | Point at which trigger execution occurs |
| BEFORE | Execution before the associated operation |
| AFTER | Execution after the associated operation |
| INSTEAD OF | Execution in place of a view operation |
| OLD | Existing row representation |
| NEW | Proposed or resulting row representation |
| ROW trigger | Trigger executed for each affected row |
| STATEMENT trigger | Trigger executed once per SQL statement |
| Audit trail | Historical record of database changes |
| Recursion | Repeated trigger execution caused by subsequent database operations |
| Cascading trigger | Trigger execution that activates other triggers |
| Transaction | Logical unit of database operations |
| Rollback | Reversal of uncommitted transactional changes |
| Commit | Successful completion of a transaction |
| Trigger condition | Predicate controlling whether trigger logic executes |
| Transition table | Set of affected rows exposed to applicable PostgreSQL statement triggers |
| View | Virtual relational interface defined by a query |
| Data integrity | Correctness and consistency of stored information |

## 18. Learning Outcomes

The five implementations establish practical understanding of:

- Automatic database event execution.
- BEFORE, AFTER and INSTEAD OF trigger timing.
- Trigger functions and their execution contexts.
- OLD and NEW record handling.
- Row-level and statement-level execution.
- Conditional trigger execution.
- Trigger ordering.
- Audit history management.
- View-based database interfaces.
- Transactional atomicity.
- Error handling and rollback.
- Trigger recursion.
- Database integrity enforcement.
- Performance and security implications.

The central technical distinction is that trigger timing determines when logic executes, the triggering event determines why it executes, and the trigger function determines what database logic is performed.
