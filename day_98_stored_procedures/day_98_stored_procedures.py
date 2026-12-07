#!/usr/bin/env python3
"""
Stored Procedures: procedural database logic and transaction management.

Demonstrates:
- Stored procedure concepts through executable database operations.
- Input validation and business rules.
- Transaction boundaries and rollback.
- Inventory reservation, shipment, and cancellation.
- Parameterized SQL and protection against SQL injection.
- Audit logging and exception handling.

Runtime: Python 3.10+
Dependencies: Python standard library (sqlite3).
"""

from __future__ import annotations

import sqlite3
import logging
from dataclasses import dataclass
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("stored_procedures")


class OrderStatus(str, Enum):
    PENDING = "PENDING"
    RESERVED = "RESERVED"
    SHIPPED = "SHIPPED"
    CANCELLED = "CANCELLED"


class ProcedureError(Exception):
    """Base exception for simulated stored procedure failures."""


class ValidationError(ProcedureError):
    pass


class InsufficientInventoryError(ProcedureError):
    pass


class InvalidStateError(ProcedureError):
    pass


@dataclass(frozen=True)
class OrderItem:
    product_id: int
    quantity: int


@dataclass(frozen=True)
class ProcedureResult:
    success: bool
    message: str
    order_id: Optional[int] = None


class Database:
    """Manages database connections and transaction configuration."""

    def __init__(self, database_path: str = ":memory:"):
        self.database_path = database_path
        self.connection = sqlite3.connect(
            database_path,
            isolation_level=None
        )
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self.create_schema()

    def create_schema(self) -> None:
        self.connection.executescript("""
            CREATE TABLE IF NOT EXISTS products (
                product_id INTEGER PRIMARY KEY,
                product_name TEXT NOT NULL UNIQUE,
                stock INTEGER NOT NULL CHECK(stock >= 0),
                unit_price NUMERIC NOT NULL CHECK(unit_price >= 0)
            );

            CREATE TABLE IF NOT EXISTS orders (
                order_id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_name TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'PENDING'
                    CHECK(status IN (
                        'PENDING',
                        'RESERVED',
                        'SHIPPED',
                        'CANCELLED'
                    )),
                total_amount NUMERIC NOT NULL DEFAULT 0
                    CHECK(total_amount >= 0),
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS order_items (
                order_id INTEGER NOT NULL,
                product_id INTEGER NOT NULL,
                quantity INTEGER NOT NULL CHECK(quantity > 0),
                unit_price NUMERIC NOT NULL CHECK(unit_price >= 0),
                PRIMARY KEY(order_id, product_id),
                FOREIGN KEY(order_id)
                    REFERENCES orders(order_id),
                FOREIGN KEY(product_id)
                    REFERENCES products(product_id)
            );

            CREATE TABLE IF NOT EXISTS inventory_movements (
                movement_id INTEGER PRIMARY KEY AUTOINCREMENT,
                product_id INTEGER NOT NULL,
                order_id INTEGER NOT NULL,
                movement_type TEXT NOT NULL
                    CHECK(movement_type IN (
                        'RESERVE',
                        'RELEASE',
                        'SHIP'
                    )),
                quantity INTEGER NOT NULL CHECK(quantity > 0),
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY(product_id)
                    REFERENCES products(product_id),
                FOREIGN KEY(order_id)
                    REFERENCES orders(order_id)
            );

            CREATE TABLE IF NOT EXISTS procedure_audit (
                audit_id INTEGER PRIMARY KEY AUTOINCREMENT,
                procedure_name TEXT NOT NULL,
                order_id INTEGER,
                outcome TEXT NOT NULL,
                details TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE INDEX IF NOT EXISTS idx_orders_status
                ON orders(status);

            CREATE INDEX IF NOT EXISTS idx_movements_order
                ON inventory_movements(order_id);
        """)

    def close(self) -> None:
        self.connection.close()


