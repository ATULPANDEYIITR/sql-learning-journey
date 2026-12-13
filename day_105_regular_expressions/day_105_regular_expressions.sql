-- ============================================================
-- REGULAR EXPRESSION TOOLKIT
-- PostgreSQL implementation
--
-- Operations:
-- 1. Matching
-- 2. Extraction
-- 3. Full-string validation
-- 4. Global transformation
-- ============================================================

CREATE SCHEMA IF NOT EXISTS regex_toolkit;

-- ------------------------------------------------------------
-- 1. INPUT VALIDATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION regex_toolkit.validate_inputs(
    p_pattern TEXT,
    p_text TEXT,
    p_replacement TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_pattern IS NULL OR p_pattern = '' THEN
        RAISE EXCEPTION 'Pattern must be a non-empty string.';
    END IF;

    IF length(p_pattern) > 4096 THEN
        RAISE EXCEPTION 'Pattern exceeds maximum length.';
    END IF;

    IF p_text IS NULL THEN
        RAISE EXCEPTION 'Input text cannot be NULL.';
    END IF;

    IF length(p_text) > 1000000 THEN
        RAISE EXCEPTION 'Input text exceeds maximum length.';
    END IF;

    IF p_replacement IS NOT NULL
       AND length(p_replacement) > 1000000 THEN
        RAISE EXCEPTION 'Replacement exceeds maximum length.';
    END IF;

    RETURN TRUE;
END;
$$;

-- ------------------------------------------------------------
-- 2. REGEX MATCHING
-- Searches for the first occurrence.
-- Returns the first matching substring or NULL.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION regex_toolkit.regex_match(
    p_pattern TEXT,
    p_text TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_match TEXT;
BEGIN
    PERFORM regex_toolkit.validate_inputs(
        p_pattern,
        p_text
    );

    v_match := substring(p_text FROM p_pattern);

    RETURN v_match;

EXCEPTION
    WHEN invalid_regular_expression THEN
        RAISE EXCEPTION 'Invalid regular expression: %', p_pattern;
END;
$$;

-- ------------------------------------------------------------
-- 3. FULL-STRING VALIDATION
-- Checks whether the entire input matches the pattern.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION regex_toolkit.regex_validate(
    p_pattern TEXT,
    p_text TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    PERFORM regex_toolkit.validate_inputs(
        p_pattern,
        p_text
    );

    RETURN p_text ~ ('^(?:' || p_pattern || ')$');

EXCEPTION
    WHEN invalid_regular_expression THEN
        RAISE EXCEPTION 'Invalid regular expression: %', p_pattern;
END;
$$;

-- ------------------------------------------------------------
-- 4. GLOBAL EXTRACTION
-- Returns every matching substring.
-- Uses PostgreSQL's global regex matching.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION regex_toolkit.regex_extract(
    p_pattern TEXT,
    p_text TEXT
)
RETURNS TABLE (
    match_number BIGINT,
    matched_text TEXT
)
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    PERFORM regex_toolkit.validate_inputs(
        p_pattern,
        p_text
    );

    RETURN QUERY
    SELECT
        row_number() OVER () AS match_number,
        matches.match_value
    FROM regexp_matches(
        p_text,
        p_pattern,
        'g'
    ) AS matches(match_groups)
    CROSS JOIN LATERAL unnest(matches.match_groups)
        AS matches_unpacked(match_value);

EXCEPTION
    WHEN invalid_regular_expression THEN
        RAISE EXCEPTION 'Invalid regular expression: %', p_pattern;
END;
$$;

-- ------------------------------------------------------------
-- 5. GLOBAL TRANSFORMATION
-- Replaces all matching substrings.
-- Uses PostgreSQL replacement syntax.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION regex_toolkit.regex_transform(
    p_pattern TEXT,
    p_text TEXT,
    p_replacement TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    PERFORM regex_toolkit.validate_inputs(
        p_pattern,
        p_text,
        p_replacement
    );

    IF p_replacement IS NULL THEN
        RAISE EXCEPTION 'Replacement cannot be NULL.';
    END IF;

    RETURN regexp_replace(
        p_text,
        p_pattern,
        p_replacement,
        'g'
    );

EXCEPTION
    WHEN invalid_regular_expression THEN
        RAISE EXCEPTION 'Invalid regular expression: %', p_pattern;
END;
$$;

-- ------------------------------------------------------------
-- 6. EXAMPLE EXECUTION
-- ------------------------------------------------------------

-- First occurrence of a number.
SELECT regex_toolkit.regex_match(
    '[0-9]+',
    'Order 12345 received on 2026'
);

-- Validate an email-like address.
SELECT regex_toolkit.regex_validate(
    '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
    'user@example.com'
);

-- Extract all numbers.
SELECT *
FROM regex_toolkit.regex_extract(
    '[0-9]+',
    'Order 12345, quantity 20, price 500'
);

-- Replace all numbers.
SELECT regex_toolkit.regex_transform(
    '[0-9]+',
    'Order 12345, quantity 20',
    '[NUMBER]'
);

-- Extract words.
SELECT *
FROM regex_toolkit.regex_extract(
    '[A-Za-z]+',
    'Regular expressions simplify text processing.'
);

-- Validate a date in YYYY-MM-DD format.
SELECT regex_toolkit.regex_validate(
    '[0-9]{4}-[0-9]{2}-[0-9]{2}',
    '2026-12-13'
);

-- Invalid patterns raise an exception.
-- Example:
-- SELECT regex_toolkit.regex_match('[', 'sample');
