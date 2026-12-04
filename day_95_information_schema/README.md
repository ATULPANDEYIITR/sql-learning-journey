# INFORMATION_SCHEMA: Portable Database Metadata Queries

## 1. Introduction

`INFORMATION_SCHEMA` is a collection of standardized relational views that exposes metadata about database objects. It provides a structured interface for inspecting schemas, tables, columns, constraints, views, routines and privileges.

Metadata describes the structure and organization of a database rather than the application records stored inside its tables.

The SQL standard defines common metadata concepts, while individual database management systems determine which views, columns and implementation details they support.

This project implements five complementary perspectives:

| Implementation | Main responsibility |
|---|---|
| Python | Metadata catalog simulation, validation and schema comparison |
| JavaScript | Asynchronous metadata discovery, caching and event handling |
| C++17 | Structured metadata catalog and query evaluation |
| Java 17 | Enterprise metadata provider and reporting architecture |
| PostgreSQL | Actual INFORMATION_SCHEMA queries and relational metadata inspection |

## 2. INFORMATION_SCHEMA Architecture

The metadata interface organizes database information into relational views.

The principal relationship is:

    Database
       |
       +-- Schemas
       |     |
       |     +-- Tables
       |     |     |
       |     |     +-- Columns
       |     |     +-- Constraints
       |     |     +-- Index-related information
       |     |
       |     +-- Views
       |     |
       |     +-- Routines
       |           |
       |           +-- Parameters
       |
       +-- Privileges
       |
       +-- Referential relationships

An application can query these views using SQL instead of directly depending on every internal system catalog.

### 2.1 Metadata and application data

Two different categories of information must be distinguished.

| Category | Example | Purpose |
|---|---|---|
| Application data | Customer email | Represents an application record |
| Metadata | Column data type | Describes the database structure |
| Application data | Order amount | Represents a business value |
| Metadata | Numeric precision | Describes a column's numeric definition |
| Application data | Order status | Represents an application state |
| Metadata | Check constraint | Describes an integrity rule |

Metadata queries do not normally require access to the underlying application records.

### 2.2 Metadata visibility

The metadata returned by INFORMATION_SCHEMA is generally restricted by the privileges of the current database user.

Consequently, an object may exist in the database but remain absent from a metadata query when the executing account lacks the necessary visibility.

This distinction is important when building database inventory systems, deployment validation services and monitoring applications.

## 3. Principal INFORMATION_SCHEMA Views

### 3.1 SCHEMATA

`INFORMATION_SCHEMA.SCHEMATA` describes schemas visible to the current user.

Important columns include:

| Column | Meaning |
|---|---|
| SCHEMA_NAME | Schema identifier |
| SCHEMA_OWNER | Schema owner |
| DEFAULT_CHARACTER_SET_NAME | Default character set where supported |
| SQL_PATH | SQL path information |

Example retrieval:

    SELECT SCHEMA_NAME
    FROM INFORMATION_SCHEMA.SCHEMATA
    ORDER BY SCHEMA_NAME;

A schema provides a logical namespace for database objects.

For example, `metadata_sales.customers` identifies the `customers` table inside the `metadata_sales` schema.

### 3.2 TABLES

`INFORMATION_SCHEMA.TABLES` identifies visible tables and views.

Important columns include:

| Column | Meaning |
|---|---|
| TABLE_CATALOG | Database catalog |
| TABLE_SCHEMA | Schema name |
| TABLE_NAME | Object name |
| TABLE_TYPE | Object classification |
| IS_INSERTABLE_INTO | Whether insertion is supported |

Common table classifications include:

- BASE TABLE
- VIEW

Additional classifications may be available depending on the database product.

A metadata application should not assume that every database exposes identical object classifications.

### 3.3 COLUMNS

`INFORMATION_SCHEMA.COLUMNS` describes individual columns.

Important attributes include:

| Column | Meaning |
|---|---|
| TABLE_SCHEMA | Parent schema |
| TABLE_NAME | Parent table |
| COLUMN_NAME | Column identifier |
| ORDINAL_POSITION | Position within the table |
| COLUMN_DEFAULT | Default expression |
| IS_NULLABLE | Nullability |
| DATA_TYPE | Declared data type |
| CHARACTER_MAXIMUM_LENGTH | Character length limit |
| NUMERIC_PRECISION | Numeric precision |
| NUMERIC_SCALE | Numeric scale |
| DATETIME_PRECISION | Date/time fractional precision |

