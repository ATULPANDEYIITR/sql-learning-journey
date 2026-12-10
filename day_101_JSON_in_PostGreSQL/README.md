# JSON and JSONB in PostgreSQL

## 1. JSON as a Data Representation

JSON (JavaScript Object Notation) is a text-based data interchange format used to represent structured information.

It supports six fundamental value categories:

| Type | Example |
|---|---|
| Object | `{"name":"Aarav"}` |
| Array | `["Python","SQL"]` |
| String | `"PostgreSQL"` |
| Number | `95000` |
| Boolean | `true` |
| Null | `null` |

An object contains key-value pairs. An array contains an ordered collection of JSON values.

Nested structures allow objects to contain other objects and arrays.

Example:

    {
      "employee": {
        "name": "Aarav Sharma",
        "department": "Engineering",
        "skills": ["Python", "PostgreSQL"],
        "address": {
          "city": "Lucknow",
          "country": "India"
        }
      }
    }

This structure represents a document containing employee information, an array of skills, and a nested address object.

PostgreSQL supports JSON storage and processing through two principal data types: `JSON` and `JSONB`.

## 2. JSON Versus JSONB

Both types store valid JSON values, but their internal representations and operational characteristics differ.

| Characteristic | JSON | JSONB |
|---|---|---|
| Storage representation | Text | Decomposed binary representation |
| Input validation | Yes | Yes |
| Original whitespace | Preserved | Not preserved |
| Object key order | Preserved in stored text | Not preserved |
| Duplicate object keys | Preserved in input text | Duplicate keys are normalized |
| Containment operators | No | Yes |
| GIN indexing | No direct JSON GIN indexing | Supported |
| Nested querying | Supported | Supported |
| Update operations | Usually involve text reconstruction | Supports JSONB manipulation functions |
| Typical use | Original JSON text retention | Query-intensive document storage |

### JSON

`JSON` stores the supplied JSON representation as text.

PostgreSQL validates the JSON syntax when the value is inserted.

The original whitespace and object-key ordering remain available in the stored representation.

This is useful when preserving the supplied textual document matters.

### JSONB

`JSONB` stores a decomposed representation.

It supports indexing, containment operations, key-existence operations, and efficient structured querying.

It does not preserve the original formatting or duplicate object keys.

For applications that frequently filter, search, update, or aggregate document fields, JSONB is generally the more practical choice.

The distinction is important: JSONB is not simply a compressed JSON string. It is a different PostgreSQL storage representation designed for structured operations.

## 3. PostgreSQL JSON Data Modeling

The SQL implementation uses a relational document table:

| Column | Purpose |
|---|---|
| `id` | Document identifier |
| `category` | Document classification |
| `raw_payload` | Original JSON representation |
| `payload` | Queryable JSONB representation |
| `status` | Document lifecycle state |
| `version` | Optimistic concurrency version |
| `metadata` | Additional structured information |
| `created_at` | Creation timestamp |
| `updated_at` | Last modification timestamp |

The table stores both JSON and JSONB versions of the sample document to demonstrate their differences.

Storing both representations is useful for comparison and specific retention requirements, but it duplicates data. Production systems should retain both only when there is a genuine requirement.

The implementation also separates document audit information and validation rules into relational tables.

This creates a hybrid data model:

    Relational identifiers and constraints
                  |
                  v
           JSONB document
                  |
          +-------+-------+
          |       |       |
        Objects Arrays  Metadata
          |       |
          +-------+
                  |
           JSON operations
                  |
           Validation rules
                  |
           Audit records

Relational columns provide stable identifiers, lifecycle information, and database constraints. JSONB accommodates variable or nested attributes.

## 4. JSON Extraction Operators

PostgreSQL provides several operators for accessing JSON and JSONB values.

| Operator | Purpose | Result |
|---|---|---|
| `->` | Extract object field or array element | JSON/JSONB |
| `->>` | Extract field or array element as text | TEXT |
| `#>` | Extract using a nested path | JSON/JSONB |
| `#>>` | Extract using a nested path as text | TEXT |

### Direct extraction

`payload -> 'name'` retrieves the JSON value associated with `name`.

`payload ->> 'name'` retrieves the same value as text.

