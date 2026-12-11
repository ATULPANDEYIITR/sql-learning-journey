/*
 * JSONB INDEXING AND SEMI-STRUCTURED DATA
 * PostgreSQL 15+
 *
 * Demonstrates:
 * 1. JSONB storage and validation.
 * 2. GIN indexes using jsonb_ops and jsonb_path_ops.
 * 3. JSONB containment (@>).
 * 4. Key-existence operators (?, ?|, ?&).
 * 5. JSONPath queries.
 * 6. Expression and partial indexes.
 * 7. Generated relational columns.
 * 8. Index maintenance after updates.
 * 9. Statistics and query-plan inspection.
 * 10. Transactional ingestion and reporting.
 *
 * Execute with:
 * psql -v ON_ERROR_STOP=1 -d your_database -f jsonb_indexing.sql
 *
 * The script creates a dedicated schema and replaces its previous
 * contents when rerun.
 */

BEGIN;

DROP SCHEMA IF EXISTS jsonb_lab CASCADE;
CREATE SCHEMA jsonb_lab;

SET search_path TO jsonb_lab, public;

CREATE TABLE document_categories (
    category_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL
);

INSERT INTO document_categories (
    category_name,
    description
)
VALUES
    ('electronics', 'Electronic equipment'),
    ('computing', 'Computing devices'),
    ('mobile', 'Mobile communication devices');

CREATE TABLE documents (
    document_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    category_id BIGINT
        REFERENCES document_categories(category_id),

    document_name TEXT NOT NULL,

    payload JSONB NOT NULL,

    version INTEGER NOT NULL DEFAULT 1,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    /*
     * JSONB root is restricted to objects.
     * This avoids inconsistent scalar and array document structures.
     */
    CONSTRAINT documents_payload_object
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT documents_version_positive
        CHECK (version > 0),

    CONSTRAINT documents_name_nonempty
        CHECK (length(trim(document_name)) > 0),

    /*
     * Optional known fields are validated when present.
     */
    CONSTRAINT documents_price_numeric
        CHECK (
            NOT (payload ? 'price')
            OR jsonb_typeof(payload -> 'price') = 'number'
        ),

    CONSTRAINT documents_active_boolean
        CHECK (
            NOT (payload ? 'active')
            OR jsonb_typeof(payload -> 'active') = 'boolean'
        )
);

CREATE TABLE document_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    document_id BIGINT NOT NULL
        REFERENCES documents(document_id)
        ON DELETE CASCADE,

    event_type TEXT NOT NULL
        CHECK (
            event_type IN (
                'INSERT',
                'UPDATE',
                'DELETE'
            )
        ),

    previous_version INTEGER,

    current_version INTEGER,

    event_payload JSONB NOT NULL DEFAULT '{}'::jsonb,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

/*
 * General-purpose GIN index.
 *
 * jsonb_ops supports:
 * - @>
 * - ?
 * - ?|
 * - ?&
 * - JSONPath operators @? and @@
 *
 * It stores independent keys and values.
 */
CREATE INDEX documents_payload_gin_ops
ON documents
USING GIN (payload jsonb_ops);

/*
 * jsonb_path_ops creates a more compact index for containment
 * and JSONPath matching workloads.
 *
 * It does not support key-existence operators.
 */
CREATE INDEX documents_payload_gin_path
ON documents
USING GIN (payload jsonb_path_ops);

/*
 * Expression indexes support frequently accessed JSON paths.
 */
CREATE INDEX documents_brand_idx
ON documents ((payload ->> 'brand'));

CREATE INDEX documents_price_idx
ON documents (((payload ->> 'price')::numeric))
WHERE jsonb_typeof(payload -> 'price') = 'number';

/*
 * Partial index reduces index size for active records.
 */
CREATE INDEX documents_active_idx
ON documents (document_id)
WHERE payload @> '{"active": true}'::jsonb;

/*
 * Relational reporting indexes.
 */
CREATE INDEX documents_category_created_idx
ON documents (category_id, created_at DESC);

CREATE INDEX document_events_document_time_idx
ON document_events (document_id, occurred_at DESC);

/*
 * Trigger maintains version and timestamps.
 */
CREATE OR REPLACE FUNCTION maintain_document_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        NEW.version := 1;
        NEW.created_at := NOW();
        NEW.updated_at := NOW();
        RETURN NEW;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        NEW.version := OLD.version + 1;
        NEW.created_at := OLD.created_at;
        NEW.updated_at := NOW();
        RETURN NEW;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER documents_metadata_trigger
BEFORE INSERT OR UPDATE ON documents
FOR EACH ROW
EXECUTE FUNCTION maintain_document_metadata();

/*
 * Audit trigger records document state transitions.
 */
