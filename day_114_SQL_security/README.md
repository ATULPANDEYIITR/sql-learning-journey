# Day 114: SQL Security

## Learning objective

Use PostgreSQL roles, schema privileges, GRANT and REVOKE, role membership, and default privileges to enforce least-privilege database access.

## Topics covered

1. **Login roles and group roles**
2. **Role inheritance and membership**
3. **Schema USAGE versus table privileges**
4. **GRANT and REVOKE**
5. **Default privileges for new objects**
6. **Auditing and least-privilege review**

## Learning dataset

The examples use a synthetic sales database with customers and order lines. The order identifier is the primary key. Each order references a customer and contains a date, region, channel, product, quantity, unit price and unit cost. Revenue is quantity multiplied by unit price; gross profit is quantity multiplied by unit price less unit cost.

## Core PostgreSQL example

```sql
SELECT rolname, rolcanlogin, rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname IN ('sql_analyst','sql_app_reader') ORDER BY rolname;
```

The SQL file creates constrained tables, inserts deterministic data without duplicating keys, adds supporting indexes and executes the main topic example. Day 114 also includes a focused PostgreSQL-specific practice block where required.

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
python day_114_SQL_security.py
```

JavaScript:
```bash
node day_114_SQL_security.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_SQL_security.cpp -o demo
./demo
```

Java 17:
```bash
javac Day114Demo.java
java Day114Demo
```

PostgreSQL:
```bash
psql -v ON_ERROR_STOP=1 -d learning_db -f day_114_SQL_security.sql
```

## Explanation and practical risks

A table-level SELECT grant is not sufficient if the role lacks USAGE on the schema. Avoid superuser access for applications, review inherited memberships, and remember that default privileges apply to objects created by the specified owner.

Do not assume that a successful query is automatically a correct business result. Confirm its row grain, population, time boundary, NULL policy and join cardinality. For database security and recovery operations, execute scripts in a controlled learning environment with an appropriately privileged account.

## Exercises

1. Create a read-only analyst role and a separate ETL writer role. Demonstrate permitted and denied operations using SET ROLE, then inspect the effective grants.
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