The distinction matters when performing comparisons, formatting output, or converting values into SQL types.

### Nested extraction

A nested path can be expressed using an array of keys.

For example:

`payload #>> '{address,city}'`

This extracts the city as text.

The equivalent JSONB expression is:

`payload #> '{address,city}'`

This returns the JSONB value.

### Missing fields

An absent path normally produces SQL `NULL`.

A missing field is different from a JSON field explicitly containing `null`.

These conditions can be distinguished using JSONB existence checks and comparisons against `'null'::jsonb`.

Applications should account for both conditions during validation.

## 5. JSONB Containment and Existence

JSONB provides operators that support structural comparisons.

| Operator | Meaning |
|---|---|
| `@>` | Left JSONB contains right JSONB |
| `<@` | Left JSONB is contained by right JSONB |
| `?` | Top-level key or string array element exists |
| `?|` | At least one specified top-level key exists |
| `?&` | All specified top-level keys exist |
| `||` | Top-level JSONB concatenation |
| `-` | Remove a top-level key or array element |
| `#-` | Remove a value at a specified path |

### Containment

A query using:

`payload @> '{"department":"Engineering"}'::jsonb`

selects documents containing the specified key-value structure.

Containment works recursively for nested objects.

Array containment checks whether the required elements are present. It does not require the candidate array to have the same ordering as the stored array.

JSONB containment is structural, not textual.

For example, an object with additional fields can still contain a smaller object.

### Existence

The `?` operator checks top-level keys in an object or top-level string elements in an array.

It does not search arbitrary nested structures.

Nested existence should be evaluated by extracting the relevant nested object or using JSONPath.

## 6. Nested Objects and Arrays

Nested JSON is particularly useful for representing information that naturally belongs together.

The employee example includes:

- Personal and employment attributes.
- An array of technical skills.
- An address object.
- An array of project objects.
- Numeric project-hour values.

PostgreSQL provides functions to expand JSON arrays into relational rows.

Important functions include:

| Function | Purpose |
|---|---|
| `json_array_elements` | Expand a JSON array |
| `jsonb_array_elements` | Expand a JSONB array |
| `json_array_elements_text` | Expand array elements as text |
| `jsonb_array_elements_text` | Expand JSONB array elements as text |
| `jsonb_object_keys` | Return object keys |
| `jsonb_each` | Return key-value pairs |
| `jsonb_each_text` | Return key-value pairs as text |
| `jsonb_array_length` | Return array length |

### LATERAL processing

The SQL implementation uses `CROSS JOIN LATERAL` to expand arrays associated with each document.

This allows a nested JSON array to participate in normal relational operations.

For example:

    Document
       |
       +-- Project 1
       |
       +-- Project 2
       |
       +-- Project 3

After expansion, each project becomes a separate query row.

The resulting rows can be filtered, grouped, sorted, and aggregated.

`LATERAL` allows the array-expansion expression to reference the current row of the preceding table expression.

## 7. JSONPath

JSONPath provides a structured way to navigate and evaluate JSON documents.

PostgreSQL supports JSONPath through functions and operators.

Important functions include:

| Function | Purpose |
|---|---|
| `jsonb_path_exists` | Determine whether a path produces a match |
| `jsonb_path_query` | Return matching JSON values |
| `jsonb_path_query_array` | Collect matching values into an array |
| `jsonb_path_query_first` | Return the first matching value |
| `jsonb_path_match` | Evaluate a JSONPath predicate |

Example:

`$.projects[*] ? (@.hours >= 100)`

The expression identifies project elements whose `hours` value meets the specified threshold.

JSONPath is useful when the required condition involves multiple nested levels or array elements.

The SQL implementation also evaluates nested monitoring metrics.

JSONPath expressions can be supplied through parameters and variables in supported PostgreSQL functions. Dynamic path construction should be avoided when it can be replaced with parameterized expressions.

## 8. JSONB Modification

PostgreSQL provides functions for transforming JSONB documents.

| Function or operator | Purpose |
|---|---|
| `jsonb_set` | Replace or create a value at a path |
| `jsonb_insert` | Insert a value into an array or object |
| `jsonb_strip_nulls` | Remove object fields containing JSON null |
| `jsonb_build_object` | Construct a JSONB object |
| `jsonb_build_array` | Construct a JSONB array |
| `jsonb_set_lax` | Set a value with configurable SQL NULL handling |

