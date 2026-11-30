# PostgreSQL Statistics: ANALYZE, Planner Statistics and Cardinality Estimation

## 1. Introduction

PostgreSQL statistics are metadata about the distribution of table and column values. The PostgreSQL query planner uses this information to estimate how many rows a query will process and to select an execution plan.

Statistics influence decisions involving:

- Sequential scans and index scans.
- Join algorithms and join order.
- Filter selectivity.
- Aggregation strategies.
- Sorting and grouping.
- Memory allocation for query operations.
- Estimated execution costs.

An SQL query can be logically correct but execute inefficiently when the planner has inaccurate information about the underlying data.

The five implementations model statistics collection, estimation, validation, and reporting from different engineering perspectives.

## 2. Fundamental Concepts

### 2.1 ANALYZE

`ANALYZE` collects statistical information about tables and their columns.

For example, `ANALYZE customers;` requests PostgreSQL to examine the customers table and update the statistics used by the query planner.

Important characteristics:

- ANALYZE normally uses sampling rather than reading every row.
- It updates planner statistics stored in PostgreSQL system catalogs.
- It does not create indexes.
- It does not modify the logical contents of application tables.
- It can be executed for an individual table or an entire database.
- It can also be invoked automatically through autovacuum.

The basic workflow is:

Data modification → ANALYZE → Statistics collection → Cardinality estimation → Cost estimation → Execution plan selection.

ANALYZE is particularly important after substantial changes to table contents, bulk imports, data migrations, and changes in data distribution.

### 2.2 Planner Statistics

Planner statistics describe the characteristics of stored data.

PostgreSQL maintains several categories of statistics.

| Statistic | Meaning | Planner application |
|---|---|---|
| Row count | Estimated number of table rows | Base relation cardinality |
| Page count | Estimated number of storage pages | I/O cost estimation |
| Null fraction | Proportion of NULL values | Predicate selectivity |
| Distinct count | Estimated number of distinct values | Equality and grouping estimates |
| MCV | Most Common Values | Frequent-value estimation |
| Histogram | Distribution of non-MCV values | Range estimation |
| Correlation | Relationship between physical row order and column values | Index scan cost estimation |
| Average width | Average storage width of values | Memory and data transfer estimates |

These statistics are estimates, not exact guarantees.

### 2.3 Cardinality Estimation

Cardinality means the number of rows produced or processed by a relational operation.

Cardinality estimation predicts this number before executing the query.

For a table containing 10,000 rows, suppose a predicate has an estimated selectivity of 0.10.

The estimated result cardinality is:

\[
10,000 \times 0.10 = 1,000
\]

A cardinality estimate is important because the planner uses it when comparing alternative execution plans.

An incorrect estimate can cause:

- An unsuitable join algorithm.
- An inefficient join order.
- An unnecessary sequential scan.
- An inappropriate index access strategy.
- Excessive memory consumption.
- Increased disk activity.

## 3. Column Statistics

### 3.1 Null Fraction

The null fraction represents the estimated proportion of NULL values in a column.

\[
f_{null} =
\frac{\text{Number of NULL values}}
{\text{Total number of rows}}
\]

For 1,000 rows containing 100 NULL values:

\[
f_{null} = \frac{100}{1000}=0.10
\]

The estimated number of NULL rows is:

\[
1,000 \times 0.10 = 100
\]

NULL handling is important because SQL uses three-valued logic. Comparisons with NULL generally produce UNKNOWN rather than TRUE or FALSE.

`IS NULL` and `IS NOT NULL` are the appropriate predicates for checking NULL values.

### 3.2 Distinct Values

The number of distinct values indicates how many different non-null values are estimated to exist in a column.

For a column containing:

`North, South, North, East, West, North`

The number of distinct values is four.

For a column with approximately uniform distribution, an equality predicate can be estimated using:

\[
Selectivity \approx \frac{1}{NDV}
\]

Where NDV represents the number of distinct values.

For 20 distinct values:

\[
Selectivity \approx \frac{1}{20}=0.05
\]

This approximation is less reliable when the distribution is highly skewed.

PostgreSQL represents `n_distinct` using either an absolute estimate or a negative fraction of the relation's row count.

