# PostgreSQL System Catalogs: pg_catalog, Metadata, Table Information and Index Information

## 1. Technical Scope

PostgreSQL System Catalogs are the internal relational structures that store information about a PostgreSQL database itself.

They describe database objects, including:

- Databases and schemas
- Tables and partitioned tables
- Views and materialized views
- Columns and data types
- Indexes and access methods
- Constraints and relationships
- Sequences and ownership
- Functions and operators
- Object dependencies
- Permissions and role relationships
- Query planner statistics

PostgreSQL exposes much of this information through the `pg_catalog` schema.

System catalogs make it possible to inspect database structure programmatically without relying on manually maintained documentation.

The five implementations approach this subject from different engineering perspectives:

| Implementation | Primary responsibility |
|---|---|
| Python | Database catalog inspection and JSON reporting |
| JavaScript | Asynchronous catalog inspection and event-driven reporting |
| C++17 | Metadata validation and catalog consistency analysis |
| Java 17 | Enterprise metadata repository and auditing |
| PostgreSQL | Actual system catalog queries, reporting views and functions |

## 2. Understanding pg_catalog

`pg_catalog` is a PostgreSQL system schema containing internal catalog relations and supporting objects.

It is normally available through PostgreSQL's search path. Explicitly qualifying catalog names with `pg_catalog` makes queries clearer and reduces ambiguity.

For example:

- `pg_catalog.pg_class`
- `pg_catalog.pg_namespace`
- `pg_catalog.pg_attribute`
- `pg_catalog.pg_index`
- `pg_catalog.pg_constraint`
- `pg_catalog.pg_type`
- `pg_catalog.pg_database`
- `pg_catalog.pg_roles`
- `pg_catalog.pg_depend`
- `pg_catalog.pg_am`

System catalogs are not simply a collection of configuration tables. They represent the database's internal object model.

### 2.1 Important system catalogs

| Catalog | Purpose | Important information |
|---|---|---|
| `pg_namespace` | Schema information | Schema names and owners |
| `pg_class` | Relation information | Tables, indexes, views and sequences |
| `pg_attribute` | Column information | Names, positions, types and nullability |
| `pg_type` | Data type information | Type OIDs, categories and definitions |
| `pg_index` | Index relationships | Uniqueness, validity and indexed relations |
| `pg_constraint` | Constraints | Primary keys, foreign keys, checks and unique constraints |
| `pg_attrdef` | Column defaults | Default and generated expressions |
| `pg_am` | Access methods | B-tree, Hash, GiST, GIN and BRIN |
| `pg_depend` | Dependencies | Relationships between database objects |
| `pg_database` | Database information | Database properties and ownership |
| `pg_roles` | Role information | Roles, attributes and privileges |
| `pg_stats` | Planner statistics | Null fractions, distinct estimates and histograms |

## 3. PostgreSQL Object Metadata

### 3.1 OIDs

An Object Identifier (OID) is a PostgreSQL identifier used to reference database objects internally.

For example, `pg_class.oid` identifies a relation within the database.

A relation can be connected to its schema through `relnamespace`.

The relationship is:

`pg_namespace.oid = pg_class.relnamespace`

The OID can then be used to connect a relation with its attributes, indexes and constraints.

OIDs are internal identifiers. Applications should not assume that an OID remains stable across database recreation, migration or dump-and-restore operations.

### 3.2 pg_namespace

`pg_namespace` describes schemas.

A schema is a logical namespace containing database objects.

Important fields include:

| Field | Meaning |
|---|---|
| `oid` | Schema identifier |
| `nspname` | Schema name |
| `nspowner` | Owner role identifier |

Schemas support logical separation between application components, reporting objects and administrative objects.

### 3.3 pg_class

Despite its name, `pg_class` contains information about multiple kinds of database relations and relation-like objects.

The `relkind` field classifies objects.

