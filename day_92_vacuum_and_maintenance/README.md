# PostgreSQL VACUUM and Maintenance

## 1. Technical Scope

This project implements and examines PostgreSQL storage maintenance through five independent programming and database perspectives.

The principal subjects are:

- Multi-Version Concurrency Control (MVCC)
- Tuple version creation and invalidation
- Transaction visibility
- Dead tuple accumulation
- VACUUM
- VACUUM FULL
- VACUUM FREEZE
- ANALYZE
- VACUUM ANALYZE
- Autovacuum
- Transaction ID freezing
- Maintenance thresholds
- Query planner statistics
- Long-running transaction monitoring

The implementations use a simplified MVCC model for educational purposes. The PostgreSQL implementation uses actual database objects, statistics views, configuration parameters and maintenance statements.

## 2. Multi-Version Concurrency Control

### 2.1 Purpose

PostgreSQL uses Multi-Version Concurrency Control to allow concurrent transactions to read and modify database records without requiring every reader to block every writer.

Rather than immediately replacing an existing tuple during an update, PostgreSQL normally creates a new tuple version.

This allows transactions operating with different visibility snapshots to observe appropriate versions of the same logical record.

### 2.2 Tuple version structure

The principal transaction identifiers associated with tuple versions are:

| Attribute | Meaning |
|---|---|
| `xmin` | Transaction ID associated with tuple creation |
| `xmax` | Transaction ID associated with tuple deletion or replacement |
| `ctid` | Physical location identifier of a tuple version |
| `relfrozenxid` | Relation-level transaction ID freezing horizon |
| `xid` | Transaction identifier |

A simplified tuple lifecycle is:

    Transaction A inserts record
              |
              v
       Tuple Version 1
         xmin = A
         xmax = NULL
              |
              v
       Transaction B updates record
              |
              v
       Tuple Version 1
         xmin = A
         xmax = B
              |
              v
       Tuple Version 2
         xmin = B
         xmax = NULL
              |
              v
       Old version becomes removable
       when visibility requirements permit

The logical record remains available through its newer version while the older version can remain physically present.

### 2.3 Transaction visibility

A transaction does not automatically see every committed change made after its snapshot was established.

Visibility depends on transaction state and snapshot rules.

The implementations model the basic distinction between:

- Committed tuple creation.
- Uncommitted tuple creation.
- Aborted tuple creation.
- Committed deletion.
- Uncommitted deletion.
- Aborted deletion.
- Active transactions retaining older visibility requirements.

The Python, JavaScript, C++ and Java implementations use transaction identifiers and tuple-version collections to demonstrate these mechanisms.

Actual PostgreSQL uses more sophisticated snapshot structures, transaction status information, command identifiers and isolation-level rules.

## 3. Dead Tuples

A dead tuple is an obsolete tuple version that is no longer visible to relevant transactions.

Common causes include:

- UPDATE operations.
- DELETE operations.
- Aborted INSERT operations.
- Aborted UPDATE operations.
- Repeated modification of frequently updated records.

Consider an employee record:

| Operation | Salary | Tuple status |
|---|---:|---|
| Initial insertion | 50,000 | Current version |
| First update | 55,000 | Previous version becomes obsolete |
| Second update | 60,000 | Previous version becomes obsolete |
| Third update | 65,000 | Previous version becomes obsolete |

The current logical record contains the latest salary, but earlier physical tuple versions may remain until they can safely be reclaimed.

### 3.1 Why dead tuples accumulate

PostgreSQL cannot remove an obsolete version merely because a newer version exists.

An older active transaction might still require that version.

For this reason, cleanup depends on the visibility horizon, which is influenced by active transactions and other database-wide retention requirements.

Long-running transactions can therefore prevent VACUUM from reclaiming otherwise obsolete tuples.

### 3.2 Consequences

Excessive dead tuples can contribute to:

- Increased relation size.
- More disk I/O.
- Additional buffer usage.
- Increased scanning overhead.
- Reduced cache efficiency.
- Bloat in tables and indexes.
- Additional maintenance work.

Dead tuples are not equivalent to deleted logical records. They are physical tuple versions associated with PostgreSQL's concurrency and storage mechanisms.

## 4. VACUUM

### 4.1 Purpose

Standard VACUUM identifies removable dead tuples and makes their storage available for reuse within the relation.

