# Day 109: Advanced Business Analytics

## 1. Learning objective

Translate transactional records into business KPIs such as revenue, gross profit, margin, average order value, repeat purchase rate, customer value, and churn risk.

This folder contains six complementary files. The PostgreSQL script is the database-focused implementation. Python uses an isolated SQLite laboratory so the core example can be run without installing a server. JavaScript, C++17 and Java 17 demonstrate equivalent application-side data validation and reporting patterns. The README connects these examples and explains where the implementations intentionally differ.

## 2. Concepts covered

1. **Revenue and gross profit calculations**
2. **Gross margin and average order value**
3. **Customer-level lifetime revenue**
4. **Repeat purchase rate**
5. **Recency-based churn indicators**
6. **Metric definitions and observation windows**

## 3. Demonstration dataset

The examples use a small sales system with two logical entities.

### customers

| Column | Meaning |
|---|---|
| customer_id | Stable customer identifier and primary key |
| customer_name | Customer display name |
| signup_date | Date the customer registered |

### orders

| Column | Meaning |
|---|---|
| order_id | Unique order-line identifier |
| customer_id | Customer foreign key |
| order_date | Date the order was recorded |
| region | Sales region |
| channel | Sales channel |
| product | Product name |
| quantity | Number of units |
| unit_price | Selling price per unit |
| unit_cost | Cost per unit |

Revenue is calculated as quantity multiplied by unit price. Gross profit is quantity multiplied by the difference between unit price and unit cost. The data is intentionally small and deterministic so that the examples can be inspected and repeated.

## 4. Core SQL example

The following PostgreSQL query demonstrates the central idea for this day.

```sql
WITH customer_metrics AS (SELECT customer_id, COUNT(*) AS order_count, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, MAX(order_date) AS last_order_date, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, order_count, ROUND(revenue, 2) AS lifetime_revenue, ROUND(gross_profit, 2) AS gross_profit, ROUND(100.0 * gross_profit / NULLIF(revenue, 0), 2) AS gross_margin_pct, last_order_date, recency_days, CASE WHEN order_count > 1 THEN 'Repeat' ELSE 'One-time' END AS purchase_segment, CASE WHEN recency_days > 14 THEN 'At risk' ELSE 'Recently active' END AS activity_status FROM customer_metrics ORDER BY lifetime_revenue DESC;
```

The script in `day_109_advanced_business_analytics.sql` creates the tables, inserts the sample rows without duplicating existing identifiers, performs basic data-quality checks, and executes the topic-specific example.

## 5. Implementation guide

### Python 3

File: `day_109_advanced_business_analytics.py`

The Python program uses the standard-library sqlite3 module to create a temporary in-memory database. It loads the sample rows inside a transaction, checks key data-quality rules, executes a SQL report, and prints a query plan. This makes the example portable and runnable without a PostgreSQL server.

For PostgreSQL-specific practice, adapt the connection layer to psycopg 3 and keep all values as bound parameters. The syntax of placeholders differs between database drivers.

### JavaScript

File: `day_109_advanced_business_analytics.js`

The Node.js program validates the sample records and demonstrates the application-side reporting pattern. It uses built-in language features only, so no npm package is required for the basic example. The SQL string printed by the program is the corresponding PostgreSQL query to execute through a PostgreSQL driver.

### C++17

File: `day_109_advanced_business_analytics.cpp`

The C++ implementation uses standard containers and explicit validation. The report shows how to structure records, group data, calculate measures, and handle invalid inputs. For live PostgreSQL access, a production application can use libpq or a maintained C++ database wrapper.

### Java 17

File: `day_109_advanced_business_analytics.java`

The Java implementation uses records, collections, LocalDate and explicit exception handling. The example focuses on the same logical task as the SQL report. JDBC is the standard bridge for executing the PostgreSQL query in a Java application.

### PostgreSQL

File: `day_109_advanced_business_analytics.sql`

This is the database-native implementation. It uses constraints to protect stored data, indexes for common access paths, and SQL expressions suited to the topic. Run it against a learning database rather than a production database.

## 6. How to run

Run the Python demonstration:

```bash
python day_109_advanced_business_analytics.py
```

Run the JavaScript demonstration:

```bash
node day_109_advanced_business_analytics.js
```

Compile and run C++17:

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_advanced_business_analytics.cpp -o day_demo
./day_demo
```

Compile and run Java 17:

```bash
javac Day109Demo.java
java Day109Demo
```

Run the PostgreSQL script:

```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_109_advanced_business_analytics.sql
```

The database must already exist and the executing role must have the required table and schema permissions. Some advanced SQL features in the final days are PostgreSQL-specific.

## 7. Interpretation and practical considerations

Observed historical revenue is not a predictive customer lifetime value by itself. A churn label depends on a defined inactivity threshold, product buying cycle, and observation date. Never compare metrics built with different date windows or revenue recognition rules.

Use the SQL result as the authoritative report when learning database semantics. The application-language examples are intentionally small demonstrations, not replacements for query planning or database-side set operations. In a real system, perform filtering and aggregation in SQL when that reduces data transfer and gives the database optimizer enough information to choose an execution plan.

For repeatable analytics, document the observation date, grouping grain, timezone, treatment of missing values, and the exact definition of every metric. A query can be syntactically correct and still produce misleading results if its population or time window is not clearly defined.

## 8. Exercises

1. Create a channel-level KPI report with revenue, gross profit, margin, repeat customer percentage, average order value, and revenue per customer.
2. Add a boundary test for an empty result set and a record with a zero-valued measure.
3. Add one index that supports the report's most selective filter. Compare the plan before and after adding the index.
4. Explain which calculation belongs in SQL and which work is appropriate in the application layer.

## 9. Validation checklist

- [ ] Primary keys are unique and positive.
- [ ] Foreign-key references are valid.
- [ ] Quantities and financial values satisfy the declared constraints.
- [ ] The query returns the expected columns and grouping grain.
- [ ] Division-by-zero cases are handled with NULLIF or an explicit guard.
- [ ] User-supplied values are bound as parameters.
- [ ] Date boundaries and time zones are documented.
- [ ] The report has been tested with empty and duplicate input cases.

## 10. Production connection

Before using this pattern in a live system, add environment-based credentials, connection pooling, structured logging, query timeouts, automated tests, access-control review, and monitoring. Avoid placing passwords in source files or committing real customer data. For operational workflows, define backup retention and recovery tests separately from the analytical query itself.

## 11. Learning outcome

After completing Day 109, you should be able to explain the topic, read and modify the corresponding PostgreSQL query, run the sample in the supported language environments, identify common correctness risks, and describe how the technique fits into a database-backed application.
