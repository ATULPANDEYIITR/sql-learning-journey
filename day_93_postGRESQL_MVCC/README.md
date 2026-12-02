# PostgreSQL MVCC: Multi-Version Concurrency Control

## 1. Introduction

Multi-Version Concurrency Control (MVCC) is a database concurrency mechanism that allows transactions to access consistent versions of records without requiring every reader to wait for concurrent writers.

PostgreSQL uses MVCC to coordinate concurrent reads, inserts, updates, and deletes.

Instead of treating an update as a simple replacement of an existing record, PostgreSQL generally creates a new physical tuple version. Transaction identifiers and snapshot visibility rules determine which version a transaction can observe.

MVCC provides several important properties:

- Consistent transaction snapshots.
- Reduced reader-writer blocking.
- Concurrent access to database records.
- Transaction isolation.
- Controlled removal of obsolete tuple versions.
- Recovery from unsuccessful transactions.

The five implementations examine MVCC through simulation, asynchronous transaction processing, systems programming, enterprise domain modeling, and actual PostgreSQL database operations.

## 2. Core MVCC Terminology

### 2.1 Transaction Identifier

A transaction identifier (XID) identifies a database transaction.

PostgreSQL assigns transaction identifiers to transactions that require them. These identifiers help establish transaction ordering and determine tuple visibility.

For example:

| Transaction | XID | Operation |
|---|---:|---|
| T1 | 101 | Insert account |
| T2 | 102 | Read account |
| T3 | 103 | Update account |
| T4 | 104 | Delete account |

The numerical values are illustrative.

Transaction identifiers are not permanent application identifiers. PostgreSQL also has transaction ID wraparound considerations, and modern PostgreSQL exposes 64-bit transaction identifiers through relevant functions and data types.

### 2.2 Tuple Version

A tuple is a physical database row representation.

An MVCC update generally produces a new tuple version rather than immediately overwriting the old version.

Consider an account:

| Version | Balance | xmin | xmax |
|---|---:|---:|---:|
| V1 | 5,000 | 101 | 103 |
| V2 | 7,000 | 103 | 105 |
| V3 | 9,000 | 105 | NULL |

The versions represent successive logical states.

The original tuple remains relevant to transactions whose snapshots require the earlier version.

### 2.3 xmin

`xmin` identifies the transaction that inserted a tuple version.

For example:

`xmin = 103`

This means transaction 103 created that particular tuple version.

### 2.4 xmax

`xmax` represents the transaction identifier associated with deleting or superseding a tuple version.

For an updated tuple, the old version receives an `xmax` associated with the updating transaction.

A NULL value is used in the educational models to represent an absent deletion marker. PostgreSQL's actual system column is an XID, not a nullable application-level field.

An important distinction is that a nonzero `xmax` does not necessarily mean that a tuple is already invisible. The transaction status and the reader's snapshot must also be considered.

### 2.5 Snapshot

A snapshot represents the transaction visibility boundary used during query execution.

A snapshot records information about:

- The lower transaction boundary (`xmin`).
- The upper transaction boundary (`xmax`).
- Transactions in progress when the snapshot was established.

A transaction cannot automatically observe every transaction that commits after its snapshot is established.

### 2.6 ctid

`ctid` identifies the physical location of a tuple version within a relation.

It can change when a row is updated.

It must not be used as a permanent business identifier or substitute for a primary key.

## 3. Tuple Visibility

Tuple visibility determines whether a particular transaction can read a particular physical tuple version.

A simplified educational model uses the following rules.

**Insertion visibility**

A tuple is visible when:

- Its inserting transaction belongs to the current transaction, or
- Its inserting transaction committed before the snapshot and was not active when the snapshot was established.

**Deletion visibility**

A tuple remains visible when:

- It has no deletion marker, or
- Its deleting transaction is not visible to the current snapshot.

A tuple becomes invisible when its deleting transaction is visible to the current snapshot.

### 3.1 Visibility example

Suppose transaction T1 creates version V1.

T1 commits.

Transaction T2 establishes a snapshot and reads V1.

Transaction T3 subsequently updates the record and creates V2.

| Transaction | Snapshot | Visible version |
|---|---|---|
| T2 | Before T3 commits | V1 |
| T3 | Own transaction | V2 |
| T4 | After T3 commits | V2 |

