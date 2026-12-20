#!/usr/bin/env python3
"""
Time-Series SQL
Day 108 of the 120-day SQL learning journey.

The program creates a repeatable SQLite laboratory, loads a compact sales dataset,
executes the day's analytical query, and prints the result. PostgreSQL-specific
implementation details and production notes are explained in the README and SQL file.
"""
from __future__ import annotations

import sqlite3
import sys
from typing import Any

DAY = 108
TOPIC = "Time-Series SQL"
REPORT_SQL = "WITH daily AS (SELECT order_date, ROUND(SUM(quantity * unit_price), 2) AS revenue FROM orders GROUP BY order_date), trend AS (SELECT order_date, revenue, ROUND(AVG(revenue) OVER (ORDER BY order_date ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS rolling_3_row_average, LAG(revenue) OVER (ORDER BY order_date) AS previous_observation FROM daily) SELECT order_date, revenue, rolling_3_row_average, previous_observation, ROUND(100.0 * (revenue - previous_observation) / NULLIF(previous_observation, 0), 2) AS change_pct FROM trend ORDER BY order_date;"

SCHEMA = """
PRAGMA foreign_keys = ON;
CREATE TABLE customers (
    customer_id INTEGER PRIMARY KEY CHECK (customer_id > 0),
    customer_name TEXT NOT NULL,
    signup_date TEXT NOT NULL
);
CREATE TABLE orders (
    order_id INTEGER PRIMARY KEY CHECK (order_id > 0),
    customer_id INTEGER NOT NULL REFERENCES customers(customer_id),
    order_date TEXT NOT NULL,
    region TEXT NOT NULL,
    channel TEXT NOT NULL,
    product TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price REAL NOT NULL CHECK (unit_price >= 0),
    unit_cost REAL NOT NULL CHECK (unit_cost >= 0)
);
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_orders_customer_date ON orders(customer_id, order_date);
CREATE INDEX idx_orders_region_date ON orders(region, order_date);
"""

CUSTOMERS = [
    (101, "Asha", "2025-11-12"),
    (102, "Ravi", "2025-12-01"),
    (103, "Mira", "2025-12-15"),
    (104, "Kabir", "2025-12-20"),
    (105, "Nila", "2025-12-28"),
    (106, "Dev", "2025-12-30"),
]

ORDERS = [
    (1, 101, "2026-01-01", "North", "Online", "Laptop", 1, 1200, 800),
    (2, 102, "2026-01-01", "South", "Store", "Mouse", 2, 25, 10),
    (3, 103, "2026-01-02", "East", "Online", "Keyboard", 1, 75, 40),
    (4, 101, "2026-01-03", "North", "Online", "Monitor", 1, 300, 180),
    (5, 104, "2026-01-04", "West", "Partner", "Laptop", 1, 1100, 760),
    (6, 102, "2026-01-05", "South", "Store", "Keyboard", 2, 70, 35),
    (7, 105, "2026-01-06", "East", "Online", "Mouse", 3, 24, 9),
    (8, 103, "2026-01-07", "East", "Online", "Monitor", 1, 320, 190),
    (9, 106, "2026-01-08", "West", "Partner", "Laptop", 1, 1150, 790),
    (10, 101, "2026-01-09", "North", "Online", "Mouse", 4, 22, 8),
    (11, 104, "2026-01-10", "West", "Partner", "Monitor", 1, 310, 185),
    (12, 105, "2026-01-12", "East", "Online", "Laptop", 1, 1250, 820),
    (13, 106, "2026-01-13", "West", "Partner", "Keyboard", 1, 80, 42),
    (14, 102, "2026-01-15", "South", "Store", "Monitor", 1, 290, 175)
]


def connect() -> sqlite3.Connection:
    """Create an isolated demo database and enable referential integrity."""
    connection = sqlite3.connect(":memory:")
    connection.row_factory = sqlite3.Row
    connection.executescript(SCHEMA)
    return connection


def load_demo_data(connection: sqlite3.Connection) -> None:
    """Load deterministic records; the context manager commits atomically."""
    with connection:
        connection.executemany(
            "INSERT INTO customers(customer_id, customer_name, signup_date) VALUES (?, ?, ?)",
            CUSTOMERS,
        )
        connection.executemany(
            """INSERT INTO orders
               (order_id, customer_id, order_date, region, channel, product,
                quantity, unit_price, unit_cost)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            ORDERS,
        )


def validate_data(connection: sqlite3.Connection) -> None:
    """Fail early when required data-quality invariants are violated."""
    checks = {
        "orphan_orders": """SELECT COUNT(*) FROM orders o
                            LEFT JOIN customers c USING(customer_id)
                            WHERE c.customer_id IS NULL""",
        "invalid_amounts": """SELECT COUNT(*) FROM orders
                              WHERE quantity <= 0 OR unit_price < 0
                                 OR unit_cost < 0""",
        "invalid_dates": """SELECT COUNT(*) FROM orders
                            WHERE date(order_date) IS NULL""",
    }
    failures = {
        name: connection.execute(query).fetchone()[0]
        for name, query in checks.items()
    }
    failures = {name: count for name, count in failures.items() if count}
    if failures:
        raise ValueError(f"Data-quality checks failed: {failures}")


def print_report(connection: sqlite3.Connection) -> list[sqlite3.Row]:
    """Execute the focused query and render records without losing column names."""
    print("=" * 88)
    print(f"DAY {DAY}: {TOPIC}")
    print("=" * 88)
    cursor = connection.execute(REPORT_SQL)
    rows = cursor.fetchall()
    columns = [description[0] for description in cursor.description or []]
    if not rows:
        print("No records matched the report.")
        return []
    print(" | ".join(columns))
    print("-" * 88)
    for row in rows:
        print(" | ".join(str(row[column]) for column in columns))
    return rows


def explain_query(connection: sqlite3.Connection) -> None:
    """Show the SQLite query plan as a learning aid, not as PostgreSQL evidence."""
    plan = connection.execute("EXPLAIN QUERY PLAN " + REPORT_SQL).fetchall()
    print("\nQUERY PLAN")
    for item in plan:
        print(" | ".join(str(value) for value in item))



def main() -> int:
    connection = connect()
    try:
        load_demo_data(connection)
        validate_data(connection)
        print_report(connection)
        explain_query(connection)
        print("\nLearning note:", "Bucket event dates into consistent periods, calculate daily revenue, apply rolling-window averages, and compare each period with its previous period.")
        return 0
    except (sqlite3.Error, ValueError, TypeError) as exc:
        print(f"Execution failed: {exc}", file=sys.stderr)
        return 1
    finally:
        connection.close()


if __name__ == "__main__":
    raise SystemExit(main())
