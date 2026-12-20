# Day 115: SQL Injection

## Learning objective

Understand how untrusted input can alter SQL structure and prevent injection with bound parameters, prepared statements, strict allow-lists, and database privilege limits.

## Topics covered

1. **Unsafe string concatenation**
2. **Parameterized queries and bound values**
3. **Prepared statements**
4. **Allow-listing dynamic identifiers and sort directions**
5. **Error leakage and defense in depth**
6. **Least-privilege application accounts**

## Learning dataset

The examples use a synthetic sales database with customers and order lines. The order identifier is the primary key. Each order references a customer and contains a date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price; gross profit is quantity multiplied by unit price less unit cost.

## Core PostgreSQL example

```sql
PREPARE find_customer_orders(BIGINT) AS SELECT order_id, customer_id, order_date, product, quantity * unit_price AS revenue FROM orders WHERE customer_id = $1 ORDER BY order_date, order_id; EXECUTE find_customer_orders(101); DEALLOCATE find_customer_orders;
```

The SQL file creates constrained tables, inserts deterministic data without duplicating keys, adds supporting indexes and executes the main topic example. Day 115 also includes a focused PostgreSQL-specific practice block where required.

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
python day_115_SQL_injection.py
```

JavaScript:
```bash
node day_115_SQL_injection.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_SQL_injection.cpp -o demo
./demo
```

Java 17:
```bash
javac Day115Demo.java
java Day115Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_115_SQL_injection.sql
```

## Explanation and practical risks

Placeholders protect values, not table names, column names, or sort-direction keywords. Use a strict allow-list for identifiers. Escaping and blacklist filters are not substitutes for parameter binding.

Do not assume that a successful query is automatically a correct business result. Confirm its row grain, population, time boundary, NULL policy and join cardinality. For database security and recovery operations, execute scripts in a controlled learning environment with an appropriately privileged account.

## Exercises

1. Review an endpoint that concatenates customer_id and sort_field into SQL. Replace the value with a bound parameter and map sort_field through a fixed allow-list.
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