class StoredProcedureEngine:
    """
    Simulates database stored procedures.

    Each public procedure owns its transaction.
    A failure rolls back every database change made
    during that procedure invocation.
    """

    def __init__(self, database: Database):
        self.db = database
        self.conn = database.connection

    def _audit(
        self,
        procedure: str,
        order_id: Optional[int],
        outcome: str,
        details: str
    ) -> None:
        self.conn.execute(
            """
            INSERT INTO procedure_audit
                (procedure_name, order_id, outcome, details)
            VALUES (?, ?, ?, ?)
            """,
            (procedure, order_id, outcome, details)
        )

    def _get_order(self, order_id: int) -> sqlite3.Row:
        row = self.conn.execute(
            "SELECT * FROM orders WHERE order_id = ?",
            (order_id,)
        ).fetchone()

        if row is None:
            raise ValidationError(
                f"Order {order_id} does not exist."
            )

        return row

    def create_order(
        self,
        customer_name: str,
        items: list[OrderItem]
    ) -> ProcedureResult:
        if not customer_name or not customer_name.strip():
            raise ValidationError("Customer name is required.")

        if not items:
            raise ValidationError("An order needs at least one item.")

        if any(
            item.product_id <= 0 or item.quantity <= 0
            for item in items
        ):
            raise ValidationError("Invalid product or quantity.")

        quantities: dict[int, int] = {}

        for item in items:
            quantities[item.product_id] = (
                quantities.get(item.product_id, 0) + item.quantity
            )

        try:
            self.conn.execute("BEGIN IMMEDIATE")

            cursor = self.conn.execute(
                "INSERT INTO orders(customer_name) VALUES (?)",
                (customer_name.strip(),)
            )
            order_id = cursor.lastrowid
            total = 0.0

            for product_id, quantity in sorted(quantities.items()):
                product = self.conn.execute(
                    """
                    SELECT unit_price
                    FROM products
                    WHERE product_id = ?
                    """,
                    (product_id,)
                ).fetchone()

                if product is None:
                    raise ValidationError(
                        f"Product {product_id} does not exist."
                    )

                price = float(product["unit_price"])
                total += price * quantity

                self.conn.execute(
                    """
                    INSERT INTO order_items
                        (order_id, product_id, quantity, unit_price)
                    VALUES (?, ?, ?, ?)
                    """,
                    (order_id, product_id, quantity, price)
                )

            self.conn.execute(
                """
                UPDATE orders
                SET total_amount = ?
                WHERE order_id = ?
                """,
                (round(total, 2), order_id)
            )

            self._audit(
                "create_order",
                order_id,
                "SUCCESS",
                "Order and order items created."
            )

            self.conn.commit()

            return ProcedureResult(
                True,
                "Order created successfully.",
                order_id
            )

        except Exception:
            self.conn.rollback()
            logger.exception("create_order failed")
            raise

    def reserve_inventory(self, order_id: int) -> ProcedureResult:
        try:
            self.conn.execute("BEGIN IMMEDIATE")

            order = self._get_order(order_id)

            if order["status"] != OrderStatus.PENDING.value:
                raise InvalidStateError(
                    "Only pending orders can reserve inventory."
                )

            items = self.conn.execute(
                """
                SELECT product_id, quantity
                FROM order_items
                WHERE order_id = ?
                ORDER BY product_id
                """,
                (order_id,)
            ).fetchall()

            if not items:
                raise ValidationError("Order has no items.")

            # Validate all stock before modifying inventory.
            for item in items:
                product = self.conn.execute(
                    """
                    SELECT stock, product_name
                    FROM products
                    WHERE product_id = ?
                    """,
                    (item["product_id"],)
                ).fetchone()

                if product is None:
                    raise ValidationError("Referenced product missing.")

                if product["stock"] < item["quantity"]:
                    raise InsufficientInventoryError(
                        f"Insufficient stock for "
                        f"{product['product_name']}"
                    )

            # Apply inventory changes only after successful validation.
            for item in items:
                self.conn.execute(
                    """
                    UPDATE products
                    SET stock = stock - ?
                    WHERE product_id = ?
                    """,
                    (item["quantity"], item["product_id"])
                )

                self.conn.execute(
                    """
                    INSERT INTO inventory_movements
                        (product_id, order_id, movement_type, quantity)
                    VALUES (?, ?, 'RESERVE', ?)
                    """,
                    (
                        item["product_id"],
                        order_id,
                        item["quantity"]
                    )
                )

            self.conn.execute(
                "UPDATE orders SET status = 'RESERVED' WHERE order_id = ?",
                (order_id,)
            )

            self._audit(
                "reserve_inventory",
                order_id,
                "SUCCESS",
                "Inventory reserved atomically."
            )

            self.conn.commit()

            return ProcedureResult(
                True,
                "Inventory reserved.",
                order_id
            )

        except Exception:
            self.conn.rollback()
            logger.exception("reserve_inventory failed")
            raise

    def ship_order(self, order_id: int) -> ProcedureResult:
        try:
            self.conn.execute("BEGIN IMMEDIATE")

            order = self._get_order(order_id)

            if order["status"] != OrderStatus.RESERVED.value:
                raise InvalidStateError(
                    "Only reserved orders can be shipped."
                )

            self.conn.execute(
                "UPDATE orders SET status = 'SHIPPED' WHERE order_id = ?",
                (order_id,)
            )

            self.conn.execute(
                """
                INSERT INTO inventory_movements
                    (product_id, order_id, movement_type, quantity)
                SELECT product_id, order_id, 'SHIP', quantity
                FROM order_items
                WHERE order_id = ?
                """,
                (order_id,)
            )

            self._audit(
                "ship_order",
                order_id,
                "SUCCESS",
                "Order shipped."
            )

            self.conn.commit()

            return ProcedureResult(True, "Order shipped.", order_id)

        except Exception:
            self.conn.rollback()
            logger.exception("ship_order failed")
            raise

    def cancel_order(self, order_id: int) -> ProcedureResult:
        try:
            self.conn.execute("BEGIN IMMEDIATE")

            order = self._get_order(order_id)

            if order["status"] not in (
                OrderStatus.PENDING.value,
                OrderStatus.RESERVED.value
            ):
                raise InvalidStateError(
                    "Only pending or reserved orders can be cancelled."
                )

            if order["status"] == OrderStatus.RESERVED.value:
                items = self.conn.execute(
                    """
                    SELECT product_id, quantity
                    FROM order_items
                    WHERE order_id = ?
                    """,
                    (order_id,)
                ).fetchall()

                for item in items:
                    self.conn.execute(
                        """
                        UPDATE products
                        SET stock = stock + ?
                        WHERE product_id = ?
                        """,
                        (item["quantity"], item["product_id"])
                    )

                    self.conn.execute(
                        """
                        INSERT INTO inventory_movements
                            (product_id, order_id, movement_type, quantity)
                        VALUES (?, ?, 'RELEASE', ?)
                        """,
                        (
                            item["product_id"],
                            order_id,
                            item["quantity"]
                        )
                    )

            self.conn.execute(
                "UPDATE orders SET status = 'CANCELLED' WHERE order_id = ?",
                (order_id,)
            )

            self._audit(
                "cancel_order",
                order_id,
                "SUCCESS",
                "Order cancelled."
            )

            self.conn.commit()

            return ProcedureResult(
                True,
                "Order cancelled.",
                order_id
            )

        except Exception:
            self.conn.rollback()
            logger.exception("cancel_order failed")
            raise

    def get_order_report(self, order_id: int) -> dict:
        order = self._get_order(order_id)

        items = self.conn.execute(
            """
            SELECT
                p.product_name,
                oi.quantity,
                oi.unit_price,
                oi.quantity * oi.unit_price AS line_total
            FROM order_items oi
            JOIN products p
                ON p.product_id = oi.product_id
            WHERE oi.order_id = ?
            ORDER BY p.product_name
            """,
            (order_id,)
        ).fetchall()

        return {
            "order_id": order["order_id"],
            "customer": order["customer_name"],
            "status": order["status"],
            "total": float(order["total_amount"]),
            "items": [dict(item) for item in items]
        }


