# Advanced SQL Programming

## 1. Technical Scope

Advanced SQL programming involves constructing, executing, validating, and managing database operations dynamically rather than relying exclusively on fixed SQL statements.

This implementation covers four closely connected capabilities:

- Dynamic SQL: Constructing SQL statements at runtime.
- EXECUTE: Executing dynamically constructed statements inside procedural database code.
- Exception handling: Detecting, classifying, and recovering from database errors.
- Reusable database logic: Encapsulating operations into functions, procedures, query definitions, and service components.

The implementations use an employee and department management system as their common business domain.

The system supports employee retrieval, salary modifications, department reporting, transaction processing, execution auditing, and controlled query construction.

## 2. Dynamic SQL

Dynamic SQL is SQL constructed during program execution. It is useful when table names, column names, sorting rules, reporting dimensions, or other structural elements depend on runtime requirements.

A conventional SQL statement has a fixed structure:

- A predefined table.
- Predefined columns.
- Fixed filtering conditions.
- Fixed ordering.

A dynamic statement allows selected structural elements to change without writing a separate query for every possible combination.

### 2.1 Dynamic SQL components

| Component | Purpose |
|---|---|
| SQL template | Defines the statement structure |
| Identifier | Represents a table, schema, or column |
| Parameter | Represents a data value |
| Query builder | Constructs a valid statement |
| Query plan | Stores the constructed statement and parameters |
| Executor | Sends the statement to the database |
| Audit record | Captures execution outcomes |

An important distinction exists between SQL identifiers and SQL values.

Identifiers determine the structure of a query. Values represent the data being processed.

For example, a department identifier supplied as a filter value should be bound as a parameter. A column name used for sorting must be validated and inserted into the SQL structure.

### 2.2 Safe query construction

The implementations apply two separate controls.

**Identifier validation**

- Restrict table names to registered tables.
- Restrict columns to authorized columns.
- Validate identifier syntax.
- Restrict sorting to approved columns.
- Restrict operators to supported comparisons.

**Parameter binding**

- Keep user-supplied values outside the SQL statement text.
- Pass values through database parameters.
- Avoid constructing SQL by concatenating user input.
- Reject unsupported parameter types.

For PostgreSQL, `format()` supports specialized formatting:

| Format specifier | Purpose |
|---|---|
| `%I` | SQL identifier |
| `%L` | SQL literal |
| `%s` | String substitution |

For identifiers, `%I` is the appropriate formatting mechanism.

For data values, parameter binding through `USING` is generally preferable to literal substitution.

## 3. PostgreSQL EXECUTE

PostgreSQL provides procedural dynamic execution through PL/pgSQL.

The fundamental structure is:

- Construct a SQL statement.
- Execute the statement.
- Supply runtime parameters.
- Capture results where necessary.
- Handle exceptions.

The PostgreSQL implementation uses `EXECUTE` in the dynamic employee search, aggregation, and insertion routines.

### 3.1 EXECUTE with USING

The `USING` clause supplies values separately from the dynamically constructed SQL statement.

For example, the employee search function constructs a query using an authorized table and filter column.

The actual department or employee filter value is supplied separately.

This separation reduces SQL injection risk and improves statement clarity.

### 3.2 EXECUTE with INTO

PL/pgSQL supports capturing the result of a dynamic statement:

- `EXECUTE ... INTO` captures a result.
- `EXECUTE ... USING` supplies parameters.
- `EXECUTE ... INTO ... USING` combines both operations.

The employee insertion procedure uses this approach to capture the generated employee identifier.

### 3.3 RETURN QUERY EXECUTE

A PL/pgSQL set-returning function can return rows produced by a dynamic query.

The employee search and department reporting functions demonstrate this behavior.

This allows reusable reporting logic to return structured database results without requiring callers to know the internal SQL construction.

### 3.4 Dynamic SQL and query planning

Dynamic SQL has performance implications.

PostgreSQL plans an `EXECUTE` statement when it is executed. This differs from the planning behavior of a reusable static statement inside PL/pgSQL.

