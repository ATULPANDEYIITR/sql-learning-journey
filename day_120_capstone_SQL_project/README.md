# Day 120: Capstone SQL Project

## Learning objective

Integrate relational schema design, constraints, business analytics, data quality, query optimization, least-privilege access, data warehousing concepts, and operational documentation into a compact sales intelligence system.

## Concepts covered

1. **Relational schema and referential integrity**
2. **Reusable views and KPI definitions**
3. **Customer, product, regional and time-series reports**
4. **Data-quality and financial reconciliation controls**
5. **Indexes and EXPLAIN plan review**
6. **Access control, backup and recovery runbook**

## Dataset and metric definitions

The practice database represents a small sales operation. An order row is the grain of the source table. It records a customer, order date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price. Gross profit is quantity multiplied by unit price less unit cost. The source order identifier is the stable business key used by the examples.

## PostgreSQL example

```sql
WITH daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY order_date), customer AS (SELECT customer_id,COUNT(*) AS order_count,SUM(quantity*unit_price) AS lifetime_revenue FROM orders GROUP BY customer_id), region AS (SELECT region,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY region), product AS (SELECT product,SUM(quantity) AS units_sold,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY product) SELECT 'daily' AS report_type,order_date::TEXT AS dimension,ROUND(revenue,2) AS metric_one,ROUND(gross_profit,2) AS metric_two FROM daily UNION ALL SELECT 'customer',customer_id::TEXT,order_count,ROUND(lifetime_revenue,2) FROM customer UNION ALL SELECT 'region',region,ROUND(revenue,2),ROUND(gross_profit,2) FROM region UNION ALL SELECT 'product',product,units_sold,ROUND(revenue,2) FROM product ORDER BY report_type,dimension;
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

Python: `python day_120_capstone_SQL_project.py`

JavaScript: `node day_120_capstone_SQL_project.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_capstone_SQL_project.cpp -o demo
./demo
```

Java 17:
```bash
javac Day120Demo.java
java Day120Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_120_capstone_SQL_project.sql
```

## Explanation and design considerations

A capstone is not production-ready until KPI definitions, ownership, data lineage, privilege boundaries, restore tests and query-performance evidence are documented. Keep operational transactions separate from broad analytical scans and reconcile totals against a trusted source.

For data engineering and analytics, correctness depends on the business key, source ordering, transaction boundary, time window, and the grain of each table. For query optimization, verify the plan and data distribution rather than assuming that adding an index always improves performance. For a capstone, a successful execution is only one part of the deliverable: security, recovery and documentation must also be addressed.

## Exercises

1. Add monthly targets and variance, a read-only reporting role, incremental order ingestion, a customer Type 2 history, automated data-quality checks and a tested backup/restore runbook.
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
