# Analytical SQL: Cohort Analysis, Retention, Conversion Rates and Segmentation

## 1. Project overview

This project demonstrates analytical SQL techniques used to understand customer behavior, product engagement, marketing performance, and revenue generation.

It implements the same analytical problem independently in five languages:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

The implementations use a common sample dataset containing users, registration dates, customer attributes, behavioral events, and purchase revenue.

The central objective is to transform transactional event data into actionable business metrics.

## 2. Problem definition

A business collects customer registration and behavioral information.

Each customer has:

- Unique user ID
- Signup date
- Country
- Acquisition channel
- Device type

Each event contains:

- Event ID or event sequence
- User ID
- Event type
- Event date
- Revenue

The supported event types are:

- signup
- active
- purchase

The analytical system must answer the following questions:

1. When did customers join?
2. How many customers returned after registration?
3. What percentage of customers remained active?
4. How many customers progressed from signup to activation?
5. How many customers made purchases?
6. Which acquisition channels generated the highest revenue?
7. Which customers belong to high-value, medium-value, and low-value segments?
8. Which countries and devices contribute the most revenue?

## 3. Dataset structure

### Users table

| Column | Type | Description |
|---|---|---|
| user_id | BIGINT | Unique customer identifier |
| signup_date | DATE | Customer registration date |
| country | VARCHAR | Customer country |
| acquisition_channel | VARCHAR | Marketing acquisition source |
| device_type | VARCHAR | Customer device category |

### Events table

| Column | Type | Description |
|---|---|---|
| event_id | BIGINT | Unique event identifier |
| user_id | BIGINT | Customer reference |
| event_type | VARCHAR | Signup, active, or purchase |
| event_date | DATE | Event occurrence date |
| revenue | DECIMAL | Revenue generated |

### Relationships

The relationship between the tables is:

- One user can generate multiple events.
- Every event must reference an existing user.
- A user can generate multiple activity events.
- A user can make multiple purchases.
- Revenue is associated with purchase events.

The PostgreSQL implementation enforces referential integrity using a foreign key.

## 4. Analytical concepts

### 4.1 Cohort analysis

Cohort analysis groups users according to a common starting event, such as their registration month.

For example, customers registering during January belong to the January cohort.

The analysis measures how many members of that cohort remain active during subsequent months.

The monthly cohort period is calculated as:

    Cohort Period = Activity Month - Signup Month

Retention percentage:

    Retention Rate = Retained Users / Original Cohort Size * 100

Example:

A cohort contains 100 users. If 65 users remain active during the following month:

    Retention Rate = 65 / 100 * 100 = 65%

The implementation uses distinct users to prevent multiple events from inflating retention.

### 4.2 Retention analysis

Retention measures whether customers continue using a product after their initial activity.

The implementations calculate daily retention using the first observed active event as the cohort starting point.

Day 0 represents the first observed active day.

Day 1 represents the following calendar day.

The calculation is:

    Daily Retention = Active Users on Day N / Original Daily Cohort Size * 100

Important distinction:

Signup-based retention and first-activity-based retention are different metrics.

This implementation uses signup dates for monthly cohort analysis and first observed activity for daily retention.

For production reporting, the chosen definition should remain consistent across reports.

### 4.3 Conversion rate analysis

Conversion analysis measures how users progress through a business funnel.

The implemented funnel contains:

    Signup -> Activation -> Purchase

Three conversion rates are calculated.

Signup-to-activation:

    Activated Users / Signup Users * 100

Signup-to-purchase:

    Purchasing Users / Signup Users * 100

Activation-to-purchase:

    Purchasing Users / Activated Users * 100

The implementation counts unique users at each stage.

This is a user-level funnel, not a sequential event funnel. It does not establish that activation occurred before purchase.

A production sequential funnel should compare event timestamps and enforce stage ordering.

### 4.4 Customer segmentation

Segmentation divides customers into meaningful groups based on measurable attributes.

The implementation provides revenue-based segmentation.

| Segment | Revenue threshold |
|---|---:|
| High Value | >= 200 |
| Medium Value | >= 100 and < 200 |
| Low Value | < 100 |

These are demonstration thresholds, not universal business standards.

Segmentation can also use:

- Country
- Device type
- Acquisition channel
- Purchase frequency
- Activity frequency
- Customer lifetime value
- Recency, frequency and monetary value

### 4.5 Acquisition channel analysis

The acquisition channel analysis compares the performance of different marketing sources.

Metrics include:

- Total customers
- Number of purchases
- Total revenue
- Revenue per user
- Average activity events per user

Revenue per user:

    Revenue Per User = Total Channel Revenue / Channel Users

This makes it possible to compare marketing channels while accounting for differences in customer volume.

## 5. Implementation details

### Python

The Python implementation uses:

- SQLite
- sqlite3
- CTEs
- Aggregate functions
- Conditional aggregation
- Date calculations
- Parameterized SQL
- Database indexes

