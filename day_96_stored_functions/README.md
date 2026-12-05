# Stored Functions in PostgreSQL

## 1. Introduction

A stored function is a named, reusable database routine that accepts parameters, executes database operations or calculations, and returns a defined result.

Stored functions centralize business logic within a database. They can perform calculations, validate input, retrieve records, transform data, execute multiple SQL statements, and combine the results of other functions.

In PostgreSQL, functions are created using `CREATE FUNCTION`.

The general structure is:

`CREATE FUNCTION function_name(parameters) RETURNS return_type LANGUAGE language_name AS ...`

A function definition establishes four essential elements:

| Element | Purpose |
|---|---|
| Function name | Identifies the routine |
| Parameters | Supply input or output values |
| Return type | Defines the result structure |
| Function body | Contains executable logic |

## 2. Function Parameters

Parameters allow functions to receive information from calling SQL statements.

PostgreSQL supports three principal parameter modes.

| Parameter mode | Meaning |
|---|---|
| IN | Receives a value from the caller |
| OUT | Returns a value to the caller |
| INOUT | Receives a value and returns its modified value |

`IN` is the default parameter mode.

A function can accept multiple parameters of different data types.

For example, an order calculation function can receive a unit price and quantity. It multiplies these values and returns the order total.

Parameter validation is important because incorrect input can produce invalid calculations or unexpected database behavior.

The implementations enforce constraints such as nonnegative monetary amounts, valid percentage ranges, positive identifiers, and bounded quantities.

## 3. Return Types

A return type defines the structure and data type of a function result.

PostgreSQL supports scalar values, records, collections of records, and other database types.

| Return type | Application |
|---|---|
| INTEGER | Counts and identifiers |
| NUMERIC | Financial calculations |
| TEXT | Messages and classifications |
| BOOLEAN | Conditions and validation results |
| JSONB | Structured application data |
| TABLE | Multiple named columns |
| SETOF | Multiple returned values or records |

### Scalar functions

A scalar function returns one value.

Examples include:

- `calculate_total`
- `calculate_discount`
- `calculate_tax`
- `classify_transaction`

A scalar function can be executed directly through a SQL `SELECT` statement.

### Table-returning functions

A table-returning function produces a result containing multiple columns and potentially multiple rows.

The PostgreSQL implementation uses `RETURNS TABLE` to retrieve transaction records and account summaries.

These functions can participate in ordinary SQL queries.

For example, the account summary function can be filtered and sorted by its returned balance.

### Set-returning functions

A set-returning function returns multiple values or records.

PostgreSQL supports `RETURNS SETOF` and `RETURNS TABLE` for these requirements.

These mechanisms are useful when a database operation produces a collection rather than a single scalar result.

## 4. Function Languages

PostgreSQL supports multiple function implementation languages.

The two principal languages demonstrated here are SQL and PL/pgSQL.

### SQL-language functions

SQL functions contain SQL statements.

They are suitable for straightforward calculations, data transformations, and database queries.

The `calculate_total` function uses SQL to multiply price by quantity.

Advantages include:

- Compact implementation.
- Direct integration with SQL queries.
- Potential query optimization and function inlining.
- Appropriate execution characteristics for simple operations.

### PL/pgSQL functions

PL/pgSQL is PostgreSQL's procedural language.

It supports:

- Variables.
- Conditional statements.
- Loops.
- Exception handling.
- Database queries.
- Multiple statements.
- Procedural calculations.

The `calculate_discount` function validates its arguments before calculating the discount.

The `transfer_funds` function demonstrates multiple database updates, row locking, and exception handling within one database operation.

SQL and PL/pgSQL serve different implementation requirements. A simple calculation does not necessarily need procedural logic.

## 5. Function Execution

Functions are normally executed through `SELECT`.

Examples of execution include:

- Calculating an order total.
- Applying a discount.
- Calculating tax.
- Retrieving an account balance.
- Returning account transaction records.
- Generating an account summary.

Functions can also be composed.

Function composition occurs when one function executes another function and uses its result.

