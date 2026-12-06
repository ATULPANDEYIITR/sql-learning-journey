#!/usr/bin/env python3
"""
PL/pgSQL Learning Model: Variables, Control Flow, IF, LOOP, and Exceptions.

Scenario:
A warehouse processes customer orders, checks inventory, updates stock,
and records successful or rejected transactions.

Python provides an executable model of the database workflow.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Optional
import json
from pathlib import Path


class OrderStatus(Enum):
    PENDING = "PENDING"
    PROCESSING = "PROCESSING"
    COMPLETED = "COMPLETED"
    REJECTED = "REJECTED"


class OrderError(Exception):
    """Base exception for order-processing failures."""


class InsufficientStockError(OrderError):
    """Raised when inventory cannot satisfy an order."""


class InvalidOrderError(OrderError):
    """Raised when an order contains invalid information."""


@dataclass
class Product:
    product_id: int
    name: str
    stock: int
    price: float

    def validate(self) -> None:
        if self.product_id <= 0:
            raise ValueError("Product ID must be positive.")
        if not self.name.strip():
            raise ValueError("Product name cannot be empty.")
        if self.stock < 0:
            raise ValueError("Stock cannot be negative.")
        if self.price < 0:
            raise ValueError("Price cannot be negative.")


@dataclass
class OrderItem:
    product_id: int
    quantity: int


@dataclass
class Order:
    order_id: int
    customer: str
    items: list[OrderItem]
    status: OrderStatus = OrderStatus.PENDING
    total: float = 0.0


@dataclass
class AuditEntry:
    order_id: int
    event: str
    details: str


@dataclass
class Warehouse:
    products: dict[int, Product] = field(default_factory=dict)
    orders: dict[int, Order] = field(default_factory=dict)
    audit_log: list[AuditEntry] = field(default_factory=list)

    def add_product(self, product: Product) -> None:
        product.validate()

        if product.product_id in self.products:
            raise ValueError("Duplicate product ID.")

        self.products[product.product_id] = product

    def add_order(self, order: Order) -> None:
        if order.order_id <= 0:
            raise InvalidOrderError("Invalid order ID.")

        if order.order_id in self.orders:
            raise InvalidOrderError("Duplicate order ID.")

        if not order.customer.strip():
            raise InvalidOrderError("Customer name is required.")

        if not order.items:
            raise InvalidOrderError("An order must contain items.")

        for item in order.items:
            if item.quantity <= 0:
                raise InvalidOrderError("Quantity must be positive.")

            if item.product_id not in self.products:
                raise InvalidOrderError("Unknown product.")

        self.orders[order.order_id] = order

    def log(self, order_id: int, event: str, details: str) -> None:
        self.audit_log.append(
            AuditEntry(order_id, event, details)
        )

    def process_order(self, order_id: int) -> bool:
        order = self.orders.get(order_id)

        if order is None:
            raise InvalidOrderError("Order does not exist.")

        if order.status != OrderStatus.PENDING:
            raise InvalidOrderError("Order is not pending.")

        # Snapshot inventory to support atomic rollback.
        original_stock = {
            product_id: product.stock
            for product_id, product in self.products.items()
        }

        order.status = OrderStatus.PROCESSING
        total = 0.0

        try:
            # Validate the complete order before changing inventory.
            for item in order.items:
                product = self.products[item.product_id]

                if product.stock < item.quantity:
                    raise InsufficientStockError(
                        f"{product.name}: requested {item.quantity}, "
                        f"available {product.stock}"
                    )

            # LOOP equivalent: process each order item.
            index = 0

            while index < len(order.items):
                item = order.items[index]
                product = self.products[item.product_id]

                product.stock -= item.quantity
                total += product.price * item.quantity

                index += 1

            order.total = round(total, 2)
            order.status = OrderStatus.COMPLETED

            self.log(
                order_id,
                "COMPLETED",
                f"Order processed. Total: {order.total:.2f}"
            )

            return True

        except InsufficientStockError as error:
            # Restore all inventory changes if processing fails.
            for product_id, previous_stock in original_stock.items():
                self.products[product_id].stock = previous_stock

            order.total = 0.0
            order.status = OrderStatus.REJECTED

            self.log(order_id, "REJECTED", str(error))

            return False

        except Exception:
            for product_id, previous_stock in original_stock.items():
                self.products[product_id].stock = previous_stock

            order.status = OrderStatus.PENDING
            raise

    def inventory_report(self) -> list[dict]:
        return [
            {
                "product_id": product.product_id,
                "name": product.name,
                "stock": product.stock,
                "price": product.price
            }
            for product in self.products.values()
        ]

    def save_audit(self, filename: str) -> None:
        records = [
            {
                "order_id": entry.order_id,
                "event": entry.event,
                "details": entry.details
            }
            for entry in self.audit_log
        ]

        path = Path(filename)
        temporary = path.with_suffix(path.suffix + ".tmp")

        try:
            temporary.write_text(
                json.dumps(records, indent=2),
                encoding="utf-8"
            )
            temporary.replace(path)
        except OSError as error:
            temporary.unlink(missing_ok=True)
            raise RuntimeError("Unable to save audit log.") from error


def demonstrate_control_flow() -> None:
    """Demonstrate variables, IF, LOOP, and exception handling."""

    counter = 1
    total = 0

    print("\nCONTROL FLOW DEMONSTRATION")

    # LOOP equivalent with a terminating condition.
    while True:
        if counter > 5:
            break

        if counter % 2 == 0:
            print(f"{counter}: EVEN")
        else:
            print(f"{counter}: ODD")

        total += counter
        counter += 1

    print("Total:", total)

    try:
        divisor = 0

        if divisor == 0:
            raise ZeroDivisionError("Division by zero is not permitted.")

        print(10 / divisor)

    except ZeroDivisionError as error:
        print("EXCEPTION:", error)

    finally:
        print("Control flow demonstration finished.")


def run_tests() -> None:
    warehouse = Warehouse()

    warehouse.add_product(Product(101, "Laptop", 10, 55000.00))
    warehouse.add_product(Product(102, "Keyboard", 20, 1500.00))
    warehouse.add_product(Product(103, "Mouse", 30, 700.00))

    warehouse.add_order(
        Order(
            1001,
            "Customer A",
            [
                OrderItem(101, 2),
                OrderItem(102, 3)
            ]
        )
    )

    warehouse.add_order(
        Order(
            1002,
            "Customer B",
            [
                OrderItem(101, 50),
                OrderItem(103, 2)
            ]
        )
    )

    warehouse.add_order(
        Order(
            1003,
            "Customer C",
            [
                OrderItem(102, 2),
                OrderItem(103, 4)
            ]
        )
    )

    print("WAREHOUSE ORDER PROCESSING")

    for order_id in (1001, 1002, 1003):
        success = warehouse.process_order(order_id)
        order = warehouse.orders[order_id]

        print(
            f"Order {order_id}: {order.status.value}, "
            f"success={success}, total={order.total:.2f}"
        )

    assert warehouse.orders[1001].status == OrderStatus.COMPLETED
    assert warehouse.orders[1002].status == OrderStatus.REJECTED
    assert warehouse.orders[1003].status == OrderStatus.COMPLETED

    assert warehouse.products[101].stock == 8
    assert warehouse.products[102].stock == 15
    assert warehouse.products[103].stock == 26

    print("\nINVENTORY REPORT")
    print(json.dumps(warehouse.inventory_report(), indent=2))

    print("\nAUDIT LOG")

    for entry in warehouse.audit_log:
        print(
            f"{entry.order_id} | {entry.event} | {entry.details}"
        )

    warehouse.save_audit("warehouse_audit.json")

    demonstrate_control_flow()

    print("\nALL ASSERTIONS PASSED.")


if __name__ == "__main__":
    try:
        run_tests()
    except (ValueError, OrderError, RuntimeError) as error:
        print(f"APPLICATION ERROR: {error}")
        raise
