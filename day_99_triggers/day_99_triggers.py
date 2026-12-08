#!/usr/bin/env python3
"""
Database Triggers: BEFORE, AFTER, INSTEAD OF and Trigger Functions.

Executable SQLite demonstration covering:
- BEFORE INSERT and BEFORE UPDATE validation.
- AFTER INSERT, UPDATE and DELETE auditing.
- INSTEAD OF triggers on views.
- Trigger execution order and OLD/NEW values.
- Transaction rollback and integrity enforcement.
- Recursive-trigger considerations.
- Automated assertions and failure handling.

Run:
    python database_triggers.py
"""

from __future__ import annotations

import sqlite3
import logging
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

DATABASE = ":memory:"


class TriggerError(Exception):
    """Raised when a trigger rejects a database operation."""


@dataclass(frozen=True)
class Product:
    product_id: int
    name: str
    price: float
    quantity: int


class DatabaseManager:
    def __init__(self, database: str = DATABASE):
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA recursive_triggers = OFF")
        self.create_schema()
        self.create_triggers()

    def create_schema(self) -> None:
        schema = """
        CREATE TABLE IF NOT EXISTS products (
            product_id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            price REAL NOT NULL CHECK(price > 0),
            quantity INTEGER NOT NULL CHECK(quantity >= 0),
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE IF NOT EXISTS product_audit (
            audit_id INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id INTEGER NOT NULL,
            operation TEXT NOT NULL CHECK(
                operation IN ('INSERT', 'UPDATE', 'DELETE')
            ),
            old_price REAL,
            new_price REAL,
            old_quantity INTEGER,
            new_quantity INTEGER,
            changed_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE IF NOT EXISTS trigger_events (
            event_id INTEGER PRIMARY KEY AUTOINCREMENT,
            event_type TEXT NOT NULL,
            description TEXT NOT NULL,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE VIEW IF NOT EXISTS product_catalog AS
        SELECT
            product_id,
            name,
            price,
            quantity
        FROM products;
        """
        self.connection.executescript(schema)

    def create_triggers(self) -> None:
        triggers = """
        DROP TRIGGER IF EXISTS products_before_insert;
        DROP TRIGGER IF EXISTS products_before_update;
        DROP TRIGGER IF EXISTS products_after_insert;
        DROP TRIGGER IF EXISTS products_after_update;
        DROP TRIGGER IF EXISTS products_after_delete;
        DROP TRIGGER IF EXISTS catalog_instead_of_insert;
        DROP TRIGGER IF EXISTS catalog_instead_of_update;
        DROP TRIGGER IF EXISTS catalog_instead_of_delete;

        -- BEFORE INSERT: reject invalid business data.
        CREATE TRIGGER products_before_insert
        BEFORE INSERT ON products
        FOR EACH ROW
        BEGIN
            SELECT CASE
                WHEN LENGTH(TRIM(NEW.name)) = 0
                THEN RAISE(ABORT, 'Product name cannot be empty')
            END;

            SELECT CASE
                WHEN NEW.price <= 0
                THEN RAISE(ABORT, 'Product price must be positive')
            END;

            SELECT CASE
                WHEN NEW.quantity < 0
                THEN RAISE(ABORT, 'Product quantity cannot be negative')
            END;
        END;

        -- BEFORE UPDATE: prevent invalid modifications.
        CREATE TRIGGER products_before_update
        BEFORE UPDATE ON products
        FOR EACH ROW
        BEGIN
            SELECT CASE
                WHEN LENGTH(TRIM(NEW.name)) = 0
                THEN RAISE(ABORT, 'Updated name cannot be empty')
            END;

            SELECT CASE
                WHEN NEW.price <= 0
                THEN RAISE(ABORT, 'Updated price must be positive')
            END;

            SELECT CASE
                WHEN NEW.quantity < 0
                THEN RAISE(ABORT, 'Updated quantity cannot be negative')
            END;
        END;

        -- AFTER INSERT: record successful insertions.
        CREATE TRIGGER products_after_insert
        AFTER INSERT ON products
        FOR EACH ROW
        BEGIN
            INSERT INTO product_audit (
                product_id,
                operation,
                new_price,
                new_quantity
            )
            VALUES (
                NEW.product_id,
                'INSERT',
                NEW.price,
                NEW.quantity
            );

            INSERT INTO trigger_events (
                event_type,
                description
            )
            VALUES (
                'AFTER INSERT',
                'Product ' || NEW.product_id || ' created'
            );
        END;

        -- AFTER UPDATE: preserve old and new values.
        CREATE TRIGGER products_after_update
        AFTER UPDATE ON products
        FOR EACH ROW
        BEGIN
            INSERT INTO product_audit (
                product_id,
                operation,
                old_price,
                new_price,
                old_quantity,
                new_quantity
            )
            VALUES (
                NEW.product_id,
                'UPDATE',
                OLD.price,
                NEW.price,
                OLD.quantity,
                NEW.quantity
            );

            INSERT INTO trigger_events (
                event_type,
                description
            )
            VALUES (
                'AFTER UPDATE',
                'Product ' || NEW.product_id || ' modified'
            );
        END;

        -- AFTER DELETE: OLD remains available after deletion.
        CREATE TRIGGER products_after_delete
        AFTER DELETE ON products
        FOR EACH ROW
        BEGIN
            INSERT INTO product_audit (
                product_id,
                operation,
                old_price,
                old_quantity
            )
            VALUES (
                OLD.product_id,
                'DELETE',
                OLD.price,
                OLD.quantity
            );
        END;

        -- INSTEAD OF INSERT: redirect insertion through a view.
        CREATE TRIGGER catalog_instead_of_insert
        INSTEAD OF INSERT ON product_catalog
        FOR EACH ROW
        BEGIN
            INSERT INTO products (
                product_id,
                name,
                price,
                quantity
            )
            VALUES (
                NEW.product_id,
                NEW.name,
                NEW.price,
                NEW.quantity
            );
        END;

        -- INSTEAD OF UPDATE: redirect view updates.
        CREATE TRIGGER catalog_instead_of_update
        INSTEAD OF UPDATE ON product_catalog
        FOR EACH ROW
        BEGIN
            UPDATE products
            SET
                name = NEW.name,
                price = NEW.price,
                quantity = NEW.quantity,
                updated_at = CURRENT_TIMESTAMP
            WHERE product_id = OLD.product_id;
        END;

        -- INSTEAD OF DELETE: redirect view deletion.
        CREATE TRIGGER catalog_instead_of_delete
        INSTEAD OF DELETE ON product_catalog
        FOR EACH ROW
        BEGIN
            DELETE FROM products
            WHERE product_id = OLD.product_id;
        END;
        """
        self.connection.executescript(triggers)

    def insert_product(self, product: Product) -> None:
        try:
            with self.connection:
                self.connection.execute(
                    """
                    INSERT INTO products
                    (product_id, name, price, quantity)
                    VALUES (?, ?, ?, ?)
                    """,
                    (
                        product.product_id,
                        product.name,
                        product.price,
                        product.quantity
                    )
                )
            logging.info("Inserted product %s", product.name)

        except sqlite3.IntegrityError as error:
            raise TriggerError(str(error)) from error

    def update_product(
        self,
        product_id: int,
        price: float,
        quantity: int
    ) -> None:
        try:
            with self.connection:
                cursor = self.connection.execute(
                    """
                    UPDATE products
                    SET price = ?, quantity = ?,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE product_id = ?
                    """,
                    (price, quantity, product_id)
                )

                if cursor.rowcount == 0:
                    raise TriggerError("Product does not exist")

        except sqlite3.IntegrityError as error:
            raise TriggerError(str(error)) from error

    def insert_through_view(self, product: Product) -> None:
        with self.connection:
            self.connection.execute(
                """
                INSERT INTO product_catalog
                (product_id, name, price, quantity)
                VALUES (?, ?, ?, ?)
                """,
                (
                    product.product_id,
                    product.name,
                    product.price,
                    product.quantity
                )
            )

    def update_through_view(
        self,
        product_id: int,
        name: str,
        price: float,
        quantity: int
    ) -> None:
        with self.connection:
            cursor = self.connection.execute(
                """
                UPDATE product_catalog
                SET name = ?, price = ?, quantity = ?
                WHERE product_id = ?
                """,
                (name, price, quantity, product_id)
            )

            if cursor.rowcount == 0:
                raise TriggerError("Product does not exist")

    def delete_through_view(self, product_id: int) -> None:
        with self.connection:
            self.connection.execute(
                """
                DELETE FROM product_catalog
                WHERE product_id = ?
                """,
                (product_id,)
            )

    def get_products(self) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            """
            SELECT * FROM products
            ORDER BY product_id
            """
        ).fetchall()

        return [dict(row) for row in rows]

    def get_audit(self) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            """
            SELECT * FROM product_audit
            ORDER BY audit_id
            """
        ).fetchall()

        return [dict(row) for row in rows]

    def get_events(self) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            """
            SELECT * FROM trigger_events
            ORDER BY event_id
            """
        ).fetchall()

        return [dict(row) for row in rows]

    def trigger_report(self) -> dict[str, int]:
        result = self.connection.execute(
            """
            SELECT
                operation,
                COUNT(*) AS total
            FROM product_audit
            GROUP BY operation
            """
        ).fetchall()

        return {
            row["operation"]: row["total"]
            for row in result
        }

    def close(self) -> None:
        self.connection.close()


