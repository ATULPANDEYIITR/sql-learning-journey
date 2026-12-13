# Full-Text Search Engine

## 1. Project Overview

This project implements a full-text search engine using five technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

The objective is to search a collection of text documents efficiently, identify documents containing all requested search terms, and rank matching documents by relevance.

The implementations demonstrate important information retrieval concepts:

- Text normalization
- Tokenization
- Inverted indexing
- Term frequency
- Boolean search
- Query processing
- Relevance ranking
- PostgreSQL tsvector and tsquery
- GIN indexing

All implementations use the same basic retrieval requirement: every distinct normalized query term must appear in a matching document.

## 2. Problem Definition

Given:

- A collection of N text documents.
- A user-provided search query containing one or more terms.

Return:

- Every document containing all distinct query terms.
- A relevance score for each matching document.
- Results ordered from highest to lowest relevance.

### Example Input

    5
    PostgreSQL provides full text search.
    Database indexing improves search performance.
    Information retrieval uses ranking algorithms.
    Search engines use inverted indexes.
    Artificial intelligence improves information retrieval.
    full text search

### Expected Matching Documents

Documents 0 and 1 do not both match. Document 0 contains all three query terms.

The result contains document 0, with its relevance score and original content.

### Search Semantics

The standalone implementations use AND semantics.

For example:

    database search

A document must contain both database and search.

Repeated query terms are counted once.

Punctuation and letter case do not affect token matching.

The tokenization rule recognizes lowercase alphanumeric terms.

## 3. Technical Architecture

### 3.1 Tokenization

Tokenization converts text into normalized individual terms.

Example:

    Input:
    PostgreSQL provides FULL-TEXT Search!

    Tokens:
    postgresql
    provides
    full
    text
    search

The implementations use case-insensitive matching and alphanumeric token boundaries.

### 3.2 Inverted Index

An inverted index maps each searchable term to the documents containing it.

Example:

    database -> [0, 2, 4]
    search   -> [0, 1, 4]
    indexing -> [1, 2]

Instead of scanning every document for every query, the engine retrieves candidate documents through the index.

### 3.3 Query Processing

The search engine:

1. Normalizes the query.
2. Extracts unique terms.
3. Retrieves posting lists.
4. Intersects posting lists.
5. Calculates relevance scores.
6. Sorts matching documents.

The shortest posting list is processed first in the JavaScript, C++17, and Java implementations.

This reduces unnecessary candidate checks.

### 3.4 Relevance Ranking

The standalone implementations use the following score:

    Score(document, query) =
        Sum(TermFrequency(query_term, document))
        /
        SquareRoot(TotalDocumentTerms)

Where:

- TermFrequency represents the number of occurrences of a query term.
- TotalDocumentTerms represents the total number of tokens in the document.

A higher score indicates stronger matching frequency relative to document length.

Results with identical scores are ordered by document ID.

The PostgreSQL implementation uses native `ts_rank_cd` with normalization option 32. It also applies field weighting, giving title terms greater importance than content terms.

The PostgreSQL ranking formula is intentionally database-native rather than numerically identical to the standalone implementations.

## 4. Implementation Details

### Python

Main components:

- `SearchDocument`
- `FullTextSearchEngine`
- `tokenize()`
- `search()`
- `main()`

Technical features:

- `Counter` for term frequencies.
- Dictionaries for inverted indexing.
- Sets for candidate intersection.
- Regular expressions for tokenization.
- JSON output.
- Input validation and exception handling.

Python is suitable for prototyping search systems and implementing information retrieval experiments.

### JavaScript

Main components:

- `SearchDocument`
- `FullTextSearchEngine`
- `tokenize()`
- `main()`

Technical features:

- ES6 classes.
- `Map` for term frequencies and indexing.
- `Set` for candidate intersection.
- Asynchronous line-based input.
- Native JSON serialization.
- Deterministic result sorting.

Node.js supports integration with web applications and search APIs.

### C++17

Main components:

- `SearchDocument`
- `SearchResult`
- `FullTextSearchEngine`
- `tokenize()`
- `jsonEscape()`