T2 can continue reading V1 under Repeatable Read, while a new transaction can observe V2.

This is the central mechanism behind snapshot-based concurrency control.

## 4. Transaction Isolation Levels

PostgreSQL provides multiple transaction isolation levels.

The implementations focus on three important levels.

### 4.1 Read Committed

Read Committed is PostgreSQL's default isolation level.

Each SQL statement obtains a new snapshot.

Consequently, two SELECT statements inside one transaction can return different committed values.

Example:

| Event | Account balance |
|---|---:|
| Initial state | 5,000 |
| Transaction A reads | 5,000 |
| Transaction B updates and commits | 7,000 |
| Transaction A reads again | 7,000 |

The second SELECT can observe the newly committed update.

This behavior is useful for ordinary transactional workloads, although applications must account for non-repeatable reads.

### 4.2 Repeatable Read

PostgreSQL Repeatable Read uses snapshot isolation.

A transaction continues to use its established snapshot for ordinary queries.

Example:

| Event | Account balance |
|---|---:|
| Initial state | 5,000 |
| Transaction A establishes snapshot | 5,000 |
| Transaction B commits an update | 7,000 |
| Transaction A reads again | 5,000 |
| New transaction reads | 7,000 |

A transaction attempting to update a row changed by another transaction after its snapshot was established can receive a serialization failure.

PostgreSQL Repeatable Read prevents phantom reads in accordance with its implementation of the SQL isolation level, but it is not equivalent to full Serializable isolation.

### 4.3 Serializable

Serializable provides the strongest SQL transaction isolation level.

PostgreSQL uses Serializable Snapshot Isolation (SSI).

SSI tracks relevant read-write dependencies and detects dangerous dependency structures.

A transaction can be aborted when PostgreSQL determines that concurrent execution cannot be represented by an equivalent serial execution.

Applications should implement transaction retries for appropriate serialization failures.

| Isolation level | Snapshot behavior | Important consideration |
|---|---|---|
| Read Committed | New snapshot per statement | Non-repeatable reads |
| Repeatable Read | Transaction-level snapshot | Concurrent update failures |
| Serializable | Snapshot with dependency monitoring | Serialization retries |

## 5. PostgreSQL MVCC Architecture

The relationship between the main components can be represented as follows:

    Transaction begins
           |
           v
    Transaction receives XID
           |
           v
    Snapshot established
           |
           v
    SQL statement executes
           |
           v
    Tuple versions inspected
           |
           v
    xmin / xmax evaluated
           |
           v
    Transaction visibility checked
           |
           v
    Visible tuple returned
           |
           v
    Transaction commits or aborts
           |
           v
    Obsolete versions become vacuum candidates

PostgreSQL's implementation includes additional mechanisms such as transaction status storage, tuple locking, multitransaction identifiers, hint bits, and visibility maps.

The educational implementations model the core visibility behavior rather than reproducing every internal PostgreSQL storage mechanism.

## 6. UPDATE and DELETE Mechanics

### 6.1 UPDATE

An UPDATE generally creates a new tuple version.

For example:

Initial version:

| xmin | xmax | balance |
|---:|---:|---:|
| 101 | 0 | 5,000 |

After transaction 103 updates the record:

| xmin | xmax | balance |
|---:|---:|---:|
| 101 | 103 | 5,000 |
| 103 | 0 | 7,000 |

The old tuple is not immediately removed because an existing transaction snapshot might still require it.

PostgreSQL can use HOT (Heap-Only Tuple) updates under suitable conditions to reduce index maintenance when indexed columns remain unchanged and sufficient page space exists.

### 6.2 DELETE

A DELETE marks the old tuple version as deleted by the deleting transaction.

The physical tuple can remain in the table until it becomes safe to reclaim.

A transaction that aborts a deletion does not produce a committed logical deletion.

### 6.3 Rollback

Rollback changes transaction outcome rather than immediately rewriting every physical tuple.

Tuple versions associated with an aborted insertion are not visible as committed data.

Versions associated with unsuccessful transactions can subsequently become eligible for cleanup.

## 7. VACUUM and Dead Tuple Management

PostgreSQL retains old tuple versions when active transactions might still need them.

This creates obsolete or dead tuples.

VACUUM identifies and reclaims space associated with versions that are no longer required by any relevant snapshot.

