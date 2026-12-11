# JSONB Indexing and Semi-Structured Data

## 1. Domain and Data Model

JSONB indexing allows PostgreSQL to store and query semi-structured information without requiring every attribute to have a dedicated relational column.

The implementations use a product-document dataset containing:

- Document identity and version.
- Product category and brand.
- Numeric prices and Boolean attributes.
- Nested specifications.
- Arrays of tags.
- Optional warehouse information.
- Document creation and update metadata.

A representative document has the following logical structure:

- `type`: product classification.
- `brand`: manufacturer.
- `price`: numeric value.
- `active`: availability indicator.
- `specifications`: nested object.
- `tags`: array of classifications.
- `warehouse`: optional location object.

Documents may contain different attributes while remaining valid JSON objects.

The principal distinction is between relational structure and document structure:

| Relational data | Semi-structured data |
|---|---|
| Fixed columns | Variable attributes |
| Explicit column types | JSON value types |
| Relational constraints | JSON validation and constraints |
| Column indexes | GIN and expression indexes |
| Relational joins | JSON extraction and containment |
| Schema changes for new columns | New document attributes without table alteration |

JSONB is useful when attributes vary between records, but it does not eliminate the value of relational modeling. Stable entities, relationships, identifiers and frequently queried attributes can remain relational.

## 2. PostgreSQL JSONB Storage

PostgreSQL provides two related JSON types.

| Characteristic | JSON | JSONB |
|---|---|---|
| Storage | Preserves input text representation | Stores a decomposed binary representation |
| Processing | Requires parsing during processing | Supports efficient structural operations |
| Indexing | No direct GIN indexing | Supports GIN indexing |
| Object key order | Preserved in input representation | Not preserved |
| Duplicate object keys | Preserved in input representation | Only the last value is retained |

The SQL implementation defines:

- `documents`: stores document metadata and JSONB payloads.
- `document_categories`: maintains normalized category information.
- `document_events`: records document lifecycle events.

The `payload JSONB NOT NULL` column stores the semi-structured content.

The database enforces an object-root requirement through `jsonb_typeof(payload) = 'object'`.

Additional constraints validate known attributes without requiring every possible document to have the same structure.

This approach combines flexible document attributes with relational integrity.

## 3. JSONB Operators

PostgreSQL JSONB provides operators for containment, key existence and extraction.

| Operator | Function | Example |
|---|---|---|
| `@>` | JSONB containment | `payload @> '{"active": true}'` |
| `<@` | Containment in the reverse direction | `query <@ payload` |
| `?` | Top-level key or string-array-element existence | `payload ? 'brand'` |
| `?|` | At least one specified key exists | `payload ?| ARRAY['brand','price']` |
| `?&` | All specified keys exist | `payload ?& ARRAY['brand','price']` |
| `->` | Extract JSON or JSONB value | `payload -> 'specifications'` |
| `->>` | Extract text value | `payload ->> 'brand'` |
| `#>` | Extract nested JSON path | `payload #> '{specifications,ram}'` |
| `#>>` | Extract nested text path | `payload #>> '{specifications,ram}'` |
| `@?` | JSONPath existence test | `payload @? '$.tags[*]'` |
| `@@` | JSONPath predicate evaluation | `payload @@ '$.price > 50000'` |

### Containment semantics

The containment operator checks whether the right-hand JSONB value is structurally contained in the left-hand value.

For example:

- A document containing a `brand` attribute can match a query requiring that attribute.
- A nested query can match a nested object without specifying every field.
- An array can contain the requested elements without requiring identical array ordering.

Containment is not ordinary string matching.

The Python, JavaScript, C++ and Java programs implement educational containment evaluators. The PostgreSQL implementation uses the database's native JSONB operator.

The native PostgreSQL implementation is authoritative for actual JSONB semantics.

## 4. GIN Index Architecture

GIN means Generalized Inverted Index.

It is designed for values containing multiple searchable components, including JSONB documents.

A conventional B-tree index generally organizes indexed values as ordered entries. A GIN index instead organizes searchable components and associates them with the rows containing those components.

Conceptually:

| Indexed component | Matching document IDs |
|---|---|
| `K:brand` | 1, 2, 3 |
| `K:specifications` | 1, 2, 3 |
| `V:Lenovo` | 1 |
| `V:Dell` | 2 |
| `V:16` | 1, 3 |
| `V:business` | 1, 2, 3 |

Here, `K` represents a key and `V` represents a value.