Technical features:

- `unordered_map` for efficient indexing.
- `vector` for document and posting-list storage.
- `set` for unique query terms.
- `binary_search` for posting-list membership.
- Standard C++ algorithms.
- Explicit JSON string escaping.

C++17 provides efficient memory and data-structure management for performance-oriented search systems.

### Java 17

Main components:

- `SearchDocument`
- `SearchResult`
- `SearchEngine`
- `tokenize()`
- `escapeJson()`

Technical features:

- Object-oriented design.
- `HashMap` for indexing and term frequencies.
- `HashSet` for unique query terms.
- Java collections and comparator-based sorting.
- Buffered input.
- Exception handling.

Java is appropriate for enterprise search applications and larger backend services.

### PostgreSQL

Main database objects:

- Schema: `full_text_search`
- Table: `documents`
- Column: `search_vector`
- Index: `documents_search_vector_gin`
- Function: `search_documents()`

PostgreSQL full-text search components:

**tsvector**

Stores normalized searchable terms and their positional information.

**tsquery**

Represents a structured search expression.

**to_tsvector()**

Converts document text into a searchable vector.

**plainto_tsquery()**

Converts ordinary user text into an AND-connected query.

**phraseto_tsquery()**

Creates phrase-oriented search expressions.

**to_tsquery()**

Allows explicit Boolean query expressions.

**@@**

Tests whether a tsvector matches a tsquery.

**ts_rank_cd()**

Calculates relevance using cover-density ranking.

**ts_headline()**

Generates highlighted text snippets.

**GIN Index**

Accelerates full-text matching by indexing searchable terms.

The PostgreSQL implementation uses the `simple` text-search configuration to avoid English stemming and provide more consistent token matching with the standalone implementations.

## 5. Execution Instructions

### Python 3

Save the first implementation as:

    full_text_search.py

Execute:

    python full_text_search.py

No external packages are required.

### JavaScript

Save the second implementation as:

    full_text_search.js

Execute:

    node full_text_search.js

Requirements:

- Node.js
- Built-in readline module

No external npm packages are required.

### C++17

Save the third implementation as:

    full_text_search.cpp

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic full_text_search.cpp -o full_text_search

Execute:

    ./full_text_search

On Windows PowerShell:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic full_text_search.cpp -o full_text_search.exe

    .\full_text_search.exe

### Java 17

Save the fourth implementation as:

    FullTextSearch.java

Compile:

    javac FullTextSearch.java

Execute:

    java FullTextSearch

Requirements:

- Java Development Kit 17 or later.

### PostgreSQL

Save the fifth implementation as:

    full_text_search.sql

Execute:

    psql -U postgres -d your_database -f full_text_search.sql

The database user must have the necessary schema, table, function, and index creation permissions.

The SQL script creates sample documents and executes example searches.

## 6. Input and Output Format

All four standalone programs accept the same input structure.

Input:

    N
    document_1
    document_2
    ...
    document_N
    search_query

Example:

    3
    PostgreSQL full text search
    Database indexing and query optimization
    Information retrieval systems
    full text search

Output:

A JSON array containing matching documents.

Example:

    [
      {
        "document_id": 0,
        "score": 1.732051,
        "content": "PostgreSQL full text search"
      }
    ]

An empty result is represented by:

    []

Invalid input produces an error message on standard error and a non-zero exit status.

## 7. Validation and Edge Cases

The implementations handle the following situations:

| Test case | Expected behavior |
|---|---|
| Empty query | Empty result |
| Punctuation-only query | Empty result |
| Uppercase query | Case-insensitive matching |
| Repeated query terms | Duplicate terms removed |
| Missing query term | Empty result |
| Empty document | Never matches a non-empty query |
| Multiple matching documents | Ranked results |
| Identical scores | Document ID ordering |
| Invalid document count | Error |
| Missing input lines | Error |
| Oversized document | Error |
| Oversized query | Error |
| No matching documents | Empty JSON array |