| relkind | Object |
|---|---|
| `r` | Ordinary table |
| `p` | Partitioned table |
| `v` | View |
| `m` | Materialized view |
| `i` | Index |
| `I` | Partitioned index |
| `S` | Sequence |
| `f` | Foreign table |
| `c` | Composite type |
| `t` | TOAST table |

Other important fields include:

- `relname`: object name
- `relnamespace`: containing schema OID
- `relowner`: owner role OID
- `relpersistence`: persistence classification
- `reltuples`: estimated row count
- `relpages`: estimated page count
- `relhasindex`: indicates whether the relation has indexes

The `reltuples` value is an estimate maintained by PostgreSQL's statistics and maintenance processes. It is not equivalent to an exact `COUNT(*)`.

## 4. Table and Column Information

### 4.1 pg_attribute

`pg_attribute` stores attributes associated with relations.

For ordinary tables, these attributes represent columns.

Important fields:

| Field | Meaning |
|---|---|
| `attrelid` | Relation OID |
| `attname` | Column name |
| `atttypid` | Data type OID |
| `atttypmod` | Type modifier |
| `attnum` | Column position |
| `attnotnull` | NOT NULL property |
| `attidentity` | Identity-column classification |
| `attgenerated` | Generated-column classification |
| `attisdropped` | Whether the attribute was dropped |

A critical implementation detail is that dropped columns can remain represented in catalog metadata.

Consequently, metadata queries should normally include:

`attnum > 0 AND NOT attisdropped`

System attributes such as `ctid`, `xmin` and `xmax` are different from ordinary user-defined columns.

### 4.2 pg_type

`pg_type` describes PostgreSQL data types.

It includes built-in types and user-defined types.

Examples include:

- `integer`
- `bigint`
- `numeric`
- `text`
- `boolean`
- `timestamp with time zone`
- Arrays
- Enumerated types
- Composite types
- Domains

The relationship between `pg_attribute` and `pg_type` allows column metadata to be translated from type OIDs into understandable type names.

The PostgreSQL function `format_type()` is particularly useful:

`format_type(atttypid, atttypmod)`

It provides a formatted representation of a column's data type.

### 4.3 pg_attrdef

`pg_attrdef` stores default expressions associated with table attributes.

It can be connected to `pg_attribute` through:

- `adrelid`
- `adnum`

The `pg_get_expr()` function converts stored expressions into readable SQL representations.

Default expressions and generated-column expressions are important when reconstructing table definitions.

## 5. Index Information

An index is a database structure that supports efficient retrieval of rows.

PostgreSQL maintains index metadata in `pg_index`, while the index relation itself is represented in `pg_class`.

### 5.1 pg_index

Important fields include:

| Field | Meaning |
|---|---|
| `indexrelid` | Index relation OID |
| `indrelid` | Indexed table OID |
| `indisunique` | Whether the index enforces uniqueness |
| `indisprimary` | Whether it represents a primary-key index |
| `indisexclusion` | Whether it supports an exclusion constraint |
| `indisvalid` | Whether the index is valid for query planning |
| `indisready` | Whether the index is ready for inserts and updates |
| `indislive` | Whether the index is considered live |
| `indnkeyatts` | Number of key attributes |
| `indnatts` | Total number of indexed attributes |

An important distinction exists between index existence and index validity.

An index can exist in the catalog but not be valid for query planning.

This is particularly relevant when an index operation fails or when concurrent index creation is interrupted.

### 5.2 Index access methods

PostgreSQL supports multiple index access methods.

| Method | Typical application |
|---|---|
| B-tree | Equality, ordering and range comparisons |
| Hash | Equality comparisons |
| GiST | Generalized search structures and specialized operators |
| GIN | Arrays, JSONB and full-text search |
| BRIN | Large physically correlated datasets |

The `pg_am` catalog describes access methods.

The access method is distinct from the indexed columns and index definition.

### 5.3 Index definition

The function `pg_get_indexdef()` reconstructs a readable index definition.

For example, it can provide information equivalent to:

`CREATE INDEX ... USING btree (...)`

