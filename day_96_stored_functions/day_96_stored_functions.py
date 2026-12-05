"""
Stored Functions: PostgreSQL Function Development and Execution

Demonstrates:
- Function parameters and return types
- IN, OUT, INOUT parameter concepts
- Scalar and table-like results
- Validation and exception handling
- Function execution and composition
- Transaction behavior
- Function metadata and performance considerations

Requires PostgreSQL and psycopg is not required.
This script uses Python's standard library to model stored-function behavior.
"""

from dataclasses import dataclass
from decimal import Decimal, InvalidOperation
from typing import Callable, Any
from enum import Enum
import json
import logging
import sqlite3
from pathlib import Path

logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

DATABASE_FILE = Path("stored_functions_demo.db")


class FunctionError(Exception):
    """Base exception for stored-function operations."""


class ValidationError(FunctionError):
    """Raised when function arguments are invalid."""


class FunctionNotFoundError(FunctionError):
    """Raised when a requested function does not exist."""


class ReturnTypeError(FunctionError):
    """Raised when a function returns an unexpected type."""


class ParameterMode(Enum):
    IN = "IN"
    OUT = "OUT"
    INOUT = "INOUT"


@dataclass(frozen=True)
class FunctionParameter:
    name: str
    data_type: str
    mode: ParameterMode = ParameterMode.IN


@dataclass
class FunctionDefinition:
    name: str
    parameters: tuple[FunctionParameter, ...]
    return_type: str
    implementation: Callable[..., Any]
    description: str


class FunctionRegistry:
    """Provides a safe, validated function-dispatch mechanism."""

    def __init__(self):
        self._functions: dict[str, FunctionDefinition] = {}

    def register(self, definition: FunctionDefinition) -> None:
        if not definition.name.isidentifier():
            raise ValidationError("Invalid function name.")

        if definition.name in self._functions:
            raise ValidationError(
                f"Function already registered: {definition.name}"
            )

        self._functions[definition.name] = definition

    def execute(self, name: str, *args) -> Any:
        definition = self._functions.get(name)

        if definition is None:
            raise FunctionNotFoundError(name)

        expected = len(definition.parameters)

        if len(args) != expected:
            raise ValidationError(
                f"{name} expects {expected} arguments; received {len(args)}."
            )

        result = definition.implementation(*args)

        if definition.return_type == "INTEGER":
            if isinstance(result, bool) or not isinstance(result, int):
                raise ReturnTypeError("Expected INTEGER return value.")

        elif definition.return_type == "NUMERIC":
            if not isinstance(result, (int, float, Decimal)):
                raise ReturnTypeError("Expected NUMERIC return value.")

        elif definition.return_type == "TEXT":
            if not isinstance(result, str):
                raise ReturnTypeError("Expected TEXT return value.")

        return result

    def describe(self) -> list[dict]:
        return [
            {
                "name": function.name,
                "parameters": [
                    {
                        "name": parameter.name,
                        "type": parameter.data_type,
                        "mode": parameter.mode.value
                    }
                    for parameter in function.parameters
                ],
                "return_type": function.return_type,
                "description": function.description
            }
            for function in self._functions.values()
        ]


# Fundamental scalar functions.

def calculate_total(price: Decimal, quantity: int) -> Decimal:
    if price < 0:
        raise ValidationError("Price cannot be negative.")

    if quantity < 0:
        raise ValidationError("Quantity cannot be negative.")

    if quantity > 1_000_000:
        raise ValidationError("Quantity exceeds permitted limit.")

    return (price * quantity).quantize(Decimal("0.01"))


def calculate_discount(amount: Decimal, percentage: Decimal) -> Decimal:
    if amount < 0:
        raise ValidationError("Amount cannot be negative.")

    if not Decimal("0") <= percentage <= Decimal("100"):
        raise ValidationError("Discount must be between 0 and 100.")

    discount = amount * percentage / Decimal("100")
    return discount.quantize(Decimal("0.01"))


def calculate_final_amount(
    amount: Decimal,
    percentage: Decimal
) -> Decimal:
    discount = calculate_discount(amount, percentage)
    return amount - discount


