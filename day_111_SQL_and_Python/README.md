# Day 111: SQL + Python

## Learning objective

Connect Python to relational databases, execute parameterized SQL, manage transaction boundaries, retrieve typed rows, and handle database errors without leaking credentials.

## Concepts covered

1. **DB-API and psycopg 3**
2. **Connection and cursor lifecycle**
3. **Bound parameters and SQL injection prevention**
4. **Transactions and context managers**
5. **Fetch methods and row conversion**
6. **Environment-based credentials**

## Sample database

The lab models customers and sales orders. Each order has a customer, date, region, channel, product, quantity, selling price and unit cost. Revenue equals quantity multiplied by selling price. Gross profit equals quantity multiplied by selling price less unit cost. The stable order identifier is the deduplication key. The data is synthetic and is intended for learning, not business reporting.

## PostgreSQL example

```sql
SELECT order_id, customer_id, order_date, product, quantity, quantity * unit_price AS revenue FROM orders WHERE region = $1 ORDER BY order_date, order_id;
```

The SQL file creates constrained tables, loads deterministic records with conflict-safe inserts, creates indexes for common filters, performs basic quality checks, and runs the selected query.

## File guide

- **Python:** Uses sqlite3 for a self-contained SQL lab. The optional extension for this day demonstrates the relevant Python integration when an additional package is installed.
- **JavaScript:** Uses Node.js built-in features to validate records and demonstrate the same report or application pattern.
- **C++17:** Uses standard containers, checked inputs and explicit errors. A live PostgreSQL service can be accessed through libpq or a maintained wrapper.
- **Java 17:** Uses records, collections and input validation. JDBC PreparedStatement is the standard route for live database access.
- **SQL:** Runs the database-native PostgreSQL example and is the authoritative reference for PostgreSQL syntax.

## Run the examples

Python: `python day_111_SQL_and_Python.py`

JavaScript: `node day_111_SQL_and_Python.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_SQL_and_Python.cpp -o demo
./demo
```

Java 17:
```bash
javac Day111Demo.java
java Day111Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_111_SQL_and_Python.sql
```

The database named learning_db must already exist. Run the SQL in a learning environment using a role with the required table privileges.

## Explanation and implementation notes

Do not interpolate input into SQL. Driver placeholder syntax differs. Store DATABASE_URL outside source control, use context managers, define transaction boundaries, and avoid creating a new network connection for every row.

For real workloads, prefer database-side filtering and aggregation when this reduces network traffic and allows PostgreSQL to use indexes and its cost-based optimizer. Keep user input separate from SQL syntax. Validate input at the application boundary and enforce data integrity again in the database through constraints and foreign keys.

The language demonstrations focus on application-side concepts. Their output is not a substitute for executing the PostgreSQL query when database-specific semantics, concurrency, indexing, or query plans are being studied.

## Exercises

1. Write a Python function that accepts a region and date range, executes a bound query through psycopg, and returns dictionaries after validating the input.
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