This is useful for:

- Schema inspection
- Database documentation
- Migration verification
- Index audits
- Performance investigations

An index definition should be evaluated together with its validity, uniqueness, access method, predicate and size.

### 5.4 Partial and composite indexes

A composite index contains multiple indexed attributes.

For example, an index on `(customer_id, created_at)` can support queries involving customer identification and date ordering.

A partial index contains only rows satisfying a specified predicate.

The predicate is represented in `pg_index.indpred`.

These distinctions matter because two indexes on the same table can have very different query-planning characteristics.

## 6. Constraints and Relationships

`pg_constraint` stores relational constraint metadata.

The principal constraint classifications are:

| contype | Meaning |
|---|---|
| `p` | Primary key |
| `f` | Foreign key |
| `u` | Unique |
| `c` | Check |
| `x` | Exclusion |
| `n` | Not-null constraint in supported PostgreSQL versions |

Important fields include:

- `conname`
- `contype`
- `conrelid`
- `confrelid`
- `conindid`
- `convalidated`
- `condeferrable`
- `condeferred`

The `convalidated` field is important when examining constraints introduced using `NOT VALID`.

A constraint can exist without having been validated against all existing rows.

`pg_get_constraintdef()` reconstructs the constraint definition.

A foreign-key relationship can also be investigated through the referencing and referenced relation identifiers.

Constraints and indexes are related but not interchangeable.

A primary key requires uniqueness and non-null values, and PostgreSQL creates or uses a supporting unique index. A regular index does not automatically create a primary-key constraint.

## 7. Object Dependencies

PostgreSQL records object dependencies in `pg_depend`.

Dependencies are relevant to:

- Views
- Functions
- Types
- Tables
- Constraints
- Sequences
- Extensions

Dependency information helps PostgreSQL determine whether an object can be dropped and what other objects may be affected.

The dependency type indicates the nature of the relationship.

An important practical application is understanding why a database object cannot be dropped independently.

Dependency inspection should be interpreted carefully because not all dependencies involve ordinary relations. Catalog objects can reference functions, types, operators and other object classes.

## 8. Planner Statistics

PostgreSQL query planning depends on statistics.

The `pg_stats` view provides information used by the query planner.

Important attributes include:

| Attribute | Meaning |
|---|---|
| `null_frac` | Estimated fraction of null values |
| `n_distinct` | Estimated number of distinct values |
| `most_common_vals` | Frequently occurring values |
| `most_common_freqs` | Frequencies of common values |
| `histogram_bounds` | Distribution boundaries |
| `correlation` | Correlation between logical value order and physical row order |

Statistics are important for estimating query costs and selecting execution plans.

The `ANALYZE` command collects or updates planner statistics.

A distinction must be maintained between:

- Catalog metadata describing database structure
- Planner statistics describing estimated data distributions
- Actual application records stored in tables

These are related but serve different purposes.

## 9. Python Implementation

The Python implementation is an operational PostgreSQL inspection utility.

It uses the PostgreSQL `psql` command-line client through the standard-library `subprocess` module.

### Main components

| Component | Responsibility |
|---|---|
| `ConnectionConfig` | Connection parameter validation |
| `TableMetadata` | Structured relation metadata |
| `CatalogReport` | Consolidated schema report |
| `PostgreSQLCatalogExplorer` | Catalog query execution |
| `execute_json()` | PostgreSQL JSON retrieval |
| `inspect_schema()` | Schema and relation inspection |
| `database_statistics()` | Database-level reporting |
| `find_indexes()` | Index discovery |
| `find_large_tables()` | Relation-size ranking |
| `save_json()` | Atomic JSON report creation |

### Workflow

The script performs the following operations:

1. Validates database connection parameters.
2. Locates the PostgreSQL client.
3. Executes catalog queries.
4. Retrieves schema metadata.
5. Collects table columns and data types.
6. Inspects indexes and constraints.
7. Produces structured JSON metadata.
8. Identifies large relations.
9. Optionally saves the report.

