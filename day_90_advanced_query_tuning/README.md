# Advanced Query Tuning

## 1. Technical Scope

Advanced Query Tuning concerns the systematic analysis and improvement of database query performance.

A database query can become slow because of inefficient access paths, inaccurate cardinality estimates, unsuitable join strategies, excessive sorting, memory pressure, disk I/O, locking, or unnecessarily large result sets.

Query tuning is not simply the process of creating indexes. It requires understanding the relationship between:

- SQL query structure
- Database optimizer decisions
- Execution plans
- Table and column statistics
- Index structures
- Data distribution
- Query workload
- Memory and storage resources
- Actual execution measurements

The implementations in this repository demonstrate these mechanisms through executable Python, JavaScript, C++17, Java 17, and PostgreSQL examples.

## 2. Query Execution Architecture

A relational database generally processes a query through several stages.

| Stage | Mechanism | Purpose |
|---|---|---|
| Parsing | SQL parser | Validates SQL syntax |
| Analysis | Semantic analysis | Resolves tables, columns and data types |
| Rewriting | Query rewriting | Applies logical transformations |
| Optimization | Query planner | Evaluates possible execution strategies |
| Execution | Execution engine | Performs scans, joins, sorting and aggregation |
| Measurement | Runtime instrumentation | Collects execution statistics |

The query optimizer evaluates possible execution plans using estimated resource costs.

A lower estimated cost does not guarantee lower actual execution time. Incorrect statistics, data skew, resource contention and runtime conditions can produce unexpected results.

## 3. Execution Plans

An execution plan describes how the database intends to retrieve and process data.

Important PostgreSQL plan operators include:

| Operator | Purpose | Tuning consideration |
|---|---|---|
| Sequential Scan | Reads table rows sequentially | Check relation size and filter selectivity |
| Index Scan | Uses an index to locate rows | Examine heap access and index selectivity |
| Index Only Scan | Retrieves required values from an index when visibility permits | Examine heap fetches |
| Bitmap Index Scan | Identifies matching row locations | Useful for combining index conditions |
| Nested Loop | Executes an inner operation for outer rows | Inspect outer cardinality and inner access |
| Hash Join | Builds and probes a hash table | Examine hash size and disk spills |
| Merge Join | Combines sorted inputs | Examine sorting and existing order |
| Sort | Orders intermediate rows | Inspect memory usage and temporary I/O |
| Aggregate | Computes grouped results | Examine input cardinality and grouping cost |

### Estimated and actual execution plans

Two categories of information must be distinguished.

**Estimated information**

- Estimated startup cost
- Estimated total cost
- Estimated rows
- Estimated width

These values are calculated by the optimizer before execution.

**Actual information**

- Actual execution time
- Actual rows processed
- Actual loops
- Buffer hits and reads
- Temporary blocks
- Heap fetches

PostgreSQL provides execution-plan inspection through `EXPLAIN`.

`EXPLAIN ANALYZE` executes the statement and reports actual runtime information.

A representative command is:

`EXPLAIN (ANALYZE, BUFFERS, VERBOSE, SETTINGS) SELECT ...`

Execution plans should be examined from their root and child relationships. An expensive parent operation may be caused by a costly child operation rather than the parent itself.

## 4. Slow Query Identification

A slow query is a query whose execution behavior violates an acceptable performance target.

A single execution measurement is insufficient to characterize a workload.

Useful measurements include:

| Metric | Meaning |
|---|---|
| Average latency | Mean execution duration |
| Minimum latency | Fastest observed execution |
| Maximum latency | Slowest observed execution |
| P95 latency | Duration below which approximately 95% of observations fall |
| P99 latency | Duration below which approximately 99% of observations fall |
| Execution frequency | Number of executions |
| Rows returned | Output cardinality |
| Buffer hits | Accesses served by shared buffers |
| Buffer reads | Blocks read into shared buffers |
| Temporary blocks | Temporary storage activity |
| Failure count | Unsuccessful executions |