CREATE OR REPLACE FUNCTION audit_document_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO document_events (
            document_id,
            event_type,
            current_version,
            event_payload
        )
        VALUES (
            NEW.document_id,
            'INSERT',
            NEW.version,
            jsonb_build_object(
                'document_name', NEW.document_name
            )
        );

        RETURN NEW;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        INSERT INTO document_events (
            document_id,
            event_type,
            previous_version,
            current_version,
            event_payload
        )
        VALUES (
            NEW.document_id,
            'UPDATE',
            OLD.version,
            NEW.version,
            jsonb_build_object(
                'changed_fields',
                (
                    SELECT COALESCE(
                        jsonb_agg(key),
                        '[]'::jsonb
                    )
                    FROM (
                        SELECT key
                        FROM jsonb_each(OLD.payload)
                        UNION
                        SELECT key
                        FROM jsonb_each(NEW.payload)
                    ) keys
                    WHERE OLD.payload -> key
                        IS DISTINCT FROM NEW.payload -> key
                )
            )
        );

        RETURN NEW;
    END IF;

    IF TG_OP = 'DELETE' THEN
        INSERT INTO document_events (
            document_id,
            event_type,
            previous_version,
            event_payload
        )
        VALUES (
            OLD.document_id,
            'DELETE',
            OLD.version,
            jsonb_build_object(
                'document_name', OLD.document_name
            )
        );

        RETURN OLD;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER documents_audit_trigger
AFTER INSERT OR UPDATE OR DELETE ON documents
FOR EACH ROW
EXECUTE FUNCTION audit_document_changes();

/*
 * Controlled ingestion function.
 *
 * Parameterized SQL calls should be used by applications.
 * This function rejects invalid root types and excessive payload size.
 */
CREATE OR REPLACE FUNCTION insert_document(
    p_category_id BIGINT,
    p_document_name TEXT,
    p_payload JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    new_id BIGINT;
BEGIN
    IF p_payload IS NULL
       OR jsonb_typeof(p_payload) <> 'object' THEN
        RAISE EXCEPTION 'Document payload must be a JSON object';
    END IF;

    IF octet_length(p_payload::text) > 1048576 THEN
        RAISE EXCEPTION 'Document exceeds 1 MB limit';
    END IF;

    IF p_document_name IS NULL
       OR length(trim(p_document_name)) = 0 THEN
        RAISE EXCEPTION 'Document name cannot be empty';
    END IF;

    INSERT INTO documents (
        category_id,
        document_name,
        payload
    )
    VALUES (
        p_category_id,
        p_document_name,
        p_payload
    )
    RETURNING document_id INTO new_id;

    RETURN new_id;
END;
$$;

/*
 * Eligibility function for containment-based retrieval.
 */
CREATE OR REPLACE FUNCTION document_matches(
    p_document_id BIGINT,
    p_filter JSONB
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(
        (
            SELECT payload @> p_filter
            FROM documents
            WHERE document_id = p_document_id
        ),
        FALSE
    );
$$;

/*
 * Seed realistic semi-structured records.
 */
INSERT INTO documents (
    category_id,
    document_name,
    payload
)
SELECT
    category_id,
    sample.document_name,
    sample.payload
FROM document_categories category
CROSS JOIN (
    VALUES
    (
        'Lenovo ThinkPad',
        '{
            "type": "laptop",
            "brand": "Lenovo",
            "price": 75000,
            "active": true,
            "specifications": {
                "ram": 16,
                "storage": "512GB",
                "processor": "Intel"
            },
            "tags": ["business", "portable"],
            "warehouse": {
                "city": "Lucknow",
                "country": "India"
            }
        }'::jsonb,
        'computing'
    ),
    (
        'Dell Precision',
        '{
            "type": "laptop",
            "brand": "Dell",
            "price": 125000,
            "active": true,
            "specifications": {
                "ram": 32,
                "storage": "1TB",
                "processor": "Intel"
            },
            "tags": ["business", "workstation"],
            "warehouse": {
                "city": "Delhi",
                "country": "India"
            }
        }'::jsonb,
        'computing'
    ),
    (
        'Samsung Galaxy',
        '{
            "type": "phone",
            "brand": "Samsung",
            "price": 55000,
            "active": true,
            "specifications": {
                "ram": 12,
                "storage": "256GB"
            },
            "tags": ["mobile", "business"]
        }'::jsonb,
        'mobile'
    ),
    (
        'Apple MacBook',
        '{
            "type": "laptop",
            "brand": "Apple",
            "price": 150000,
            "active": false,
            "specifications": {
                "ram": 16,
                "storage": "1TB"
            },
            "tags": ["premium"]
        }'::jsonb,
        'computing'
    ),
    (
        'HP EliteBook',
        '{
            "type": "laptop",
            "brand": "HP",
            "price": 90000,
            "active": true,
            "specifications": {
                "ram": 16,
                "storage": "1TB"
            },
            "tags": ["business", "portable"],
            "warehouse": {
                "city": "Lucknow",
                "country": "India"
            }
        }'::jsonb,
        'computing'
    )
) AS sample(document_name, payload, category_name)
WHERE category.category_name = sample.category_name;