The invoice calculation demonstrates this relationship:

`calculate_invoice()` calls `calculate_tax()` and adds the returned tax to the original amount.

This separates tax calculation from invoice calculation and reduces duplicated logic.

## 6. Function Overloading

PostgreSQL supports function overloading.

Function overloading means that multiple functions can share the same name when their parameter signatures differ.

The SQL implementation defines two `describe_value` functions:

| Function signature | Behavior |
|---|---|
| `describe_value(INTEGER)` | Describes an integer |
| `describe_value(TEXT)` | Describes a text value |

PostgreSQL determines which implementation to execute using the supplied argument types and function resolution rules.

Overloading improves the organization of related operations, although ambiguous function signatures should be avoided.

## 7. Output Parameters

An `OUT` parameter allows a function to return multiple named output values.

For example, an invoice calculation can return:

- Tax amount.
- Final invoice amount.

The PostgreSQL implementation uses `demonstrate_output_parameters()` for this purpose.

An `INOUT` parameter accepts an input value and returns its modified value.

The `calculate_with_tax()` function receives an amount and tax rate, then returns the amount including tax.

These parameter modes provide an alternative to returning a composite record or table.

## 8. Stored Functions and Stored Procedures

PostgreSQL supports both functions and procedures, but they have different execution semantics.

| Feature | Function | Procedure |
|---|---|---|
| Definition | `CREATE FUNCTION` | `CREATE PROCEDURE` |
| Invocation | `SELECT` or another SQL expression | `CALL` |
| Return value | Has a declared return type | No function-style `RETURNS` clause |
| SQL expression use | Supported | Not supported |
| Transaction control | Cannot independently commit or roll back | Supported in appropriate execution contexts |
| Typical purpose | Calculations, queries, reusable operations | Operational workflows and transaction management |

The SQL implementation includes `record_account_transfer()` as a procedure.

It delegates the actual transfer operation to the `transfer_funds()` function.

This distinction is important because a function executes within the transaction established by its caller. A function cannot independently commit or roll back that transaction.

## 9. Database Transactions and Function Execution

Database functions can perform multiple database operations.

These operations must preserve database consistency.

The account transfer implementation performs the following operations:

1. Validates source and destination identifiers.
2. Checks that the transfer amount is valid.
3. Locks the affected account rows.
4. Checks the source account balance.
5. Reduces the source balance.
6. Increases the destination balance.
7. Records the debit transaction.
8. Records the credit transaction.

All changes occur within the caller's transaction.

If an error occurs, the transaction must not leave a partially completed transfer.

The implementation uses row-level locking to prevent concurrent transfers from incorrectly spending the same available balance.

Locking accounts in a consistent order reduces the possibility of deadlocks when multiple transfers execute concurrently.

## 10. Function Volatility

PostgreSQL classifies functions according to their relationship with database state and their results.

| Classification | Meaning |
|---|---|
| IMMUTABLE | Same arguments always produce the same result |
| STABLE | Result remains consistent within one SQL statement |
| VOLATILE | Result can change between calls |

Examples:

- A mathematical discount calculation can be `IMMUTABLE`.
- A database lookup can be `STABLE`.
- An account transfer must be `VOLATILE`.

These classifications influence query planning and optimization.

Incorrect volatility declarations can cause incorrect query behavior.

For example, a function that modifies database records must not be declared `IMMUTABLE`.

## 11. Exception Handling and Validation

Functions should reject invalid inputs explicitly.

Important validation scenarios include:

- NULL arguments.
- Negative financial amounts.
- Invalid percentages.
- Missing database records.
- Duplicate identifiers.
- Incorrect parameter types.
- Insufficient account balances.
- Invalid transaction amounts.

PL/pgSQL provides `RAISE EXCEPTION` for reporting errors.

Exception blocks can intercept errors using `EXCEPTION WHEN`.

The Python, JavaScript, C++17, and Java 17 implementations use language-specific exceptions to demonstrate equivalent validation principles.

