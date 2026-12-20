# Day 117: Data Warehousing

## Learning objective

Separate transactional OLTP workloads from analytical OLAP workloads, define fact-table grain, design dimensions, and query sales through a star schema.

## Topics covered

1. **OLTP versus OLAP**
2. **Fact table grain and measures**
3. **Dimension tables and surrogate keys**
4. **Star schema and snowflake schema**
5. **Date dimensions and calendar attributes**
6. **Dimensional joins and aggregation**

## Learning dataset

The examples use a synthetic sales database with customers and order lines. The order identifier is the primary key. Each order references a customer and contains a date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price; gross profit is quantity multiplied by unit price less unit cost.

## Core PostgreSQL example

```sql
SELECT r.region_name, p.product_name, COUNT(*) AS order_count, SUM(f.quantity) AS units_sold, SUM(f.sales_amount) AS revenue, SUM(f.gross_profit) AS gross_profit FROM fact_sales f JOIN dim_region r ON r.region_key=f.region_key JOIN dim_product p ON p.product_key=f.product_key GROUP BY r.region_name,p.product_name ORDER BY r.region_name,revenue DESC;
```

The SQL file creates constrained tables, inserts deterministic data without duplicating keys, adds supporting indexes and executes the main topic example. Day 117 also includes a focused PostgreSQL-specific practice block where required.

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
python day_117_data_warehousing.py
```

JavaScript:
```bash
node day_117_data_warehousing.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_data_warehousing.cpp -o demo
./demo
```

Java 17:
```bash
javac Day117Demo.java
java Day117Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_117_data_warehousing.sql
```

## Explanation and practical risks

Declare the fact-table grain before adding measures. Joining facts to non-unique dimension keys multiplies totals. Define how late-arriving facts and historical dimension changes are represented.

Do not assume that a successful query is automatically a correct business result. Confirm its row grain, population, time boundary, NULL policy and join cardinality. For database security and recovery operations, execute scripts in a controlled learning environment with an appropriately privileged account.

## Exercises

1. Add a date dimension, load the fact table, and compare regional revenue by product and calendar month.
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