def classify_transaction(amount: Decimal) -> str:
    if amount < 0:
        raise ValidationError("Transaction cannot be negative.")

    if amount >= Decimal("100000"):
        return "HIGH_VALUE"

    if amount >= Decimal("10000"):
        return "MEDIUM_VALUE"

    return "STANDARD"


def calculate_compound_interest(
    principal: Decimal,
    annual_rate: Decimal,
    years: int
) -> Decimal:
    if principal <= 0:
        raise ValidationError("Principal must be positive.")

    if annual_rate < 0 or annual_rate > 100:
        raise ValidationError("Invalid annual interest rate.")

    if not 0 <= years <= 100:
        raise ValidationError("Years must be between 0 and 100.")

    result = principal * (
        Decimal("1") + annual_rate / Decimal("100")
    ) ** years

    return result.quantize(Decimal("0.01"))


# Register functions with explicit signatures.

registry = FunctionRegistry()

registry.register(FunctionDefinition(
    name="calculate_total",
    parameters=(
        FunctionParameter("price", "NUMERIC"),
        FunctionParameter("quantity", "INTEGER")
    ),
    return_type="NUMERIC",
    implementation=calculate_total,
    description="Calculates price multiplied by quantity."
))

registry.register(FunctionDefinition(
    name="calculate_discount",
    parameters=(
        FunctionParameter("amount", "NUMERIC"),
        FunctionParameter("percentage", "NUMERIC")
    ),
    return_type="NUMERIC",
    implementation=calculate_discount,
    description="Calculates a percentage discount."
))

registry.register(FunctionDefinition(
    name="classify_transaction",
    parameters=(
        FunctionParameter("amount", "NUMERIC"),
    ),
    return_type="TEXT",
    implementation=classify_transaction,
    description="Classifies a transaction by value."
))


# Database-backed function execution simulation.
# SQLite is used only for portable local demonstration.
# The PostgreSQL implementation is provided in the SQL deliverable.

class StoredFunctionDatabase:

    def __init__(self, database_path: Path):
        self.connection = sqlite3.connect(database_path)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.create_schema()

    def create_schema(self):
        with self.connection:
            self.connection.execute("""
                CREATE TABLE IF NOT EXISTS accounts (
                    account_id INTEGER PRIMARY KEY,
                    account_name TEXT NOT NULL,
                    balance NUMERIC NOT NULL
                        CHECK (balance >= 0)
                )
            """)

            self.connection.execute("""
                CREATE TABLE IF NOT EXISTS transactions (
                    transaction_id INTEGER PRIMARY KEY,
                    account_id INTEGER NOT NULL,
                    amount NUMERIC NOT NULL CHECK (amount > 0),
                    transaction_type TEXT NOT NULL,
                    FOREIGN KEY (account_id)
                        REFERENCES accounts(account_id)
                )
            """)

    def add_account(self, account_id: int, name: str, balance: Decimal):
        if account_id <= 0:
            raise ValidationError("Account ID must be positive.")

        if not name.strip():
            raise ValidationError("Account name cannot be empty.")

        if balance < 0:
            raise ValidationError("Balance cannot be negative.")

        try:
            with self.connection:
                self.connection.execute(
                    """
                    INSERT INTO accounts
                    (account_id, account_name, balance)
                    VALUES (?, ?, ?)
                    """,
                    (account_id, name, str(balance))
                )
        except sqlite3.IntegrityError as error:
            raise FunctionError(str(error)) from error

    def execute_transfer(
        self,
        source_id: int,
        destination_id: int,
        amount: Decimal
    ) -> dict:

        if source_id == destination_id:
            raise ValidationError("Source and destination must differ.")

        if amount <= 0:
            raise ValidationError("Transfer amount must be positive.")

        if not amount.is_finite():
            raise ValidationError("Transfer amount must be finite.")

        try:
            with self.connection:
                source = self.connection.execute(
                    "SELECT balance FROM accounts WHERE account_id = ?",
                    (source_id,)
                ).fetchone()

                destination = self.connection.execute(
                    "SELECT balance FROM accounts WHERE account_id = ?",
                    (destination_id,)
                ).fetchone()

                if source is None or destination is None:
                    raise FunctionError("Account does not exist.")

                source_balance = Decimal(str(source["balance"]))

                if source_balance < amount:
                    raise FunctionError("Insufficient funds.")

                self.connection.execute(
                    """
                    UPDATE accounts
                    SET balance = balance - ?
                    WHERE account_id = ?
                    """,
                    (str(amount), source_id)
                )

                self.connection.execute(
                    """
                    UPDATE accounts
                    SET balance = balance + ?
                    WHERE account_id = ?
                    """,
                    (str(amount), destination_id)
                )

                self.connection.execute(
                    """
                    INSERT INTO transactions
                    (account_id, amount, transaction_type)
                    VALUES (?, ?, 'DEBIT')
                    """,
                    (source_id, str(amount))
                )

                self.connection.execute(
                    """
                    INSERT INTO transactions
                    (account_id, amount, transaction_type)
                    VALUES (?, ?, 'CREDIT')
                    """,
                    (destination_id, str(amount))
                )

            return {
                "status": "SUCCESS",
                "source": source_id,
                "destination": destination_id,
                "amount": str(amount)
            }

        except sqlite3.Error as error:
            raise FunctionError("Database operation failed.") from error

    def account_report(self) -> list[dict]:
        rows = self.connection.execute("""
            SELECT
                a.account_id,
                a.account_name,
                a.balance,
                COUNT(t.transaction_id) AS transaction_count
            FROM accounts a
            LEFT JOIN transactions t
                ON a.account_id = t.account_id
            GROUP BY a.account_id, a.account_name, a.balance
            ORDER BY a.account_id
        """).fetchall()

        return [dict(row) for row in rows]

    def close(self):
        self.connection.close()