SQLite provides a lightweight execution environment for demonstrating analytical SQL without requiring an external database server.

The analytical calculations are performed through SQL queries rather than replacing SQL with Python-only aggregation.

Execution:

    python analytics.py --demo

### JavaScript

The JavaScript implementation uses:

- Node.js
- Map
- Set
- Array transformations
- Date calculations
- Structured records
- Input validation
- Exception handling

Map and Set provide efficient grouping and distinct-user calculations.

Execution:

    node analytics.js

### C++17

The C++ implementation uses:

- STL containers
- std::map
- std::set
- std::unordered_map
- Structures
- Sorting
- Date validation
- Exception handling

Ordered maps provide deterministic reporting, while sets prevent duplicate user counting.

Execution:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic analytics.cpp -o analytics

    ./analytics

### Java 17

The Java implementation uses:

- Java records
- LocalDate
- YearMonth
- ChronoUnit
- HashMap
- TreeMap
- HashSet
- Streams
- Comparator
- Exception handling

Java's date and time API handles calendar-based calculations without manually converting dates into timestamps.

Execution:

    javac AnalyticalAnalytics.java

    java AnalyticalAnalytics

### PostgreSQL

The PostgreSQL implementation is the primary relational database implementation.

It demonstrates:

- Relational table design
- Primary keys
- Foreign keys
- Check constraints
- Common Table Expressions
- Aggregate functions
- Conditional aggregation
- FILTER clauses
- Window functions
- Views
- Indexes
- Query execution plans
- Database transactions

It creates reusable analytical views:

1. monthly_cohort_analysis
2. daily_retention_analysis
3. conversion_funnel_analysis
4. acquisition_channel_segmentation
5. customer_value_segmentation

Execution:

    createdb analytics_db

    psql -U postgres -d analytics_db -f analytics.sql

The database user must have permission to create tables, indexes, and views.

The SQL script uses INSERT statements designed to avoid duplicate sample records when rerun against the same dataset.

## 6. Expected analytical results

The demonstration dataset contains eight users.

### Conversion funnel

| Metric | Expected result |
|---|---:|
| Total users | 8 |
| Signups | 8 |
| Activated users | 8 |
| Purchasing users | 5 |
| Signup-to-activation | 100% |
| Signup-to-purchase | 62.50% |
| Activation-to-purchase | 62.50% |

### Revenue by acquisition channel

| Channel | Users | Revenue |
|---|---:|---:|
| Organic | 3 | 120 |
| Paid | 3 | 650 |
| Referral | 2 | 80 |

### Customer value segmentation

| User | Revenue | Segment |
|---|---:|---|
| 8 | 300 | High Value |
| 2 | 200 | High Value |
| 5 | 150 | Medium Value |
| 1 | 120 | Medium Value |
| 3 | 80 | Low Value |
| 4 | 0 | Low Value |
| 6 | 0 | Low Value |
| 7 | 0 | Low Value |

Revenue totals:

    Total Revenue = 770

    Total Purchasing Users = 5

    Average Revenue Per User = 96.25

## 7. SQL techniques demonstrated

### Common Table Expressions

CTEs divide complex analytical queries into understandable stages.

Example:

    WITH user_cohorts AS (
        SELECT
            user_id,
            DATE_TRUNC('month', signup_date) AS cohort_month
        FROM users
    )
    SELECT *
    FROM user_cohorts;

Benefits:

- Better query readability
- Logical separation of calculations
- Easier debugging
- Reusable analytical structure within a query

### Conditional aggregation

Example:

    SELECT
        COUNT(*) FILTER (
            WHERE event_type = 'purchase'
        ) AS purchase_events
    FROM events;

This calculates a metric for a selected event category without requiring separate queries.

### Window functions

The PostgreSQL implementation uses SUM() OVER() and AVG() OVER() to calculate cumulative revenue and rolling averages.

Window functions preserve individual rows while calculating values across related rows.

### Indexing

The following indexes support common analytical access patterns:

- user_id and event_date
- event_type and event_date
- signup_date
- acquisition_channel

Indexes can reduce query execution time for selective access patterns.

Large analytical workloads may benefit from partitioning, materialized views, and carefully designed composite indexes.

Index selection should be validated with EXPLAIN ANALYZE rather than assumed to improve every query.

## 8. Complexity analysis

Let:

- U = Number of users
- E = Number of events
- C = Number of cohorts
- S = Number of segments

### Data validation

User validation:

    O(U)

Event validation:

    O(E)

Overall:

    O(U + E)

### Cohort analysis

Building user cohort information:

    O(U)

Processing events:

    O(E)

Grouping and ordering:

    O(E log E)

Overall worst-case:

    O(U + E log E)

### Daily retention

Finding first activity:

    O(E)

Grouping distinct users:

    O(E log E)

Overall:

    O(U + E log E)

### Conversion analysis

Building user funnel metrics:

    O(U + E)