def seed_database(database: Database) -> None:
    database.connection.executemany(
        """
        INSERT INTO products
            (product_id, product_name, stock, unit_price)
        VALUES (?, ?, ?, ?)
        """,
        [
            (1, "Industrial Sensor", 100, 2500.00),
            (2, "Network Controller", 40, 7500.00),
            (3, "Security Camera", 25, 4500.00),
            (4, "Power Supply", 60, 1200.00)
        ]
    )


def run_tests(engine: StoredProcedureEngine) -> None:
    """Basic assertions covering successful and failed procedures."""

    # A missing product must not leave a partially created order.
    before = engine.conn.execute(
        "SELECT COUNT(*) FROM orders"
    ).fetchone()[0]

    try:
        engine.create_order(
            "Invalid Customer",
            [OrderItem(999, 1)]
        )
        raise AssertionError("Missing product should fail.")
    except ValidationError:
        pass

    after = engine.conn.execute(
        "SELECT COUNT(*) FROM orders"
    ).fetchone()[0]

    assert before == after

    # An order exceeding stock must not partially reserve products.
    insufficient = engine.create_order(
        "Test Customer",
        [OrderItem(1, 101)]
    )

    original_stock = engine.conn.execute(
        "SELECT stock FROM products WHERE product_id = 1"
    ).fetchone()[0]

    try:
        engine.reserve_inventory(insufficient.order_id)
        raise AssertionError("Insufficient stock should fail.")
    except InsufficientInventoryError:
        pass

    current_stock = engine.conn.execute(
        "SELECT stock FROM products WHERE product_id = 1"
    ).fetchone()[0]

    assert original_stock == current_stock

    # A shipped order cannot be cancelled.
    valid = engine.create_order(
        "Test Customer",
        [OrderItem(4, 2)]
    )

    engine.reserve_inventory(valid.order_id)
    engine.ship_order(valid.order_id)

    try:
        engine.cancel_order(valid.order_id)
        raise AssertionError("Shipped order cannot be cancelled.")
    except InvalidStateError:
        pass

    print("All automated tests passed.")


