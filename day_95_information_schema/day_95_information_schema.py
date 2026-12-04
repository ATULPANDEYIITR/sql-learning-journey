#!/usr/bin/env python3
"""
INFORMATION_SCHEMA: Portable Relational Database Metadata Queries

Demonstrates:
- Standard INFORMATION_SCHEMA concepts
- Schemas, tables, columns, constraints, views and routines
- Metadata filtering and aggregation
- Portable metadata query construction
- Database product capability differences
- Identifier validation and safe query parameters
- Metadata comparison and schema-drift detection
- JSON metadata export
- Unit-style assertions

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import json
import logging
import re
from collections import defaultdict
from dataclasses import asdict, dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Iterable


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("information_schema")


class MetadataError(Exception):
    """Base exception for metadata operations."""


class ValidationError(MetadataError):
    """Raised when metadata input is invalid."""


class UnsupportedFeatureError(MetadataError):
    """Raised when a database does not support a requested feature."""


class ObjectType(str, Enum):
    TABLE = "TABLE"
    VIEW = "VIEW"
    MATERIALIZED_VIEW = "MATERIALIZED VIEW"
    SEQUENCE = "SEQUENCE"


class DatabaseProduct(str, Enum):
    POSTGRESQL = "POSTGRESQL"
    MYSQL = "MYSQL"
    SQL_SERVER = "SQL_SERVER"
    ORACLE = "ORACLE"
    SQLITE = "SQLITE"


@dataclass(frozen=True)
class ColumnMetadata:
    table_schema: str
    table_name: str
    column_name: str
    ordinal_position: int
    data_type: str
    is_nullable: bool
    character_maximum_length: int | None = None
    numeric_precision: int | None = None
    column_default: str | None = None


@dataclass(frozen=True)
class TableMetadata:
    table_schema: str
    table_name: str
    table_type: str
    owner: str = "application_user"


@dataclass(frozen=True)
class ConstraintMetadata:
    constraint_schema: str
    constraint_name: str
    table_schema: str
    table_name: str
    constraint_type: str
    columns: tuple[str, ...] = ()


@dataclass(frozen=True)
class SchemaMetadata:
    schema_name: str
    owner: str


@dataclass(frozen=True)
class DatabaseCapabilities:
    product: DatabaseProduct
    information_schema_supported: bool
    supports_schemata: bool
    supports_views: bool
    supports_routines: bool
    supports_sequences: bool


@dataclass
class MetadataCatalog:
    schemas: list[SchemaMetadata] = field(default_factory=list)
    tables: list[TableMetadata] = field(default_factory=list)
    columns: list[ColumnMetadata] = field(default_factory=list)
    constraints: list[ConstraintMetadata] = field(default_factory=list)

    def validate(self) -> None:
        schema_names = {s.schema_name for s in self.schemas}

        if len(schema_names) != len(self.schemas):
            raise ValidationError("Duplicate schema names.")

        table_keys = {
            (t.table_schema, t.table_name)
            for t in self.tables
        }

        if len(table_keys) != len(self.tables):
            raise ValidationError("Duplicate table definitions.")

        for table in self.tables:
            if table.table_schema not in schema_names:
                raise ValidationError(
                    f"Unknown schema: {table.table_schema}"
                )

        seen_columns = set()

        for column in self.columns:
            table_key = (
                column.table_schema,
                column.table_name
            )

            if table_key not in table_keys:
                raise ValidationError(
                    f"Column references unknown table: {table_key}"
                )

            if column.ordinal_position < 1:
                raise ValidationError("Invalid ordinal position.")

            column_key = (
                column.table_schema,
                column.table_name,
                column.column_name
            )

            if column_key in seen_columns:
                raise ValidationError(
                    f"Duplicate column: {column_key}"
                )

            seen_columns.add(column_key)

        for constraint in self.constraints:
            table_key = (
                constraint.table_schema,
                constraint.table_name
            )

            if table_key not in table_keys:
                raise ValidationError(
                    f"Constraint references unknown table: {table_key}"
                )

            for column_name in constraint.columns:
                column_key = (
                    constraint.table_schema,
                    constraint.table_name,
                    column_name
                )

                if column_key not in seen_columns:
                    raise ValidationError(
                        f"Unknown constraint column: {column_key}"
                    )


class MetadataRepository:
    """Provides structured metadata queries over a catalog."""

    def __init__(
        self,
        catalog: MetadataCatalog,
        capabilities: DatabaseCapabilities
    ):
        catalog.validate()
        self.catalog = catalog
        self.capabilities = capabilities

    def list_schemas(self) -> list[SchemaMetadata]:
        if not self.capabilities.supports_schemata:
            raise UnsupportedFeatureError(
                "Schema enumeration is unavailable."
            )

        return sorted(
            self.catalog.schemas,
            key=lambda item: item.schema_name
        )

    def list_tables(
        self,
        schema: str | None = None,
        object_type: str | None = None
    ) -> list[TableMetadata]:
        result = self.catalog.tables

        if schema is not None:
            result = [
                item for item in result
                if item.table_schema == schema
            ]

        if object_type is not None:
            normalized = object_type.upper()
            result = [
                item for item in result
                if item.table_type.upper() == normalized
            ]

        return sorted(
            result,
            key=lambda item: (
                item.table_schema,
                item.table_name
            )
        )

    def list_columns(
        self,
        schema: str,
        table: str
    ) -> list[ColumnMetadata]:
        if not any(
            t.table_schema == schema and t.table_name == table
            for t in self.catalog.tables
        ):
            raise MetadataError(
                f"Table does not exist: {schema}.{table}"
            )

        return sorted(
            [
                column for column in self.catalog.columns
                if column.table_schema == schema
                and column.table_name == table
            ],
            key=lambda item: item.ordinal_position
        )

    def find_columns(
        self,
        data_type: str
    ) -> list[ColumnMetadata]:
        normalized = data_type.lower()

        return [
            column for column in self.catalog.columns
            if column.data_type.lower() == normalized
        ]

    def list_constraints(
        self,
        schema: str | None = None
    ) -> list[ConstraintMetadata]:
        result = self.catalog.constraints

        if schema is not None:
            result = [
                item for item in result
                if item.constraint_schema == schema
            ]

        return sorted(
            result,
            key=lambda item: (
                item.table_name,
                item.constraint_name
            )
        )

    def table_statistics(self) -> dict[str, int]:
        statistics = defaultdict(int)

        for table in self.catalog.tables:
            statistics[table.table_type] += 1

        return dict(sorted(statistics.items()))

    def schema_report(self, schema: str) -> dict[str, Any]:
        tables = self.list_tables(schema)

        report = {
            "schema": schema,
            "table_count": len(tables),
            "objects": []
        }

        for table in tables:
            columns = self.list_columns(
                table.table_schema,
                table.table_name
            )

            constraints = [
                constraint
                for constraint in self.catalog.constraints
                if constraint.table_schema == table.table_schema
                and constraint.table_name == table.table_name
            ]

            report["objects"].append({
                "name": table.table_name,
                "type": table.table_type,
                "column_count": len(columns),
                "constraint_count": len(constraints),
                "columns": [
                    asdict(column)
                    for column in columns
                ]
            })

        return report


class PortableQueryBuilder:
    """
    Builds parameterized INFORMATION_SCHEMA queries.

    Identifiers are validated separately because SQL parameters
    cannot safely substitute table or column identifiers.
    """

    IDENTIFIER_PATTERN = re.compile(
        r"^[A-Za-z_][A-Za-z0-9_]{0,62}$"
    )

    @classmethod
    def validate_identifier(cls, identifier: str) -> str:
        if not isinstance(identifier, str):
            raise ValidationError("Identifier must be a string.")

        if not cls.IDENTIFIER_PATTERN.fullmatch(identifier):
            raise ValidationError(
                f"Unsafe or invalid identifier: {identifier!r}"
            )

        return identifier

    @staticmethod
    def tables_query() -> tuple[str, tuple]:
        return (
            """
            SELECT TABLE_SCHEMA,
                   TABLE_NAME,
                   TABLE_TYPE
            FROM INFORMATION_SCHEMA.TABLES
            WHERE TABLE_SCHEMA = ?
            ORDER BY TABLE_NAME
            """,
            ()
        )

    @staticmethod
    def columns_query() -> str:
        return """
        SELECT TABLE_SCHEMA,
               TABLE_NAME,
               COLUMN_NAME,
               ORDINAL_POSITION,
               DATA_TYPE,
               IS_NULLABLE,
               CHARACTER_MAXIMUM_LENGTH,
               NUMERIC_PRECISION,
               COLUMN_DEFAULT
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = ?
          AND TABLE_NAME = ?
        ORDER BY ORDINAL_POSITION
        """

    @staticmethod
    def constraints_query() -> str:
        return """
        SELECT tc.CONSTRAINT_SCHEMA,
               tc.TABLE_NAME,
               tc.CONSTRAINT_NAME,
               tc.CONSTRAINT_TYPE,
               kcu.COLUMN_NAME
        FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS tc
        LEFT JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE kcu
          ON tc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
         AND tc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
         AND tc.TABLE_SCHEMA = kcu.TABLE_SCHEMA
         AND tc.TABLE_NAME = kcu.TABLE_NAME
        WHERE tc.TABLE_SCHEMA = ?
        ORDER BY tc.TABLE_NAME, tc.CONSTRAINT_NAME
        """


class SchemaComparator:
    """Identifies differences between two metadata snapshots."""

    @staticmethod
    def compare_columns(
        old: Iterable[ColumnMetadata],
        new: Iterable[ColumnMetadata]
    ) -> dict[str, list[str]]:
        old_map = {
            (
                item.table_schema,
                item.table_name,
                item.column_name
            ): item
            for item in old
        }

        new_map = {
            (
                item.table_schema,
                item.table_name,
                item.column_name
            ): item
            for item in new
        }

        old_keys = set(old_map)
        new_keys = set(new_map)

        changed = []

        for key in old_keys & new_keys:
            previous = old_map[key]
            current = new_map[key]

            if (
                previous.data_type != current.data_type
                or previous.is_nullable != current.is_nullable
                or previous.character_maximum_length
                != current.character_maximum_length
            ):
                changed.append(".".join(key))

        return {
            "added": sorted(".".join(k) for k in new_keys - old_keys),
            "removed": sorted(".".join(k) for k in old_keys - new_keys),
            "changed": sorted(changed)
        }


def build_sample_catalog() -> MetadataCatalog:
    catalog = MetadataCatalog(
        schemas=[
            SchemaMetadata("public", "database_owner"),
            SchemaMetadata("sales", "sales_owner"),
            SchemaMetadata("audit", "audit_owner")
        ],
        tables=[
            TableMetadata("sales", "customers", "BASE TABLE"),
            TableMetadata("sales", "orders", "BASE TABLE"),
            TableMetadata("sales", "active_customers", "VIEW"),
            TableMetadata("audit", "activity_log", "BASE TABLE")
        ],
        columns=[
            ColumnMetadata(
                "sales", "customers", "customer_id",
                1, "integer", False, numeric_precision=32
            ),
            ColumnMetadata(
                "sales", "customers", "email",
                2, "character varying", False,
                character_maximum_length=255
            ),
            ColumnMetadata(
                "sales", "customers", "full_name",
                3, "character varying", True,
                character_maximum_length=150
            ),
            ColumnMetadata(
                "sales", "orders", "order_id",
                1, "integer", False, numeric_precision=32
            ),
            ColumnMetadata(
                "sales", "orders", "customer_id",
                2, "integer", False, numeric_precision=32
            ),
            ColumnMetadata(
                "sales", "orders", "total_amount",
                3, "numeric", False, numeric_precision=12,
                column_default="0"
            ),
            ColumnMetadata(
                "sales", "orders", "created_at",
                4, "timestamp with time zone", False
            ),
            ColumnMetadata(
                "sales", "active_customers", "customer_id",
                1, "integer", True
            ),
            ColumnMetadata(
                "audit", "activity_log", "event_id",
                1, "bigint", False
            ),
            ColumnMetadata(
                "audit", "activity_log", "event_type",
                2, "character varying", False,
                character_maximum_length=100
            )
        ],
        constraints=[
            ConstraintMetadata(
                "sales", "customers_pkey",
                "sales", "customers", "PRIMARY KEY",
                ("customer_id",)
            ),
            ConstraintMetadata(
                "sales", "customers_email_key",
                "sales", "customers", "UNIQUE",
                ("email",)
            ),
            ConstraintMetadata(
                "sales", "orders_pkey",
                "sales", "orders", "PRIMARY KEY",
                ("order_id",)
            ),
            ConstraintMetadata(
                "sales", "orders_customer_fk",
                "sales", "orders", "FOREIGN KEY",
                ("customer_id",)
            )
        ]
    )

    catalog.validate()
    return catalog


def run_tests(repository: MetadataRepository) -> None:
    assert len(repository.list_schemas()) == 3
    assert len(repository.list_tables("sales")) == 3
    assert len(repository.list_columns("sales", "orders")) == 4
    assert len(repository.find_columns("integer")) == 4
    assert len(repository.list_constraints("sales")) == 4

    try:
        repository.list_columns("sales", "missing_table")
    except MetadataError:
        pass
    else:
        raise AssertionError("Missing-table validation failed.")

    try:
        PortableQueryBuilder.validate_identifier("orders; DROP TABLE")
    except ValidationError:
        pass
    else:
        raise AssertionError("Identifier validation failed.")

    print("All assertions passed.")


def main() -> None:
    capabilities = DatabaseCapabilities(
        product=DatabaseProduct.POSTGRESQL,
        information_schema_supported=True,
        supports_schemata=True,
        supports_views=True,
        supports_routines=True,
        supports_sequences=True
    )

    catalog = build_sample_catalog()
    repository = MetadataRepository(catalog, capabilities)

    print("\nDATABASE INFORMATION SCHEMA DEMONSTRATION")
    print("=" * 55)

    print("\n1. Schemas")
    for schema in repository.list_schemas():
        print(f"{schema.schema_name}: owner={schema.owner}")

    print("\n2. Tables and Views")
    for table in repository.list_tables("sales"):
        print(
            f"{table.table_schema}.{table.table_name} "
            f"({table.table_type})"
        )

    print("\n3. Orders Table Columns")
    for column in repository.list_columns("sales", "orders"):
        print(
            f"{column.ordinal_position}. "
            f"{column.column_name}: {column.data_type}, "
            f"nullable={column.is_nullable}"
        )

    print("\n4. Constraints")
    for constraint in repository.list_constraints("sales"):
        print(
            f"{constraint.constraint_name}: "
            f"{constraint.constraint_type} "
            f"{constraint.columns}"
        )

    print("\n5. Table Statistics")
    print(
        json.dumps(
            repository.table_statistics(),
            indent=2
        )
    )

    print("\n6. Schema Report")
    report = repository.schema_report("sales")
    print(json.dumps(report, indent=2))

    print("\n7. Portable SQL Query")
    print(PortableQueryBuilder.columns_query().strip())

    print("\n8. Schema Comparison")
    previous = list(catalog.columns)

    current = previous + [
        ColumnMetadata(
            "sales", "customers", "phone_number",
            4, "character varying", True,
            character_maximum_length=20
        )
    ]

    comparison = SchemaComparator.compare_columns(
        previous,
        current
    )

    print(json.dumps(comparison, indent=2))

    print("\n9. Validation")
    run_tests(repository)

    print("\n10. Optional JSON Export")
    output = Path("information_schema_report.json")

    try:
        output.write_text(
            json.dumps(report, indent=2),
            encoding="utf-8"
        )
        print(f"Report written to {output.resolve()}")
    except OSError as exc:
        logger.error("Unable to export report: %s", exc)


if __name__ == "__main__":
    main()
