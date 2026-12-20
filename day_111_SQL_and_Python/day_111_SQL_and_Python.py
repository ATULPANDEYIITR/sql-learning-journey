#!/usr/bin/env python3
"""Day 111: SQL + Python. See README.md for concepts, assumptions and exercises."""
from __future__ import annotations
import sqlite3
import sys
from typing import Any

DAY = 111
TOPIC = "SQL + Python"
QUERY = "SELECT order_id, customer_id, order_date, product, quantity, quantity * unit_price AS revenue FROM orders WHERE region = ? ORDER BY order_date, order_id;"
PARAMETERS: tuple[Any, ...] = ("North",)

SCHEMA = """
CREATE TABLE IF NOT EXISTS customers (
 customer_id INTEGER PRIMARY KEY, customer_name TEXT NOT NULL, signup_date TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS orders (
 order_id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customers(customer_id),
 order_date TEXT NOT NULL, region TEXT NOT NULL, channel TEXT NOT NULL, product TEXT NOT NULL,
 quantity INTEGER NOT NULL CHECK(quantity > 0), unit_price REAL NOT NULL CHECK(unit_price >= 0),
 unit_cost REAL NOT NULL CHECK(unit_cost >= 0)
);
CREATE INDEX IF NOT EXISTS idx_orders_customer_date ON orders(customer_id, order_date);
CREATE INDEX IF NOT EXISTS idx_orders_region_date ON orders(region, order_date);
"""
CUSTOMERS = [
    (101,"Asha","2025-11-12"),(102,"Ravi","2025-12-01"),
    (103,"Mira","2025-12-15"),(104,"Kabir","2025-12-20"),
    (105,"Nila","2025-12-28"),(106,"Dev","2025-12-30")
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
    connection = sqlite3.connect(":memory:")
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    connection.executescript(SCHEMA)
    return connection

def load_data(connection: sqlite3.Connection) -> None:
    with connection:
        connection.executemany("INSERT INTO customers VALUES (?, ?, ?)", CUSTOMERS)
        connection.executemany("INSERT INTO orders VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", ORDERS)

def validate(connection: sqlite3.Connection) -> None:
    checks = {
        "orphan_customer": "SELECT COUNT(*) FROM orders o LEFT JOIN customers c USING(customer_id) WHERE c.customer_id IS NULL",
        "invalid_quantity": "SELECT COUNT(*) FROM orders WHERE quantity <= 0",
        "invalid_prices": "SELECT COUNT(*) FROM orders WHERE unit_price < 0 OR unit_cost < 0"
    }
    failed = {name: connection.execute(sql).fetchone()[0] for name, sql in checks.items()}
    failed = {name: count for name, count in failed.items() if count}
    if failed:
        raise ValueError(f"Data validation failed: {failed}")

def report(connection: sqlite3.Connection) -> None:
    print("=" * 86)
    print(f"DAY {DAY}: {TOPIC}")
    print("=" * 86)
    cursor = connection.execute(QUERY, PARAMETERS)
    rows = cursor.fetchall()
    columns = [item[0] for item in cursor.description or []]
    if not rows:
        print("No rows returned.")
        return
    print(" | ".join(columns))
    for row in rows:
        print(" | ".join(str(row[column]) for column in columns))


def optional_postgres_example(region: str) -> None:
    """psycopg 3 example. Install psycopg[binary] and set DATABASE_URL."""
    import os
    try:
        import psycopg
    except ImportError as exc:
        raise RuntimeError("Install psycopg[binary] for PostgreSQL access.") from exc
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is not configured.")
    with psycopg.connect(url) as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT order_id, order_date, quantity * unit_price AS revenue FROM orders WHERE region = %s ORDER BY order_date",
                (region,),
            )
            for record in cursor.fetchall():
                print(record)

def main() -> int:
    connection = connect()
    try:
        load_data(connection)
        validate(connection)
        report(connection)
        print("\nLearning focus:", "Connect Python to relational databases, execute parameterized SQL, manage transaction boundaries, retrieve typed rows, and handle database errors without leaking credentials.")
        return 0
    except (sqlite3.Error, ValueError, TypeError) as exc:
        print("Execution failed:", exc, file=sys.stderr)
        return 1
    finally:
        connection.close()

if __name__ == "__main__":
    raise SystemExit(main())
