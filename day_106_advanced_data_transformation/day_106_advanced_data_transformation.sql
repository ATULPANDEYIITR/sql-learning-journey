/*
    Advanced Data Transformation
    Demonstrates:
    - STRING_AGG
    - ARRAY_AGG
    - JSON_AGG
    - JSONB_AGG
    - FILTER
    - DISTINCT
    - Ordered aggregation
    - Nested JSON transformations
    - Department-level statistics

    Compatible with PostgreSQL 14+.
*/

BEGIN;

DROP TABLE IF EXISTS transformation_employees;

CREATE TABLE transformation_employees (
    id INTEGER PRIMARY KEY,
    department VARCHAR(100) NOT NULL,
    employee VARCHAR(150) NOT NULL,
    salary NUMERIC(14, 2) NOT NULL CHECK (salary >= 0),
    skills TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],

    CONSTRAINT valid_employee_name
        CHECK (LENGTH(TRIM(employee)) > 0),

    CONSTRAINT valid_department_name
        CHECK (LENGTH(TRIM(department)) > 0)
);

INSERT INTO transformation_employees (
    id,
    department,
    employee,
    salary,
    skills
)
VALUES
(
    1,
    'Engineering',
    'Alice',
    90000,
    ARRAY['Python', 'SQL', 'Docker']
),
(
    2,
    'Engineering',
    'Bob',
    85000,
    ARRAY['JavaScript', 'SQL']
),
(
    3,
    'Security',
    'Charlie',
    95000,
    ARRAY['Python', 'Cryptography']
),
(
    4,
    'Security',
    'David',
    88000,
    ARRAY['Linux', 'Python']
);

-- 1. STRING_AGG: Aggregate employee names into strings.

SELECT
    department,
    STRING_AGG(
        employee,
        ', ' ORDER BY salary, employee
    ) AS employee_names
FROM transformation_employees
GROUP BY department
ORDER BY department;


-- 2. ARRAY_AGG: Aggregate employee names and salaries into arrays.

SELECT
    department,

    ARRAY_AGG(
        employee ORDER BY salary, employee
    ) AS employee_array,

    ARRAY_AGG(
        salary ORDER BY salary
    ) AS salary_array

FROM transformation_employees
GROUP BY department
ORDER BY department;


-- 3. Aggregate unique skills using UNNEST and ARRAY_AGG.

SELECT
    department,

    ARRAY_AGG(
        DISTINCT skill
        ORDER BY skill
    ) AS unique_skills

FROM transformation_employees

CROSS JOIN LATERAL
    UNNEST(skills) AS skill

GROUP BY department
ORDER BY department;


-- 4. JSON aggregation for individual employees.

SELECT
    department,

    JSONB_AGG(
        JSONB_BUILD_OBJECT(
            'id', id,
            'employee', employee,
            'salary', salary,
            'skills', skills
        )
        ORDER BY salary, employee
    ) AS employee_json

FROM transformation_employees
GROUP BY department
ORDER BY department;


-- 5. Complex transformation combining all aggregations.

WITH employee_details AS (
    SELECT
        department,
        id,
        employee,
        salary,
        skills
    FROM transformation_employees
),

skill_details AS (
    SELECT
        department,
        ARRAY_AGG(
            DISTINCT skill
            ORDER BY skill
        ) AS all_skills
    FROM employee_details

    CROSS JOIN LATERAL
        UNNEST(skills) AS skill

    GROUP BY department
),

department_summary AS (
    SELECT
        department,

        COUNT(*) AS employee_count,

        STRING_AGG(
            employee,
            ', ' ORDER BY salary, employee
        ) AS employee_names_string,

        ARRAY_AGG(
            employee ORDER BY salary, employee
        ) AS employee_names,

        ROUND(AVG(salary), 2) AS average_salary,

        SUM(salary) AS total_salary,

        JSONB_AGG(
            JSONB_BUILD_OBJECT(
                'id', id,
                'employee', employee,
                'salary', salary,
                'skills', skills
            )
            ORDER BY salary, employee
        ) AS employees_json

    FROM employee_details

    GROUP BY department
)

SELECT
    summary.department,
    summary.employee_count,
    summary.employee_names_string,
    summary.employee_names,
    skills.all_skills,
    summary.average_salary,
    summary.total_salary,
    summary.employees_json

FROM department_summary AS summary

LEFT JOIN skill_details AS skills
    ON skills.department = summary.department

ORDER BY summary.department;


-- 6. FILTER: Conditional aggregation.

SELECT
    department,

    COUNT(*) AS total_employees,

    COUNT(*) FILTER (
        WHERE salary >= 90000
    ) AS high_salary_employees,

    STRING_AGG(
        employee,
        ', ' ORDER BY employee
    ) FILTER (
        WHERE salary >= 90000
    ) AS high_salary_employee_names,

    ARRAY_AGG(
        employee ORDER BY employee
    ) FILTER (
        WHERE salary < 90000
    ) AS employees_below_90000

FROM transformation_employees

GROUP BY department
ORDER BY department;


-- 7. Generate a single nested JSON document.

WITH department_data AS (
    SELECT
        department,

        COUNT(*) AS employee_count,

        ROUND(AVG(salary), 2) AS average_salary,

        SUM(salary) AS total_salary,

        STRING_AGG(
            employee,
            ', ' ORDER BY salary, employee
        ) AS employee_names_string,

        ARRAY_AGG(
            employee ORDER BY salary, employee
        ) AS employee_names,

        (
            SELECT ARRAY_AGG(
                DISTINCT skill
                ORDER BY skill
            )
            FROM transformation_employees AS e2

            CROSS JOIN LATERAL
                UNNEST(e2.skills) AS skill

            WHERE e2.department = e1.department
        ) AS all_skills,

        JSONB_AGG(
            JSONB_BUILD_OBJECT(
                'id', id,
                'employee', employee,
                'salary', salary,
                'skills', skills
            )
            ORDER BY salary, employee
        ) AS employees

    FROM transformation_employees AS e1

    GROUP BY department
)

SELECT JSONB_BUILD_OBJECT(
    'department_count',
    COUNT(*),

    'total_employees',
    COALESCE(SUM(employee_count), 0),

    'departments',
    COALESCE(
        JSONB_AGG(
            JSONB_BUILD_OBJECT(
                'department', department,
                'employee_count', employee_count,
                'employee_names_string', employee_names_string,
                'employee_names', employee_names,
                'skills', all_skills,
                'average_salary', average_salary,
                'total_salary', total_salary,
                'employees', employees
            )
            ORDER BY department
        ),
        '[]'::JSONB
    )
) AS complete_transformation

FROM department_data;


-- 8. Performance-oriented indexes.

CREATE INDEX idx_transformation_department
    ON transformation_employees(department);

CREATE INDEX idx_transformation_salary
    ON transformation_employees(salary);

-- Inspect query execution plans when optimizing production queries.
EXPLAIN ANALYZE
SELECT
    department,
    STRING_AGG(employee, ', ' ORDER BY employee)
FROM transformation_employees
GROUP BY department;

COMMIT;
