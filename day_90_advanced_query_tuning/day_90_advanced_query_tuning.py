#!/usr/bin/env python3
"""
Advanced Query Tuning
Slow query analysis, execution plans, database statistics,
index optimization, bottleneck identification, and benchmarking.

Requires Python 3.10+.
Uses only the Python standard library and SQLite.
"""

from __future__ import annotations

import json
import logging
import random
import sqlite3
import statistics
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any
from enum import Enum


DATABASE = Path("query_tuning_lab.db")
RANDOM_SEED = 42

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("query-tuning")


class Severity(Enum):
    LOW = "LOW"
    MEDIUM = "MEDIUM"
    HIGH = "HIGH"
    CRITICAL = "CRITICAL"


@dataclass(frozen=True)
class QueryMetric:
    name: str
    duration_ms: float
    rows_returned: int
    plan: tuple[str, ...]


@dataclass(frozen=True)
class Recommendation:
    severity: Severity
    category: str
    description: str
    suggested_action: str


class DatabaseError(Exception):
    """Raised when a database operation fails."""


class QueryAnalyzer:
    def __init__(self, database: Path):
        self.database = database
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row

        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA journal_mode = WAL")
        self.connection.execute("PRAGMA busy_timeout = 5000")

    def close(self) -> None:
        self.connection.close()

    def execute(self, sql: str, parameters: tuple = ()) -> sqlite3.Cursor:
        try:
            return self.connection.execute(sql, parameters)
        except sqlite3.Error as exc:
            raise DatabaseError(str(exc)) from exc

    def create_schema(self) -> None:
        script = """
        CREATE TABLE IF NOT EXISTS customers (
            customer_id INTEGER PRIMARY KEY,
            customer_name TEXT NOT NULL,
            region TEXT NOT NULL,
            active INTEGER NOT NULL CHECK(active IN (0, 1)),
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS orders (
            order_id INTEGER PRIMARY KEY,
            customer_id INTEGER NOT NULL,
            order_date TEXT NOT NULL,
            status TEXT NOT NULL,
            total_amount REAL NOT NULL CHECK(total_amount >= 0),
            FOREIGN KEY(customer_id)
                REFERENCES customers(customer_id)
        );

        CREATE TABLE IF NOT EXISTS order_items (
            item_id INTEGER PRIMARY KEY,
            order_id INTEGER NOT NULL,
            product_name TEXT NOT NULL,
            quantity INTEGER NOT NULL CHECK(quantity > 0),
            unit_price REAL NOT NULL CHECK(unit_price >= 0),
            FOREIGN KEY(order_id)
                REFERENCES orders(order_id)
        );
        """

        self.connection.executescript(script)
        logger.info("Database schema initialized.")

    def populate(self, customers: int = 1000,
                 orders: int = 30000) -> None:
        if customers <= 0 or orders < 0:
            raise ValueError("Invalid dataset dimensions.")

        rng = random.Random(RANDOM_SEED)

        regions = ["North", "South", "East", "West"]
        statuses = ["PENDING", "PAID", "SHIPPED", "CANCELLED"]

        try:
            with self.connection:
                self.connection.execute("DELETE FROM order_items")
                self.connection.execute("DELETE FROM orders")
                self.connection.execute("DELETE FROM customers")

                customer_rows = [
                    (
                        customer_id,
                        f"Customer {customer_id}",
                        rng.choice(regions),
                        rng.randint(0, 1),
                        f"2024-{rng.randint(1, 12):02d}-01"
                    )
                    for customer_id in range(1, customers + 1)
                ]

                self.connection.executemany(
                    """
                    INSERT INTO customers
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    customer_rows
                )

                order_rows = []
                item_rows = []
                item_id = 1

                for order_id in range(1, orders + 1):
                    customer_id = rng.randint(1, customers)
                    month = rng.randint(1, 12)
                    day = rng.randint(1, 28)
                    amount = round(rng.uniform(20, 5000), 2)

                    order_rows.append((
                        order_id,
                        customer_id,
                        f"2025-{month:02d}-{day:02d}",
                        rng.choice(statuses),
                        amount
                    ))

                    for _ in range(rng.randint(1, 4)):
                        quantity = rng.randint(1, 10)
                        price = round(rng.uniform(5, 500), 2)

                        item_rows.append((
                            item_id,
                            order_id,
                            f"Product {rng.randint(1, 100)}",
                            quantity,
                            price
                        ))
                        item_id += 1

                self.connection.executemany(
                    "INSERT INTO orders VALUES (?, ?, ?, ?, ?)",
                    order_rows
                )

                self.connection.executemany(
                    "INSERT INTO order_items VALUES (?, ?, ?, ?, ?)",
                    item_rows
                )

            logger.info(
                "Inserted %s customers and %s orders.",
                customers, orders
            )

        except sqlite3.Error as exc:
            raise DatabaseError(
                f"Dataset generation failed: {exc}"
            ) from exc

    def create_optimized_indexes(self) -> None:
        statements = [
            """
            CREATE INDEX IF NOT EXISTS idx_orders_status_date
            ON orders(status, order_date)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_orders_customer
            ON orders(customer_id)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_customers_region_active
            ON customers(region, active)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_items_order
            ON order_items(order_id)
            """
        ]

        with self.connection:
            for statement in statements:
                self.connection.execute(statement)

        logger.info("Optimization indexes created.")

    def collect_statistics(self) -> None:
        # ANALYZE refreshes SQLite's planner statistics.
        self.execute("ANALYZE")
        logger.info("Query planner statistics collected.")

    def explain(self, sql: str,
                parameters: tuple = ()) -> list[str]:
        cursor = self.execute(
            "EXPLAIN QUERY PLAN " + sql,
            parameters
        )

        return [
            str(row["detail"])
            for row in cursor.fetchall()
        ]

    def execute_timed(self, name: str, sql: str,
                      parameters: tuple = ()) -> QueryMetric:
        plan = self.explain(sql, parameters)

        start = time.perf_counter()

        cursor = self.execute(sql, parameters)
        rows = cursor.fetchall()

        duration = (time.perf_counter() - start) * 1000

        return QueryMetric(
            name=name,
            duration_ms=round(duration, 4),
            rows_returned=len(rows),
            plan=tuple(plan)
        )

    def detect_bottlenecks(
        self,
        metric: QueryMetric
    ) -> list[Recommendation]:

        recommendations = []
        plan_text = " ".join(metric.plan).upper()

        if "SCAN ORDERS" in plan_text:
            recommendations.append(
                Recommendation(
                    Severity.HIGH,
                    "FULL TABLE SCAN",
                    "The execution plan scans the orders table.",
                    "Evaluate indexes on selective filter and join columns."
                )
            )

        if "SCAN CUSTOMERS" in plan_text:
            recommendations.append(
                Recommendation(
                    Severity.MEDIUM,
                    "CUSTOMER TABLE SCAN",
                    "The customer table is scanned.",
                    "Evaluate an index matching the region and activity filters."
                )
            )

        if "TEMP B-TREE" in plan_text:
            recommendations.append(
                Recommendation(
                    Severity.MEDIUM,
                    "TEMPORARY SORT",
                    "The execution plan uses a temporary B-tree.",
                    "Evaluate an index supporting ORDER BY or GROUP BY."
                )
            )

        if metric.duration_ms > 100:
            recommendations.append(
                Recommendation(
                    Severity.HIGH,
                    "HIGH LATENCY",
                    f"Query execution took {metric.duration_ms} ms.",
                    "Inspect cardinality, access paths, joins and I/O."
                )
            )

        if not recommendations:
            recommendations.append(
                Recommendation(
                    Severity.LOW,
                    "NO OBVIOUS BOTTLENECK",
                    "No configured bottleneck pattern was detected.",
                    "Continue monitoring actual execution measurements."
                )
            )

        return recommendations

    def demonstrate_bad_query(self) -> QueryMetric:
        # Applying a function to the indexed date column can prevent
        # efficient use of a conventional date index.
        sql = """
        SELECT order_id, customer_id, total_amount
        FROM orders
        WHERE substr(order_date, 1, 7) = ?
          AND status = ?
        ORDER BY total_amount DESC
        """

        return self.execute_timed(
            "Unoptimized monthly order query",
            sql,
            ("2025-06", "PAID")
        )

    def demonstrate_optimized_query(self) -> QueryMetric:
        # A half-open date range preserves the original column
        # and allows the planner to consider a B-tree index.
        sql = """
        SELECT order_id, customer_id, total_amount
        FROM orders
        WHERE status = ?
          AND order_date >= ?
          AND order_date < ?
        ORDER BY total_amount DESC
        """

        return self.execute_timed(
            "Optimized monthly order query",
            sql,
            ("PAID", "2025-06-01", "2025-07-01")
        )

    def demonstrate_join_optimization(self) -> QueryMetric:
        sql = """
        SELECT
            c.region,
            COUNT(o.order_id) AS order_count,
            ROUND(SUM(o.total_amount), 2) AS revenue
        FROM customers c
        JOIN orders o
            ON o.customer_id = c.customer_id
        WHERE c.region = ?
          AND c.active = 1
          AND o.status = ?
        GROUP BY c.region
        """

        return self.execute_timed(
            "Regional revenue aggregation",
            sql,
            ("North", "PAID")
        )

    def benchmark(self, sql: str,
                  parameters: tuple = (),
                  iterations: int = 7) -> dict[str, float]:

        if iterations < 1 or iterations > 1000:
            raise ValueError("Iterations must be between 1 and 1000.")

        # First execution warms the SQLite page cache.
        self.execute(sql, parameters).fetchall()

        measurements = []

        for _ in range(iterations):
            start = time.perf_counter()
            self.execute(sql, parameters).fetchall()
            measurements.append(
                (time.perf_counter() - start) * 1000
            )

        return {
            "minimum_ms": round(min(measurements), 4),
            "maximum_ms": round(max(measurements), 4),
            "average_ms": round(statistics.mean(measurements), 4),
            "median_ms": round(statistics.median(measurements), 4),
            "p95_ms": round(
                sorted(measurements)[
                    min(
                        len(measurements) - 1,
                        int(len(measurements) * 0.95)
                    )
                ],
                4
            )
        }

    def report(self, metric: QueryMetric) -> dict[str, Any]:
        recommendations = self.detect_bottlenecks(metric)

        return {
            "query": metric.name,
            "execution_time_ms": metric.duration_ms,
            "rows_returned": metric.rows_returned,
            "execution_plan": list(metric.plan),
            "recommendations": [
                {
                    **asdict(item),
                    "severity": item.severity.value
                }
                for item in recommendations
            ]
        }


def run_tests(analyzer: QueryAnalyzer) -> None:
    assert analyzer.execute(
        "SELECT COUNT(*) FROM customers"
    ).fetchone()[0] > 0

    assert analyzer.execute(
        "SELECT COUNT(*) FROM orders"
    ).fetchone()[0] > 0

    assert len(
        analyzer.explain("SELECT * FROM orders WHERE order_id = ?", (1,))
    ) > 0

    try:
        analyzer.populate(customers=0, orders=10)
        raise AssertionError("Invalid population was accepted.")
    except ValueError:
        pass

    logger.info("All validation tests passed.")


def main() -> None:
    analyzer = QueryAnalyzer(DATABASE)

    try:
        analyzer.create_schema()
        analyzer.populate()
        run_tests(analyzer)

        logger.info("Analyzing unoptimized query.")
        before = analyzer.demonstrate_bad_query()
        print(json.dumps(analyzer.report(before), indent=2))

        analyzer.create_optimized_indexes()
        analyzer.collect_statistics()

        logger.info("Analyzing optimized query.")
        after = analyzer.demonstrate_optimized_query()
        print(json.dumps(analyzer.report(after), indent=2))

        join_metric = analyzer.demonstrate_join_optimization()
        print(json.dumps(analyzer.report(join_metric), indent=2))

        benchmark = analyzer.benchmark(
            """
            SELECT order_id, total_amount
            FROM orders
            WHERE customer_id = ?
              AND status = ?
            """,
            (10, "PAID")
        )

        print("\nBENCHMARK RESULTS")
        print(json.dumps(benchmark, indent=2))

        print("\nQUERY TUNING COMPARISON")
        print(f"Before optimization: {before.duration_ms:.4f} ms")
        print(f"After optimization:  {after.duration_ms:.4f} ms")

        if before.duration_ms > 0:
            improvement = (
                (before.duration_ms - after.duration_ms)
                / before.duration_ms
            ) * 100

            print(
                f"Observed latency difference: {improvement:.2f}%"
            )

        print("\nQUERY TUNING EXERCISE COMPLETED")

    except (DatabaseError, sqlite3.Error, ValueError) as exc:
        logger.exception("Query tuning exercise failed: %s", exc)

    finally:
        analyzer.close()


if __name__ == "__main__":
    main()