Column metadata supports:

- Database documentation.
- Schema validation.
- Type compatibility checks.
- Data integration.
- Automated migration analysis.
- Schema comparison.
- Application configuration validation.

`ORDINAL_POSITION` must be used when reconstructing the declared column order.

A query without an explicit ordering requirement must not assume that metadata rows are returned in table-definition order.

### 3.4 TABLE_CONSTRAINTS

`INFORMATION_SCHEMA.TABLE_CONSTRAINTS` describes table-level constraints.

The principal constraint categories are:

| Constraint | Purpose |
|---|---|
| PRIMARY KEY | Identifies a row uniquely |
| FOREIGN KEY | Enforces a relationship with another table |
| UNIQUE | Enforces uniqueness |
| CHECK | Enforces a Boolean condition |

A constraint represents an integrity rule rather than ordinary application metadata.

The constraint catalog can be joined with column-level metadata to identify which columns participate in a constraint.

### 3.5 KEY_COLUMN_USAGE

`INFORMATION_SCHEMA.KEY_COLUMN_USAGE` identifies columns participating in key constraints.

Its useful attributes include:

- TABLE_SCHEMA
- TABLE_NAME
- CONSTRAINT_NAME
- COLUMN_NAME
- ORDINAL_POSITION
- POSITION_IN_UNIQUE_CONSTRAINT

The ordinal position is important for composite keys.

For example, a primary key involving `country_code` and `customer_number` must preserve the ordering of its constituent columns.

### 3.6 REFERENTIAL_CONSTRAINTS

`INFORMATION_SCHEMA.REFERENTIAL_CONSTRAINTS` describes referential relationships.

Important attributes include:

- CONSTRAINT_NAME
- UNIQUE_CONSTRAINT_NAME
- MATCH_OPTION
- UPDATE_RULE
- DELETE_RULE

It can be combined with `KEY_COLUMN_USAGE` and `CONSTRAINT_COLUMN_USAGE` to identify the child and parent columns of a foreign-key relationship.

### 3.7 CHECK_CONSTRAINTS

`INFORMATION_SCHEMA.CHECK_CONSTRAINTS` exposes check-constraint definitions where supported.

A check constraint may enforce a rule such as:

`total_amount >= 0`

The metadata describes the condition, while the database engine enforces it during data modification.

### 3.8 VIEWS

`INFORMATION_SCHEMA.VIEWS` provides information about visible views.

A view represents a stored query definition.

Metadata inspection can identify view names and definitions where the database permits access to their definitions.

A view is not necessarily equivalent to a physical table. It may depend on multiple tables, joins, filters or other views.

### 3.9 ROUTINES and PARAMETERS

`INFORMATION_SCHEMA.ROUTINES` describes stored routines.

`INFORMATION_SCHEMA.PARAMETERS` describes their parameters.

These views are useful for inspecting database interfaces, stored procedures and functions.

Routine metadata varies considerably between database products. Parameter modes, routine definitions and supported data types should be checked against the target product.

### 3.10 Privilege views

The following metadata views provide information about database permissions:

- TABLE_PRIVILEGES
- COLUMN_PRIVILEGES
- USAGE_PRIVILEGES

They help identify granted privileges and the database objects to which those privileges apply.

A metadata query is not a substitute for an effective-permission evaluation. Role inheritance, ownership, public privileges and vendor-specific security behavior may influence actual access.

## 4. Portable Metadata Query Design

Portability means using common SQL concepts and metadata views wherever possible while recognizing product-specific differences.

A basic table-discovery query is:

    SELECT
        TABLE_SCHEMA,
        TABLE_NAME,
        TABLE_TYPE
    FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = ?
    ORDER BY TABLE_NAME;

A basic column-discovery query is:

    SELECT
        COLUMN_NAME,
        ORDINAL_POSITION,
        DATA_TYPE,
        IS_NULLABLE
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = ?
      AND TABLE_NAME = ?
    ORDER BY ORDINAL_POSITION;

The question-mark parameter notation is used by several database interfaces, including JDBC and many client drivers. PostgreSQL native SQL uses `$1`, `$2` in prepared statements, while other clients may provide different parameter conventions.