### Object merging

The `||` operator performs a top-level merge.

For example, merging:

- `{"department":"Engineering"}`
- `{"verified":true}`

produces an object containing both fields.

If both objects contain the same key, the right-hand value takes precedence.

This is a shallow merge. It does not recursively merge nested objects.

### Nested updates

`jsonb_set` accepts:

1. The original JSONB document.
2. A text-array path.
3. The replacement JSONB value.
4. A Boolean controlling whether missing path elements may be created.

For example:

`jsonb_set(payload, '{address,city}', '"Delhi"'::jsonb, true)`

This replaces the nested city value.

JSONB updates still create a new database row version under PostgreSQL's MVCC model. They should not be treated as in-place modification of an isolated field.

## 9. JSON Construction and Aggregation

PostgreSQL can construct JSON directly from relational data.

Important functions include:

- `json_build_object`
- `jsonb_build_object`
- `json_build_array`
- `jsonb_build_array`
- `json_agg`
- `jsonb_agg`
- `row_to_json`
- `to_json`
- `to_jsonb`

These functions are useful when producing API responses, reports, and hierarchical output.

For example, employee rows can be grouped by department and returned as JSONB arrays.

This avoids requiring the application layer to reconstruct every nested response manually.

Ordering should be specified inside an aggregate when array element ordering is significant.

## 10. JSON Validation and Integrity

JSON syntax validation alone does not establish business correctness.

A syntactically valid document might still have:

- Missing mandatory attributes.
- Incorrect data types.
- Invalid status values.
- Unexpected nesting.
- Invalid numeric values.
- Empty identifiers.
- Inconsistent relationships.

The SQL implementation uses a category-specific validation table.

Each rule defines:

- Required field names.
- Expected JSON types.
- Whether the rule is enabled.

The `validate_json_document` function checks required fields and compares actual JSON types with configured types.

A trigger invokes this function before relevant inserts and updates.

This separates structural validation rules from individual application queries.

The table also uses PostgreSQL constraints to protect relational attributes and ensure that the document root is an object.

Database constraints remain important because applications are not the only possible source of database changes.

For complex requirements, validation should also cover numeric ranges, date formats, allowed enumeration values, and relationships between nested fields.

## 11. JSONB Indexing and Query Performance

JSONB supports Generalized Inverted Indexes (GIN).

A GIN index can accelerate operations involving JSONB containment and supported key-existence searches.

Two important index configurations are demonstrated.

| Index | Characteristics |
|---|---|
| Default JSONB GIN | Supports a broader range of JSONB operations |
| `jsonb_path_ops` GIN | More specialized indexing for containment and supported JSONPath operations |

### Default GIN

The default JSONB GIN operator class is `jsonb_ops`.

It supports containment, key existence, and several JSONPath-related operations.

It is appropriate when queries use multiple JSONB operators.

### JSONB path operations

`jsonb_path_ops` stores a more specialized index representation.

It is generally smaller for many containment-oriented workloads.

It does not support all operations supported by the default operator class. In particular, it does not support the key-existence operators.

Index selection should be based on actual query patterns.

### Expression indexes

A query that frequently filters by:

`payload ->> 'department'`

can benefit from a B-tree expression index.

This is often more efficient than relying on a general JSONB index for a frequently accessed scalar field.

### Query planning

The SQL implementation includes `EXPLAIN (ANALYZE, BUFFERS)`.

It helps inspect:

- Execution plans.
- Index scans.
- Sequential scans.
- Actual execution time.
- Buffer usage.
- Estimated versus actual row counts.

A sequential scan is not automatically a performance problem. Small tables may be processed more efficiently without using an index.

## 12. Transaction Management and Concurrency

The PostgreSQL implementation demonstrates transactional updates and row locking.

A transaction groups database operations into a unit of work.

If an operation fails before commit, the transaction can be rolled back.

Savepoints provide intermediate rollback boundaries within a transaction.

### Optimistic concurrency

The `version` column supports optimistic concurrency control.

An update specifies the expected version.