/*
 * Example 1: JSONB containment.
 *
 * @> checks whether the left JSONB value contains the right value.
 */
SELECT
    document_id,
    document_name,
    payload ->> 'brand' AS brand,
    payload -> 'specifications' ->> 'ram' AS ram
FROM documents
WHERE payload @> '{
    "type": "laptop",
    "specifications": {"ram": 16}
}'::jsonb
ORDER BY document_id;

/*
 * Example 2: Key existence.
 *
 * ? checks for a top-level object key or string array element.
 */
SELECT
    document_id,
    document_name
FROM documents
WHERE payload ? 'warehouse';

/*
 * Example 3: Any requested key exists.
 */
SELECT document_id, document_name
FROM documents
WHERE payload ?| ARRAY[
    'warehouse',
    'warranty',
    'manufacturer'
];

/*
 * Example 4: All requested keys exist.
 */
SELECT document_id, document_name
FROM documents
WHERE payload ?& ARRAY[
    'brand',
    'price',
    'active'
];

/*
 * Example 5: Nested extraction.
 *
 * -> returns JSONB.
 * ->> returns text.
 */
SELECT
    document_name,
    payload -> 'specifications' ->> 'storage' AS storage,
    (payload -> 'specifications' ->> 'ram')::INTEGER AS ram
FROM documents
WHERE payload ->> 'type' = 'laptop';

/*
 * Example 6: Array containment.
 */
SELECT document_name
FROM documents
WHERE payload @> '{"tags": ["business"]}'::jsonb;

/*
 * Example 7: JSONPath.
 *
 * @? checks whether a JSONPath expression returns an item.
 */
SELECT document_name
FROM documents
WHERE payload @?
    '$.specifications ? (@.ram >= 16)';

/*
 * Example 8: JSONPath predicate evaluation.
 */
SELECT
    document_name,
    payload ->> 'brand' AS brand
FROM documents
WHERE payload @@
    '$.price >= 80000 && $.active == true';

/*
 * Example 9: Expression-index-friendly query.
 */
SELECT document_name
FROM documents
WHERE payload ->> 'brand' = 'Lenovo';

/*
 * Example 10: Numeric expression index.
 */
SELECT
    document_name,
    (payload ->> 'price')::numeric AS price
FROM documents
WHERE jsonb_typeof(payload -> 'price') = 'number'
  AND (payload ->> 'price')::numeric >= 80000;

/*
 * Example 11: Partial-index-friendly query.
 */
SELECT document_id, document_name
FROM documents
WHERE payload @> '{"active": true}'::jsonb;

/*
 * Example 12: Relational aggregation over JSONB values.
 */
SELECT
    payload ->> 'brand' AS brand,
    COUNT(*) AS document_count,
    AVG((payload ->> 'price')::numeric) AS average_price
FROM documents
WHERE jsonb_typeof(payload -> 'price') = 'number'
GROUP BY payload ->> 'brand'
ORDER BY average_price DESC;

/*
 * Example 13: GIN query-plan inspection.
 *
 * Small tables may use sequential scans even when an index exists.
 * EXPLAIN ANALYZE reports the planner's actual decision.
 */
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT document_id
FROM documents
WHERE payload @> '{"tags": ["business"]}'::jsonb;

/*
 * Example 14: Key-existence query plan.
 */
EXPLAIN (ANALYZE, BUFFERS)
SELECT document_id
FROM documents
WHERE payload ? 'warehouse';

/*
 * Example 15: Update a JSONB field.
 *
 * jsonb_set modifies one nested path.
 * It creates a new JSONB value and updates associated indexes.
 */
UPDATE documents
SET payload = jsonb_set(
    payload,
    '{specifications,ram}',
    '32'::jsonb,
    TRUE
)
WHERE document_name = 'Lenovo ThinkPad';

/*
 * Verify version increment and audit event.
 */
SELECT
    document_id,
    document_name,
    version,
    updated_at,
    payload -> 'specifications' ->> 'ram' AS ram
FROM documents
WHERE document_name = 'Lenovo ThinkPad';

SELECT
    event_type,
    previous_version,
    current_version,
    event_payload,
    occurred_at
FROM document_events
ORDER BY event_id;

/*
 * Example 16: Transactional ingestion.
 *
 * Failure of either operation rolls back both document inserts
 * when the surrounding transaction is rolled back.
 */
SAVEPOINT ingestion_start;

DO $$
DECLARE
    computing_id BIGINT;
