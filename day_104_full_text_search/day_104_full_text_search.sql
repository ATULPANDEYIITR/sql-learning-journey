/*
===============================================================================
FULL-TEXT SEARCH ENGINE
PostgreSQL Implementation
===============================================================================

Features:
1. Native PostgreSQL tsvector indexing.
2. tsquery-based Boolean search.
3. plainto_tsquery for safe natural-language query conversion.
4. ts_rank_cd for relevance ranking.
5. GIN index for efficient text searching.
6. Document validation.
7. Parameterized search function.
8. Stable result ordering.

PostgreSQL Version: 14+

Execution:
    psql -U postgres -d your_database -f full_text_search.sql

This script creates a dedicated schema and sample documents.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS full_text_search;

CREATE TABLE IF NOT EXISTS full_text_search.documents (
    document_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    title TEXT NOT NULL,

    content TEXT NOT NULL,

    search_vector TSVECTOR GENERATED ALWAYS AS (
        setweight(
            to_tsvector('simple', coalesce(title, '')),
            'A'
        )
        ||
        setweight(
            to_tsvector('simple', coalesce(content, '')),
            'B'
        )
    ) STORED,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT documents_title_not_empty
        CHECK (length(btrim(title)) > 0),

    CONSTRAINT documents_content_not_empty
        CHECK (length(btrim(content)) > 0),

    CONSTRAINT documents_title_length
        CHECK (length(title) <= 1000000),

    CONSTRAINT documents_content_length
        CHECK (length(content) <= 1000000)
);

-- GIN indexes accelerate full-text matching.
CREATE INDEX IF NOT EXISTS documents_search_vector_gin
ON full_text_search.documents
USING GIN (search_vector);

CREATE INDEX IF NOT EXISTS documents_created_at_idx
ON full_text_search.documents (created_at DESC);


-- Insert sample records only once.
INSERT INTO full_text_search.documents (title, content)
SELECT sample.title, sample.content
FROM (
    VALUES
    (
        'PostgreSQL Full Text Search',
        'PostgreSQL provides powerful full text search functionality using tsvector and tsquery.'
    ),
    (
        'Database Indexing',
        'Database indexing improves query performance. GIN indexes support efficient text search.'
    ),
    (
        'Information Retrieval',
        'Information retrieval systems use ranking algorithms to identify relevant documents.'
    ),
    (
        'Search Engine Architecture',
        'A search engine uses inverted indexes, document frequencies, query processing and relevance ranking.'
    ),
    (
        'Artificial Intelligence',
        'Artificial intelligence and machine learning improve information retrieval and semantic search.'
    )
) AS sample(title, content)
WHERE NOT EXISTS (
    SELECT 1
    FROM full_text_search.documents existing
    WHERE existing.title = sample.title
);


-- Search function.
-- plainto_tsquery safely converts plain user text into AND-connected terms.
-- The simple configuration preserves terms without English stemming.
CREATE OR REPLACE FUNCTION full_text_search.search_documents(
    p_query TEXT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    document_id BIGINT,
    title TEXT,
    content TEXT,
    relevance_score REAL,
    headline TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_query TSQUERY;
BEGIN
    IF p_query IS NULL OR length(p_query) > 10000 THEN
        RAISE EXCEPTION
            'Query must not be NULL or exceed 10000 characters.';
    END IF;

    IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
        RAISE EXCEPTION
            'Limit must be between 1 and 1000.';
    END IF;

    IF p_offset IS NULL OR p_offset < 0 THEN
        RAISE EXCEPTION
            'Offset must be a non-negative integer.';
    END IF;

    v_query := plainto_tsquery('simple', p_query);

    IF numnode(v_query) = 0 THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        d.document_id,
        d.title,
        d.content,

        ts_rank_cd(
            d.search_vector,
            v_query,
            32
        ) AS relevance_score,

        ts_headline(
            'simple',
            d.content,
            v_query,
            'MaxWords=30, MinWords=10, StartSel=<mark>, StopSel=</mark>'
        ) AS headline

    FROM full_text_search.documents AS d

    WHERE d.search_vector @@ v_query

    ORDER BY
        ts_rank_cd(d.search_vector, v_query, 32) DESC,
        d.document_id ASC

    LIMIT p_limit
    OFFSET p_offset;

END;
$$;


-- Example 1: Natural-language search.
SELECT *
FROM full_text_search.search_documents(
    'PostgreSQL full text search',
    20,
    0
);


-- Example 2: Search using an explicit tsquery.
SELECT
    d.document_id,
    d.title,
    ts_rank_cd(
        d.search_vector,
        to_tsquery('simple', 'database & indexing'),
        32
    ) AS relevance_score
FROM full_text_search.documents AS d
WHERE d.search_vector @@
      to_tsquery('simple', 'database & indexing')
ORDER BY
    relevance_score DESC,
    d.document_id ASC;


-- Example 3: OR-based search.
SELECT
    document_id,
    title,
    ts_rank_cd(
        search_vector,
        to_tsquery('simple', 'postgresql | artificial'),
        32
    ) AS relevance_score
FROM full_text_search.documents
WHERE search_vector @@
      to_tsquery('simple', 'postgresql | artificial')
ORDER BY relevance_score DESC, document_id ASC;


-- Example 4: Phrase search.
SELECT
    document_id,
    title
FROM full_text_search.documents
WHERE search_vector @@
      phraseto_tsquery('simple', 'full text search');


COMMIT;


/*
===============================================================================
OPERATIONAL NOTES
===============================================================================

Inspect the generated search vectors:

SELECT document_id, title, search_vector
FROM full_text_search.documents;

Inspect index usage:

EXPLAIN ANALYZE
SELECT document_id, title
FROM full_text_search.documents
WHERE search_vector @@
      plainto_tsquery('simple', 'database search');

Remove the dedicated schema:

DROP SCHEMA full_text_search CASCADE;

Security:
- Search parameters are passed as function arguments.
- No dynamic SQL is used.
- Input length and pagination limits are validated.
- PostgreSQL permissions should restrict access to authorized users.

Ranking:
- ts_rank_cd uses cover-density ranking.
- Weight A gives title terms higher importance than content terms.
- Ranking is native PostgreSQL ranking, not the custom scoring
  formula used by the standalone implementations.
===============================================================================
*/