High-frequency queries can consume substantial database resources even when individual executions are relatively fast.

P95 and P99 are particularly useful when investigating latency variability.

### Query fingerprinting

A query fingerprint groups related SQL statements into a workload category.

For example:

- `SELECT * FROM orders WHERE customer_id = 10`
- `SELECT * FROM orders WHERE customer_id = 20`

These statements share a similar query structure.

The JavaScript and Java implementations demonstrate basic fingerprinting for workload aggregation.

Their hash-based implementations are educational approximations. Production fingerprinting should use database-aware normalization rather than relying exclusively on whitespace normalization or language-specific hash codes.

## 5. Index Optimization

An index provides an alternative access structure for locating database records.

Without a suitable index, the database may need to inspect many rows to identify matching records.

### B-tree indexes

B-tree indexes are suitable for many equality, range and ordering operations.

Examples include:

- Equality predicates
- Range predicates
- Date intervals
- Ordered retrieval
- Composite search conditions

### Composite indexes

A composite index contains multiple columns.

For example:

`CREATE INDEX idx_orders_status_date ON orders(status, order_date);`

This index can support queries that filter by status and then constrain the order date.

Column order matters because the leading columns determine which search patterns can efficiently use the index.

An index on `(status, order_date)` is not automatically equivalent to an index on `(order_date, status)`.

### Covering indexes

A covering index contains the columns required by a query.

PostgreSQL supports non-key included columns:

`CREATE INDEX idx_orders_covering ON orders(status, order_date) INCLUDE(customer_id, total_amount);`

An index-only scan may avoid ordinary heap retrieval when the visibility map permits it.

### Partial indexes

A partial index contains only rows satisfying a defined predicate.

Example:

`CREATE INDEX idx_orders_paid_date ON orders(order_date) WHERE status = 'PAID';`

This can reduce index size and maintenance overhead when the indexed subset is substantially smaller than the entire table.

### Index trade-offs

Indexes are not free.

They introduce:

- Additional storage requirements
- Write amplification
- Insert and update maintenance
- Vacuum and maintenance overhead
- Potentially redundant structures

An index should be justified by observed workload behavior.

## 6. Query Rewriting and Sargability

Sargability describes whether a predicate can efficiently use an available index access path.

Consider the following expression:

`WHERE DATE(order_date) = DATE '2025-06-15'`

Applying a function to an indexed column can prevent a conventional B-tree index on that column from being used efficiently.

A range-based alternative is:

`WHERE order_date >= TIMESTAMPTZ '2025-06-15 00:00:00+00' AND order_date < TIMESTAMPTZ '2025-06-16 00:00:00+00'`

The half-open interval includes the entire requested day without relying on a particular timestamp precision.

Other important rewriting techniques include:

- Selecting only required columns.
- Avoiding unnecessary `DISTINCT`.
- Replacing unnecessary one-to-many joins with `EXISTS`.
- Filtering rows before expensive aggregation when logically valid.
- Avoiding unnecessary correlated subqueries.
- Using suitable pagination methods.
- Avoiding repeated expressions and redundant calculations.

A rewrite must preserve the original query's logical semantics.

## 7. Join Optimization

Joins combine rows from multiple relations.

The main physical join strategies include:

### Nested Loop Join

The database processes rows from an outer relation and searches the inner relation for matching rows.

This is often efficient when the outer input is small and the inner relation has an appropriate index.

It can become expensive when the outer relation contains many rows and inner lookups are repeated excessively.

### Hash Join

The database builds a hash table from one input and probes it using the other input.

Hash joins are useful for many equality-join workloads.

A large hash table can exceed available memory and spill to temporary storage.

### Merge Join

The database combines sorted inputs using their ordering.

This can be effective when inputs are already appropriately ordered or when sorting is otherwise economical.

The optimal join strategy depends on input cardinality, available indexes, memory, data distribution and ordering.

## 8. Database Statistics and Cardinality Estimation

Database statistics describe the distribution and characteristics of stored data.

The optimizer uses statistics to estimate the number of rows produced by individual operations.