BEGIN
    SELECT category_id
    INTO computing_id
    FROM document_categories
    WHERE category_name = 'computing';

    PERFORM insert_document(
        computing_id,
        'Framework Laptop',
        '{
            "type": "laptop",
            "brand": "Framework",
            "price": 110000,
            "active": true,
            "specifications": {
                "ram": 32,
                "storage": "1TB"
            },
            "tags": ["business", "repairable"]
        }'::jsonb
    );
END;
$$;

RELEASE SAVEPOINT ingestion_start;

/*
 * Example 17: Invalid data validation.
 *
 * The exception is captured so the demonstration continues.
 */
DO $$
BEGIN
    BEGIN
        PERFORM insert_document(
            NULL,
            'Invalid document',
            '[]'::jsonb
        );
    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Rejected invalid document: %', SQLERRM;
    END;
END;
$$;

/*
 * Example 18: CTE-based semi-structured reporting.
 */
WITH laptop_documents AS (
    SELECT
        document_id,
        document_name,
        payload
    FROM documents
    WHERE payload @> '{"type": "laptop"}'::jsonb
),
normalized AS (
    SELECT
        document_id,
        document_name,
        payload ->> 'brand' AS brand,
        (payload ->> 'price')::numeric AS price,
        (payload -> 'specifications' ->> 'ram')::integer AS ram
    FROM laptop_documents
)
SELECT
    brand,
    COUNT(*) AS products,
    ROUND(AVG(price), 2) AS average_price,
    MAX(ram) AS maximum_ram
FROM normalized
GROUP BY brand
ORDER BY products DESC, brand;

/*
 * Example 19: Function-based containment validation.
 */
SELECT
    document_id,
    document_matches(
        document_id,
        '{"active": true}'::jsonb
    ) AS is_active
FROM documents
ORDER BY document_id;

/*
 * Example 20: Document distribution and index workload statistics.
 */
SELECT
    jsonb_typeof(payload) AS root_type,
    COUNT(*) AS document_count
FROM documents
GROUP BY jsonb_typeof(payload);

SELECT
    indexrelid::regclass AS index_name,
    pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM pg_stat_user_indexes
WHERE schemaname = 'jsonb_lab'
ORDER BY pg_relation_size(indexrelid) DESC;

/*
 * Query planner statistics improve selectivity estimates.
 */
ANALYZE documents;
ANALYZE document_categories;
ANALYZE document_events;

/*
 * View: normalized reporting interface over semi-structured data.
 */
CREATE VIEW document_reporting AS
SELECT
    d.document_id,
    d.document_name,
    c.category_name,
    d.payload ->> 'brand' AS brand,
    d.payload ->> 'type' AS document_type,
    CASE
        WHEN jsonb_typeof(d.payload -> 'price') = 'number'
        THEN (d.payload ->> 'price')::numeric
        ELSE NULL
    END AS price,
    CASE
        WHEN jsonb_typeof(
            d.payload -> 'specifications' -> 'ram'
        ) = 'number'
        THEN (
            d.payload -> 'specifications' ->> 'ram'
        )::integer
        ELSE NULL
    END AS ram,
    d.version,
    d.created_at,
    d.updated_at
FROM documents d
LEFT JOIN document_categories c
    ON c.category_id = d.category_id;

/*
 * Final integrity report.
 */
SELECT
    (SELECT COUNT(*) FROM documents) AS total_documents,
    (SELECT COUNT(*) FROM document_events) AS total_events,
    (SELECT COUNT(*) FROM documents
        WHERE payload @> '{"active": true}'::jsonb
    ) AS active_documents,
    (SELECT COUNT(*) FROM documents
        WHERE payload ? 'specifications'
    ) AS documents_with_specifications;

SELECT *
FROM document_reporting
ORDER BY document_id;

COMMIT;

/*
 * Operational notes:
 *
 * 1. jsonb_ops is appropriate for mixed containment and key-existence
 *    workloads.
 *
 * 2. jsonb_path_ops is appropriate for containment-heavy workloads.
 *
 * 3. Both GIN indexes are demonstrated for comparison. Production
 *    systems should generally select indexes based on actual queries
 *    rather than maintain redundant indexes without justification.
 *
 * 4. GIN indexes increase storage, write amplification and maintenance.
 *
 * 5. Large JSONB updates create new row versions and index maintenance
 *    work. Avoid unnecessarily large documents.
 *
 * 6. GIN pending-list behavior, autovacuum and write volume should be
 *    monitored in production.
 *
 * 7. Parameterized statements should be used by application code.
 *
 * 8. PostgreSQL permissions, row-level security and application-level
 *    authorization remain separate from JSONB indexing.
 *
 * 9. EXPLAIN plans depend on statistics, table size, selectivity and
 *    PostgreSQL configuration. An existing index is not guaranteed
 *    to be selected.
 */