Its primary responsibilities include:

- Removing tuples that are no longer potentially visible.
- Updating the visibility map.
- Updating the free space map.
- Supporting transaction ID freezing.
- Maintaining storage structures needed for efficient operation.

Standard VACUUM generally does not shrink the relation file or return its unused space to the operating system.

### 4.2 Basic operation

    Existing table
          |
          v
    Identify tuple versions
          |
          v
    Determine visibility
          |
          v
    Identify removable versions
          |
          v
    Reclaim eligible tuple storage
          |
          v
    Update maintenance metadata

The Python implementation provides a `vacuum()` method.

The JavaScript implementation provides asynchronous maintenance through `MVCCStore.maintenance()`.

The C++ implementation uses a vector of tuple versions and a visibility horizon.

The Java implementation uses explicit domain objects and a maintenance service.

### 4.3 VACUUM and active transactions

Consider two transactions:

| Transaction | Operation |
|---|---|
| Transaction A | Starts reading a record |
| Transaction B | Updates and commits that record |
| Transaction A | Continues using its earlier visibility requirements |

Transaction B creates a newer tuple version.

The previous version may still be needed by Transaction A.

VACUUM must respect the applicable cleanup horizon. It cannot reclaim a tuple version while doing so could violate transaction visibility.

After Transaction A completes, the cleanup horizon can advance and the obsolete version may become removable, subject to other database-wide retention requirements.

## 5. VACUUM FULL

VACUUM FULL is different from standard VACUUM.

| Characteristic | VACUUM | VACUUM FULL |
|---|---|---|
| Dead tuple cleanup | Yes | Yes |
| Rewrites relation | No | Yes |
| Returns disk space to operating system | Generally no | Yes, when space is reclaimed |
| Requires ACCESS EXCLUSIVE lock | No | Yes |
| Additional temporary disk space | Generally limited | Required |
| Operational disruption | Lower | Higher |

VACUUM FULL rewrites the table into a new physical representation.

It can substantially reduce the physical relation size, but its locking and disk-space requirements make it unsuitable as routine maintenance.

It is not interchangeable with ordinary VACUUM.

## 6. VACUUM FREEZE

PostgreSQL uses transaction IDs to identify transaction creation and modification events.

Transaction IDs have finite width. Transaction ID wraparound must be prevented to preserve correct transaction visibility.

Freezing allows sufficiently old tuple transaction identifiers to be treated as permanently committed for visibility purposes.

### 6.1 Purpose

VACUUM FREEZE performs aggressive freezing-related maintenance on eligible tuples.

Important related concepts include:

- Transaction ID age.
- `relfrozenxid`.
- `autovacuum_freeze_max_age`.
- `vacuum_freeze_min_age`.
- `vacuum_freeze_table_age`.
- Anti-wraparound autovacuum.

### 6.2 Why freezing matters

Without appropriate freezing, old transaction identifiers could eventually become ambiguous because of transaction ID wraparound.

PostgreSQL therefore performs transaction-age monitoring and automatic maintenance.

Anti-wraparound vacuuming is a database safety mechanism, not simply a response to excessive dead tuples.

The SQL implementation includes monitoring queries for relation transaction ID age.

The programming implementations provide a simplified freezing model based on transaction age.

Their `frozen` flags represent the concept rather than PostgreSQL's actual tuple-header and transaction visibility implementation.

## 7. ANALYZE

ANALYZE collects statistical information used by the PostgreSQL query planner.

It does not reclaim dead tuples.

Its purpose is to help the query planner estimate the cost of alternative execution plans.

Relevant statistics include:

- Estimated row counts.
- Column value distributions.
- Distinct-value estimates.
- Most common values.
- Histograms.
- Null fractions.
- Correlation estimates.

For example, consider:

    SELECT *
    FROM employees
    WHERE department = 'ENGINEERING';

The planner needs information about the distribution of values in `department` to estimate how many rows the condition will return.

Incorrect or outdated statistics can result in inefficient query plans.

### 7.1 ANALYZE and query planning

The following process illustrates the relationship:

    Data modification
          |
          v
    Column distributions change
          |
          v
    Existing statistics become outdated
          |
          v
    ANALYZE collects new statistics
          |
          v
    Query planner receives updated estimates
          |
          v
    Execution plans can use improved estimates

ANALYZE uses sampling rather than necessarily examining every row.

