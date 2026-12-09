#!/usr/bin/env python3
"""
Advanced SQL Programming: Dynamic SQL, EXECUTE, Exception Handling,
Reusable Database Logic, Safe Query Construction and Transaction Management.

Python 3.10+
Uses only the Python standard library.
"""

from __future__ import annotations

import logging
import re
import sqlite3
import unittest
from dataclasses import dataclass
from enum import Enum
from typing import Any, Sequence


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("advanced_sql")


class SQLOperation(Enum):
    SELECT = "SELECT"
    INSERT = "INSERT"
    UPDATE = "UPDATE"
    DELETE = "DELETE"


class SQLExecutionError(Exception):
    """Raised when a database operation fails."""


class SQLValidationError(ValueError):
    """Raised when SQL construction inputs are invalid."""


@dataclass(frozen=True)
class QueryResult:
    rows: list[dict[str, Any]]
    row_count: int
    columns: tuple[str, ...]


@dataclass(frozen=True)
class QueryDefinition:
    name: str
    table: str
    allowed_columns: frozenset[str]


class SQLValidator:
    """Validates identifiers separately from parameter values."""

    IDENTIFIER_PATTERN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

    @classmethod
    def identifier(cls, value: str, allowed: set[str] | frozenset[str]) -> str:
        if not isinstance(value, str):
            raise SQLValidationError("Identifier must be a string.")

        if not cls.IDENTIFIER_PATTERN.fullmatch(value):
            raise SQLValidationError("Invalid SQL identifier.")

        if value not in allowed:
            raise SQLValidationError(
                f"Identifier is not authorized: {value}"
            )

        return f'"{value}"'

    @staticmethod
    def parameter(value: Any) -> Any:
        if isinstance(value, (str, int, float, bytes, type(None))):
            return value

        raise SQLValidationError(
            f"Unsupported SQL parameter type: {type(value).__name__}"
        )


class Database:
    """Manages connections, transactions and reusable SQL execution."""

    def __init__(self, database: str = ":memory:"):
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self._transaction_depth = 0

    def initialize(self) -> None:
        self.connection.executescript("""
            CREATE TABLE IF NOT EXISTS departments (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL UNIQUE
            );

            CREATE TABLE IF NOT EXISTS employees (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                salary NUMERIC NOT NULL CHECK (salary >= 0),
                department_id INTEGER NOT NULL,
                active INTEGER NOT NULL DEFAULT 1
                    CHECK (active IN (0, 1)),
                FOREIGN KEY (department_id)
                    REFERENCES departments(id)
            );

            CREATE TABLE IF NOT EXISTS execution_audit (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                operation TEXT NOT NULL,
                status TEXT NOT NULL,
                details TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE INDEX IF NOT EXISTS idx_employee_department
            ON employees(department_id);

            CREATE INDEX IF NOT EXISTS idx_employee_active_salary
            ON employees(active, salary);
        """)

        logger.info("Database initialized.")

    def execute(
        self,
        sql: str,
        parameters: Sequence[Any] = ()
    ) -> QueryResult:
        if not isinstance(sql, str) or not sql.strip():
            raise SQLValidationError("SQL statement cannot be empty.")

        safe_parameters = tuple(
            SQLValidator.parameter(value) for value in parameters
        )

        try:
            cursor = self.connection.execute(sql, safe_parameters)

            if cursor.description:
                columns = tuple(
                    item[0] for item in cursor.description
                )
                rows = [
                    dict(row) for row in cursor.fetchall()
                ]
            else:
                columns = ()
                rows = []

            return QueryResult(
                rows=rows,
                row_count=cursor.rowcount,
                columns=columns
            )

        except sqlite3.Error as exc:
            logger.exception("SQL execution failed.")
            raise SQLExecutionError(str(exc)) from exc

    def execute_dynamic(
        self,
        operation: SQLOperation,
        definition: QueryDefinition,
        selected_columns: Sequence[str],
        conditions: dict[str, Any] | None = None,
        order_by: str | None = None,
        descending: bool = False,
        limit: int = 100
    ) -> QueryResult:
        """
        Builds a dynamic SELECT statement.

        Identifiers are allowlisted.
        Data values use bound parameters.
        """

        if not 1 <= limit <= 1000:
            raise SQLValidationError("Limit must be between 1 and 1000.")

        if operation is not SQLOperation.SELECT:
            raise SQLValidationError(
                "This query builder supports SELECT only."
            )

        if not selected_columns:
            raise SQLValidationError(
                "At least one column must be selected."
            )

        table = SQLValidator.identifier(
            definition.table,
            {definition.table}
        )

        columns = [
            SQLValidator.identifier(
                column,
                definition.allowed_columns
            )
            for column in selected_columns
        ]

        conditions = conditions or {}

        if not set(conditions).issubset(definition.allowed_columns):
            raise SQLValidationError(
                "An unauthorized filter column was supplied."
            )

        where_parts = []
        parameters = []

        for column, value in conditions.items():
            quoted_column = SQLValidator.identifier(
                column,
                definition.allowed_columns
            )

            if value is None:
                where_parts.append(f"{quoted_column} IS NULL")
            else:
                where_parts.append(f"{quoted_column} = ?")
                parameters.append(
                    SQLValidator.parameter(value)
                )

        sql = (
            f"SELECT {', '.join(columns)} "
            f"FROM {table}"
        )

        if where_parts:
            sql += " WHERE " + " AND ".join(where_parts)

        if order_by is not None:
            quoted_order = SQLValidator.identifier(
                order_by,
                definition.allowed_columns
            )
            direction = "DESC" if descending else "ASC"
            sql += f" ORDER BY {quoted_order} {direction}"

        sql += " LIMIT ?"
        parameters.append(limit)

        logger.info("Executing reusable query: %s", definition.name)

        return self.execute(sql, parameters)

    def audit(
        self,
        operation: str,
        status: str,
        details: str
    ) -> None:
        self.execute(
            """
            INSERT INTO execution_audit(operation, status, details)
            VALUES (?, ?, ?)
            """,
            (operation, status, details)
        )

    def transaction(self):
        return Transaction(self)

    def close(self) -> None:
        self.connection.close()