### Engineering decisions

The script uses JSON construction inside PostgreSQL instead of relying on tab-delimited parsing.

This avoids ambiguity when metadata values contain commas, tabs or special characters.

Schema values are escaped as SQL string literals. This protects the query from straightforward SQL injection through schema-name input.

The report file is written to a temporary file before being atomically replaced.

### Limitations

The Python implementation requires `psql` and a database connection.

It does not implement the PostgreSQL wire protocol.

Database permissions influence the metadata visible to the executing role.

The row estimates are not exact row counts.

## 10. JavaScript Implementation

The JavaScript implementation focuses on asynchronous database inspection and event-driven execution.

It uses Node.js standard-library modules.

### Main components

| Component | Responsibility |
|---|---|
| `CatalogRequest` | Immutable request configuration |
| `PsqlExecutor` | Asynchronous PostgreSQL command execution |
| `CatalogExplorer` | Catalog inspection service |
| `EventEmitter` | Inspection lifecycle events |
| `validateReport()` | Metadata consistency checks |
| `retry()` | Bounded retry with exponential backoff |
| `saveReport()` | JSON report persistence |

### Event-driven workflow

The explorer publishes three events:

- `inspectionStarted`
- `inspectionCompleted`
- `inspectionFailed`

This separates database operations from reporting and monitoring.

An application can subscribe to these events without modifying the inspection service.

### Asynchronous execution

The `spawn()` API runs the PostgreSQL client without blocking the main event loop.

The implementation also includes:

- Query timeout handling
- Standard output and error collection
- JSON parsing
- Output-size limits
- Process failure detection
- Bounded retry behavior

Retries should be used carefully. They are appropriate for transient connection failures but should not be used indiscriminately for permanent SQL errors.

## 11. C++17 Implementation

The C++ implementation provides a repository-independent catalog metadata validation engine.

It models catalog snapshots rather than implementing a PostgreSQL client.

### Domain model

| Structure | Responsibility |
|---|---|
| `Column` | Column metadata |
| `Index` | Index characteristics |
| `Constraint` | Constraint definition and validation |
| `Relation` | Complete relation representation |
| `Finding` | Catalog audit result |
| `CatalogSnapshot` | Metadata repository |
| `CatalogReport` | Metadata presentation |

### Validation mechanisms

The engine validates:

- Schema and relation identifiers
- Duplicate relation names
- Duplicate column names
- Column positions
- Index references
- Primary-index uniqueness
- Index validity and readiness
- Constraint validation state

The implementation uses `std::vector` for relation storage and `std::set` for uniqueness checks.

`std::optional` distinguishes a missing relation from an existing relation.

### Audit behavior

The audit engine detects:

- Invalid indexes
- Indexes that are not ready
- Unvalidated constraints
- Tables without declared primary keys
- Unavailable planner row estimates

The implementation is useful for analyzing exported metadata snapshots, validating metadata transformation pipelines and testing catalog governance logic.

### Architectural limitation

The C++ program does not connect directly to PostgreSQL.

Its sample metadata is deliberately separated from actual PostgreSQL catalog retrieval.

A production integration would need a database connectivity layer or a metadata export mechanism.

## 12. Java 17 Implementation

The Java implementation models an enterprise metadata repository and catalog auditing service.

It emphasizes domain integrity, immutable records and service separation.

### Enterprise domain types

The implementation uses Java 17 records for:

- `ColumnMetadata`
- `IndexMetadata`
- `ConstraintMetadata`
- `RelationMetadata`
- `AuditFinding`

Records provide concise immutable data structures.

Lists are copied using `List.copyOf()` to prevent external modification of stored metadata collections.

### Service architecture

`MetadataRepository` defines the metadata storage interface.

`InMemoryMetadataRepository` implements that interface.

`CatalogAuditService` evaluates metadata consistency.

`CatalogReportingService` generates object reports and ranks relations by storage size.