The metadata view names and principal attributes are standardized, but every implementation must use the parameter syntax supported by its database driver.

### 4.1 Schema qualification

Object names should be qualified with their schema wherever ambiguity is possible.

For example:

- `sales.customers`
- `audit.activity_log`

This prevents an application from accidentally inspecting an object with the same name in a different schema.

### 4.2 Identifier validation

Parameterized queries protect values, but ordinary SQL parameters cannot substitute table names, schema names or column names.

Dynamic metadata applications must therefore distinguish between:

- Query values, which should use bound parameters.
- SQL identifiers, which must be validated and safely quoted.

The Python, JavaScript and C++ implementations apply identifier validation before constructing metadata queries.

PostgreSQL's `format('%I', identifier)` is an appropriate mechanism for safely quoting dynamically supplied identifiers in PL/pgSQL.

### 4.3 Vendor-specific differences

| Database | Metadata approach |
|---|---|
| PostgreSQL | INFORMATION_SCHEMA and PostgreSQL system catalogs |
| MySQL | INFORMATION_SCHEMA and performance-related metadata |
| SQL Server | INFORMATION_SCHEMA and system catalog views |
| Oracle | USER_*, ALL_* and DBA_* dictionary views |
| SQLite | PRAGMA commands and sqlite_schema |

Oracle and SQLite do not provide the same INFORMATION_SCHEMA implementation as PostgreSQL.

Their metadata must be accessed through their respective catalog interfaces.

Even where INFORMATION_SCHEMA is supported, differences can occur in:

- Data type names.
- Precision and scale reporting.
- Identity-column metadata.
- Generated columns.
- Constraint definitions.
- Routine parameters.
- Privilege reporting.
- Materialized-view information.
- Vendor-specific object types.

A portable application should isolate these differences behind a metadata provider or adapter.

## 5. Python Implementation

The Python program uses dataclasses and an in-memory metadata catalog.

### 5.1 Domain model

The implementation defines:

- `SchemaMetadata`
- `TableMetadata`
- `ColumnMetadata`
- `ConstraintMetadata`
- `DatabaseCapabilities`

The records represent separate database metadata entities.

The catalog stores schemas, tables, columns and constraints in independent collections.

This separation makes relationships explicit and allows metadata validation before queries are executed.

### 5.2 MetadataRepository

`MetadataRepository` provides the principal operations:

| Method | Responsibility |
|---|---|
| list_schemas | Retrieve schemas |
| list_tables | Filter tables and views |
| list_columns | Inspect table columns |
| find_columns | Find columns by data type |
| list_constraints | Retrieve constraints |
| table_statistics | Aggregate object types |
| schema_report | Build a structured schema report |

The repository validates the metadata catalog when initialized.

It rejects duplicate schemas, duplicate tables, missing parent tables and invalid constraint-column references.

### 5.3 PortableQueryBuilder

`PortableQueryBuilder` demonstrates SQL construction for common metadata views.

It keeps values separate from SQL statements and validates identifiers before using them.

This illustrates an important security distinction: a parameterized value is not equivalent to a validated SQL identifier.

### 5.4 SchemaComparator

`SchemaComparator` compares two column metadata snapshots.

It identifies:

- Added columns.
- Removed columns.
- Modified columns.

The comparison examines data type, nullability and character length.

The implementation uses dictionaries for efficient key-based comparison.

For two snapshots containing N and M columns, constructing the dictionaries and comparing their keys requires approximately O(N + M) expected time.

### 5.5 Testing and reporting

The script contains executable assertions for schema counts, table counts, data type filtering, constraint retrieval and invalid table handling.

It also demonstrates JSON report export using the standard library.

The in-memory catalog is a controlled simulation. It does not establish a live database connection or claim to retrieve actual database metadata.

## 6. JavaScript Implementation

The JavaScript implementation focuses on asynchronous metadata discovery and event-driven operations.

### 6.1 Metadata provider

`InMemoryMetadataProvider` extends Node.js `EventEmitter`.

It represents a metadata source and exposes asynchronous methods for:

- Schema retrieval.
- Table retrieval.
- Column retrieval.
- Constraint retrieval.