### 3.3 Most Common Values

Most Common Values, commonly abbreviated as MCV, represent frequently occurring values.

For example:

| Region | Frequency |
|---|---:|
| North | 0.45 |
| South | 0.30 |
| East | 0.15 |
| West | 0.10 |

The equality predicate `region = 'North'` has an estimated selectivity of 0.45.

For a 10,000-row table:

\[
10,000 \times 0.45 = 4,500
\]

MCV statistics are especially useful for skewed distributions.

Without MCV information, a planner might incorrectly assume that values occur with approximately uniform frequency.

### 3.4 Histograms

Histograms represent the distribution of values across ranges.

They are particularly useful for estimating range predicates.

Examples:

- `amount > 25000`
- `customer_score BETWEEN 60 AND 90`
- `order_date < DATE '2025-06-01'`

A histogram divides the non-MCV distribution into ordered ranges.

The planner estimates the proportion of values falling within the requested range.

Histograms are not necessarily complete lists of every stored value. They are statistical representations designed to support estimation.

### 3.5 Correlation

PostgreSQL's column correlation statistic describes how closely the physical ordering of table rows corresponds to the ordering of values in a column.

Its approximate range is:

\[
-1 \leq correlation \leq 1
\]

| Correlation | Interpretation |
|---|---|
| Close to +1 | Physical and logical ordering are similar |
| Close to -1 | Physical and logical ordering are approximately reversed |
| Close to 0 | Little linear relationship between physical and logical ordering |

Correlation helps PostgreSQL estimate the cost of index access.

It is not the same as statistical dependence between two different columns.

## 4. Statistics Storage and Inspection

PostgreSQL exposes statistics through system catalogs and system views.

| Object | Purpose |
|---|---|
| `pg_class` | Relation-level information, including estimated rows and pages |
| `pg_statistic` | Internal column statistics |
| `pg_stats` | Readable representation of column statistics |
| `pg_stat_user_tables` | Table activity and ANALYZE information |
| `pg_stats_ext` | Readable extended statistics |
| `pg_statistic_ext` | Extended statistics definitions |
| `pg_stat_user_indexes` | Index usage statistics |

The `pg_stats` view is generally preferable for ordinary inspection.

Typical fields include:

- `null_frac`
- `n_distinct`
- `most_common_vals`
- `most_common_freqs`
- `histogram_bounds`
- `correlation`
- `avg_width`

Access to underlying statistics is subject to PostgreSQL permissions and visibility rules.

## 5. Statistics Targets

The statistics target controls the amount of detail PostgreSQL attempts to collect for a column.

A larger target can improve estimates for columns with complex or skewed distributions.

For example:

`ALTER TABLE customers ALTER COLUMN region SET STATISTICS 500;`

The setting influences the collection of statistics such as MCV lists and histograms.

| Target configuration | Typical implication |
|---|---|
| Low | Less detailed statistics and lower collection overhead |
| Default | General-purpose balance |
| High | More detailed statistics and potentially better estimates |
| Very high | Increased analysis work and statistics storage |

Increasing the target does not guarantee better query performance.

The appropriate target depends on data distribution, query patterns, table size, and maintenance overhead.

## 6. Selectivity Estimation

Selectivity is the estimated fraction of rows satisfying a predicate.

\[
Selectivity =
\frac{\text{Matching rows}}
{\text{Total rows}}
\]

The estimated cardinality is:

\[
EstimatedRows =
TableRows \times Selectivity
\]

Different predicate types require different estimation mechanisms.

| Predicate | Main statistical input |
|---|---|
| Equality | MCV and distinct count |
| Inequality | MCV and distinct count |
| Range | Histogram |
| IS NULL | Null fraction |
| IS NOT NULL | Null fraction |
| Multiple predicates | Individual selectivities and extended statistics |

### 6.1 Equality Estimation

Suppose a table has 20,000 rows.

A column contains 100 distinct values, and the requested value is not present in the MCV list.

Under a uniform-distribution approximation:

\[
Selectivity = \frac{1}{100}=0.01
\]

Estimated cardinality:

\[
20,000 \times 0.01=200
\]

If the value is present in the MCV list, its recorded frequency can provide a more appropriate estimate.