The database updates the document only if its current version matches the supplied version.

The successful update increments the version.

Conceptually:

    Current version = 4
    Expected version = 4

    Update accepted
    New version = 5

If another transaction has already changed the document:

    Current version = 5
    Expected version = 4

    Update rejected

This prevents a client from silently overwriting changes made after it read the document.

### Pessimistic locking

`SELECT ... FOR UPDATE` obtains a row-level lock.

Other transactions attempting conflicting updates must wait until the lock is released or the transaction ends.

Optimistic version checks and pessimistic row locks address different concurrency requirements.

They can be used separately or together.

## 13. Audit Logging

The `document_audit` table stores historical information about document changes.

It records:

- Document identifier.
- Operation type.
- Previous payload.
- New payload.
- Previous version.
- New version.
- Operation timestamp.

An audit trigger automatically records inserts and updates.

This makes auditing independent of individual application clients.

The implementation records complete document snapshots. This is straightforward for learning and moderate document sizes, but can consume substantial storage when documents are large or frequently modified.

Production audit systems may use selective field-level changes, partitioning, retention policies, or external archival.

Audit records should also be protected against unauthorized modification.

## 14. Python Implementation

The Python program uses standard-library functionality.

| Component | Responsibility |
|---|---|
| `JSONDocument` | Document domain model |
| `DocumentStatus` | Document lifecycle |
| `JSONRepository` | In-memory document storage |
| `validate_json_value` | JSON compatibility validation |
| `parse_json` | JSON parsing |
| `serialize_json` | JSON serialization |
| `get_path` | Nested extraction |
| `set_path` | Nested modification |
| `contains_json` | JSONB-style containment |
| `merge_json_objects` | Top-level object merging |
| `extract_numeric_values` | Recursive numeric extraction |

Python dictionaries and lists represent JSON objects and arrays.

The implementation uses deep copies to avoid accidental modification of stored documents.

Optimistic version checking demonstrates how concurrent modifications can be detected at the application layer.

The containment implementation is a simplified educational model of PostgreSQL JSONB containment, not a complete implementation of PostgreSQL's JSONB comparison semantics.

## 15. JavaScript Implementation

The JavaScript implementation uses Node.js standard-library functionality.

It provides an event-driven document repository.

| Component | Responsibility |
|---|---|
| `DocumentSchema` | Document validation |
| `JSONDocumentStore` | Document storage and lifecycle |
| `JSONPathQuery` | Path-based predicate evaluation |
| `EventEmitter` | Document lifecycle events |
| `Map` | Document and aggregation storage |
| `Set` | Required schema fields |
| `crypto` | SHA-256 content digest |

The repository publishes events when documents are inserted, updated, or archived.

Consumers can subscribe to these events without tightly coupling themselves to the storage implementation.

Asynchronous methods provide an interface suitable for future database-backed implementations.

The implementation also includes JSON input-size limits and unsafe object-key checks.

JavaScript's native JSON parser does not provide every capability of PostgreSQL's JSONB parser, particularly its handling of duplicate keys, numeric precision, and JSONPath.

The implementation is therefore an application-level model rather than a PostgreSQL compatibility layer.

## 16. C++17 Implementation

The C++ implementation models JSON using `std::variant`.

The supported alternatives are:

- `nullptr_t`
- `bool`
- `double`
- `std::string`
- `std::vector`
- `std::map`

The `Json` class provides typed access, extraction, and serialization.

`JsonOperations` implements containment, merging, and recursive numeric extraction.

The repository uses:

- `std::map` for document lookup.
- `std::set` for category indexing.
- `std::optional` for potentially missing documents.
- `std::variant` for JSON value representation.
- STL algorithms and containers for processing.

The category index avoids scanning all documents when filtering by category.

The JSON representation is deliberately limited to demonstrate the domain model without introducing third-party libraries.

It does not include a complete JSON text parser.

Its numeric representation uses IEEE-754 double precision, unlike PostgreSQL JSONB numeric handling, which supports more precise decimal values within PostgreSQL's numeric limits.

## 17. Java 17 Implementation

The Java implementation uses a more explicit enterprise-oriented domain structure.

It defines a sealed `JsonValue` interface and records for individual JSON types.