This is a simplified educational representation, not PostgreSQL's internal GIN storage format.

### Inverted-index query processing

The implementations demonstrate the following process:

1. Extract searchable components from the query.
2. Retrieve posting lists for those components.
3. Start with the smallest posting list.
4. Intersect candidate document identifiers.
5. Verify candidates against the complete document.
6. Return exact matches.

For example, a query requiring a laptop with 16 GB RAM may generate candidate sets for:

- The `type` key.
- The `laptop` value.
- The `specifications` key.
- The `ram` key.
- The numeric value `16`.

Intersecting these sets reduces the number of documents requiring verification.

### Candidate generation versus exact matching

An important indexing distinction is that candidate generation is not necessarily equivalent to final query evaluation.

The educational implementations explicitly perform exact containment checks after retrieving candidates.

PostgreSQL handles its own index consistency and operator rechecks internally.

## 5. GIN Operator Classes

PostgreSQL provides two important JSONB GIN operator classes.

### jsonb_ops

The general-purpose operator class is:

`USING GIN (payload jsonb_ops)`

It supports:

- `@>`
- `?`
- `?|`
- `?&`
- `@?`
- `@@`

It indexes keys and values as separate components.

This is appropriate for workloads requiring different JSONB operations, including key-existence searches.

### jsonb_path_ops

The containment-oriented operator class is:

`USING GIN (payload jsonb_path_ops)`

It supports:

- `@>`
- `@?`
- `@@`

It uses path/value-oriented index entries and is generally more compact for suitable containment workloads.

It does not support the key-existence operators `?`, `?|` and `?&`.

### Comparison

| Property | jsonb_ops | jsonb_path_ops |
|---|---|---|
| General-purpose indexing | Yes | No |
| Containment | Yes | Yes |
| Key existence | Yes | No |
| JSONPath support | Yes | Yes |
| Index representation | Keys and values | Path/value-oriented entries |
| Typical use | Mixed JSONB queries | Containment-heavy queries |

The SQL script creates both indexes to demonstrate their differences.

Maintaining both indexes is not automatically desirable in production. Each additional index consumes storage and increases the cost of inserts, updates and deletes.

Index selection should follow actual application query patterns.

## 6. Index Types and Their Use

The SQL implementation demonstrates four index patterns.

| Index | Purpose |
|---|---|
| GIN on `payload` | General JSONB search |
| GIN on `payload` using `jsonb_path_ops` | Containment-focused search |
| B-tree expression index on `payload ->> 'brand'` | Frequently queried brand values |
| Partial B-tree index for active documents | Smaller index for a filtered workload |

An expression index stores the result of an expression rather than indexing the complete original column.

For example, an expression index on `payload ->> 'brand'` supports queries filtering on that expression.

A partial index stores entries only for rows satisfying its predicate.

For example, the active-document index excludes inactive records.

A query should use an expression and predicate compatible with the index definition.

## 7. Query Planning and Performance

An index does not guarantee a faster query.

PostgreSQL's query planner considers:

- Table size.
- Number of matching rows.
- Estimated selectivity.
- Available indexes.
- Table and index statistics.
- Query cost estimates.
- Memory and I/O considerations.

The SQL script uses:

`EXPLAIN (ANALYZE, BUFFERS, VERBOSE)`

This provides information about:

- The selected execution plan.
- Actual execution time.
- Estimated and actual row counts.
- Buffer activity.
- Index scans and sequential scans.

Small demonstration datasets may use sequential scans even when appropriate indexes exist.

This is expected planner behavior, not evidence that the index is defective.

### Complexity considerations

For the educational inverted-index implementations:

- Token extraction depends on document size.
- Posting-list lookup is based on hash-map access.
- Candidate intersection depends on posting-list sizes.
- Exact verification depends on the number and complexity of candidates.

If the candidate sets contain \(P_1, P_2, \ldots, P_k\) identifiers, the intersection work depends on their sizes and the chosen intersection strategy.

The implementations process smaller posting lists first to reduce unnecessary work.

Real PostgreSQL GIN behavior is more complex and includes internal storage, maintenance and planner mechanisms.

### Write-performance tradeoffs

GIN indexes improve suitable read workloads but introduce write costs.

Every document insertion or relevant update may require index maintenance.

Operational considerations include:

- Index size.
- Write amplification.
- GIN pending-list management.
- Autovacuum activity.
- Update frequency.
- Document size.
- Query selectivity.
- Storage capacity.