### 6.2 Range Estimation

For a numeric column, consider:

`WHERE amount > 25000`

The planner uses histogram boundaries and other available statistics to estimate how much of the distribution satisfies the condition.

A simple educational approximation is:

\[
Selectivity \approx
1-F(25000)
\]

Where \(F(x)\) is the estimated cumulative distribution function.

Actual PostgreSQL estimation is more sophisticated and can account for MCV values, histogram boundaries, and other available information.

### 6.3 Multiple Predicates

A simplified independence model estimates combined selectivity as:

\[
S(A \land B)=S(A)\times S(B)
\]

Suppose:

\[
S(A)=0.20
\]

\[
S(B)=0.10
\]

Then:

\[
S(A \land B)=0.02
\]

For 10,000 rows, the estimated cardinality is:

\[
10,000 \times 0.02=200
\]

This calculation assumes that the predicates are independent.

The assumption can produce substantial errors when columns are correlated.

## 7. Extended Statistics

Extended statistics provide additional information about relationships between columns.

They are useful when ordinary single-column statistics cannot accurately represent a data distribution.

PostgreSQL supports three important kinds.

### 7.1 Functional Dependencies

Dependencies describe how strongly one column determines another.

Consider:

| Region | Customer Type |
|---|---|
| North | Corporate |
| North | Corporate |
| South | Retail |
| South | Retail |
| East | Retail |
| East | Retail |

If every North customer is Corporate and every South customer is Retail, the columns exhibit a strong dependency.

A query combining these predicates may be poorly estimated using independent selectivities.

PostgreSQL can collect dependency statistics using:

`CREATE STATISTICS ... (dependencies)`

### 7.2 Multivariate Distinct Counts

Multivariate `ndistinct` statistics estimate the number of distinct combinations of multiple columns.

For example:

`(region, customer_type)`

This helps estimate grouping operations involving multiple columns.

It is especially useful for queries containing:

`GROUP BY region, customer_type`

### 7.3 Multivariate MCV

Multivariate MCV statistics record frequently occurring combinations of column values.

They can improve estimation when particular combinations occur much more frequently than others.

For example, Corporate customers may be concentrated in particular regions.

These statistics help the planner recognize the combined distribution instead of relying exclusively on independent column estimates.

### 7.4 Creating Extended Statistics

The PostgreSQL implementation creates three separate objects:

| Statistics object | Purpose |
|---|---|
| `customers_region_type_dependencies` | Column dependencies |
| `customers_region_type_ndistinct` | Distinct combinations |
| `customers_region_type_mcv` | Frequent combinations |

After creating extended statistics, ANALYZE must collect the relevant information.

## 8. Join Cardinality Estimation

Join cardinality estimates the number of rows produced by combining two relations.

For an equality join, a simplified educational formula is:

\[
JoinRows \approx
\frac{Rows(A)\times Rows(B)}
{\max(NDV(A),NDV(B))}
\]

Where:

- `Rows(A)` represents the first relation's row count.
- `Rows(B)` represents the second relation's row count.
- `NDV(A)` represents the distinct count of the first join column.
- `NDV(B)` represents the distinct count of the second join column.

Consider:

| Property | Customers | Orders |
|---|---:|---:|
| Rows | 1,000 | 5,000 |
| Distinct customer IDs | 1,000 | 1,000 |

The simplified estimated join cardinality is:

\[
\frac{1000\times5000}{1000}=5000
\]

Actual PostgreSQL join estimation considers more information, including uniqueness, null fractions, value distributions, constraints, and available statistics.

Accurate join estimates are important because they influence join order and join algorithm selection.

## 9. Query Planner and Cost Estimation

The PostgreSQL query planner evaluates alternative execution strategies.

Its objective is to choose a plan with a favorable estimated cost.

Possible strategies include:

- Sequential Scan
- Index Scan
- Index Only Scan
- Bitmap Heap Scan
- Nested Loop Join
- Hash Join
- Merge Join
- Sort
- Aggregate

The planner's cost model considers estimated resource consumption rather than measuring actual elapsed execution time during ordinary planning.

Important cost parameters include:

| Parameter | Purpose |
|---|---|
| `seq_page_cost` | Sequential page access cost |
| `random_page_cost` | Random page access cost |
| `cpu_tuple_cost` | Tuple processing cost |
| `cpu_index_tuple_cost` | Index tuple processing cost |
| `cpu_operator_cost` | Expression evaluation cost |
| `effective_cache_size` | Estimate of available filesystem and PostgreSQL cache |

These parameters influence cost calculations but do not directly improve statistics accuracy.

### 9.1 EXPLAIN

`EXPLAIN` displays the estimated execution plan.

It can reveal:

- Estimated rows.
- Estimated cost.
- Selected access method.
- Join strategy.
- Join order.
- Estimated width.

Example:

`EXPLAIN SELECT * FROM customers WHERE region = 'North';`

### 9.2 EXPLAIN ANALYZE

`EXPLAIN ANALYZE` executes the query and reports actual execution information.

It allows comparison between estimated and actual rows.

Example:

`EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE amount > 25000;`

Important fields include:

| Field | Meaning |
|---|---|
| Estimated rows | Planner prediction |
| Actual rows | Rows produced during execution |
| Loops | Number of node executions |
| Shared hit blocks | Blocks found in shared buffers |
| Shared read blocks | Blocks read into shared buffers |
| Planning Time | Time spent planning |
| Execution Time | Time spent executing |

EXPLAIN ANALYZE executes the statement. For data-modifying queries, execution can change stored data unless an appropriate transaction rollback strategy is used.

## 10. Measuring Estimation Accuracy

An estimated row count should be compared with the actual row count.

A useful metric is Q-error.

\[
QError =
\max\left(
\frac{EstimatedRows}{ActualRows},
\frac{ActualRows}{EstimatedRows}
\right)
\]

For calculations, zero values are commonly protected using a minimum denominator of one.

| Estimated rows | Actual rows | Q-error |
|---:|---:|---:|
| 100 | 100 | 1 |
| 200 | 100 | 2 |
| 50 | 100 | 2 |
| 1,000 | 100 | 10 |
| 100 | 1,000 | 10 |

A Q-error of 1 indicates a perfect estimate.

A high Q-error indicates a significant mismatch between predicted and observed cardinality.

Q-error is useful for comparing estimates across workloads because it measures multiplicative error.

It does not directly measure execution time or prove that an execution plan is inefficient.

## 11. Statistics Freshness

Statistics can become outdated when table contents change.

Consider the following sequence:

1. A table contains 10,000 rows.
2. ANALYZE collects statistics.
3. A bulk operation inserts another 100,000 rows.
4. The previous statistics no longer describe the full current data distribution accurately.
5. A subsequent query may be planned using outdated estimates.
6. A new ANALYZE refreshes the statistics.

PostgreSQL maintains activity information that helps determine when automatic statistics collection should occur.

Important fields include:

- `last_analyze`
- `last_autoanalyze`
- `n_live_tup`
- `n_mod_since_analyze`

Autovacuum can automatically trigger ANALYZE according to configured thresholds and relation activity.

Manual ANALYZE remains useful after significant bulk changes or when a query-planning problem requires an immediate statistics refresh.

## 12. Implementation Architecture

The six deliverables implement the same subject through distinct approaches.

| Deliverable | Engineering perspective | Main implementation |
|---|---|---|
| Python | Statistical simulation | Data tables, column collectors and planner |
| JavaScript | Event-driven statistics service | EventEmitter, asynchronous ANALYZE jobs and immutable results |
| C++17 | Performance-oriented estimation engine | STL containers, domain types and explicit state management |
| Java 17 | Enterprise service architecture | Records, service classes, concurrency and validation |
| PostgreSQL | Native relational implementation | Catalogs, ANALYZE, extended statistics, views and execution plans |
| README | Technical reference | Concepts, formulas, workflows and implementation decisions |

### 12.1 Python Implementation

The Python implementation models a relational table through `DataTable`.

`StatisticsCollector` calculates:

- Null fraction.
- Distinct-value count.
- Most Common Values.
- Histogram boundaries.
- Average width.
- Simplified ordering correlation.

`QueryPlanner` evaluates predicates and estimates result cardinality.