The provider validates catalog relationships during initialization.

The asynchronous interface allows a real database driver to replace the sample provider without requiring the service layer to be redesigned.

### 6.2 MetadataCache

`MetadataCache` stores metadata results in a `Map`.

It uses expiration timestamps to prevent cached results from remaining valid indefinitely.

The cache provides:

- Retrieval.
- Insertion.
- Expiration checks.
- Individual invalidation.
- Complete invalidation.

The sample uses a 30-second default lifetime.

A production system should consider database-specific DDL notifications, explicit invalidation after deployments, transaction isolation and concurrent metadata changes.

### 6.3 Event-driven invalidation

The metadata service listens for `schemaChanged` events.

When the provider publishes a schema-change notification, cached metadata is invalidated.

This prevents previously retrieved metadata from being treated as permanently current.

The demonstration uses an explicit event. It does not implement a real database notification listener.

### 6.4 Promise-based reporting

`buildSchemaReport` uses `Promise.all` to retrieve table descriptions concurrently.

This is useful when several independent metadata requests can be executed without waiting for each request sequentially.

Concurrency should be bounded when a production database has connection limits or expensive metadata queries.

### 6.5 Schema fingerprinting

`buildFingerprint` converts column metadata into a canonical representation and calculates a SHA-256 digest.

The fingerprint can be used to detect whether the represented structure has changed.

A fingerprint is not a substitute for a complete schema comparison. It only identifies differences in the attributes included in the canonical representation.

## 7. C++17 Implementation

The C++ program emphasizes strongly modeled metadata structures and deterministic catalog operations.

### 7.1 Domain structures

The implementation uses:

- `Schema`
- `Table`
- `Column`
- `Constraint`
- `Capabilities`
- `Query`
- `SchemaDifference`

Enumerations distinguish database products, object types and constraint types.

### 7.2 MetadataCatalog

`MetadataCatalog` owns the metadata collections and provides controlled insertion methods.

Each insertion validates relationships with existing objects.

A table cannot reference a missing schema.

A column cannot reference a missing table.

A constraint cannot reference a nonexistent column.

This creates an internally consistent catalog before metadata reporting begins.

### 7.3 PortableQueryBuilder

The query builder returns a `Query` structure containing SQL text and parameter values.

It separates the SQL statement from the values used by the statement.

This is an important foundation for integrating the catalog model with prepared-statement interfaces.

The sample does not execute SQL against a database.

### 7.4 SchemaComparator

The comparator uses associative maps keyed by column names.

It classifies changes as additions, removals or modifications.

The map-based approach provides ordered reporting and approximately O((N + M) log(N + M)) processing for the two snapshots.

### 7.5 Engineering considerations

The implementation uses STL containers and standard algorithms without external libraries.

Its metadata catalog is suitable for controlled examples, validation engines and intermediate metadata representations.

A production implementation should consider:

- Memory usage for large catalogs.
- Database-specific metadata adapters.
- Duplicate detection at scale.
- Concurrent snapshot updates.
- Composite-key identity.
- Database identifier-length limits.
- Case-sensitive and quoted identifiers.

The sample's identifier validation is intentionally conservative. It is not a complete implementation of every database's identifier grammar.

## 8. Java 17 Implementation

The Java implementation provides an enterprise-oriented metadata architecture.

### 8.1 Immutable domain records

Java 17 records represent:

- `Schema`
- `Table`
- `Column`
- `Constraint`
- `Capabilities`
- `MetadataSnapshot`
- `SchemaDifference`

Records reduce unnecessary mutable state.

Collection fields are copied into immutable lists when snapshots are created.

This prevents callers from directly modifying the stored metadata collections through returned references.

### 8.2 MetadataProvider interface

`MetadataProvider` defines the contract between the metadata service and the underlying metadata source.

The interface separates:

- Database product identification.
- Capability reporting.
- Metadata snapshot retrieval.

The current provider uses an in-memory snapshot.

A JDBC implementation can later implement the same interface by retrieving metadata from actual INFORMATION_SCHEMA views or database-specific catalogs.

### 8.3 MetadataService

`MetadataService` contains the main metadata operations.

It supports schema discovery, table listing, column descriptions, constraint retrieval, filtering and reporting.

The service checks capabilities before executing operations that require a particular feature.