class Transaction:
    """Supports nested transaction scopes through SQLite savepoints."""

    def __init__(self, database: Database):
        self.database = database
        self.savepoint: str | None = None
        self.outermost = False

    def __enter__(self):
        db = self.database

        if db._transaction_depth == 0:
            db.connection.execute("BEGIN")
            self.outermost = True
        else:
            self.savepoint = (
                f"nested_transaction_{db._transaction_depth}"
            )
            db.connection.execute(
                f"SAVEPOINT {self.savepoint}"
            )

        db._transaction_depth += 1
        return self

    def __exit__(self, exception_type, exception, traceback):
        db = self.database
        db._transaction_depth -= 1

        if exception_type is not None:
            if self.outermost:
                db.connection.rollback()
            else:
                db.connection.execute(
                    f"ROLLBACK TO SAVEPOINT {self.savepoint}"
                )
                db.connection.execute(
                    f"RELEASE SAVEPOINT {self.savepoint}"
                )
            return False

        if self.outermost:
            db.connection.commit()
        else:
            db.connection.execute(
                f"RELEASE SAVEPOINT {self.savepoint}"
            )

        return False


class EmployeeRepository:
    """Encapsulates reusable employee database operations."""

    DEFINITION = QueryDefinition(
        name="employee_search",
        table="employees",
        allowed_columns=frozenset({
            "id",
            "name",
            "email",
            "salary",
            "department_id",
            "active"
        })
    )

    def __init__(self, database: Database):
        self.database = database

    def create(
        self,
        name: str,
        email: str,
        salary: float,
        department_id: int
    ) -> int:
        if not name.strip():
            raise SQLValidationError("Employee name is required.")

        if "@" not in email:
            raise SQLValidationError("Invalid email address.")

        if salary < 0:
            raise SQLValidationError("Salary cannot be negative.")

        result = self.database.execute(
            """
            INSERT INTO employees
                (name, email, salary, department_id)
            VALUES (?, ?, ?, ?)
            """,
            (name.strip(), email.strip().lower(), salary, department_id)
        )

        return result.row_count

    def search(
        self,
        filters: dict[str, Any] | None = None,
        order_by: str = "name",
        descending: bool = False,
        limit: int = 100
    ) -> QueryResult:
        return self.database.execute_dynamic(
            operation=SQLOperation.SELECT,
            definition=self.DEFINITION,
            selected_columns=[
                "id",
                "name",
                "email",
                "salary",
                "department_id"
            ],
            conditions=filters,
            order_by=order_by,
            descending=descending,
            limit=limit
        )

    def increase_salary(
        self,
        employee_id: int,
        percentage: float
    ) -> int:
        if not 0 <= percentage <= 100:
            raise SQLValidationError(
                "Percentage must be between 0 and 100."
            )

        result = self.database.execute(
            """
            UPDATE employees
            SET salary = ROUND(salary * (1 + ? / 100.0), 2)
            WHERE id = ? AND active = 1
            """,
            (percentage, employee_id)
        )

        return result.row_count

    def deactivate(self, employee_id: int) -> int:
        result = self.database.execute(
            """
            UPDATE employees
            SET active = 0
            WHERE id = ? AND active = 1
            """,
            (employee_id,)
        )

        return result.row_count