`ExtendedStatisticsCollector` records relationships between columns.

The implementation also demonstrates statistics invalidation after insertion.

An estimation request against stale statistics raises an exception rather than silently using an outdated snapshot.

### 12.2 JavaScript Implementation

The JavaScript implementation uses an event-driven architecture.

`StatisticsCollector` extends Node.js `EventEmitter`.

It emits events when statistics collection starts, completes, fails, or updates a table.

The asynchronous analysis interface uses Promises and `setImmediate`.

Statistics results are represented using immutable objects.

The implementation separates:

- Data storage.
- Statistics collection.
- Extended statistics.
- Predicate evaluation.
- Query planning.
- Reporting.

This structure is suitable for understanding how statistics services can participate in a larger application.

### 12.3 C++17 Implementation

The C++ implementation emphasizes explicit domain modeling and controlled resource usage.

It uses:

- `struct` for statistics records.
- `enum class` for operation types.
- `std::vector` for relational records.
- `std::map` for value frequencies.
- `std::optional` for NULL handling.
- STL algorithms for aggregation and filtering.
- Exceptions for invalid states.

The planner refuses to estimate queries when statistics are missing or stale.

The implementation separates numeric and textual column access, making the model's supported data types explicit.

Its estimation methods use standard-library containers without third-party dependencies.

### 12.4 Java 17 Implementation

The Java implementation follows an enterprise-oriented service design.

Its major components include:

- `DataTable`
- `StatisticsCollector`
- `ExtendedStatisticsService`
- `QueryPlanner`
- `StatisticsReport`

Records represent immutable data-transfer and statistics objects.

An executor service demonstrates concurrent ANALYZE operations on independent tables.

A version check prevents publication of statistics when the table changes during collection.

This is an educational concurrency model. Production systems also require carefully designed transaction and snapshot semantics.

### 12.5 PostgreSQL Implementation

The SQL implementation uses native PostgreSQL functionality.

It creates:

- A relational schema.
- Customer and order tables.
- Constraints and indexes.
- Workload records.
- Statistics collection commands.
- Extended statistics.
- Diagnostic views.
- A statistics validation function.
- Execution-plan demonstrations.
- A transactional workload.

It inspects actual PostgreSQL catalog information rather than relying exclusively on simulated statistics.

## 13. Performance Considerations

Statistics collection has its own resource costs.

| Consideration | Practical effect |
|---|---|
| Sampling | Reduces the work required compared with scanning every row |
| Statistics target | Controls the level of statistical detail |
| Table size | Influences collection and maintenance work |
| Column distribution | Affects estimation accuracy |
| Extended statistics | Improve estimates for selected multi-column relationships |
| Automatic ANALYZE | Reduces manual maintenance requirements |
| Excessive statistics targets | Increase collection and storage overhead |
| Frequent modifications | Can make previously collected statistics less representative |

Statistics should be collected with the actual workload in mind.

Increasing every column's statistics target indiscriminately can increase maintenance costs without producing meaningful query improvements.

## 14. Common Failure Modes

| Failure | Cause | Corrective action |
|---|---|---|
| Statistics unavailable | ANALYZE has not run | Execute ANALYZE |
| Incorrect equality estimate | Skewed value distribution | Inspect MCV information |
| Incorrect range estimate | Inadequate histogram detail | Review histogram and target |
| Poor multi-column estimate | Column dependencies | Create extended statistics |
| Incorrect join cardinality | Inaccurate join-column distributions | Analyze both relations and inspect join statistics |
| Unexpected sequential scan | Planner estimates favor sequential access | Inspect plan and cost assumptions |
| Stale statistics | Significant data modification | Run ANALYZE |
| High planning cost | Excessive query or planning complexity | Inspect query structure and planning overhead |
| Incorrect manual assumptions | Treating estimates as exact counts | Compare EXPLAIN ANALYZE results |

## 15. Practical SQL Workflows

### 15.1 Inspect Existing Statistics

The first diagnostic step is to inspect column statistics.

Relevant fields include:

- Null fraction.
- Distinct count.
- MCV values.
- MCV frequencies.
- Histogram boundaries.
- Correlation.

### 15.2 Refresh Statistics

Execute ANALYZE on the affected table.

