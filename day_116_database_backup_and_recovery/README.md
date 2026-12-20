# Day 116: Database Backup and Recovery

## Learning objective

Plan, create and validate PostgreSQL logical backups, restore them into an isolated target, compare control totals, and document recovery point and recovery time objectives.

## Topics covered

1. **Logical versus physical backups**
2. **pg_dump formats and options**
3. **pg_restore inspection and restoration**
4. **Restore into a clean target database**
5. **Checksums and control-total validation**
6. **RPO, RTO and periodic recovery drills**

## Learning dataset

The examples use a synthetic sales database with customers and order lines. The order identifier is the primary key. Each order references a customer and contains a date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price; gross profit is quantity multiplied by unit price less unit cost.

## Core PostgreSQL example

```sql
SELECT COUNT(*) AS order_count, COUNT(DISTINCT customer_id) AS customer_count, MIN(order_date) AS first_order_date, MAX(order_date) AS last_order_date, ROUND(SUM(quantity * unit_price),2) AS revenue_control_total FROM orders;
```

The SQL file creates constrained tables, inserts deterministic data without duplicating keys, adds supporting indexes and executes the main topic example. Day 116 also includes a focused PostgreSQL-specific practice block where required.

## What each file demonstrates

- **Python:** A repeatable SQLite lab, data checks and the selected topic-specific code pattern.
- **JavaScript:** Node.js validation and a compact application-side demonstration.
- **C++17:** Explicit record validation and a standard-library implementation of the selected idea.
- **Java 17:** A record-based implementation with collections and controlled errors.
- **SQL:** PostgreSQL-native schema, data, query and database operations.
- **README:** Concept explanations, run commands, risks and exercises.

The non-SQL language examples are small teaching implementations. PostgreSQL remains the authoritative source for database permissions, prepared-statement behavior, backup tools and dimensional-table constraints.

## Execution

Python:
```bash
python day_116_database_backup_and_recovery.py
```

JavaScript:
```bash
node day_116_database_backup_and_recovery.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_database_backup_and_recovery.cpp -o demo
./demo
```

Java 17:
```bash
javac Day116Demo.java
java Day116Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_116_database_backup_and_recovery.sql
```

## Explanation and practical risks

A successful dump command does not prove recoverability. Protect backup files and encryption keys, verify checksums, test restoration regularly, and record the source version and target environment.

Do not assume that a successful query is automatically a correct business result. Confirm its row grain, population, time boundary, NULL policy and join cardinality. For database security and recovery operations, execute scripts in a controlled learning environment with an appropriately privileged account.

## Exercises

1. Create a custom-format backup, inspect its table of contents, restore it to a new database, and compare row counts and revenue control totals.
2. Test an empty result set and a deliberately invalid input.
3. Add a supporting index where appropriate and compare the query plan.
4. Write down the operational assumptions needed before using the technique in a production system.

## Validation checklist

- [ ] Primary keys and foreign keys enforce the expected relationships.
- [ ] Quantities and financial amounts satisfy their constraints.
- [ ] Application inputs are validated and values are parameterized.
- [ ] The result has the intended grouping grain and data types.
- [ ] Error handling avoids exposing credentials or internal database details.
- [ ] The examples run with the documented language versions.
- [ ] Database-specific operations have been reviewed before execution.

## Production notes

Use environment variables or a secret manager for credentials. Prefer role separation, bounded result sets, connection pooling, transactions for multi-step writes, structured logs and tested recovery procedures. Keep real customer data and secrets out of source control.

## Expected outcome

You should be able to explain the concept, execute and modify the PostgreSQL example, follow the corresponding application code, identify key failure modes, and describe how the technique fits a larger database system.