def run_tests():
    assert calculate_total(
        Decimal("125.50"), 4
    ) == Decimal("502.00")

    assert calculate_discount(
        Decimal("1000"), Decimal("10")
    ) == Decimal("100.00")

    assert calculate_final_amount(
        Decimal("1000"), Decimal("10")
    ) == Decimal("900.00")

    assert classify_transaction(
        Decimal("150000")
    ) == "HIGH_VALUE"

    assert calculate_compound_interest(
        Decimal("1000"), Decimal("10"), 2
    ) == Decimal("1210.00")

    try:
        calculate_discount(Decimal("100"), Decimal("150"))
        raise AssertionError("Invalid discount was accepted.")
    except ValidationError:
        pass

    try:
        registry.execute("calculate_total", Decimal("10"))
        raise AssertionError("Invalid argument count was accepted.")
    except ValidationError:
        pass

    print("All unit tests passed.")


def main():
    print("\nSTORED FUNCTIONS DEMONSTRATION")
    print("=" * 50)

    print("\n1. Function execution")

    total = registry.execute(
        "calculate_total",
        Decimal("250.00"),
        5
    )

    print("Total:", total)

    discount = registry.execute(
        "calculate_discount",
        Decimal("1250.00"),
        Decimal("12.5")
    )

    print("Discount:", discount)

    print("\n2. Function metadata")

    print(json.dumps(registry.describe(), indent=2))

    print("\n3. Database-backed workflow")

    database = StoredFunctionDatabase(DATABASE_FILE)

    try:
        existing = database.connection.execute(
            "SELECT COUNT(*) FROM accounts"
        ).fetchone()[0]

        if existing == 0:
            database.add_account(
                1, "Operations Account", Decimal("50000.00")
            )

            database.add_account(
                2, "Research Account", Decimal("25000.00")
            )

        result = database.execute_transfer(
            1, 2, Decimal("5000.00")
        )

        print("Transfer result:", result)

        print("\nAccount report:")

        for account in database.account_report():
            print(account)

    except FunctionError as error:
        logging.error("Workflow failed: %s", error)

    finally:
        database.close()

    print("\n4. Validation tests")
    run_tests()

    print("\nExecution completed.")


if __name__ == "__main__":
    main()