For an individual table:

`ANALYZE customers;`

For a complete database, use the corresponding database-level maintenance operation.

### 15.3 Compare Estimated and Actual Rows

Use EXPLAIN to inspect planner predictions.

Use EXPLAIN ANALYZE to compare predictions with actual execution.

Pay particular attention to operations with substantial row-estimation errors.

### 15.4 Improve Multi-Column Estimates

When independent column statistics fail to describe a workload, create appropriate extended statistics.

For example, dependencies statistics can help when two customer attributes are strongly related.

Run ANALYZE after creating the statistics object.

### 15.5 Evaluate the Result

Repeat the original query-plan inspection.

Compare:

- Estimated rows.
- Actual rows.
- Join strategy.
- Execution time.
- Buffer activity.

An improved cardinality estimate is useful, but actual execution performance remains the final operational measure.

## 16. Security and Operational Considerations

Statistics are useful operational metadata, but they can reveal information about database contents.

Production deployments should consider:

- Restricting access to database system catalogs and monitoring views.
- Granting ANALYZE permissions according to operational responsibilities.
- Avoiding unrestricted access to diagnostic information.
- Monitoring expensive statistics collection.
- Avoiding unnecessary exposure of sensitive query parameters in logs.
- Reviewing execution plans before running expensive diagnostic queries.
- Applying appropriate transaction and backup controls during maintenance.

Statistics collection does not replace data integrity constraints, access controls, transaction isolation, or query security.

## 17. Limitations of the Implementations

The Python, JavaScript, C++17, and Java 17 implementations are educational statistical simulators.

They demonstrate important estimation concepts but do not reproduce PostgreSQL's complete internal optimizer.

Their simplified models have the following limitations:

- Histograms are constructed using sampled or in-memory values rather than PostgreSQL's internal sampling implementation.
- MCV selection is simplified.
- Range estimates use simplified distribution calculations.
- Combined predicate estimation generally assumes independence.
- Extended statistics are represented through simplified dependency and distinct-count models.
- Join estimation does not implement every PostgreSQL join-estimation rule.
- Cost calculations are illustrative rather than PostgreSQL's complete cost model.
- Concurrent analysis does not reproduce PostgreSQL MVCC and transaction-snapshot behavior.

The PostgreSQL implementation uses the database's actual ANALYZE commands, system catalogs, extended statistics, and EXPLAIN facilities.

The SQL health report uses an illustrative modification threshold. It is not an exact implementation of PostgreSQL's internal autovacuum scheduling algorithm.

## 18. Technical Relationship Diagram

The complete statistics workflow can be represented as:

Relational Tables
        |
        v
Data Distribution
        |
        v
ANALYZE
        |
        v
Statistics Collection
        |
        +----------------------+
        |                      |
        v                      v
Single-Column Statistics   Extended Statistics
        |                      |
        +-----------+----------+
                    |
                    v
             Selectivity Estimation
                    |
                    v
             Cardinality Estimation
                    |
                    v
              Cost Estimation
                    |
                    v
             Query Plan Selection
                    |
                    v
               Query Execution
                    |
                    v
          EXPLAIN ANALYZE Diagnostics
                    |
                    v
             Statistics Review

## 19. Important Technical Distinctions

| Concept | What it describes | What it does not mean |
|---|---|---|
| ANALYZE | Collection of planner statistics | Index creation |
| Planner statistics | Estimated data distribution | Exact table contents |
| Selectivity | Estimated fraction satisfying a predicate | Actual execution time |
| Cardinality | Number of rows in a relational result | Number of disk pages |
| MCV | Frequently occurring values | Complete value distribution |
| Histogram | Distribution across value ranges | Complete list of values |
| Correlation | Physical ordering versus column ordering | General dependency between columns |
| Extended statistics | Relationships across multiple columns | A replacement for all ordinary statistics |
| EXPLAIN | Estimated execution plan | Actual execution measurement |
| EXPLAIN ANALYZE | Execution and measured plan information | A guarantee that another execution will have identical performance |

The central distinction is that PostgreSQL statistics describe the data, cardinality estimation predicts query result sizes, and the cost-based planner uses those predictions to select execution strategies.