Cardinality estimation affects:

- Index selection
- Join ordering
- Join algorithm selection
- Aggregation strategy
- Sorting decisions
- Memory allocation

PostgreSQL maintains statistics through `ANALYZE` and automatic maintenance processes.

Example:

`ANALYZE orders;`

### Estimation errors

Suppose the optimizer estimates 1,000 rows but the execution processes 250,000 rows.

The estimation ratio is:

`Actual Rows / Estimated Rows = 250`

This substantial difference can indicate:

- Stale statistics
- Data skew
- Correlated columns
- Insufficient statistics targets
- Inaccurate predicate selectivity
- Parameter-sensitive workloads

PostgreSQL extended statistics support the analysis of relationships between multiple columns.

The SQL implementation demonstrates dependency, most-common-value and distinct-count statistics.

Statistics should be refreshed based on data changes and workload behavior, not simply according to an arbitrary fixed schedule.

## 9. Bottleneck Identification

A bottleneck is a resource or operation that significantly restricts query performance.

| Bottleneck | Observable evidence | Investigation |
|---|---|---|
| Excessive scanning | Large sequential scan | Selectivity and index design |
| Poor cardinality estimates | Actual rows differ substantially from estimates | Statistics and data distribution |
| Expensive joins | High join row counts or repeated loops | Join order and access paths |
| Sorting | Expensive Sort operator | Ordering requirements and indexes |
| Disk spill | Temporary blocks written | Memory and intermediate result sizes |
| I/O pressure | High buffer reads | Working set and storage behavior |
| Excessive output | Very large returned result | Projection and pagination |
| Lock contention | Wait events and blocking sessions | Transaction duration and concurrency |
| High query frequency | Large cumulative execution time | Workload-level optimization |

The implementations demonstrate configurable detection rules.

These rules are diagnostic indicators rather than universal definitions of poor performance.

A sequential scan can be optimal for a small table or a query that retrieves a substantial proportion of a relation.

Similarly, a hash join or temporary sort is not inherently inefficient.

## 10. Python Implementation

The Python script uses SQLite to build an executable query-tuning laboratory.

### Implemented components

| Component | Responsibility |
|---|---|
| `QueryAnalyzer` | Database connection and query analysis |
| `QueryMetric` | Immutable execution measurements |
| `Recommendation` | Structured optimization findings |
| `Severity` | Finding classification |
| `DatabaseError` | Database failure handling |
| `explain()` | Retrieves SQLite execution-plan information |
| `execute_timed()` | Measures query execution |
| `detect_bottlenecks()` | Identifies configured plan patterns |
| `benchmark()` | Calculates execution statistics |

### Workflow

Repository-independent database tuning workflow:

`Schema Creation → Dataset Generation → Baseline Execution → Plan Inspection → Index Creation → ANALYZE → Optimized Execution → Benchmarking`

The script creates customers, orders and order items.

It demonstrates:

- Relational integrity.
- Reproducible synthetic data.
- Baseline query measurement.
- Query-plan inspection.
- Composite indexes.
- Join optimization.
- Query benchmarking.
- Validation assertions.
- Structured diagnostic output.

SQLite's `EXPLAIN QUERY PLAN` differs from PostgreSQL's execution-plan interface.

The Python script therefore demonstrates transferable tuning concepts rather than reproducing PostgreSQL's complete optimizer behavior.

## 11. JavaScript Implementation

The JavaScript file implements an event-driven query monitoring and plan-analysis system.

### Architecture

| Component | Responsibility |
|---|---|
| `QueryRecord` | Query identity and lifecycle |
| `QueryStatistics` | Workload measurements |
| `ExecutionPlanAnalyzer` | Execution-plan inspection |
| `QueryMonitor` | Asynchronous execution monitoring |
| `OptimizationAdvisor` | Diagnostic recommendations |
| `QueryValidationError` | Input validation |
| `QueryExecutionError` | Execution failure reporting |

### Query lifecycle

`REGISTERED → RUNNING → COMPLETED`