def main() -> None:
    database = Database()
    engine = StoredProcedureEngine(database)

    try:
        seed_database(database)

        print("\n--- STORED PROCEDURE SIMULATION ---")

        result = engine.create_order(
            "National Infrastructure Services",
            [
                OrderItem(1, 3),
                OrderItem(2, 1),
                OrderItem(4, 2)
            ]
        )

        order_id = result.order_id
        print(result.message, "Order:", order_id)

        print("\n1. Reserve inventory")
        print(engine.reserve_inventory(order_id))

        print("\n2. Inspect order")
        print(engine.get_order_report(order_id))

        print("\n3. Ship order")
        print(engine.ship_order(order_id))

        print("\n4. Attempt invalid cancellation")

        try:
            engine.cancel_order(order_id)
        except InvalidStateError as error:
            print("Expected failure:", error)

        print("\n5. Test transaction rollback")
        run_tests(engine)

        print("\n6. Procedure execution audit")
        rows = database.connection.execute(
            """
            SELECT procedure_name, order_id, outcome, details
            FROM procedure_audit
            ORDER BY audit_id
            """
        ).fetchall()

        for row in rows:
            print(dict(row))

        print("\n7. Final inventory")

        inventory = database.connection.execute(
            """
            SELECT product_name, stock
            FROM products
            ORDER BY product_id
            """
        ).fetchall()

        for item in inventory:
            print(dict(item))

    except sqlite3.Error:
        logger.exception("Database operation failed")
        raise

    finally:
        database.close()


if __name__ == "__main__":
    main()