### 8.4 SchemaComparator

The comparator identifies structural differences between metadata snapshots.

The implementation distinguishes:

- Newly introduced columns.
- Removed columns.
- Modified column definitions.

The comparison includes data type, nullability and maximum character length.

### 8.5 Enterprise implications

The provider-service separation is useful for systems that manage several database products.

A central metadata service can present a common interface while individual providers handle database-specific differences.

A production implementation should also introduce:

- Connection-pool management.
- Query timeouts.
- Database authentication.
- Access-control checks.
- Snapshot versioning.
- Structured audit logs.
- Retry policies for transient failures.
- Bounded concurrency.
- Explicit transaction and isolation behavior.

The sample remains dependency-free and uses only Java 17 standard-library functionality.

## 9. PostgreSQL Implementation

The PostgreSQL script executes actual metadata queries.

It creates three schemas:

- `metadata_sales`
- `metadata_audit`
- `metadata_lab`

It creates sample tables, constraints, indexes, a view and a stored function.

The resulting objects provide a meaningful relational environment for metadata inspection.

### 9.1 Database structure

The sample relational model is:

    metadata_sales
       |
       +-- customers
       |     |
       |     +-- customer_id
       |     +-- email
       |     +-- full_name
       |     +-- created_at
       |
       +-- orders
       |     |
       |     +-- order_id
       |     +-- customer_id
       |     +-- total_amount
       |     +-- order_status
       |
       +-- active_customers
             |
             +-- View over customer records

    metadata_audit
       |
       +-- activity_log

    metadata_lab
       |
       +-- describe_table()
       +-- column_snapshots

The `orders.customer_id` foreign key references `customers.customer_id`.

The database also enforces primary-key, uniqueness, nonnegative-amount and permitted-status rules.

### 9.2 Metadata retrieval

The SQL script demonstrates queries against:

- SCHEMATA
- TABLES
- COLUMNS
- VIEWS
- TABLE_CONSTRAINTS
- KEY_COLUMN_USAGE
- REFERENTIAL_CONSTRAINTS
- CONSTRAINT_COLUMN_USAGE
- CHECK_CONSTRAINTS
- ROUTINES
- PARAMETERS
- TABLE_PRIVILEGES
- COLUMN_PRIVILEGES

These views support database inventory and structural inspection.

### 9.3 CTE-based reporting

The column inventory query uses common table expressions to calculate:

- Total columns.
- Nullable columns.
- Required columns.
- Total constraints.

The results are combined into one report.

This approach separates the aggregation stages and makes the query easier to maintain.

### 9.4 Dynamic metadata inspection

The `metadata_lab.describe_table` function accepts schema and table names as parameters.

It returns column names, positions, data types and nullability.

The function uses bound values rather than dynamically concatenating user-supplied SQL.

This reduces SQL injection risk.

### 9.5 Metadata snapshots

The `column_snapshots` table stores captured column definitions.

Each record includes:

- Capture timestamp.
- Schema name.
- Table name.
- Column name.
- Column position.
- Data type.
- Nullability.
- Maximum character length.

The snapshot table supports historical comparison and deployment analysis.

### 9.6 Schema drift detection

The drift query uses a full outer join to compare the latest recorded metadata with the currently visible metadata.

It classifies results as:

| Status | Meaning |
|---|---|
| ADDED | A current column is absent from the snapshot |
| REMOVED | A snapshot column is absent from current metadata |
| CHANGED | A tracked column attribute differs |
| UNCHANGED | The tracked attributes match |

This provides a basic foundation for database migration verification.

A complete production schema comparison must also inspect constraints, indexes, sequences, views, routines, permissions, generated expressions and other relevant database objects.

## 10. Important Technical Distinctions

### 10.1 INFORMATION_SCHEMA versus system catalogs

INFORMATION_SCHEMA provides a standardized metadata interface.

System catalogs expose implementation-specific information.

For PostgreSQL, examples of system catalogs and related interfaces include:

| PostgreSQL interface | Purpose |
|---|---|
| `pg_catalog.pg_class` | Relations and database objects |
| `pg_catalog.pg_attribute` | Relation attributes |
| `pg_catalog.pg_namespace` | Namespaces |
| `pg_catalog.pg_constraint` | Constraints |
| `pg_catalog.pg_index` | Index definitions |
| `pg_catalog.pg_proc` | Functions and procedures |

