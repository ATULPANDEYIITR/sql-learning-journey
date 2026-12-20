# Day 112: SQL + Pandas

## Learning objective

Combine SQL and Pandas by filtering and aggregating close to the database, loading a bounded result set, validating DataFrame dtypes, transforming it with vectorized operations, and writing results safely.

## Concepts covered

1. **pandas.read_sql_query**
2. **SQLAlchemy connection engines**
3. **Database-side filtering and aggregation**
4. **DataFrame dtype and NULL control**
5. **GroupBy, transform and vectorization**
6. **Controlled writes with to_sql**

## Sample database

The lab models customers and sales orders. Each order has a customer, date, region, channel, product, quantity, selling price and unit cost. Revenue equals quantity multiplied by selling price. Gross profit equals quantity multiplied by selling price less unit cost. The stable order identifier is the deduplication key. The data is synthetic and is intended for learning, not business reporting.

## PostgreSQL example

```sql
SELECT region, product, COUNT(*) AS order_count, SUM(quantity) AS units_sold, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit FROM orders GROUP BY region, product ORDER BY revenue DESC;
```

The SQL file creates constrained tables, loads deterministic records with conflict-safe inserts, creates indexes for common filters, performs basic quality checks, and runs the selected query.

## File guide

- **Python:** Uses sqlite3 for a self-contained SQL lab. The optional extension for this day demonstrates the relevant Python integration when an additional package is installed.
- **JavaScript:** Uses Node.js built-in features to validate records and demonstrate the same report or application pattern.
- **C++17:** Uses standard containers, checked inputs and explicit errors. A live PostgreSQL service can be accessed through libpq or a maintained wrapper.
- **Java 17:** Uses records, collections and input validation. JDBC PreparedStatement is the standard route for live database access.
- **SQL:** Runs the database-native PostgreSQL example and is the authoritative reference for PostgreSQL syntax.

## Run the examples

Python: `python day_112_SQL_and_Pandas.py`

JavaScript: `node day_112_SQL_and_Pandas.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_SQL_and_Pandas.cpp -o demo
./demo
```

Java 17:
```bash
javac Day112Demo.java
java Day112Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_112_SQL_and_Pandas.sql
```

The database named learning_db must already exist. Run the SQL in a learning environment using a role with the required table privileges.

## Explanation and implementation notes

Do not load an entire fact table when SQL can filter or aggregate it first. Explicitly inspect date and numeric dtypes. Avoid to_sql(if_exists='replace') on production tables because it can drop constraints and indexes.

For real workloads, prefer database-side filtering and aggregation when this reduces network traffic and allows PostgreSQL to use indexes and its cost-based optimizer. Keep user input separate from SQL syntax. Validate input at the application boundary and enforce data integrity again in the database through constraints and foreign keys.

The language demonstrations focus on application-side concepts. Their output is not a substitute for executing the PostgreSQL query when database-specific semantics, concurrency, indexing, or query plans are being studied.

## Exercises

1. Calculate each product's share of regional revenue in Pandas and write the output to a separate reporting table using a transaction-aware connection.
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