Consequently, collected statistics are estimates, not guaranteed exact inventories.

## 8. VACUUM ANALYZE

VACUUM ANALYZE combines two separate maintenance operations.

| Operation | Responsibility |
|---|---|
| VACUUM | Reclaims eligible dead tuple storage |
| ANALYZE | Collects planner statistics |
| VACUUM ANALYZE | Performs both operations |

This combination is useful following substantial data modifications.

It does not imply that every index, table and planner statistic is completely rebuilt.

## 9. Autovacuum

Autovacuum is PostgreSQL's automatic maintenance mechanism.

It performs background vacuuming and statistics collection based on configured thresholds and other maintenance requirements.

### 9.1 Basic update/delete threshold

A simplified vacuum threshold is:

`vacuum_threshold + vacuum_scale_factor × estimated_live_tuples`

For example:

| Parameter | Value |
|---|---:|
| Base vacuum threshold | 50 |
| Scale factor | 0.20 |
| Estimated live tuples | 1,000 |
| Calculated threshold | 250 |

A dead-tuple estimate above this threshold can make a table eligible for ordinary autovacuum.

The simplified formula is not a complete representation of PostgreSQL's scheduling logic.

### 9.2 Analyze threshold

A simplified analyze threshold is:

`analyze_threshold + analyze_scale_factor × estimated_live_tuples`

For example:

| Parameter | Value |
|---|---:|
| Base analyze threshold | 50 |
| Scale factor | 0.10 |
| Estimated live tuples | 1,000 |
| Calculated threshold | 150 |

The number of modifications since the last analysis influences whether automatic ANALYZE is needed.

### 9.3 Other autovacuum considerations

Actual PostgreSQL maintenance decisions also depend on:

- Insert-triggered vacuuming.
- Transaction ID age.
- Per-table storage parameters.
- Available autovacuum workers.
- Cost-based delay.
- Cost limits.
- Maintenance memory.
- Replication and logical decoding retention.
- Database activity and resource availability.

The JavaScript and C++ implementations expose policy objects to separate threshold calculation from maintenance execution.

## 10. Four-Program Implementation Design

### 10.1 Python: MVCC simulation

The Python implementation uses:

| Component | Responsibility |
|---|---|
| `Transaction` | Transaction state |
| `TupleVersion` | Individual tuple versions |
| `MVCCDatabase` | Transaction and table management |
| `TableStatistics` | Maintenance statistics |
| `VacuumReport` | Execution results |
| `MaintenanceScheduler` | Maintenance threshold decisions |

The main workflow demonstrates:

1. Inserting committed employee records.
2. Starting a long-running reader.
3. Updating records through a writer.
4. Comparing old and new transaction visibility.
5. Running VACUUM while the reader is active.
6. Completing the reader.
7. Running VACUUM again.
8. Performing ANALYZE.
9. Cleaning aborted insertions.
10. Evaluating automatic maintenance thresholds.

The implementation uses dictionaries for transaction and table lookup, with lists for tuple-version storage.

Its maintenance scan is linear in the number of tuple versions.

### 10.2 JavaScript: Event-driven maintenance

The JavaScript implementation provides a separate event-driven architecture.

Its principal components are:

| Component | Responsibility |
|---|---|
| `MVCCStore` | Tuple and transaction management |
| `Transaction` | Transaction state |
| `TupleVersion` | Version metadata |
| `AutovacuumPolicy` | Maintenance threshold evaluation |
| `MaintenanceCoordinator` | Asynchronous maintenance execution |
| `MaintenanceError` | Operational failures |

`EventEmitter` publishes events for:

- Transaction creation.
- Transaction commit.
- Transaction rollback.
- Tuple insertion.
- Tuple updates.
- Tuple deletion.
- Maintenance completion.
- Maintenance failure.

The coordinator prevents duplicate simultaneous maintenance requests for the same table within its own process.

This is an application-level coordination mechanism, not a substitute for PostgreSQL's internal maintenance locking and scheduling.

The implementation uses `Map` for indexed lookups and `Set` for tracking running maintenance operations.

### 10.3 C++17: Storage maintenance engine

The C++ implementation emphasizes explicit data structures and deterministic processing.

Its principal structures are:

- `Transaction`.
- `TupleVersion`.
- `TableStatistics`.
- `VacuumReport`.
- `PolicyDecision`.

