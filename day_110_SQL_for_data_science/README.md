# Day 110: SQL for Data Science

## Learning objective

Construct a leakage-aware, analysis-ready feature table in SQL. Calculate customer frequency, monetary value, recency, average order value, profit and categorical indicators at a clearly defined customer grain.

## Concepts covered

1. **Feature engineering with GROUP BY and CASE**
2. **Recency, frequency and monetary features**
3. **NULL handling and type consistency**
4. **Feature grain and stable entity keys**
5. **Avoiding target leakage with observation cutoffs**
6. **SQL-side preprocessing before model training**

## Sample database

The lab models customers and sales orders. Each order has a customer, date, region, channel, product, quantity, selling price and unit cost. Revenue equals quantity multiplied by selling price. Gross profit equals quantity multiplied by selling price less unit cost. The stable order identifier is the deduplication key. The data is synthetic and is intended for learning, not business reporting.

## PostgreSQL example

```sql
WITH features AS (SELECT customer_id, COUNT(*) AS frequency, SUM(quantity * unit_price) AS monetary_value, AVG(quantity * unit_price) AS average_order_value, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, frequency, ROUND(monetary_value,2) AS monetary_value, ROUND(average_order_value,2) AS average_order_value, ROUND(gross_profit,2) AS gross_profit, recency_days, CASE WHEN frequency >= 3 THEN 1 ELSE 0 END AS frequent_customer FROM features ORDER BY customer_id;
```

The SQL file creates constrained tables, loads deterministic records with conflict-safe inserts, creates indexes for common filters, performs basic quality checks, and runs the selected query.

## File guide

- **Python:** Uses sqlite3 for a self-contained SQL lab. The optional extension for this day demonstrates the relevant Python integration when an additional package is installed.
- **JavaScript:** Uses Node.js built-in features to validate records and demonstrate the same report or application pattern.
- **C++17:** Uses standard containers, checked inputs and explicit errors. A live PostgreSQL service can be accessed through libpq or a maintained wrapper.
- **Java 17:** Uses records, collections and input validation. JDBC PreparedStatement is the standard route for live database access.
- **SQL:** Runs the database-native PostgreSQL example and is the authoritative reference for PostgreSQL syntax.

## Run the examples

Python: `python day_110_SQL_for_data_science.py`

JavaScript: `node day_110_SQL_for_data_science.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_SQL_for_data_science.cpp -o demo
./demo
```

Java 17:
```bash
javac Day110Demo.java
java Day110Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_110_SQL_for_data_science.sql
```

The database named learning_db must already exist. Run the SQL in a learning environment using a role with the required table privileges.

## Explanation and implementation notes

Only use records available at the prediction timestamp. A feature calculated with future orders leaks the answer into the model. Keep one row per customer, document the observation cutoff, and decide how NULLs and outliers are treated.

For real workloads, prefer database-side filtering and aggregation when this reduces network traffic and allows PostgreSQL to use indexes and its cost-based optimizer. Keep user input separate from SQL syntax. Validate input at the application boundary and enforce data integrity again in the database through constraints and foreign keys.

The language demonstrations focus on application-side concepts. Their output is not a substitute for executing the PostgreSQL query when database-specific semantics, concurrency, indexing, or query plans are being studied.

## Exercises

1. Add customer tenure and product-diversity features, then explain why a train/test split must be made by time for a future-purchase prediction.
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