The separation between repository, audit and reporting services makes the architecture easier to test and extend.

### Validation rules

The domain model enforces:

- Required relation identifiers
- Valid relation statistics
- Unique column names
- Unique column positions
- Unique index names
- Valid index-column references
- Primary-index uniqueness

### Practical application

This structure can serve as the domain layer of a larger database governance platform.

An alternative repository implementation could retrieve metadata directly from PostgreSQL.

The in-memory repository is intentionally used to demonstrate the domain architecture independently of database connectivity.

## 13. PostgreSQL Implementation

The SQL implementation is the primary source of actual PostgreSQL metadata.

It creates sample business objects and an isolated `catalog_lab` schema.

### Sample database objects

| Object | Type | Purpose |
|---|---|---|
| `business.customers` | Table | Customer records |
| `business.orders` | Table | Transaction records |
| `business.audit_events` | Table | Audit events |
| `business.order_archive` | Table | Archive structure |
| `business.customer_order_summary` | View | Aggregated customer information |
| `business.monthly_sales` | Materialized view | Monthly sales aggregation |

The sample tables include primary keys, foreign keys, unique constraints, check constraints, defaults and indexes.

### Metadata views

| View | Source catalog |
|---|---|
| `catalog_lab.relation_metadata` | `pg_class`, `pg_namespace` |
| `catalog_lab.column_metadata` | `pg_attribute`, `pg_attrdef` |
| `catalog_lab.index_metadata` | `pg_index`, `pg_class`, `pg_am` |
| `catalog_lab.constraint_metadata` | `pg_constraint` |
| `catalog_lab.database_statistics` | Database functions and system catalogs |
| `catalog_lab.column_statistics` | `pg_stats` |
| `catalog_lab.object_dependencies` | `pg_depend` |

These views provide reusable reporting interfaces.

### Functions

The script defines three principal reporting functions:

**inspect_schema()**

Returns JSONB describing database objects in a specified schema.

**inspect_table()**

Returns a structured description of a relation, including columns, indexes and constraints.

**index_health_report()**

Evaluates index validity and readiness.

These functions use catalog metadata rather than querying application table contents to reconstruct structural information.

### Transactions

The script executes its DDL and sample-data operations within a transaction.

The audit-event example demonstrates a savepoint.

A failed statement can be rolled back to a savepoint without necessarily discarding all earlier transactional work.

## 14. Integrated Metadata Inspection Workflow

The implementations collectively demonstrate the following inspection sequence:

    PostgreSQL Database
           |
           v
       pg_catalog
           |
           +---- pg_namespace
           |
           +---- pg_class
           |
           +---- pg_attribute
           |
           +---- pg_type
           |
           +---- pg_index
           |
           +---- pg_constraint
           |
           +---- pg_depend
           |
           +---- pg_stats
           |
           v
       Metadata Extraction
           |
           +---- Python JSON Reporting
           |
           +---- JavaScript Event Processing
           |
           +---- C++ Metadata Validation
           |
           +---- Java Enterprise Repository
           |
           +---- PostgreSQL Reporting Views
           |
           v
       Database Metadata Analysis

The distinction between extraction and analysis is important.

PostgreSQL supplies authoritative catalog information subject to database visibility rules. The programming-language implementations transform and evaluate that information for different operational purposes.

## 15. Practical Applications

### Database documentation

Catalog queries can automatically generate:

- Table inventories
- Column dictionaries
- Relationship descriptions
- Index inventories
- Constraint documentation
- Schema ownership reports

### Database migration verification

Metadata comparisons can identify differences between development, testing and production databases.

Examples include:

- Missing indexes
- Unexpected columns
- Changed data types
- Missing foreign keys
- Different constraints
- Changed ownership

Catalog OIDs should not be used as cross-environment comparison keys. Schema-qualified object names and normalized definitions are more suitable for such comparisons.

### Performance investigation

Catalog information can assist in identifying:

- Large tables
- Large indexes
- Invalid indexes
- Missing or stale statistics
- Index access methods
- Column distributions

Index presence alone does not establish that a query will use that index. Query plans must also be examined.

### Database governance

Metadata audits can support:

- Ownership reviews
- Schema standards
- Primary-key policies
- Constraint validation
- Index-health checks
- Database inventory management

## 16. Security and Operational Considerations

System catalog access is subject to PostgreSQL privileges and metadata visibility rules.

Important operational controls include:

1. Use read-only database roles for routine inspection.
2. Avoid superuser access unless a specific administrative operation requires it.
3. Never modify PostgreSQL system catalogs directly.
4. Validate and safely escape dynamic SQL values.
5. Avoid logging passwords or connection secrets.
6. Apply connection and query timeouts.
7. Restrict generated report-file permissions.
8. Avoid exposing sensitive metadata in public reports.
9. Consider the effect of metadata queries on heavily loaded databases.
10. Check PostgreSQL version compatibility before relying on catalog fields.

Some catalog fields and internal representations can change between major PostgreSQL releases.

PostgreSQL's documented system views and SQL functions are generally preferable when a stable interface is available.

## 17. Important Distinctions

| Concept | Explanation |
|---|---|
| System catalog | Internal PostgreSQL metadata relation |
| System view | SQL interface exposing metadata |
| Schema | Logical namespace for database objects |
| Relation | Table, view, index or another relation-like object |
| Attribute | Column or relation attribute |
| OID | Internal object identifier |
| Index | Structure supporting data retrieval |
| Constraint | Rule enforcing relational integrity |
| Statistics | Information used by the query planner |
| Dependency | Recorded relationship between database objects |
| Materialized view | Stored result of a query |
| Database metadata | Structural information about database objects |

A system catalog should not be confused with an application table.

Likewise, a catalog view should not be confused with a physical table definition.

## 18. Performance and Scalability

Catalog inspection should be designed to minimize unnecessary work.

Important considerations include:

- Restrict inspection to the required schema.
- Filter relation kinds where possible.
- Avoid retrieving unnecessary attribute records.
- Use aggregation to reduce database round trips.
- Apply limits when producing ranked reports.
- Avoid repeated full catalog scans in frequently executed monitoring jobs.
- Cache metadata when appropriate, with explicit invalidation or refresh policies.

Catalog inspection is generally lightweight compared with scanning large application datasets, but broad recursive metadata queries can still consume resources.

Relation-size functions and planner statistics also have different semantics. A size measurement does not indicate the number of active records, while a planner estimate does not provide exact storage consumption.

## 19. Execution Requirements

| Implementation | Runtime | External requirement |
|---|---|---|
| Python | Python 3.10+ | PostgreSQL `psql` client |
| JavaScript | Node.js 18+ | PostgreSQL `psql` client |
| C++17 | C++17 compiler | None |
| Java | Java 17 | None |
| PostgreSQL | PostgreSQL 14+ | PostgreSQL database |

Python execution examples:

- `python catalog_explorer.py --database postgres --schema public`
- `python catalog_explorer.py --database postgres --schema business --output report.json`
- `python catalog_explorer.py --database postgres --statistics`
- `python catalog_explorer.py --self-test`

JavaScript execution examples:

- `node catalog_explorer.js --database postgres --schema business`
- `node catalog_explorer.js --database postgres --schema business --output report.json`
- `node catalog_explorer.js --database postgres --statistics`
- `node catalog_explorer.js --database postgres --schema business --indexes-only`

C++ compilation:

- `g++ -std=c++17 -O2 -Wall -Wextra -pedantic catalog_explorer.cpp -o catalog_explorer`

Java compilation:

- `javac CatalogExplorer.java`

PostgreSQL execution:

- `psql -X -v ON_ERROR_STOP=1 -d postgres -f catalog_explorer.sql`

For remote database connections, configure the PostgreSQL connection environment and authentication securely rather than embedding passwords in source files or command-line arguments.