The `MVCCDatabase` class owns the transaction registry and tuple-version collections.

The `AutovacuumPolicy` class isolates threshold evaluation.

The implementation uses:

- `unordered_map` for transaction and table lookup.
- `vector` for tuple storage.
- `optional` for nullable deletion transaction identifiers.
- `set` for distinct-value statistics.
- STL algorithms for filtering and aggregation.

VACUUM constructs a survivor collection and swaps it into the table.

This approach makes tuple reclamation explicit, with an \(O(n)\) maintenance scan and additional memory proportional to surviving tuples.

### 10.4 Java 17: Enterprise maintenance services

The Java implementation uses explicit domain types and a service-oriented design.

Its principal types are:

| Type | Responsibility |
|---|---|
| `Transaction` | Transaction lifecycle |
| `TupleVersion` | Version metadata |
| `TupleSnapshot` | Immutable tuple representation |
| `TableStatistics` | Table maintenance state |
| `MVCCStore` | Transaction and storage operations |
| `AutovacuumPolicy` | Maintenance rules |
| `MaintenanceService` | Execution coordination |
| `VacuumReport` | Immutable execution result |
| `AnalysisReport` | Immutable statistics report |

Java records provide immutable report and snapshot objects.

The maintenance service coordinates operation selection and rejects duplicate operations for the same table within its service instance.

The implementation separates storage behavior, maintenance policy and operational execution.

## 11. PostgreSQL Database Implementation

The SQL script creates the `maintenance_lab` schema.

Its principal database objects are:

| Object | Purpose |
|---|---|
| `repositories` | Repository ownership information |
| `maintenance_targets` | Per-table maintenance configuration |
| `employees` | Employee business records |
| `mvcc_orders` | Order records for tuple-version experiments |
| `maintenance_audit` | Maintenance execution history |
| `update_modified_timestamp()` | Timestamp-maintenance trigger function |
| `vacuum_policy_evaluation` | Maintenance threshold view |
| `maintenance_health_report` | Table health reporting view |
| `record_maintenance()` | Auditing function |
| `evaluate_vacuum_eligibility()` | Eligibility function |
| `log_maintenance_decision()` | Maintenance logging procedure |

### 11.1 Referential integrity

`maintenance_targets.repository_id` references `repositories.repository_id`.

`maintenance_audit.target_id` references `maintenance_targets.target_id`.

These relationships prevent maintenance configuration and audit records from referring to nonexistent parent records.

### 11.2 Data validation

The schema uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Not-null constraints.
- JSONB validation through structured storage.
- Trigger-based timestamp maintenance.

The audit table also validates execution status and operation type.

### 11.3 Database statistics

The SQL implementation reads from PostgreSQL's `pg_stat_user_tables`.

Important fields include:

| Field | Meaning |
|---|---|
| `n_live_tup` | Estimated live tuple count |
| `n_dead_tup` | Estimated dead tuple count |
| `n_tup_ins` | Inserted tuple count |
| `n_tup_upd` | Updated tuple count |
| `n_tup_del` | Deleted tuple count |
| `last_vacuum` | Last manual VACUUM |
| `last_autovacuum` | Last automatic VACUUM |
| `last_analyze` | Last manual ANALYZE |
| `last_autoanalyze` | Last automatic ANALYZE |

These statistics are estimates and must not be treated as exact physical tuple counts.

### 11.4 Storage monitoring

The script uses:

- `pg_relation_size()`
- `pg_indexes_size()`
- `pg_total_relation_size()`
- `pg_size_pretty()`

These functions distinguish table storage, index storage and combined relation storage.

### 11.5 Transaction monitoring

`pg_stat_activity` provides visibility into running transactions.

Important fields include:

- `pid`
- `usename`
- `application_name`
- `state`
- `xact_start`
- `backend_xid`
- `backend_xmin`
- `wait_event_type`
- `wait_event`

Long-running transactions should be investigated when they prevent cleanup horizons from advancing.

### 11.6 Transaction ID age monitoring

The SQL implementation uses:

`age(relfrozenxid)`

This measures the transaction ID age associated with a relation's freezing horizon.

The monitoring query compares this age against the configured `autovacuum_freeze_max_age`.

Transaction ID wraparound protection requires continuous operational monitoring.

## 12. Important Operational Distinctions