The PostgreSQL implementation also uses table constraints to protect data independently of function validation.

This separation is important: application-level validation does not replace database integrity constraints.

## 12. Function Security

Database functions can execute with the caller's privileges or the function owner's privileges.

The default behavior is `SECURITY INVOKER`.

`SECURITY DEFINER` executes with the privileges of the function owner.

Security-definer functions require careful design because they can expose privileges that the caller does not normally possess.

Important controls include:

- Restricting `EXECUTE` permissions.
- Using dedicated database roles.
- Validating all inputs.
- Avoiding unsafe dynamic SQL.
- Securing the function's `search_path`.
- Restricting access to sensitive tables.
- Avoiding unnecessary privilege elevation.

The PostgreSQL implementation demonstrates revoking public execution permissions from selected functions.

Production deployments should grant execution privileges only to authorized application roles.

## 13. Function Metadata

PostgreSQL stores function definitions and metadata in its system catalogs.

The principal catalog used for function metadata is `pg_proc`.

Related catalogs include:

- `pg_namespace`, which identifies schemas.
- `pg_language`, which identifies implementation languages.

Useful metadata includes:

| Metadata | Description |
|---|---|
| `proname` | Function name |
| `proargtypes` | Input argument types |
| `prorettype` | Return type identifier |
| `provolatile` | Volatility classification |
| `prosecdef` | Security-definer setting |
| `pg_get_function_arguments()` | Human-readable argument definition |
| `pg_get_function_result()` | Human-readable return definition |

The PostgreSQL implementation queries these catalogs to inspect registered functions.

Function metadata is useful for database administration, documentation, deployment validation, and debugging.

## 14. Function Auditing

Database auditing records important execution events.

The SQL implementation creates a `function_audit` table containing:

- Audit identifier.
- Function name.
- Execution status.
- JSONB execution details.
- Execution timestamp.

An account-update trigger records changes to account balances.

This demonstrates the distinction between function execution and trigger execution.

A function must be invoked explicitly or through another database mechanism.

A trigger function is invoked automatically when its associated trigger event occurs.

The audit table provides a foundation for monitoring database operations.

A production auditing system should also consider execution identity, retention policies, access controls, and protection against unauthorized modification.

## 15. Performance Considerations

Stored functions can improve code organization, but their use does not automatically guarantee faster queries.

Performance depends on the function implementation, execution frequency, query plan, indexes, and database workload.

Important considerations include:

- Use SQL functions for straightforward SQL operations.
- Avoid unnecessary procedural loops over large datasets.
- Prefer set-based SQL operations when appropriate.
- Use suitable indexes for frequent lookup conditions.
- Avoid repeated expensive function calls.
- Examine execution plans.
- Consider function volatility when designing reusable routines.
- Measure performance with realistic workloads.

The SQL implementation creates indexes on transaction account identifiers, transaction timestamps, and transaction types.

It also includes `EXPLAIN` queries to inspect query plans.

## 16. Python Implementation

The Python implementation models a stored-function execution environment.

It uses:

| Feature | Purpose |
|---|---|
| Dataclasses | Function and parameter metadata |
| Enums | Parameter modes |
| Dictionaries | Function registry |
| Type hints | Interface clarity |
| Exceptions | Validation and execution failures |
| Decimal | Accurate financial calculations |
| SQLite | Local relational workflow simulation |
| Assertions | Automated testing |
| JSON | Function metadata inspection |

The `FunctionRegistry` registers function definitions and checks argument counts and return types.

The `StoredFunctionDatabase` demonstrates a database-backed transfer workflow with transactional updates.

SQLite is used for portability. It does not implement PostgreSQL's stored-function system, so the PostgreSQL SQL file provides the actual PostgreSQL implementation.

## 17. JavaScript Implementation

The JavaScript implementation focuses on event-driven function execution.

Its main components are:

- `FunctionCatalog`
- `FunctionEngine`
- Function definitions
- Execution events
- Audit records
- Parameter validation
- Asynchronous function execution

The catalog uses a `Map` to store function definitions.

