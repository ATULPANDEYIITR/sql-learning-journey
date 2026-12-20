# Day 119: Extreme SQL Mastery

## Learning objective

Combine recursive CTEs, multi-stage transformations, window frames, ranking, running totals, conditional aggregation, and EXPLAIN plan review into a production-style analytical query.

## Concepts covered

1. **Recursive CTEs and termination conditions**
2. **Layered CTE query architecture**
3. **Window functions and explicit frames**
4. **Top-N per group and tie handling**
5. **Running totals and period comparisons**
6. **Execution plans, indexes and statistics**

## Dataset and metric definitions

The practice database represents a small sales operation. An order row is the grain of the source table. It records a customer, order date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price. Gross profit is quantity multiplied by unit price less unit cost. The source order identifier is the stable business key used by the examples.

## PostgreSQL example

```sql
WITH RECURSIVE calendar(day) AS (SELECT MIN(order_date) FROM orders UNION ALL SELECT day+1 FROM calendar WHERE day < (SELECT MAX(order_date) FROM orders)), daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY order_date), filled AS (SELECT c.day,COALESCE(d.revenue,0) AS revenue FROM calendar c LEFT JOIN daily d ON d.order_date=c.day), analytics AS (SELECT day,revenue,AVG(revenue) OVER(ORDER BY day ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_three_days,LAG(revenue) OVER(ORDER BY day) AS previous_day,SUM(revenue) OVER(ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue FROM filled) SELECT day,revenue,ROUND(rolling_three_days,2) AS rolling_three_days,previous_day,ROUND(running_revenue,2) AS running_revenue,ROUND(100.0*(revenue-previous_day)/NULLIF(previous_day,0),2) AS change_pct FROM analytics ORDER BY day;
```

The SQL file creates the core relational tables, uses constraints to reject invalid records, inserts a deterministic dataset without duplicating keys, and demonstrates the daily topic. The later days add staging, execution-plan, or capstone objects.

## File guide

- **Python:** SQLite-based executable practice, with a topic-specific implementation or validation routine.
- **JavaScript:** Node.js example for validation and application-side data processing.
- **C++17:** Standard-library example using explicit records and checked calculations.
- **Java 17:** Record-based implementation using collections and exception handling.
- **PostgreSQL SQL:** Database-native query, schema and operational pattern.
- **README:** Learning notes, execution steps, risks and exercises.

The application-language versions are educational implementations of the same logical workflow. PostgreSQL-specific features such as recursive SQL, conflict handling, database privileges and query plans must be tested in PostgreSQL.

## Run

Python: `python day_119_extreme_SQL_mastery.py`

JavaScript: `node day_119_extreme_SQL_mastery.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_extreme_SQL_mastery.cpp -o demo
./demo
```

Java 17:
```bash
javac Day119Demo.java
java Day119Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_119_extreme_SQL_mastery.sql
```

## Explanation and design considerations

A recursive query needs a clear stop condition. Window ordering must be deterministic when ties matter. EXPLAIN ANALYZE executes the statement, so use it carefully and avoid it for unsafe mutating statements. Optimize only after checking actual row counts and the plan.

For data engineering and analytics, correctness depends on the business key, source ordering, transaction boundary, time window, and the grain of each table. For query optimization, verify the plan and data distribution rather than assuming that adding an index always improves performance. For a capstone, a successful execution is only one part of the deliverable: security, recovery and documentation must also be addressed.

## Exercises

1. Extend the report with top two products per region, a recursive product category hierarchy, and a measured comparison of query plans before and after a suitable index.
2. Test an empty input batch and an input containing a duplicate business key.
3. Add explicit data-quality checks and make the pipeline fail before committing invalid records.
4. Document the operational steps that would be needed to run this technique safely in production.

## Validation checklist

- [ ] Primary and foreign keys preserve the intended relationships.
- [ ] Financial values and quantities satisfy constraints.
- [ ] Repeated processing does not create unintended duplicates.
- [ ] Date and numeric fields use consistent types.
- [ ] Query output matches its declared row grain.
- [ ] Errors are handled without leaking connection credentials.
- [ ] Query-plan and recovery claims are supported by tests.

## Production readiness

Keep database credentials in a secret manager or environment variables. Use transactions for multi-step loads, bounded queries for services, connection pooling for concurrent applications, structured logging, ownership for database objects, least-privilege roles and scheduled restore tests. Keep real customer data out of the repository.

## Expected learning outcome

You should be able to explain the topic, run the database example, follow the corresponding language implementations, identify correctness and operational risks, and extend the sample into a larger SQL system.
