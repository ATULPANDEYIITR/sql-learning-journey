# Day 118: Advanced Data Engineering SQL

## Learning objective

Build repeatable ETL/ELT operations with staging tables, incremental watermarks, deterministic deduplication, idempotent upserts, data-quality gates, and Slowly Changing Dimensions.

## Concepts covered

1. **Staging and curated target layers**
2. **Incremental extraction and watermarks**
3. **ROW_NUMBER deduplication**
4. **INSERT ON CONFLICT upsert**
5. **Transaction-safe, idempotent batches**
6. **SCD Type 1 and Type 2 history**

## Dataset and metric definitions

The practice database represents a small sales operation. An order row is the grain of the source table. It records a customer, order date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price. Gross profit is quantity multiplied by unit price less unit cost. The source order identifier is the stable business key used by the examples.

## PostgreSQL example

```sql
WITH ranked AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY order_id ORDER BY source_updated_at DESC,ingest_id DESC) AS version_no FROM staging_orders), latest AS (SELECT * FROM ranked WHERE version_no=1) INSERT INTO orders(order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost) SELECT order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost FROM latest ON CONFLICT(order_id) DO UPDATE SET customer_id=EXCLUDED.customer_id,order_date=EXCLUDED.order_date,region=EXCLUDED.region,channel=EXCLUDED.channel,product=EXCLUDED.product,quantity=EXCLUDED.quantity,unit_price=EXCLUDED.unit_price,unit_cost=EXCLUDED.unit_cost;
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

Python: `python day_118_advanced_data_engineering_SQL.py`

JavaScript: `node day_118_advanced_data_engineering_SQL.js`

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_advanced_data_engineering_SQL.cpp -o demo
./demo
```

Java 17:
```bash
javac Day118Demo.java
java Day118Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_118_advanced_data_engineering_SQL.sql
```

## Explanation and design considerations

A timestamp-only watermark can miss late-arriving records. Store the watermark with the batch transaction, keep loads idempotent, define how deletes are captured, and specify which source event wins when duplicate keys arrive. Type 2 dimensions need non-overlapping effective-date ranges.

For data engineering and analytics, correctness depends on the business key, source ordering, transaction boundary, time window, and the grain of each table. For query optimization, verify the plan and data distribution rather than assuming that adding an index always improves performance. For a capstone, a successful execution is only one part of the deliverable: security, recovery and documentation must also be addressed.

## Exercises

1. Load a batch twice without creating duplicate facts, persist a watermark, and implement a customer history table that retains old and new region values with effective dates.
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