Dynamic SQL is useful when the query structure genuinely changes. It should not be introduced merely to replace ordinary parameterized SQL.

Excessive dynamic construction can increase planning overhead and make query performance more difficult to analyze.

## 4. Exception Handling

Exception handling defines how a database operation behaves when execution fails.

Typical failure conditions include:

- Duplicate unique values.
- Foreign-key violations.
- Invalid input.
- Unauthorized identifiers.
- Numeric constraint violations.
- Missing records.
- Query execution errors.
- Transaction failures.

### 4.1 PostgreSQL exception handling

PL/pgSQL provides structured exception blocks.

The general structure consists of:

1. Executable statements.
2. An `EXCEPTION` section.
3. One or more matching error conditions.
4. Recovery or propagation logic.

The PostgreSQL implementation handles:

| Condition | PostgreSQL SQLSTATE |
|---|---|
| Unique violation | `23505` |
| Foreign-key violation | `23503` |
| Check violation | `23514` |
| Invalid parameter value | `22023` |
| Insufficient privilege | `42501` |
| Generic database exception | `OTHERS` |

`SQLSTATE` provides a machine-readable error identifier.

`SQLERRM` provides the associated error message.

`GET DIAGNOSTICS` retrieves execution information such as affected row counts.

### 4.2 Exception propagation

An exception handler does not automatically mean that an operation should be considered successful.

There are three important possibilities:

- Recover from a known and acceptable failure.
- Record the failure and re-raise it.
- Roll back the surrounding transaction.

The PostgreSQL functions record execution failures and propagate the original failure to their callers.

A PL/pgSQL block containing an exception handler also introduces a subtransaction boundary. Persistent audit records and transaction rollback therefore require careful consideration.

An audit entry written inside a transaction that is subsequently rolled back will also be rolled back. Durable failure logging may require a separate transaction or an external logging mechanism.

### 4.3 Python exception handling

The Python implementation introduces separate exception classes:

- `SQLValidationError`
- `SQLExecutionError`

This distinguishes invalid requests from failures originating in the database engine.

The database execution component converts SQLite errors into application-level exceptions while preserving the original exception as the cause.

### 4.4 JavaScript and Java exception handling

The JavaScript implementation separates validation, policy, and execution errors.

Asynchronous execution uses promises and `async/await`. Rejected database operations are recorded and propagated to the caller.

The Java implementation uses a custom `SQLException` containing an `ErrorCategory`. This allows enterprise services to distinguish validation, security, execution, transaction, and configuration failures.

### 4.5 C++ exception handling

The C++ implementation defines separate exception types derived from `std::runtime_error`.

This enables callers to distinguish authorization failures from invalid query construction and execution errors.

## 5. Reusable Database Logic

Reusable database logic places frequently required operations into well-defined components.

Instead of repeating SQL construction and execution across multiple application modules, a system can centralize common operations.

### 5.1 Reusable functions

A database function returns a value or a set of rows.

Typical applications include:

- Employee retrieval.
- Salary calculations.
- Department aggregation.
- Query performance reporting.
- Validation results.

The PostgreSQL implementation provides reusable search, aggregation, salary update, and reporting functions.

### 5.2 Stored procedures

A stored procedure encapsulates a database operation that can be invoked through `CALL`.

Procedures are suitable for multi-step database workflows.

The implementation includes:

- Dynamic employee insertion.
- Salary adjustment processing.

Functions and procedures have different execution semantics. PostgreSQL procedures can support transaction control in eligible invocation contexts, while functions execute within the transaction of their caller.

### 5.3 Application-level reusable components

