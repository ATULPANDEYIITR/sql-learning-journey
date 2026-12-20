# Day 113: SQL APIs

## Learning objective

Expose a database-backed report through an API with validated inputs, bound SQL parameters, capped pagination, dependency-managed connections, typed responses, and controlled error handling.

## Concepts covered

1. **FastAPI routes and Pydantic validation**
2. **Database connection dependencies**
3. **Parameterized filters and pagination**
4. **Response schemas and status codes**
5. **Connection pooling and query timeouts**
6. **Safe error handling and observability**

## Sample database

The lab models customers and sales orders. Each order has a customer, date, region, channel, product, quantity, selling price and unit cost. Revenue equals quantity multiplied by selling price. Gross profit equals quantity multiplied by selling price less unit cost. The stable order identifier is the deduplication key. The data is synthetic and is intended for learning, not business reporting.

## PostgreSQL example

```sql
SELECT order_id, order_date, customer_id, region, product, quantity, quantity * unit_price AS revenue FROM orders WHERE region = $1 ORDER BY order_date DESC, order_id DESC LIMIT $2 OFFSET $3;
```

The SQL file creates constrained tables, loads deterministic records with conflict-safe inserts, creates indexes for common filters, performs basic quality checks, and runs the selected query.

## File guide

- **Python:** Uses sqlite3 for a self-contained SQL lab. The optional extension for this day demonstrates the relevant Python integration when an additional package is installed.
- **JavaScript:** Uses Node.js built-in features to validate records and demonstrate the same report or application pattern.
- **C++17:** Uses standard containers, checked inputs and explicit errors. A live PostgreSQL service can be accessed through libpq or a maintained wrapper.
- **Java 17:** Uses records, collections and input validation. JDBC PreparedStatement is the standard route for live database access.
- **SQL:** Runs the database-native PostgreSQL example and is the authoritative reference for PostgreSQL syntax.

## Run the examples

Python: `python day_113_SQL_APIs.py`

JavaScript: `node day_113_SQL_APIs.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_SQL_APIs.cpp -o demo
./demo
```

Java 17:
```bash
javac Day113Demo.java
java Day113Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_113_SQL_APIs.sql
```

The database named learning_db must already exist. Run the SQL in a learning environment using a role with the required table privileges.

## Explanation and implementation notes

Validate page size and offset, cap the maximum result size, parameterize values, and never return raw database exceptions. Identifiers and sort directions need allow-lists because ordinary value placeholders cannot bind SQL identifiers.

For real workloads, prefer database-side filtering and aggregation when this reduces network traffic and allows PostgreSQL to use indexes and its cost-based optimizer. Keep user input separate from SQL syntax. Validate input at the application boundary and enforce data integrity again in the database through constraints and foreign keys.

The language demonstrations focus on application-side concepts. Their output is not a substitute for executing the PostgreSQL query when database-specific semantics, concurrency, indexing, or query plans are being studied.

## Exercises

1. Implement a /sales endpoint with region, date range, limit and offset parameters, a response model, and a test for invalid pagination.
2. Test empty input, duplicate identifiers, NULL values and a zero denominator.
3. Add a suitable index and compare the plan before and after the change.
4. Document the exact row grain, time boundary and assumptions used by the report.

## Validation checklist

- [ ] Primary keys are unique and referential integrity is enforced.
- [ ] Quantities and financial values satisfy the declared constraints.
- [ ] Query parameters are bound instead of interpolated.
- [ ] Result columns and grouping grain match the problem definition.
- [ ] Missing values and date boundaries are handled explicitly.
- [ ] Errors are reported without exposing credentials or database internals.
- [ ] The code runs using the documented compiler/runtime version.

## Production considerations

Keep credentials in environment variables or a secret manager. Use connection pooling for concurrent applications, bounded result sets for APIs, transactions for multi-step updates, structured logs for failures, and automated tests for important business rules. Never commit personal, confidential or production customer data.

## Expected learning outcome

You should be able to explain the database concept, run the PostgreSQL query, follow its application-language counterpart, identify correctness and security risks, and adapt the pattern to a larger dataset.
