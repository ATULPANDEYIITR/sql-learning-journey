/*
    PROJECT: ARRAY DATA TYPES, INDEXING, SEARCHING AND UNNESTING

    DATABASE: PostgreSQL

    Demonstrates:
    1. Integer array declaration.
    2. One-dimensional and two-dimensional arrays.
    3. Array dimensions and data types.
    4. Array indexing.
    5. Searching array elements.
    6. Finding duplicate occurrences.
    7. Unnesting multidimensional arrays.
    8. Array validation and constraints.
*/

BEGIN;

DROP TABLE IF EXISTS array_operations_demo;

CREATE TEMPORARY TABLE array_operations_demo (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    matrix INTEGER[][] NOT NULL,

    CONSTRAINT matrix_not_empty
        CHECK (cardinality(matrix) > 0),

    CONSTRAINT matrix_size_limit
        CHECK (cardinality(matrix) <= 1000000)
);

-- -----------------------------------------------------
-- 1. INSERT A TWO-DIMENSIONAL INTEGER ARRAY
-- -----------------------------------------------------

INSERT INTO array_operations_demo (matrix)
VALUES (
    ARRAY[
        [10, 20, 30],
        [40, 50, 60],
        [70, 80, 90]
    ]::INTEGER[][]
);

-- -----------------------------------------------------
-- 2. ARRAY DATA TYPE AND DIMENSIONS
-- -----------------------------------------------------

SELECT
    id,
    pg_typeof(matrix) AS array_data_type,
    array_ndims(matrix) AS number_of_dimensions,
    array_length(matrix, 1) AS number_of_rows,
    array_length(matrix, 2) AS number_of_columns,
    cardinality(matrix) AS total_elements,
    array_dims(matrix) AS array_boundaries,
    matrix
FROM array_operations_demo;

-- -----------------------------------------------------
-- 3. ONE-DIMENSIONAL ARRAY EXAMPLE
-- -----------------------------------------------------

SELECT
    ARRAY[10, 20, 30, 40, 50]::INTEGER[] AS integer_array,
    pg_typeof(ARRAY[10, 20, 30, 40, 50]) AS data_type,
    array_length(
        ARRAY[10, 20, 30, 40, 50],
        1
    ) AS array_length;

-- -----------------------------------------------------
-- 4. ARRAY INDEXING
-- PostgreSQL uses one-based indexing by default.
-- -----------------------------------------------------

SELECT
    matrix[1][1] AS first_element,
    matrix[1][2] AS second_element,
    matrix[2][2] AS middle_element,
    matrix[3][3] AS last_element
FROM array_operations_demo;

-- Retrieve a complete row.

SELECT
    matrix[1:1][1:3] AS first_row
FROM array_operations_demo;

-- Retrieve a complete column using subscripting.

SELECT
    ARRAY[
        matrix[1][2],
        matrix[2][2],
        matrix[3][2]
    ] AS second_column
FROM array_operations_demo;

-- -----------------------------------------------------
-- 5. SEARCHING WITH ARRAY SUBSCRIPTS
-- -----------------------------------------------------

-- Find all positions containing a specified value.

SELECT
    row_number,
    column_number,
    matrix[row_number][column_number] AS matching_value
FROM array_operations_demo
CROSS JOIN LATERAL generate_subscripts(matrix, 1)
    AS rows(row_number)
CROSS JOIN LATERAL generate_subscripts(matrix, 2)
    AS columns(column_number)
WHERE matrix[row_number][column_number] = 50
ORDER BY row_number, column_number;

-- -----------------------------------------------------
-- 6. SEARCHING USING UNNEST
-- -----------------------------------------------------

SELECT
    value
FROM array_operations_demo
CROSS JOIN LATERAL unnest(matrix) AS elements(value)
WHERE value = 50;

-- -----------------------------------------------------
-- 7. UNNESTING A TWO-DIMENSIONAL ARRAY
-- PostgreSQL unnest returns elements in storage order.
-- -----------------------------------------------------

SELECT
    element_number,
    value
FROM array_operations_demo
CROSS JOIN LATERAL unnest(matrix)
    WITH ORDINALITY AS elements(value, element_number)
ORDER BY element_number;

-- -----------------------------------------------------
-- 8. UNNESTING WITH ROW AND COLUMN POSITIONS
-- -----------------------------------------------------

SELECT
    row_number,
    column_number,
    matrix[row_number][column_number] AS value
FROM array_operations_demo
CROSS JOIN LATERAL generate_subscripts(matrix, 1)
    AS rows(row_number)
CROSS JOIN LATERAL generate_subscripts(matrix, 2)
    AS columns(column_number)
ORDER BY row_number, column_number;

-- -----------------------------------------------------
-- 9. FLATTENING A TWO-DIMENSIONAL ARRAY
-- -----------------------------------------------------

SELECT
    array_agg(value ORDER BY element_number) AS flattened_array
FROM array_operations_demo
CROSS JOIN LATERAL unnest(matrix)
    WITH ORDINALITY AS elements(value, element_number);

-- -----------------------------------------------------
-- 10. COUNT OCCURRENCES OF AN ELEMENT
-- -----------------------------------------------------

SELECT
    COUNT(*) AS occurrence_count
FROM array_operations_demo
CROSS JOIN LATERAL unnest(matrix) AS elements(value)
WHERE value = 50;

-- -----------------------------------------------------
-- 11. SEARCHING FOR A MISSING ELEMENT
-- -----------------------------------------------------

SELECT
    CASE
        WHEN EXISTS (
            SELECT 1
            FROM array_operations_demo
            CROSS JOIN LATERAL unnest(matrix) AS elements(value)
            WHERE value = 999
        )
        THEN 'FOUND'
        ELSE 'NOT FOUND'
    END AS search_result;

-- -----------------------------------------------------
-- 12. ARRAY FUNCTIONS
-- -----------------------------------------------------

SELECT
    array_length(matrix, 1) AS rows,
    array_length(matrix, 2) AS columns,
    cardinality(matrix) AS total_elements,
    array_ndims(matrix) AS dimensions
FROM array_operations_demo;

-- -----------------------------------------------------
-- 13. ONE-DIMENSIONAL ARRAY SEARCH
-- -----------------------------------------------------

SELECT
    array_position(
        ARRAY[10, 20, 30, 20, 50]::INTEGER[],
        20
    ) AS first_matching_position;

-- Return every occurrence position.

SELECT
    position
FROM unnest(
    ARRAY[10, 20, 30, 20, 50]::INTEGER[]
) WITH ORDINALITY AS elements(value, position)
WHERE value = 20
ORDER BY position;

-- -----------------------------------------------------
-- 14. NULL AND EMPTY ARRAY HANDLING
-- -----------------------------------------------------

SELECT
    cardinality(ARRAY[]::INTEGER[]) AS empty_array_elements,
    array_length(ARRAY[]::INTEGER[], 1) AS empty_array_length,
    cardinality(NULL::INTEGER[]) AS null_array_elements,
    array_ndims(NULL::INTEGER[]) AS null_array_dimensions;

-- -----------------------------------------------------
-- 15. CLEANUP
-- -----------------------------------------------------

DROP TABLE array_operations_demo;

COMMIT;