| Mechanism | Main responsibility | Removes dead tuples |
|---|---|---|
| MVCC | Transaction visibility and concurrency | No |
| VACUUM | Reclaim eligible obsolete tuple storage | Yes |
| VACUUM FULL | Rewrite relation and reclaim physical space | Yes |
| VACUUM FREEZE | Aggressive tuple freezing | As part of vacuuming |
| ANALYZE | Collect query planner statistics | No |
| VACUUM ANALYZE | Combine vacuuming and statistics collection | Yes |
| Autovacuum | Schedule automatic maintenance | Yes, when vacuuming is performed |

These operations address different database requirements and should not be treated as interchangeable.

## 13. Edge Cases and Failure Conditions

### 13.1 Long-running transactions

A long-running transaction can prevent dead tuple reclamation.

The correct response is to investigate the transaction and its retention requirements rather than repeatedly executing VACUUM without addressing the underlying condition.

### 13.2 Aborted transactions

Aborted insertions do not become visible committed records.

Their physical tuple versions can be reclaimed when safe.

### 13.3 Uncommitted deletions

An uncommitted deletion must not make an existing tuple invisible to other transactions.

The simulation explicitly models this distinction.

### 13.4 Empty tables

ANALYZE and maintenance reporting must handle tables without records.

The implementations avoid division-by-zero errors and return valid empty-table statistics.

### 13.5 Transaction ID wraparound

Ordinary dead-tuple thresholds are not sufficient for wraparound protection.

Transaction ID freezing and anti-wraparound autovacuum have independent operational importance.

### 13.6 Concurrent maintenance

The application implementations use maintenance coordination to reject duplicate operations within their respective service instances.

PostgreSQL performs its own locking and maintenance coordination.

### 13.7 Physical bloat

Standard VACUUM generally makes storage reusable inside a relation.

It does not guarantee a reduction in the relation's physical file size.

VACUUM FULL can reclaim physical space through a rewrite, but its locking and temporary storage requirements must be considered.

## 14. Performance and Security Considerations

### Performance

- Monitor dead tuple accumulation and relation growth.
- Investigate long-running transactions.
- Configure autovacuum for individual high-churn tables when necessary.
- Monitor maintenance worker availability.
- Avoid unnecessary VACUUM FULL operations.
- Collect planner statistics after substantial data modifications.
- Monitor index growth separately from table growth.
- Consider maintenance cost limits and memory settings.
- Account for replication slots and other retention mechanisms.

### Security

- Execute maintenance operations with appropriate database privileges.
- Restrict access to operational audit records.
- Avoid exposing sensitive SQL statements through monitoring interfaces.
- Validate dynamically supplied relation names.
- Use parameterized queries for application-level database access.
- Apply least-privilege permissions to maintenance automation.
- Review privileged maintenance operations before execution.

## 15. Execution

### Python

Run:

`python vacuum.py`

The script uses only the Python standard library.

### JavaScript

Run:

`node vacuum.js`

The implementation requires Node.js 18 or newer.

### C++17

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic vacuum.cpp -o vacuum`

Run:

`./vacuum`

### Java 17

Compile:

`javac VacuumMaintenance.java`

Run:

`java VacuumMaintenance`

### PostgreSQL

Execute the SQL script against a PostgreSQL database using a role with sufficient schema creation and maintenance privileges.

The actual VACUUM statements must execute outside explicit transaction blocks.

The SQL script creates its own demonstration schema and sample records.

## 16. Implementation Limitations

The four application implementations are educational MVCC simulations, not PostgreSQL storage engines.

They do not reproduce:

- PostgreSQL heap page structures.
- Actual transaction snapshots.
- Command identifiers.
- Commit-log internals.
- Multixact management.
- Visibility-map page-level behavior.
- Free-space-map internals.
- HOT updates.
- Index tuple cleanup.
- TOAST storage.
- Parallel vacuum workers.
- Replication-slot retention.
- PostgreSQL's complete anti-wraparound mechanisms.
- Actual transaction ID freezing.

Their visibility-horizon models illustrate the central relationship between transaction lifetime and dead tuple reclamation.

The PostgreSQL implementation operates on real database relations and reads actual PostgreSQL statistics, but its policy evaluation is a simplified operational model rather than a replacement for the built-in autovacuum scheduler.

The distinction between the simulated models and actual PostgreSQL internals is essential when interpreting the results.