### 7.1 Vacuum responsibilities

- Identify obsolete tuple versions.
- Respect the oldest relevant transaction horizon.
- Reclaim reusable storage space.
- Maintain visibility-related information.
- Support long-term database maintenance.

### 7.2 Vacuum limitations

VACUUM cannot safely remove tuple versions that are still required by active snapshots.

Long-running transactions can delay cleanup.

Replication slots and other database horizons can also prevent removal of obsolete data.

A high dead-tuple count can indicate:

- Frequent UPDATE operations.
- Frequent DELETE operations.
- Long-running transactions.
- Insufficient vacuum activity.
- An unsuitable autovacuum configuration.

VACUUM does not normally return all reclaimed storage to the operating system. It primarily makes space reusable within the relation.

VACUUM FULL has different behavior, requiring a table rewrite and stronger locking.

## 8. Python Implementation

File: `mvcc.py`

The Python implementation provides a complete in-memory MVCC simulation.

### Main components

| Component | Responsibility |
|---|---|
| `Snapshot` | Stores visibility boundaries |
| `Transaction` | Maintains transaction identity and state |
| `TupleVersion` | Represents a physical row version |
| `MVCCDatabase` | Coordinates storage and visibility |
| `IsolationLevel` | Defines transaction isolation |
| `TransactionStatus` | Tracks transaction outcomes |

### Implemented mechanisms

The database maintains:

- A transaction identifier counter.
- A transaction status dictionary.
- A mapping of logical keys to tuple-version chains.
- An active transaction registry.
- A physical version identifier.

Each update creates a new tuple version.

The previous version receives an `xmax` marker.

The visibility evaluator determines whether a tuple's insertion and deletion transactions are visible to the reader.

The `RLock` protects shared in-memory state during individual operations.

The `vacuum()` method calculates a cleanup horizon using active transactions.

### Important design decision

The Python implementation separates logical records from physical tuple versions.

This allows multiple physical versions of the same logical record to coexist.

It also makes transaction visibility independently testable.

The implementation is an educational simulation. It does not provide PostgreSQL's complete lock manager, crash recovery, WAL, SSI dependency tracking, or production-grade transaction durability.

## 9. JavaScript Implementation

File: `mvcc.js`

The JavaScript implementation uses Node.js event-driven programming to represent transaction activity.

### Main components

| Component | Responsibility |
|---|---|
| `EventBus` | Publishes transaction events |
| `Snapshot` | Stores immutable visibility metadata |
| `VersionedTable` | Manages tuple chains |
| `Transaction` | Performs transactional operations |
| `MVCCDatabase` | Coordinates transaction lifecycle |

### Event-driven behavior

The implementation publishes events for:

- Transaction creation.
- Tuple creation.
- Transaction completion.
- Vacuum completion.

These events separate transaction processing from operational reporting.

### Asynchronous execution

The application uses an asynchronous entry point and Promise-based error handling.

The storage operations are synchronous in this example. The use of an asynchronous entry point does not imply that the implementation provides real concurrent database transactions.

### State management

JavaScript Maps maintain:

- Transaction statuses.
- Active transaction records.
- Logical record versions.

Sets maintain active transaction identifiers and transaction write sets.

`structuredClone()` prevents returned record data from directly exposing internal mutable objects.

The implementation demonstrates optimistic conflict validation and transaction rollback.

## 10. C++17 Implementation

File: `mvcc.cpp`

The C++ implementation focuses on efficient storage and explicit control over tuple-version management.

### Main components

| Component | Responsibility |
|---|---|
| `Snapshot` | Transaction visibility |
| `Tuple` | Physical tuple metadata |
| `Transaction` | Transaction state and write tracking |
| `MVCCDatabase` | Version storage and evaluation |
| `Isolation` | Isolation configuration |
| `TxStatus` | Transaction outcome |

### Data structures

The implementation uses:

- `std::map` for deterministic logical-key ordering.
- `std::vector` for version chains.
- `std::set` for active transaction identifiers.
- `std::unordered_map` for transaction statuses.
- `std::find_if` for version identification.

A version chain allows the engine to inspect versions in reverse order and identify the newest visible version.

The design provides straightforward lookup and version-cleanup operations.

### Performance characteristics

Let:

- N represent the number of logical records.
- V represent the number of versions for a particular record.
- A represent the number of active transactions.

The principal operations have these approximate costs:

| Operation | Complexity |
|---|---|
| Ordered logical-key lookup | O(log N) |
| Version visibility scan | O(V) |
| Active transaction snapshot construction | O(A) |
| Version-chain cleanup | O(total stored versions) |

The C++ implementation uses no external dependencies and compiles under C++17.

It is a single-process simulation, not a replacement for PostgreSQL's concurrent storage engine.

## 11. Java 17 Implementation

File: `MVCCEnterprise.java`

The Java implementation models MVCC through an enterprise-oriented domain design.

### Domain components

- `Transaction`
- `Snapshot`
- `TupleVersion`
- `MVCCDatabase`
- `TransactionListener`
- `IsolationLevel`
- `TransactionState`

### Enterprise design decisions

**Explicit transaction states**

A transaction begins in ACTIVE state and can transition to COMMITTED or ABORTED.

Finished transactions cannot execute further operations.

**Immutable snapshots**

Snapshot metadata is constructed using immutable collection copies.

This prevents accidental modification of transaction visibility boundaries.

**Event notifications**

The transaction listener interface separates database state transitions from reporting.

**Version tracking**

Each physical version receives an independent version identifier.

The logical key remains unchanged across successive versions.

**Optimistic conflict detection**

The commit service validates the original version before accepting a write transaction.

This provides an educational model of concurrent write validation.

### Limitations

The Java implementation does not implement durable storage, distributed transaction coordination, PostgreSQL's full SSI mechanism, or a production-grade locking system.

## 12. PostgreSQL Implementation

File: `mvcc.sql`

Unlike the other four implementations, the PostgreSQL script uses the actual database engine.

It creates a dedicated schema called `mvcc_lab`.

### Database objects

| Object | Purpose |
|---|---|
| `accounts` | Transactional business records |
| `transaction_log` | Operation audit history |
| `account_version_report` | Tuple metadata reporting view |
| `audit_account_change()` | Audit trigger function |
| `get_account()` | Account retrieval function |
| `credit_account()` | Validated credit procedure |

### System columns

The SQL script inspects:

- `xmin`
- `xmax`
- `ctid`
- `tableoid`

It also uses transaction and snapshot functions:

- `txid_current()`
- `pg_current_xact_id()`
- `pg_current_snapshot()`
- `pg_snapshot_xmin()`
- `pg_snapshot_xmax()`
- `pg_snapshot_xip()`
- `pg_visible_in_snapshot()`

These functions provide direct visibility into PostgreSQL's transaction metadata.

### Actual concurrency experiments

The SQL script contains separate-session experiments for:

1. Read Committed.
2. Repeatable Read.
3. Concurrent write conflicts.
4. Serializable transactions.

These experiments require two independent database sessions because a single sequential SQL session cannot reproduce the required concurrent execution.

### Database integrity

The schema uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- B-tree indexes.
- Audit triggers.
- Transactional procedures.

The database rejects invalid account balances and unsupported account states.

The credit procedure validates its input and rejects missing or inactive accounts.

### Performance monitoring

The script queries `pg_stat_user_tables` and `pg_stat_activity` to inspect:

- Live tuple estimates.
- Dead tuple estimates.
- Insert, update, and delete statistics.
- Autovacuum activity.
- Transaction start times.
- Backend transaction identifiers.
- Backend snapshot horizons.

It also runs `EXPLAIN (ANALYZE, BUFFERS)` to examine query execution.

Statistics views are observational tools. Their estimates should not be interpreted as exact counts of currently visible tuple versions.

## 13. Distinctions Between the Five Implementations

| Implementation | Primary engineering perspective |
|---|---|
| Python | Algorithmic MVCC simulation |
| JavaScript | Event-driven transaction processing |
| C++17 | Version-chain storage and visibility evaluation |
| Java 17 | Enterprise transaction lifecycle |
| PostgreSQL | Actual database MVCC behavior |

All implementations model the same fundamental concepts but use different programming abstractions.

The Python version emphasizes readability and validation.

The JavaScript version emphasizes event notifications and structured transaction state.

The C++ version emphasizes explicit data structures and storage operations.

The Java version emphasizes domain types and controlled state transitions.

The PostgreSQL script demonstrates the actual behavior of a production relational database.