class SQLAnalytics:
    """Provides reusable aggregation and reporting operations."""

    def __init__(self, database: Database):
        self.database = database

    def department_salary_report(self) -> QueryResult:
        return self.database.execute("""
            SELECT
                d.name AS department,
                COUNT(e.id) AS employee_count,
                ROUND(AVG(e.salary), 2) AS average_salary,
                ROUND(MAX(e.salary), 2) AS maximum_salary
            FROM departments d
            LEFT JOIN employees e
                ON e.department_id = d.id
                AND e.active = 1
            GROUP BY d.id, d.name
            ORDER BY average_salary DESC NULLS LAST
        """)

    def high_salary_employees(
        self,
        minimum_salary: float
    ) -> QueryResult:
        return self.database.execute(
            """
            SELECT id, name, salary
            FROM employees
            WHERE active = 1 AND salary >= ?
            ORDER BY salary DESC
            """,
            (minimum_salary,)
        )


def load_sample_data(database: Database) -> None:
    with database.transaction():
        database.execute(
            "INSERT INTO departments(id, name) VALUES (?, ?)",
            (1, "Engineering")
        )

        database.execute(
            "INSERT INTO departments(id, name) VALUES (?, ?)",
            (2, "Security")
        )

        database.execute(
            "INSERT INTO departments(id, name) VALUES (?, ?)",
            (3, "Research")
        )

        repository = EmployeeRepository(database)

        repository.create(
            "Aarav Sharma",
            "aarav@example.com",
            85000,
            1
        )

        repository.create(
            "Meera Singh",
            "meera@example.com",
            105000,
            1
        )

        repository.create(
            "Kabir Verma",
            "kabir@example.com",
            92000,
            2
        )

        repository.create(
            "Ananya Rao",
            "ananya@example.com",
            120000,
            3
        )


class AdvancedSQLTests(unittest.TestCase):

    def setUp(self):
        self.database = Database()
        self.database.initialize()
        load_sample_data(self.database)
        self.repository = EmployeeRepository(self.database)

    def tearDown(self):
        self.database.close()

    def test_dynamic_search(self):
        result = self.repository.search(
            {"department_id": 1},
            order_by="salary",
            descending=True
        )
        self.assertEqual(len(result.rows), 2)
        self.assertEqual(result.rows[0]["salary"], 105000)

    def test_parameterized_search(self):
        result = self.repository.search({
            "name": "' OR 1=1 --"
        })
        self.assertEqual(len(result.rows), 0)

    def test_invalid_identifier(self):
        with self.assertRaises(SQLValidationError):
            self.repository.search(
                order_by="salary; DROP TABLE employees"
            )

    def test_invalid_limit(self):
        with self.assertRaises(SQLValidationError):
            self.repository.search(limit=5000)

    def test_salary_update(self):
        updated = self.repository.increase_salary(1, 10)
        self.assertEqual(updated, 1)

        result = self.repository.search({"id": 1})
        self.assertEqual(result.rows[0]["salary"], 93500)

    def test_nested_transaction_rollback(self):
        with self.database.transaction():
            self.database.execute(
                """
                INSERT INTO departments(id, name)
                VALUES (?, ?)
                """,
                (4, "Temporary")
            )

            try:
                with self.database.transaction():
                    self.database.execute(
                        """
                        INSERT INTO departments(id, name)
                        VALUES (?, ?)
                        """,
                        (5, "Rollback")
                    )
                    raise RuntimeError("Simulated failure")
            except RuntimeError:
                pass

        result = self.database.execute(
            "SELECT id FROM departments ORDER BY id"
        )

        ids = [row["id"] for row in result.rows]
        self.assertIn(4, ids)
        self.assertNotIn(5, ids)

    def test_duplicate_email(self):
        with self.assertRaises(SQLExecutionError):
            self.repository.create(
                "Duplicate",
                "aarav@example.com",
                50000,
                1
            )


def main() -> None:
    database = Database()
    database.initialize()
    load_sample_data(database)

    repository = EmployeeRepository(database)
    analytics = SQLAnalytics(database)

    print("\n1. Dynamic SQL search")
    result = repository.search(
        filters={"department_id": 1},
        order_by="salary",
        descending=True
    )

    for row in result.rows:
        print(row)

    print("\n2. Salary update")
    print("Rows updated:", repository.increase_salary(1, 10))

    print("\n3. Department salary report")
    for row in analytics.department_salary_report().rows:
        print(row)

    print("\n4. High salary employees")
    for row in analytics.high_salary_employees(100000).rows:
        print(row)

    print("\n5. Automated validation tests")
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(
        AdvancedSQLTests
    )
    unittest.TextTestRunner(verbosity=2).run(suite)

    database.close()


if __name__ == "__main__":
    main()