| Language | Reusable component | Responsibility |
|---|---|---|
| Python | `Database` | Connection and SQL execution |
| Python | `EmployeeRepository` | Employee operations |
| Python | `SQLAnalytics` | Aggregation and reporting |
| JavaScript | `QueryBuilder` | Dynamic query construction |
| JavaScript | `QueryExecutor` | Asynchronous execution |
| JavaScript | `ExecutionAudit` | Event-based audit tracking |
| C++17 | `IdentifierRegistry` | Identifier authorization |
| C++17 | `DynamicQueryBuilder` | Query construction |
| C++17 | `GovernanceEngine` | Query-plan validation |
| Java 17 | `QueryCatalog` | Enterprise schema metadata |
| Java 17 | `QueryFactory` | Query construction |
| Java 17 | `ExecutionService` | Execution coordination |
| PostgreSQL | PL/pgSQL functions | Reusable database operations |
| PostgreSQL | Procedures | Business workflow execution |

## 6. SQL Execution Lifecycle

A controlled dynamic SQL operation follows a defined lifecycle.

    Application Request
           |
           v
    Input Validation
           |
           v
    Identifier Authorization
           |
           v
    Query Construction
           |
           v
    Parameter Binding
           |
           v
    Query Plan Validation
           |
           v
    Database Execution
           |
       +---+---+
       |       |
    Success   Failure
       |       |
       v       v
    Results  Exception Handler
       |       |
       v       v
    Audit    Error Audit
       |       |
       +---+---+
           |
           v
       Application

The separation of these stages improves maintainability, testing, and error diagnosis.

A query should not reach the database execution layer until its structural elements and input values have passed the required validation.

## 7. Implementation Comparison

The five implementations provide different engineering perspectives.

| Area | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Query construction | Dynamic builder | Policy-driven builder | Registry-driven builder | Catalog-driven factory | `format()` |
| Parameter binding | SQLite placeholders | PostgreSQL placeholders | PostgreSQL placeholders | PostgreSQL placeholders | `USING` |
| Error management | Custom exceptions | Error hierarchy | Exception classes | Categorized exceptions | `EXCEPTION` |
| Reusable logic | Repository | Query service | Builder and engine | Enterprise services | Functions and procedures |
| Auditing | Database table | Event emitter | Audit collection | Concurrent event queue | Audit table |
| Transactions | Savepoints | Adapter boundary | Transaction manager | Transaction service | SQL transactions |
| Execution | SQLite | Simulated adapter | Query-plan evaluation | Simulated adapter | Actual PostgreSQL |

The Python program performs actual database operations through SQLite.

The JavaScript, C++17, and Java 17 programs implement query construction, policy validation, and execution coordination. Their adapters demonstrate the execution boundary rather than connecting to a real database.

The PostgreSQL script provides the actual database-side implementation.

## 8. Transaction Management

A transaction groups related database operations into one logical unit.

The primary ACID properties are:

- Atomicity: All operations succeed together or are rolled back.
- Consistency: Database constraints remain satisfied.
- Isolation: Concurrent transactions are controlled according to the isolation level.
- Durability: Committed changes persist.

### 8.1 Transaction operations

| Command | Purpose |
|---|---|
| `BEGIN` | Starts a transaction |
| `COMMIT` | Makes changes permanent |
| `ROLLBACK` | Reverses uncommitted changes |
| `SAVEPOINT` | Creates an intermediate recovery point |
| `ROLLBACK TO SAVEPOINT` | Reverts changes after a savepoint |
| `RELEASE SAVEPOINT` | Removes a savepoint |

### 8.2 Nested transactions

PostgreSQL does not provide independently nested transactions in the ordinary sense.

Savepoints provide nested recovery behavior within an existing transaction.

The Python implementation demonstrates this using SQLite savepoints.

The Java and C++ implementations model transaction lifecycle coordination.

### 8.3 Transaction boundaries

An important production decision is identifying which operations belong in one transaction.

For example, employee insertion and a corresponding database-side business record may require atomic processing.

External operations such as email delivery should not be treated as ordinary database statements. They require a separate coordination mechanism.

## 9. Database Constraints and Validation

The PostgreSQL implementation uses declarative constraints to enforce data integrity.

| Constraint | Purpose |
|---|---|
| Primary key | Uniquely identifies a record |
| Foreign key | Enforces referential integrity |
| Unique | Prevents duplicate values |
| Not null | Requires a value |
| Check | Enforces a business condition |

Examples include:

- Salary cannot be negative.
- Employee email addresses must be unique.
- Every employee must reference an existing department.
- Query operations must belong to an approved operation set.

Application validation improves error messages and reduces unnecessary database requests.

Database constraints remain necessary because application-level validation alone cannot guarantee integrity under concurrent access or direct database operations.

## 10. SQL Security

Dynamic SQL introduces security risks when query structure is influenced by external input.

### 10.1 SQL injection

SQL injection occurs when untrusted input changes the intended structure of a SQL statement.

For example, accepting a user-supplied sorting expression without validation can allow unintended SQL syntax to enter the query.

The implementations apply these controls:

- Identifier allowlists.
- Parameter binding.
- Restricted comparison operators.
- Validated ordering rules.
- Restricted update conditions.
- Rejection of unrestricted deletion.
- Controlled database privileges.

### 10.2 Identifier validation is not parameter binding

These mechanisms solve different problems.

| Mechanism | Protects |
|---|---|
| Identifier allowlist | Table and column selection |
| Identifier quoting | SQL identifier syntax |
| Parameter binding | Data values |
| Operator allowlist | Query comparison structure |
| Database privileges | Permitted database actions |
| Constraints | Data integrity |

Quoting an arbitrary identifier does not establish that the caller is authorized to use it.

Likewise, parameter binding cannot generally replace a dynamic table or column identifier.

### 10.3 PostgreSQL security considerations

The PostgreSQL implementation uses `SECURITY INVOKER` for its functions and procedures.

This means database privileges are evaluated using the invoking user's permissions.

The search path is explicitly controlled in important procedural functions to reduce object-resolution risks.

Production deployments should grant only the required schema, table, sequence, and function privileges.

Audit tables should also have restricted write and modification privileges.

## 11. Performance Considerations

Dynamic SQL performance depends on query complexity, execution frequency, indexing, and query-planning overhead.

### 11.1 Index selection

The database implementation defines indexes for:

- Employee department lookups.
- Active employee and salary filtering.
- Recent employee records.
- Execution audit history.

An index should correspond to an actual access pattern.

Creating indexes for every column increases storage requirements and can reduce insert and update performance.

### 11.2 Query planning

PostgreSQL provides `EXPLAIN` and `EXPLAIN ANALYZE`.

`EXPLAIN` displays the planned execution strategy.

`EXPLAIN ANALYZE` executes the statement and reports actual execution information.

`BUFFERS` provides additional information about memory and disk buffer activity.

The SQL script includes an execution-plan inspection query.

### 11.3 Result limits

The query builders restrict result limits.

This prevents an ordinary search request from unintentionally retrieving an excessive number of rows.

For larger datasets, pagination, keyset pagination, selective filtering, and appropriate indexes are important.

### 11.4 Complexity

Let:

- `n` represent the number of registered columns.
- `f` represent the number of query filters.
- `r` represent the number of returned rows.

Typical costs include:

| Operation | Expected complexity |
|---|---|
| Hash-based table lookup | Average O(1) |
| Set-based identifier lookup | O(log n) |
| Query filter construction | O(f) |
| Query parameter collection | O(f) |
| Audit insertion | Database-dependent |
| Indexed equality lookup | Approximately O(log n) |
| Full table scan | O(n) |

Actual query execution complexity depends on the database execution plan and data distribution.

## 12. Edge Cases and Failure Scenarios

The implementations explicitly address several failure conditions.

| Scenario | Expected behavior |
|---|---|
| Unknown table | Reject the query |
| Unauthorized column | Reject the query |
| Malformed identifier | Reject the query |
| Unsupported operator | Reject the query |
| Empty selected columns | Reject the query |
| Invalid result limit | Reject the query |
| NULL filter value | Use appropriate NULL comparison |
| Negative salary | Reject through validation or constraints |
| Duplicate email | Raise a uniqueness error |
| Missing department | Reject through foreign-key enforcement |
| Unrestricted UPDATE | Reject the query |
| Unrestricted DELETE | Reject the query |
| Failed transaction | Roll back according to transaction scope |
| Unsupported parameter type | Reject the input |
| Database execution failure | Record and propagate the error |