## 14. Edge Cases and Failure Conditions

### 14.1 Uncommitted insertion

A transaction inserts a tuple but has not committed.

Other transactions must not treat the tuple as a committed record.

### 14.2 Aborted insertion

A transaction inserts a tuple and subsequently aborts.

The inserted version must not become visible to other transactions.

### 14.3 Uncommitted deletion

A transaction marks a tuple for deletion but has not committed.

Other transactions with appropriate snapshots can continue seeing the previous committed version.

### 14.4 Concurrent updates

Two transactions attempt to update the same logical record.

The database must coordinate the updates and can reject conflicting operations.

### 14.5 Long-running transactions

A transaction retains an old snapshot.

The database may need to preserve older tuple versions until they are no longer required.

### 14.6 Transaction identifier wraparound

PostgreSQL transaction identifiers have finite-width representations in important internal mechanisms.

Vacuum and transaction freezing are essential to prevent transaction ID wraparound from compromising visibility correctness.

### 14.7 Vacuum interference

Aggressive or premature cleanup must not remove tuple versions needed by active transactions.

The oldest relevant cleanup horizon therefore matters.

## 15. Performance and Security Considerations

### Performance

MVCC improves concurrency by allowing readers and writers to operate with reduced blocking.

Its storage costs include:

- Additional tuple versions.
- Dead tuple accumulation.
- Visibility evaluation.
- Vacuum maintenance.
- Transaction metadata management.

Frequently updated tables require appropriate autovacuum monitoring and configuration.

Long-running transactions should be monitored because they can delay cleanup.

Indexes should be selected according to query patterns rather than added indiscriminately.

### Security

MVCC does not replace database authorization.

Production applications should use:

- Role-based access control.
- Least-privilege database roles.
- Parameterized SQL.
- Transaction boundaries.
- Appropriate isolation levels.
- Restricted access to transaction metadata and monitoring views.
- Secure application error handling.

Audit records should be protected from unauthorized modification.

Transaction isolation should be selected according to business consistency requirements.

## 16. Testing Strategy

The implementations include executable assertions and demonstrations.

The essential validation cases are:

| Test | Expected behavior |
|---|---|
| Initial insertion | New record becomes visible after commit |
| Concurrent update | New tuple version is created |
| Repeatable Read | Original snapshot remains stable |
| Read Committed | Later statements can observe committed updates |
| Rollback | Aborted insertion remains invisible |
| Delete | Record becomes invisible after committed deletion |
| Duplicate insertion | Rejected |
| Missing record update | Rejected |
| Invalid transaction state | Rejected |
| Vacuum | Obsolete versions become eligible for removal |

The Python, JavaScript, C++17, and Java 17 implementations include executable assertions for their principal scenarios.

The SQL implementation uses actual PostgreSQL operations, system metadata, constraints, and concurrent-session experiments.

## 17. Execution Requirements

| File | Requirement | Execution |
|---|---|---|
| Python | Python 3.10+ | `python mvcc.py` |
| JavaScript | Node.js 18+ | `node mvcc.js` |
| C++17 | C++17 compiler | `g++ -std=c++17 -O2 -Wall -Wextra -pedantic mvcc.cpp -o mvcc` |
| Java 17 | JDK 17 | `javac MVCCEnterprise.java` followed by `java MVCCEnterprise` |
| PostgreSQL | PostgreSQL 13+ | Execute `mvcc.sql` in a dedicated learning database |

## 18. Technical Scope and Limitations

The four application-language implementations are educational transaction engines.

They reproduce important MVCC concepts, but they do not implement every mechanism in PostgreSQL.

In particular, they do not fully reproduce:

- Write-ahead logging.
- Crash recovery.
- Buffer management.
- Heap page management.
- Index-level MVCC behavior.
- Tuple locking.
- MultiXact identifiers.
- Transaction ID freezing.
- Full Serializable Snapshot Isolation.
- Replication and recovery consistency.
- Production-grade concurrent transaction scheduling.

The PostgreSQL implementation provides the actual database behavior and should be treated as the authoritative implementation when examining PostgreSQL-specific MVCC semantics.

The distinction between a logical row, its physical tuple versions, a transaction snapshot, and the final visibility decision is fundamental to understanding PostgreSQL concurrency control.