Failure transition:

`REGISTERED → RUNNING → FAILED`

Invalid transitions are rejected.

The event-driven monitor supports:

- Slow-query notifications.
- Execution-failure notifications.
- Concurrent query execution.
- Execution history.
- Query fingerprint aggregation.
- P95 and P99 measurements.
- Structured diagnostic reports.

The executor is an adapter boundary. A production database integration should use a database driver and parameterized statements.

The included executor simulates asynchronous execution and does not connect to an actual database.

## 12. C++17 Implementation

The C++17 program implements a query-plan assessment engine using explicit domain models and STL containers.

### Main components

| Component | Responsibility |
|---|---|
| `PlanNode` | Recursive execution-plan representation |
| `Query` | Query and execution metadata |
| `BranchPolicy` | Configurable assessment thresholds |
| `Finding` | Structured diagnostic output |
| `QueryPlanAnalyzer` | Recursive plan evaluation |
| `StatisticsCatalog` | Table statistics assessment |
| `QueryWorkload` | Execution measurement aggregation |
| `QueryTuningEngine` | Coordinates tuning operations |

The recursive plan representation allows multiple plan levels to be evaluated without restricting analysis to a single operator.

The engine checks:

- Sequential scans.
- Nested-loop joins.
- Cardinality estimation.
- Disk spills.
- Shared buffer activity.
- Execution latency.
- Statistics freshness.
- Workload percentiles.

A configurable policy separates diagnostic logic from enterprise performance thresholds.

The implementation uses ordered workload measurements for reporting and hash-based storage for table statistics.

Its complexity depends on plan-node count and the number of recorded execution samples.

## 13. Java 17 Implementation

The Java 17 program models an enterprise query-performance assessment service.

It uses records, immutable collections, interfaces, enums and service classes.

### Domain model

| Type | Purpose |
|---|---|
| `TableStatistics` | Table cardinality and analysis metadata |
| `QueryMetrics` | Runtime measurements |
| `Finding` | Performance diagnosis |
| `TuningPolicy` | Enterprise performance policy |
| `PlanNode` | Immutable recursive plan |
| `QueryExecution` | Query lifecycle |
| `PlanEvaluator` | Evaluation contract |
| `EnterprisePlanEvaluator` | Concrete evaluation implementation |
| `StatisticsService` | Statistics management |
| `WorkloadRepository` | Query workload aggregation |
| `QueryTuningService` | Application service |

### Enterprise design decisions

The implementation separates:

- Query identity from query execution measurements.
- Estimated plan properties from actual execution metrics.
- Performance findings from policy configuration.
- Statistics management from plan evaluation.
- Workload history from individual query execution.

Records provide immutable value objects for metrics, statistics and findings.

`List.copyOf()` protects plan child collections from external modification.

Explicit query state transitions prevent invalid lifecycle operations.

The `PlanEvaluator` interface allows alternative assessment policies without changing the service layer.

The included fingerprinting method is suitable only for the demonstration workload. Production systems should use normalized SQL fingerprints and a stable hashing strategy.

## 14. PostgreSQL Implementation

The SQL script creates a complete relational query-tuning laboratory.

### Relational architecture

`customers`

- Customer identity
- Region
- Customer segment
- Account status

`products`

- Product identity
- Category
- Unit price

`orders`

- Customer relationship
- Order date
- Order status
- Amount
- Payment method

`order_items`

- Order relationship
- Product relationship
- Quantity
- Unit price

`query_execution_log`

- Query fingerprint
- Query name
- Execution duration
- Rows returned
- Buffer reads
- Temporary blocks
- Execution status

`tuning_recommendations`

- Query fingerprint
- Severity
- Bottleneck category
- Description
- Recommended action
- Resolution status

### Database mechanisms

The implementation demonstrates:

- Primary and foreign keys.
- Unique constraints.
- Check constraints.
- Relational joins.
- Composite indexes.
- Partial indexes.
- Covering indexes.
- Extended statistics.
- CTE-based aggregation.
- SQL functions.
- PL/pgSQL validation.
- Triggers.
- Views.
- Transactional updates.
- Execution monitoring.
- Performance reporting.