The execution engine extends Node.js `EventEmitter` and publishes execution-started, execution-completed, and execution-failed events.

Promises allow functions to execute asynchronously.

The engine also demonstrates function composition, named arguments, structured execution records, and execution timeouts.

The implementation uses Node.js built-in modules and requires no third-party packages.

## 18. C++17 Implementation

The C++17 implementation provides a type-safe function execution engine.

Its principal design elements are:

| Component | Responsibility |
|---|---|
| `DataType` | Defines supported data types |
| `Parameter` | Describes function arguments |
| `FunctionMetadata` | Stores function signatures |
| `StoredFunction` | Validates and executes functions |
| `FunctionCatalog` | Registers and retrieves functions |
| `Value` | Represents supported return and argument types |

The implementation uses `std::variant` for type-safe value storage.

`std::function` represents executable function implementations.

`std::map` provides function registration and lookup.

The engine validates argument counts, parameter types, and returned values before accepting execution results.

This approach demonstrates how a database-style function catalog can be implemented using compile-time and runtime type checks.

## 19. Java 17 Implementation

The Java implementation focuses on enterprise function management.

Its domain model includes:

- Function definitions.
- Parameter metadata.
- Parameter modes.
- Data types.
- Execution records.
- Execution statuses.
- Function registry.
- Function service.

Java records represent immutable metadata and execution records.

The registry validates function arguments, dispatches implementations, and records execution outcomes.

`BigDecimal` provides decimal arithmetic for financial calculations.

The service layer separates business operations from function registration and execution.

The audit records support execution reporting and operational monitoring.

The implementation demonstrates the use of Java 17 records, collections, interfaces, streams, and custom exceptions.

## 20. Execution Workflow Across the Five Implementations

The implementations use different mechanisms, but their function-execution workflows share a common structure.

Plain-text representation:

Function Definition
       |
       v
Parameter Declaration
       |
       v
Argument Validation
       |
       v
Function Lookup
       |
       v
Function Execution
       |
       v
Return-Type Validation
       |
       v
Result Delivery
       |
       v
Execution Audit

The PostgreSQL implementation performs actual database operations.

The Python implementation simulates function registration and database-backed execution.

The JavaScript implementation demonstrates asynchronous execution and event monitoring.

The C++17 implementation demonstrates a type-safe execution catalog.

The Java implementation demonstrates enterprise-oriented function registration, execution, and auditing.

## 21. Edge Cases and Limitations

The following cases require explicit consideration:

| Edge case | Required handling |
|---|---|
| Missing parameter | Reject execution |
| Incorrect argument type | Reject execution |
| NULL input | Apply the function's defined NULL behavior |
| Negative amount | Reject invalid financial values |
| Invalid tax percentage | Enforce the permitted range |
| Unknown function | Report a function lookup error |
| Invalid return value | Reject the result |
| Insufficient balance | Abort the transfer |
| Concurrent transfers | Use appropriate transaction isolation and locking |
| Function execution failure | Propagate or handle the exception |
| Unauthorized execution | Enforce database permissions |
| Expensive function | Measure execution plans and workload impact |

The cross-language implementations are educational execution models rather than PostgreSQL-compatible database engines.

The PostgreSQL implementation is the authoritative database-specific deliverable for function definitions, parameter modes, return types, SQL execution, PL/pgSQL logic, and database transactions.

## 22. Practical Applications

Stored functions are useful in several database-oriented environments.

| Application | Example |
|---|---|
| Banking | Calculate account balances and transaction values |
| Financial systems | Calculate interest, discounts, and taxes |
| Inventory | Calculate stock availability |
| Enterprise applications | Centralize business rules |
| Reporting | Return aggregated records |
| Data validation | Verify database input |
| Transaction processing | Execute related database updates |
| Administration | Inspect database function metadata |
| Auditing | Record database operations |

The implementations use financial calculations and account transfers as a consistent domain scenario.

They demonstrate how reusable database operations can be defined, executed, validated, composed, monitored, and protected through database-level controls.