Large JSONB documents should be avoided when the application only needs a small number of frequently accessed attributes.

## 8. Python Implementation

The Python script implements a standalone document repository using standard-library features.

### Main components

| Component | Responsibility |
|---|---|
| `Document` | Immutable identity conventions and document metadata |
| `InvertedJSONIndex` | Posting-list maintenance |
| `DocumentStore` | Insert, update, delete and search operations |
| `SearchResult` | Search statistics |
| `QueryOperator` | Query operation classification |
| `normalize_document()` | JSON serialization and validation |
| `json_contains()` | Recursive containment evaluation |
| `flatten_document()` | Token extraction |

### Important mechanisms

The index uses dictionaries containing sets of document identifiers.

A document update removes its old index entries and installs entries for the replacement document.

If replacement indexing fails, the old document is reinserted into the index.

The implementation also provides JSON Lines persistence using a temporary file followed by replacement.

Index consistency checks compare the stored document tokens against the indexed token representation.

### Limitations

The Python index is an educational inverted-index model.

It is not a replacement for PostgreSQL GIN.

It also simplifies array matching and does not implement all PostgreSQL JSONB operators or equality rules.

## 9. JavaScript Implementation

The JavaScript program models an event-driven ingestion and search service.

### Main components

- `Repository`: document lifecycle and query operations.
- `DocumentIndex`: inverted-index maintenance.
- `EventEmitter`: lifecycle event notifications.
- `validateJSON()`: input validation.
- `contains()`: recursive containment.
- `ingestBatch()`: asynchronous batch ingestion.

### Event-driven behavior

The repository emits events after successful state transitions:

- `document:inserted`
- `document:updated`
- `document:deleted`
- `batch:completed`
- `batch:failed`

Consumers can subscribe to these events for application-level reporting and integration.

### Asynchronous ingestion

The batch processor processes records in bounded chunks.

It yields control between chunks using the Node.js event loop.

If an insertion fails, documents inserted by the batch are removed.

This demonstrates a limited in-memory rollback mechanism. It is not a durable database transaction.

### Security considerations

The implementation rejects:

- Unsupported JavaScript objects.
- Non-finite numbers.
- Undefined values.
- Excessive nesting.
- Oversized strings.
- Excessive arrays.

Plain JSON objects are accepted to reduce ambiguity between JavaScript objects and serialized JSON values.

## 10. C++17 Implementation

The C++ implementation emphasizes explicit domain modeling and data structures.

### Main components

| Component | Responsibility |
|---|---|
| `JSONValue` | Recursive JSON value representation |
| `Document` | Document identity and version |
| `JSONIndex` | Inverted index |
| `Repository` | Repository state management |
| `QueryResult` | Candidate and execution statistics |

The JSON value representation uses `std::variant` to distinguish:

- Null.
- Boolean.
- Numeric values.
- Strings.
- Objects.
- Arrays.

Objects use ordered maps, while posting lists use unordered sets.

The implementation separates candidate retrieval from exact verification.

Document updates use a remove-and-reinsert strategy with restoration of the old index state if the replacement fails.

### Engineering considerations

The program avoids external JSON libraries and implements only the subset needed for its demonstration.

It does not parse arbitrary JSON text.

The `encode()` function provides a compact internal representation for equality and indexing. It should not be treated as a complete JSON serialization format.

The example is single-threaded and does not provide concurrent transaction isolation.

## 11. Java 17 Implementation

The Java implementation provides an enterprise-oriented domain structure.

### Main components

- `JSON`: validation, immutable conversion, containment and token extraction.
- `Document`: immutable document record.
- `InvertedIndex`: posting-list management.
- `DocumentRepository`: repository interface.
- `InMemoryRepository`: service implementation.
- `SearchReport`: structured query statistics.
- `IndexStrategy`: execution strategy selection.

Java records provide concise immutable domain structures.

Collections are used to manage document metadata and posting lists.

The repository synchronizes operations to protect its in-memory state against concurrent method calls.

### Execution strategies

The implementation supports two strategies:

| Strategy | Description |
|---|---|
| `INVERTED` | Retrieves candidate identifiers using posting-list intersection |
| `SEQUENTIAL` | Examines all stored documents |

Both strategies perform exact containment verification.

The program compares their candidate counts and execution times.

The comparison is educational. Actual performance depends on document distribution, JVM behavior and dataset size.

### Immutability

The `JSON.freeze()` method recursively converts maps and collections into unmodifiable structures.

This prevents callers from modifying indexed document contents without going through repository update operations.