Overall:

    O(U + E)

### Segmentation

Calculating customer-level metrics:

    O(U + E)

Grouping and sorting acquisition channels:

    O(U + S log S)

Overall:

    O(U + E + S log S)

The PostgreSQL execution cost depends on indexes, table statistics, query plans, data distribution, and available memory.

The SQL queries use grouping and distinct counting, which can require sorting or hashing.

## 9. Validation and security

The implementations include the following checks:

- Unique user identifiers
- Valid calendar dates
- Existing user references
- Supported event types
- Non-negative revenue
- Valid user attributes
- Division-by-zero protection
- Distinct-user retention calculations
- Structured error handling

Additional production recommendations:

1. Use parameterized queries for externally supplied values.
2. Restrict database permissions.
3. Avoid granting application users unnecessary administrative privileges.
4. Use database transactions for related data modifications.
5. Validate incoming event payloads.
6. Define explicit event deduplication rules.
7. Store timestamps consistently, preferably in UTC.
8. Use NUMERIC or DECIMAL for financial values.
9. Protect personally identifiable information.
10. Apply data retention and access policies.

## 10. Important production considerations

### Event deduplication

Duplicate events can inflate purchase counts and activity frequency.

A production event model should include an external event identifier and an appropriate uniqueness constraint.

Retention calculations should count distinct users, as demonstrated here.

### Late-arriving events

Some event systems deliver records after the actual event date.

Analytics pipelines should support controlled backfills and recalculation of affected cohorts.

### Incomplete cohorts

Recent cohorts have not had the same opportunity to generate future activity as older cohorts.

Comparing incomplete cohorts without accounting for observation periods can produce misleading conclusions.

### Revenue definitions

Revenue can mean gross revenue, net revenue, recognized revenue, or collected revenue.

The business definition must be documented and consistently applied.

The sample dataset uses purchase-event revenue.

### Conversion sequencing

A user-level conversion funnel only establishes that a user performed each event type.

It does not prove the order of those events.

Production funnel analysis should use event timestamps and explicit attribution windows.

### Time zones

Date boundaries can differ across geographical regions.

For international products, store event timestamps in UTC and convert them into the selected reporting timezone when calculating calendar-day retention.

### Scalability

For larger datasets, consider:

- PostgreSQL table partitioning
- Materialized analytical views
- Incremental aggregation
- BRIN indexes for suitable time-ordered tables
- Composite B-tree indexes
- Columnar analytical storage
- Scheduled ETL or ELT pipelines
- Approximate distinct counting where acceptable

## 11. Testing strategy

Recommended test scenarios:

1. Empty user dataset.
2. Empty event dataset.
3. User without activity.
4. User without purchases.
5. Multiple purchases by one user.
6. Duplicate activity events on one date.
7. Activity on the signup date.
8. Activity across month boundaries.
9. Invalid calendar dates.
10. Negative revenue.
11. Events referencing nonexistent users.
12. Zero denominator in conversion calculations.
13. Customers with exactly 100 revenue.
14. Customers with exactly 200 revenue.
15. Multiple countries and acquisition channels.

Expected boundary behavior:

- Revenue of 99.99 belongs to Low Value.
- Revenue of 100 belongs to Medium Value.
- Revenue of 199.99 belongs to Medium Value.
- Revenue of 200 belongs to High Value.
- A zero conversion denominator returns zero rather than causing division errors.

## 12. Technical limitations

The Python, JavaScript, C++17, and Java 17 programs implement the same analytical calculations using native language data structures.

They are independent demonstrations and do not connect to a shared production database.

The PostgreSQL script is the database-oriented implementation and demonstrates actual analytical SQL.

The sample data is intentionally small and designed for learning.

The sample revenue thresholds and event definitions should be replaced with business-approved definitions before using these reports for operational decisions.

## 13. Learning outcomes

After completing this project, a developer should understand:

- How to structure analytical datasets.
- How to use SQL aggregations.
- How to write CTE-based queries.
- How to calculate customer cohorts.
- How to measure retention.
- How to calculate conversion rates.
- How to implement customer segmentation.
- How to use window functions.
- How to design database indexes.
- How to validate analytical data.
- How to compare relational SQL with native programming-language implementations.
- How to identify limitations in business metrics.

## 14. Final project objective

The objective is to build a reusable analytical foundation for customer behavior and business intelligence.

The project connects database engineering, analytical SQL, data processing, customer analytics, and performance optimization.

Its central workflow is:

    Raw Events
        |
        v
    Data Validation
        |
        v
    User and Event Aggregation
        |
        v
    Cohort Analysis
        |
        v
    Retention Measurement
        |
        v
    Conversion Funnel
        |
        v
    Customer Segmentation
        |
        v
    Revenue and Business Intelligence Reports

This foundation can be extended into a production analytics platform with scheduled reporting, dashboards, incremental processing, and automated data quality monitoring.