Additional technical considerations:

- The standalone implementations use ASCII-oriented alphanumeric tokenization.
- Unicode language-specific tokenization and stemming are not implemented.
- Phrase matching is not part of the standalone search interface.
- PostgreSQL supports additional phrase and Boolean query functionality through its native text-search operators.
- Search results are ranked, not guaranteed to represent semantic similarity.

## 8. Security Considerations

The implementations include:

1. Maximum document count restrictions.
2. Maximum document length restrictions.
3. Maximum query length restrictions.
4. Input type and format validation.
5. Safe JSON string escaping in C++ and Java.
6. No dynamic SQL execution.
7. Parameterized PostgreSQL function inputs.
8. Bounded PostgreSQL pagination.
9. Deterministic result ordering.

For production deployment, further measures should include:

- Authentication and authorization.
- Database role separation.
- Query rate limiting.
- Request timeouts.
- Resource monitoring.
- Audit logging.
- Unicode normalization.
- Protection against excessively expensive search expressions.
- Secure database connection configuration.

## 9. Complexity Analysis

Let:

- N = Number of documents.
- T = Total number of tokens across all documents.
- V = Number of distinct indexed terms.
- K = Number of distinct query terms.
- P = Number of candidate documents in the shortest posting list.
- R = Number of matching documents.

### Index Construction

Tokenization and index construction:

    Time: O(T)

    Space: O(T + N + V)

The inverted index stores document references for indexed terms.

### Query Processing

Retrieving posting lists:

    O(K)

Candidate intersection depends on posting-list sizes.

The JavaScript and C++ implementations process the shortest posting list and check candidate membership against the remaining lists.

The Java implementation uses list membership checks, which can be slower for large posting lists.

Python uses set-based intersections.

### Ranking

For R matching documents and K query terms:

    O(R * K)

### Result Sorting

    O(R log R)

### Overall Search Complexity

For the Python implementation:

    O(sum of posting-list sizes + R*K + R log R)

For the JavaScript implementation:

    O(P*K + R*K + R log R)

For the C++17 implementation:

    O(P*K*log L + R*K + R log R)

Here, L is the maximum posting-list size.

For the Java implementation:

    O(P*K*L + R*K + R log R)

The Java membership checks use `List.contains()`.

For PostgreSQL, actual query complexity depends on the GIN index, query selectivity, document distribution, ranking, and execution plan.

### Space Complexity

    O(T + N + V)

The principal storage requirement is the inverted index and document collection.

## 10. Performance Optimization Opportunities

Potential production improvements include:

1. Use compressed posting lists.
2. Store document lengths separately.
3. Cache frequently executed queries.
4. Use skip pointers for posting-list intersections.
5. Implement top-K ranking with a priority queue.
6. Apply document-frequency-based IDF weighting.
7. Introduce stemming and stop-word filtering.
8. Implement phrase and proximity search.
9. Add incremental index updates.
10. Partition very large document collections.
11. Use PostgreSQL GIN indexes for database-backed retrieval.
12. Benchmark query execution with realistic document distributions.

## 11. Learning Outcomes

This project demonstrates:

- Information retrieval fundamentals.
- Full-text indexing.
- Inverted-index construction.
- Boolean query processing.
- Term-frequency ranking.
- Search-result ordering.
- Data-structure selection.
- Cross-language implementation.
- PostgreSQL text-search architecture.
- Database indexing and query optimization.

## 12. Project Completion Criteria

The project is complete when:

- All four standalone programs compile or execute successfully.
- All four accept the same input format.
- All four implement AND-based term matching.
- All four calculate frequency-based relevance scores.
- All four return deterministic JSON results.
- PostgreSQL creates the required table, generated tsvector, and GIN index.
- PostgreSQL successfully executes natural-language and Boolean searches.
- Input validation and error handling work correctly.
- The implementations handle empty and unmatched queries.
- Execution instructions work with the specified language versions.

**Final objective:** Build a working foundation for full-text information retrieval that connects programming-language implementations with PostgreSQL's native search architecture.