## 12. PostgreSQL Workflow

The SQL script implements the actual JSONB database workflow.

<escape>Category
    |
    v
Documents
    |
    v
JSONB Payload
    |
    +------> GIN jsonb_ops
    |
    +------> GIN jsonb_path_ops
    |
    +------> Expression Indexes
    |
    v
Containment / Key / JSONPath Queries
    |
    v
Query Planner
    |
    v
Results and Reporting</escape>

### Data integrity

The database uses:

- Primary keys.
- Foreign keys.
- Unique category names.
- Check constraints.
- Version validation.
- JSONB type validation.
- Document metadata triggers.
- Audit-event triggers.

### Document lifecycle

The insert function validates the document root, document name and payload size.

The metadata trigger maintains document versions and timestamps.

The audit trigger records insert, update and delete events.

The update demonstration uses `jsonb_set()` to modify a nested JSONB attribute.

### Reporting

The SQL script includes:

- Brand aggregation.
- Average price calculations.
- Numeric JSON extraction.
- Nested specification extraction.
- JSONPath filtering.
- CTE-based reporting.
- A relational reporting view.
- Index-size inspection.
- Query-plan analysis.

These operations demonstrate how relational SQL and semi-structured JSONB data can be combined.

## 13. Important Distinctions

### JSONB indexing versus relational indexing

A GIN index on JSONB indexes document components. A B-tree index on a relational column indexes ordered column values.

Neither is universally superior.

The correct choice depends on the query operators and workload.

### Containment versus extraction

Containment evaluates structural inclusion.

Extraction retrieves a value from a JSON document.

For example:

- `@>` checks whether a nested structure exists.
- `->` retrieves a JSONB value.
- `->>` retrieves a text representation.

### GIN versus B-tree

GIN is suitable for multi-component document values and membership-oriented searches.

B-tree is suitable for ordered comparisons, sorting, equality and range conditions on compatible expressions.

### Index versus constraint

An index improves data retrieval.

A constraint enforces data integrity.

A GIN index does not validate whether a product has a valid price or whether its payload has the required structure.

Those responsibilities belong to constraints and validation logic.

### JSONB flexibility versus schema governance

Flexible document storage can introduce inconsistent naming, types and attribute structures.

Applications should define validation rules for important attributes.

Stable attributes that require strong relational guarantees may be better represented as ordinary relational columns.

## 14. Edge Cases and Failure Handling

The implementations demonstrate several important failure conditions.

| Condition | Handling |
|---|---|
| Non-object root document | Rejected |
| Non-finite numeric values | Rejected |
| Unsupported data types | Rejected |
| Missing document identifier | Error |
| Duplicate indexed identifier | Error |
| Missing query tokens | Empty candidate set |
| Nested attributes | Recursive processing |
| Array containment | Element-based matching |
| Empty containment query | All documents are candidates |
| Failed index replacement | Old index restored |
| Invalid document update | Rejected |
| Excessive input size | Rejected by configured limits |

A production PostgreSQL system also needs explicit controls for concurrent updates, transaction isolation, authorization, backups and recovery.

## 15. Security and Operational Governance

JSONB storage does not automatically provide application-level security.

Important controls include:

- Use parameterized SQL queries.
- Validate externally supplied documents.
- Restrict database roles.
- Apply row-level security where appropriate.
- Limit document sizes and nesting depth.
- Avoid unsafe dynamic SQL.
- Validate numeric conversions.
- Monitor index growth.
- Maintain database statistics.
- Review audit-event retention.
- Use appropriate transaction isolation.
- Monitor long-running queries and write activity.

The database should remain the authoritative source for durable document state and index consistency.

The in-memory implementations demonstrate indexing concepts rather than production database durability or concurrency guarantees.

## 16. Execution

| File | Runtime |
|---|---|
| Python | Python 3.10+ |
| JavaScript | Node.js 18+ |
| C++17 | C++17-compatible compiler |
| Java | Java 17 |
| PostgreSQL | PostgreSQL 15+ |

The Python and JavaScript programs use only standard-library functionality.

The C++ and Java programs require no third-party dependencies.

The PostgreSQL script creates the `jsonb_lab` schema and its database objects. It drops an existing schema with that name before rebuilding it, so it should be executed only against a database where replacing that schema is acceptable.

The five implementations demonstrate different perspectives on the same technical subject: document validation, inverted indexing, candidate retrieval, query verification, index maintenance and relational JSONB operations.