INFORMATION_SCHEMA is generally preferable when a query needs common metadata concepts.

System catalogs are necessary when detailed PostgreSQL-specific information is required.

### 10.2 INFORMATION_SCHEMA versus JDBC DatabaseMetaData

JDBC `DatabaseMetaData` is a Java API for inspecting database capabilities and metadata.

It is not itself an SQL metadata schema.

The distinction is:

| Interface | Nature |
|---|---|
| INFORMATION_SCHEMA | SQL-standard relational metadata views |
| JDBC DatabaseMetaData | Java metadata API |
| PostgreSQL system catalogs | PostgreSQL-specific relational catalogs |
| SQLite PRAGMA | SQLite-specific metadata commands |

A JDBC application may use `DatabaseMetaData` without directly writing INFORMATION_SCHEMA queries.

### 10.3 Metadata visibility versus object existence

A missing metadata row does not always prove that an object does not exist.

The current database user's permissions may restrict metadata visibility.

A reliable metadata system should distinguish between:

- Confirmed absence.
- Insufficient visibility.
- Unsupported metadata capability.
- Query failure.
- Incomplete metadata retrieval.

### 10.4 Metadata consistency

Database metadata can change during inspection.

For example, a deployment may add a column between two metadata queries.

A production inventory process should consider transaction isolation, snapshot consistency and deployment coordination.

A collection of independently executed metadata queries does not automatically represent one atomic schema snapshot.

## 11. Validation, Security and Performance

### 11.1 Validation

Metadata validation should examine:

- Schema existence.
- Table existence.
- Column uniqueness.
- Column ordinal positions.
- Constraint references.
- Data type definitions.
- Nullability.
- Identifier validity.
- Database feature availability.

The implementations use different validation mechanisms appropriate to their languages.

### 11.2 Security

Important controls include:

- Parameterized queries.
- Identifier validation.
- Safe identifier quoting.
- Least-privilege database accounts.
- Restricted metadata access.
- Protected database credentials.
- Controlled metadata exports.
- Auditing of administrative operations.

Metadata can reveal database structure, business terminology and internal relationships. It should not automatically be considered public information.

### 11.3 Performance

Metadata queries are generally smaller than queries over large application datasets, but extensive catalog inspection can still become expensive.

Useful practices include:

- Restricting queries to required schemas.
- Filtering by specific table names.
- Retrieving only necessary columns.
- Avoiding repeated full-catalog scans.
- Caching metadata with explicit expiration.
- Reusing database connections.
- Using bounded concurrent requests.
- Comparing snapshots rather than repeatedly generating complete reports.

The PostgreSQL example includes indexes on snapshot lookup columns and demonstrates query-plan inspection.

## 12. Limitations

The five implementations have different execution boundaries.

| Implementation | Execution characteristics |
|---|---|
| Python | In-memory catalog simulation |
| JavaScript | Asynchronous provider simulation |
| C++17 | In-memory metadata engine |
| Java 17 | Immutable enterprise metadata model |
| PostgreSQL | Actual database metadata queries |

The first four programs do not connect to an external database.

Their sample metadata represents controlled database structures and allows the domain operations to be executed without external dependencies.

The PostgreSQL implementation is executable against PostgreSQL and uses actual INFORMATION_SCHEMA views.

The sample does not attempt to implement complete vendor compatibility.

A fully portable production application requires a database-specific adapter for differences in metadata availability, SQL parameter syntax, object definitions, identifier rules and privilege semantics.

## 13. Practical Applications

INFORMATION_SCHEMA queries are useful in several engineering and administration activities.

| Application | Metadata requirement |
|---|---|
| Database inventory | Schema and table discovery |
| Data integration | Column and type mapping |
| ETL validation | Source and destination compatibility |
| Migration verification | Structural comparison |
| Database documentation | Table and column descriptions |
| Security auditing | Privilege inspection |
| Data governance | Constraint and relationship discovery |
| Deployment validation | Schema drift detection |
| Application initialization | Runtime structure verification |
| Database monitoring | Object inventory and change tracking |

The central design principle is to treat database metadata as structured information with its own validation, access controls, lifecycle and consistency requirements.