def run_tests(database: DatabaseManager) -> None:
    # BEFORE and AFTER INSERT.
    database.insert_product(
        Product(1, "Enterprise Laptop", 85000.0, 12)
    )

    # BEFORE and AFTER UPDATE.
    database.update_product(1, 90000.0, 10)

    # INSTEAD OF INSERT and underlying AFTER INSERT.
    database.insert_through_view(
        Product(2, "Network Switch", 25000.0, 8)
    )

    # INSTEAD OF UPDATE and underlying AFTER UPDATE.
    database.update_through_view(
        2, "Managed Network Switch", 28000.0, 7
    )

    # INSTEAD OF DELETE and underlying AFTER DELETE.
    database.delete_through_view(2)

    # Invalid data must be rejected.
    try:
        database.insert_product(
            Product(3, "Invalid Product", -100.0, 5)
        )
        raise AssertionError("Invalid price was accepted")

    except TriggerError:
        logging.info("Invalid price correctly rejected")

    # Empty names must be rejected.
    try:
        database.insert_product(
            Product(4, "   ", 100.0, 5)
        )
        raise AssertionError("Empty product name was accepted")

    except TriggerError:
        logging.info("Empty product name correctly rejected")

    # Negative stock must be rejected.
    try:
        database.update_product(1, 90000.0, -5)
        raise AssertionError("Negative quantity was accepted")

    except TriggerError:
        logging.info("Negative quantity correctly rejected")

    # A failed transaction must not create audit records.
    before = len(database.get_audit())

    try:
        with database.connection:
            database.connection.execute(
                """
                INSERT INTO products
                (product_id, name, price, quantity)
                VALUES (5, 'Temporary Product', 1000, 5)
                """
            )

            database.connection.execute(
                """
                INSERT INTO products
                (product_id, name, price, quantity)
                VALUES (1, 'Duplicate Product', 1000, 5)
                """
            )

    except sqlite3.IntegrityError:
        logging.info("Transaction rolled back after duplicate key")

    assert len(database.get_audit()) == before

    assert len(database.get_products()) == 1

    report = database.trigger_report()

    assert report["INSERT"] == 2
    assert report["UPDATE"] == 2
    assert report["DELETE"] == 1

    logging.info("All automated tests passed")


def main() -> None:
    database = DatabaseManager()

    try:
        run_tests(database)

        print("\nPRODUCTS")
        for product in database.get_products():
            print(product)

        print("\nAUDIT RECORDS")
        for record in database.get_audit():
            print(record)

        print("\nTRIGGER EVENTS")
        for event in database.get_events():
            print(event)

        print("\nTRIGGER REPORT")
        print(database.trigger_report())

    finally:
        database.close()


if __name__ == "__main__":
    main()