### PostgreSQL execution analysis

The SQL examples use:

- `EXPLAIN`
- `EXPLAIN ANALYZE`
- `BUFFERS`
- `VERBOSE`
- `SETTINGS`
- `ANALYZE`

These mechanisms help distinguish optimizer estimates from actual execution behavior.

### Monitoring views

`pg_stat_user_tables` provides table-level statistics, including sequential scans and index scans.

`pg_stat_user_indexes` provides index usage measurements.

`pg_total_relation_size()` and related functions help identify storage consumption.

The custom `slow_query_summary` view aggregates recorded execution measurements and calculates P95 latency.

The custom execution log is an educational monitoring structure. It does not automatically capture all PostgreSQL executions.

For production query aggregation, `pg_stat_statements` provides normalized query statistics when installed and configured.

## 15. Important Performance Distinctions

| Concept | Meaning | What it does not establish |
|---|---|---|
| Query cost | Optimizer-estimated resource cost | Actual execution time |
| Execution time | Observed duration | Complete resource consumption |
| Cardinality | Number of rows processed or estimated | Query complexity by itself |
| Index usage | Access through an index | Guaranteed performance improvement |
| Buffer hit | Block served from shared buffers | Absence of all physical I/O |
| Buffer read | Block read into shared buffers | Necessarily one physical disk operation |
| Statistics freshness | Currency of collected statistics | Accuracy of every estimate |
| Query frequency | Number of executions | Individual query efficiency |
| P95 latency | 95th-percentile measurement | Maximum possible latency |

These distinctions prevent misleading tuning decisions.

## 16. Practical Tuning Workflow

A disciplined tuning investigation follows this sequence:

1. Identify queries with high cumulative execution time or unacceptable latency.
2. Group similar SQL statements using query fingerprints.
3. Record average, P95 and P99 execution measurements.
4. Inspect the execution plan.
5. Compare estimated and actual row counts.
6. Identify expensive scans, joins, sorting and temporary I/O.
7. Examine table statistics and data distribution.
8. Evaluate query rewrites and suitable indexes.
9. Refresh statistics where necessary.
10. Execute the revised query under comparable conditions.
11. Compare execution plans and runtime measurements.
12. Monitor the workload after deployment.

Optimization should be based on measurable improvements, not the number of indexes created or the apparent simplicity of SQL.

## 17. Security and Production Considerations

Query tuning systems must preserve database security and operational reliability.

Important controls include:

- Parameterized SQL execution.
- Least-privilege database accounts.
- Restricted access to query logs.
- Careful handling of sensitive SQL literals.
- Bounded execution history.
- Controlled report-file permissions.
- Transaction management.
- Query timeout policies.
- Connection pooling.
- Monitoring of lock waits.
- Controlled index deployment.
- Evaluation of index storage overhead.
- Production-safe execution-plan inspection.

`EXPLAIN ANALYZE` executes the statement being examined. Data-modifying statements therefore require particular care.

Index creation can affect production workload availability and write performance. PostgreSQL's `CREATE INDEX CONCURRENTLY` can reduce write blocking for eligible production deployments, although it has additional operational considerations and cannot run inside an ordinary transaction block.

The PostgreSQL script uses ordinary index creation for straightforward reproducibility.

## 18. Limitations

| Implementation | Limitation |
|---|---|
| Python | Uses SQLite rather than PostgreSQL |
| JavaScript | Uses a simulated execution adapter |
| C++17 | Uses supplied execution-plan measurements |
| Java 17 | Uses an in-memory enterprise assessment model |
| PostgreSQL | Uses synthetic records and manually recorded execution metrics |

The implementations demonstrate complementary aspects of advanced query tuning.

They are not interchangeable database engines or complete replacements for native database monitoring.

Actual optimization decisions require representative production data, execution plans, runtime measurements, workload concurrency and infrastructure context.