## 13. Testing and Debugging

The Python implementation includes executable unit tests covering:

- Dynamic department filtering.
- Parameterized searches.
- Identifier injection attempts.
- Invalid result limits.
- Salary modification.
- Nested transaction rollback.
- Duplicate email handling.

The JavaScript implementation demonstrates asynchronous success and failure handling, query-plan inspection, and event-based auditing.

The C++17 implementation demonstrates policy enforcement, query-plan validation, and transaction lifecycle handling.

The Java 17 implementation demonstrates domain validation, categorized exceptions, reusable services, and enterprise audit events.

The PostgreSQL implementation provides sample records, reusable routines, validation queries, execution reports, and execution-plan inspection.

## 14. PostgreSQL Functions Versus Procedures

PostgreSQL supports both functions and procedures, but they have distinct roles.

| Feature | Function | Procedure |
|---|---|---|
| Invocation | `SELECT` or expression context | `CALL` |
| Return value | Can return scalar or set | Uses output parameters where applicable |
| SQL composition | Can be used in SQL expressions | Called as a standalone command |
| Transaction control | Cannot independently commit or roll back its transaction | Can control transactions in eligible contexts |
| Typical application | Calculation, retrieval, reusable logic | Business workflow and operational processing |

The implementation uses functions for employee retrieval, aggregation, salary updates, and reporting.

It uses procedures for employee insertion and salary-adjustment workflows.

## 15. Important PostgreSQL Diagnostic Mechanisms

| Mechanism | Application |
|---|---|
| `EXECUTE` | Runs dynamically constructed SQL |
| `format()` | Formats SQL statements |
| `%I` | Safely formats identifiers |
| `USING` | Supplies execution parameters |
| `INTO` | Captures query results |
| `RETURN QUERY EXECUTE` | Returns dynamic query results |
| `GET DIAGNOSTICS` | Retrieves execution metadata |
| `SQLSTATE` | Identifies database errors |
| `SQLERRM` | Retrieves error messages |
| `RAISE EXCEPTION` | Raises a database exception |
| `RAISE NOTICE` | Reports informational messages |
| `clock_timestamp()` | Measures elapsed wall-clock time |
| `CURRENT_TIMESTAMP` | Provides the transaction timestamp |

## 16. Implementation Limitations

The implementations deliberately separate query construction from production database connectivity.

- Python uses SQLite to provide executable database behavior without external dependencies. Its SQL syntax and transaction behavior are not identical to PostgreSQL.
- JavaScript uses an asynchronous demonstration adapter. A production deployment requires a PostgreSQL driver and connection management.
- C++17 validates and evaluates query plans but does not establish a real database connection.
- Java 17 implements enterprise query construction and service boundaries but uses a demonstration adapter.
- PostgreSQL contains the actual database functions, procedures, constraints, indexes, and sample execution workflows.

The demonstration adapters do not execute PostgreSQL statements against a live server. Their purpose is to illustrate application-side responsibilities separately from database-side execution.

The SQL audit implementation records failures occurring within its transaction context. An outer transaction rollback can also reverse those audit records.

Production monitoring that must survive transaction rollback requires an independently managed logging mechanism.

## 17. Complete Domain Workflow

The common employee management workflow is:

    Employee Request
          |
          v
    Input Validation
          |
          v
    Query Definition
          |
          v
    Dynamic SQL Construction
          |
          v
    Identifier Authorization
          |
          v
    Parameter Binding
          |
          v
    Database Function / Procedure
          |
          v
    Constraint Enforcement
          |
          v
    Transaction Processing
          |
          v
    Execution Result
          |
          v
    Audit and Reporting

The five source implementations demonstrate how dynamic SQL and reusable database logic can be organized across programming languages and the database layer.

The central engineering distinction is that query structure, parameter values, execution policy, transaction boundaries, and error handling are separate responsibilities. Their explicit separation makes dynamic database operations easier to validate, maintain, test, and secure.