The records provide immutable value objects.

`JSONSchema` enforces required fields and expected types.

`DocumentRepository` handles persistence-like operations and version checks.

`DocumentService` provides the application-level interface and records audit events.

The repository uses `ConcurrentHashMap` for concurrent document access and atomic per-key update operations.

Category indexing supports grouped retrieval.

The `AuditEvent` record represents immutable audit information.

This design separates:

- Data representation.
- Schema validation.
- Repository operations.
- Business services.
- Audit events.

The Java implementation does not include a complete textual JSON parser. Its JSON documents are constructed from Java values.

It demonstrates domain modeling and processing logic without requiring an external JSON library.

## 18. Relationship Between the Five Implementations

| Implementation | Primary engineering perspective |
|---|---|
| Python | Document processing and validation |
| JavaScript | Event-driven document operations |
| C++17 | Typed JSON representation and repository indexing |
| Java 17 | Enterprise domain modeling and service separation |
| PostgreSQL | Persistent JSONB storage, indexing, transactions and auditing |

The four application-language implementations provide independent models of JSON processing.

The PostgreSQL implementation provides the actual database mechanisms, including native JSON and JSONB types, SQL operators, indexing, constraints, functions, triggers, and transaction handling.

The language implementations should not be interpreted as complete replacements for PostgreSQL's JSONB engine.

## 19. Complexity and Performance Considerations

Performance depends on document size, nesting depth, indexing, query selectivity, and update frequency.

| Operation | Typical consideration |
|---|---|
| Direct object extraction | Depends on representation and path depth |
| Recursive traversal | O(n) in visited JSON nodes |
| Array expansion | O(n) in array elements |
| Containment without indexing | May require scanning document contents |
| Map-based document lookup | O(log n) in the C++ implementation |
| Hash-based document lookup | Average O(1) in hash-based implementations |
| Category indexing | Depends on index and result size |
| JSON serialization | O(n) in serialized document size |
| GIN maintenance | Additional storage and write overhead |
| Full-document update | Creates a new row version and can generate write amplification |

GIN indexes improve suitable read workloads but add costs to writes, updates, storage, and maintenance.

Large JSON documents can increase memory consumption and make frequent updates expensive.

Frequently queried attributes should be considered for promotion into ordinary relational columns or expression indexes.

## 20. Security and Data Integrity

JSON documents can contain sensitive business information.

Appropriate controls include:

- Parameterized SQL statements.
- Database role separation.
- Least-privilege permissions.
- Input-size limits.
- Structural validation.
- Restricted update permissions.
- Audit logging.
- Secure handling of sensitive attributes.
- Transaction isolation and concurrency checks.
- Controlled retention of historical documents.

Dynamic SQL should not concatenate untrusted JSON values or user-supplied identifiers into executable SQL.

Parameterized queries should be used for document values.

The database schema should enforce stable business requirements even when the JSON document structure evolves.

A JSONB document is not automatically secure merely because it is stored in a database.

## 21. Limitations and Practical Design Boundaries

JSON and JSONB are useful for flexible attributes, but they do not eliminate the need for relational modeling.

Important limitations include:

1. JSONB does not automatically enforce foreign-key relationships between values inside documents and other relational tables.
2. Type validation beyond basic JSON syntax requires explicit rules.
3. Deeply nested structures can become difficult to query and maintain.
4. Frequently changing JSONB documents can generate substantial database write activity.
5. Duplicate keys and original formatting cannot be preserved through JSONB normalization.
6. Array ordering must be handled deliberately when constructing query results.
7. Application-language numeric and equality semantics may differ from PostgreSQL's.
8. A generic JSONB index cannot optimize every possible nested expression.
9. A successful JSON validation operation does not guarantee business correctness.
10. Large document updates can increase storage and vacuum maintenance requirements.

A hybrid model is often appropriate:

- Relational columns for identifiers, relationships, frequently queried attributes, and stable constraints.
- JSONB for flexible nested attributes and variable document structures.
- Separate relational tables for information requiring strong referential integrity, independent lifecycle management, or frequent joins.

The distinction between JSON and JSONB should be based on storage requirements, query patterns, data preservation needs, and update behavior rather than treating either format as universally superior.
