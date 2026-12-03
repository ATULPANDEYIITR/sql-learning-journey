#!/usr/bin/env python3
"""
PostgreSQL System Catalog Explorer
==================================
Explores PostgreSQL pg_catalog metadata, schemas, tables, columns,
constraints, indexes, dependencies, and database object statistics.

Requirements:
    Python 3.10+
    PostgreSQL client (psql)
    PostgreSQL database access

Example:
    python catalog_explorer.py --database postgres --schema public
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from dataclasses import dataclass, asdict
from enum import Enum
from typing import Any


class CatalogError(Exception):
    """Raised when catalog inspection fails."""


class ObjectType(str, Enum):
    TABLE = "r"
    INDEX = "i"
    VIEW = "v"
    MATERIALIZED_VIEW = "m"
    SEQUENCE = "S"
    FOREIGN_TABLE = "f"
    PARTITIONED_TABLE = "p"


@dataclass(frozen=True)
class ConnectionConfig:
    database: str
    host: str | None = None
    port: int | None = None
    username: str | None = None

    def validate(self) -> None:
        if not self.database or "\x00" in self.database:
            raise ValueError("A valid database name is required.")

        if self.port is not None and not 1 <= self.port <= 65535:
            raise ValueError("Port must be between 1 and 65535.")

        if self.host and "\x00" in self.host:
            raise ValueError("Invalid host.")


@dataclass
class TableMetadata:
    schema: str
    name: str
    object_type: str
    owner: str
    persistence: str
    estimated_rows: float
    total_size: str
    columns: list[dict[str, Any]]
    indexes: list[dict[str, Any]]
    constraints: list[dict[str, Any]]


@dataclass
class CatalogReport:
    database: str
    schema: str
    tables: list[TableMetadata]

    def to_dict(self) -> dict[str, Any]:
        return {
            "database": self.database,
            "schema": self.schema,
            "table_count": len(self.tables),
            "tables": [asdict(table) for table in self.tables],
        }


class PostgreSQLCatalogExplorer:
    """
    Uses PostgreSQL's psql client to query system catalogs.

    Identifiers and values are handled separately. Schema values are
    escaped as SQL string literals rather than interpolated as identifiers.
    """

    def __init__(self, config: ConnectionConfig):
        config.validate()
        self.config = config
        self.psql = shutil.which("psql")

        if not self.psql:
            raise CatalogError("The PostgreSQL psql executable was not found.")

    @staticmethod
    def sql_literal(value: str) -> str:
        if "\x00" in value:
            raise ValueError("Null characters are not allowed.")
        return "'" + value.replace("'", "''") + "'"

    def execute_json(self, query: str) -> Any:
        command = [
            self.psql,
            "-X",
            "-A",
            "-t",
            "-q",
            "-v",
            "ON_ERROR_STOP=1",
            "-d",
            self.config.database,
        ]

        if self.config.host:
            command.extend(["-h", self.config.host])

        if self.config.port:
            command.extend(["-p", str(self.config.port)])

        if self.config.username:
            command.extend(["-U", self.config.username])

        try:
            result = subprocess.run(
                command,
                input=query,
                capture_output=True,
                text=True,
                timeout=60,
                check=False,
                env=os.environ.copy(),
            )
        except subprocess.TimeoutExpired as exc:
            raise CatalogError("Catalog query timed out.") from exc
        except OSError as exc:
            raise CatalogError(f"Could not execute psql: {exc}") from exc

        if result.returncode != 0:
            # Avoid displaying connection credentials or environment variables.
            message = result.stderr.strip() or "Unknown PostgreSQL error."
            raise CatalogError(message)

        output = result.stdout.strip()

        if not output:
            return None

        try:
            return json.loads(output)
        except json.JSONDecodeError as exc:
            raise CatalogError("PostgreSQL returned invalid JSON.") from exc

    def inspect_schema(self, schema: str) -> CatalogReport:
        if not schema or "\x00" in schema:
            raise ValueError("Schema name cannot be empty.")

        schema_literal = self.sql_literal(schema)

        query = f"""
        WITH selected_schema AS (
            SELECT oid, nspname, pg_get_userbyid(nspowner) AS owner
            FROM pg_catalog.pg_namespace
            WHERE nspname = {schema_literal}
        ),
        table_objects AS (
            SELECT
                c.oid,
                n.nspname AS schema_name,
                c.relname AS table_name,
                c.relkind,
                pg_get_userbyid(c.relowner) AS owner,
                c.relpersistence,
                c.reltuples,
                pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
            FROM pg_catalog.pg_class c
            JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
            JOIN selected_schema s ON s.oid = n.oid
            WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
        ),
        columns AS (
            SELECT
                a.attrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', a.attname,
                        'position', a.attnum,
                        'data_type', pg_catalog.format_type(
                            a.atttypid, a.atttypmod
                        ),
                        'nullable', NOT a.attnotnull,
                        'default', pg_catalog.pg_get_expr(
                            d.adbin, d.adrelid
                        ),
                        'identity', a.attidentity,
                        'generated', a.attgenerated
                    ) ORDER BY a.attnum
                ) AS items
            FROM pg_catalog.pg_attribute a
            LEFT JOIN pg_catalog.pg_attrdef d
                ON d.adrelid = a.attrelid
                AND d.adnum = a.attnum
            JOIN table_objects t ON t.oid = a.attrelid
            WHERE a.attnum > 0
              AND NOT a.attisdropped
            GROUP BY a.attrelid
        ),
        indexes AS (
            SELECT
                i.indrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', ci.relname,
                        'definition', pg_catalog.pg_get_indexdef(i.indexrelid),
                        'unique', i.indisunique,
                        'primary', i.indisprimary,
                        'valid', i.indisvalid,
                        'ready', i.indisready
                    ) ORDER BY ci.relname
                ) AS items
            FROM pg_catalog.pg_index i
            JOIN pg_catalog.pg_class ci ON ci.oid = i.indexrelid
            JOIN table_objects t ON t.oid = i.indrelid
            GROUP BY i.indrelid
        ),
        constraints AS (
            SELECT
                con.conrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', con.conname,
                        'type', con.contype,
                        'definition', pg_catalog.pg_get_constraintdef(con.oid)
                    ) ORDER BY con.conname
                ) AS items
            FROM pg_catalog.pg_constraint con
            JOIN table_objects t ON t.oid = con.conrelid
            GROUP BY con.conrelid
        )
        SELECT jsonb_build_object(
            'database', current_database(),
            'schema', {schema_literal},
            'tables', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'schema', t.schema_name,
                            'name', t.table_name,
                            'object_type', t.relkind,
                            'owner', t.owner,
                            'persistence', t.relpersistence,
                            'estimated_rows', t.reltuples,
                            'total_size', t.total_size,
                            'columns', COALESCE(c.items, '[]'::jsonb),
                            'indexes', COALESCE(i.items, '[]'::jsonb),
                            'constraints', COALESCE(k.items, '[]'::jsonb)
                        ) ORDER BY t.table_name
                    )
                    FROM table_objects t
                    LEFT JOIN columns c ON c.attrelid = t.oid
                    LEFT JOIN indexes i ON i.indrelid = t.oid
                    LEFT JOIN constraints k ON k.conrelid = t.oid
                ),
                '[]'::jsonb
            )
        );
        """

        data = self.execute_json(query)

        if data is None:
            raise CatalogError("No metadata was returned.")

        tables = [
            TableMetadata(
                schema=item["schema"],
                name=item["name"],
                object_type=item["object_type"],
                owner=item["owner"],
                persistence=item["persistence"],
                estimated_rows=item["estimated_rows"],
                total_size=item["total_size"],
                columns=item["columns"],
                indexes=item["indexes"],
                constraints=item["constraints"],
            )
            for item in data["tables"]
        ]

        return CatalogReport(
            database=data["database"],
            schema=data["schema"],
            tables=tables,
        )

    def database_statistics(self) -> dict[str, Any]:
        query = """
        SELECT jsonb_build_object(
            'database', current_database(),
            'database_size',
                pg_catalog.pg_size_pretty(
                    pg_catalog.pg_database_size(current_database())
                ),
            'server_version', current_setting('server_version'),
            'server_encoding', current_setting('server_encoding'),
            'schemas', (
                SELECT count(*)
                FROM pg_catalog.pg_namespace
                WHERE nspname NOT LIKE 'pg_toast%'
                  AND nspname NOT LIKE 'pg_temp%'
            ),
            'tables', (
                SELECT count(*)
                FROM pg_catalog.pg_class c
                JOIN pg_catalog.pg_namespace n
                    ON n.oid = c.relnamespace
                WHERE c.relkind IN ('r', 'p')
                  AND n.nspname NOT LIKE 'pg_%'
                  AND n.nspname <> 'information_schema'
            )
        );
        """
        return self.execute_json(query)

    def find_indexes(self, schema: str) -> list[dict[str, Any]]:
        literal = self.sql_literal(schema)

        query = f"""
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'table', t.relname,
                    'index', i.relname,
                    'definition', pg_catalog.pg_get_indexdef(i.oid),
                    'unique', x.indisunique,
                    'valid', x.indisvalid
                ) ORDER BY t.relname, i.relname
            ),
            '[]'::jsonb
        )
        FROM pg_catalog.pg_index x
        JOIN pg_catalog.pg_class t ON t.oid = x.indrelid
        JOIN pg_catalog.pg_class i ON i.oid = x.indexrelid
        JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace
        WHERE n.nspname = {literal};
        """

        return self.execute_json(query)

    def find_large_tables(
        self, schema: str, limit: int = 10
    ) -> list[dict[str, Any]]:
        if not 1 <= limit <= 100:
            raise ValueError("Limit must be between 1 and 100.")

        literal = self.sql_literal(schema)

        query = f"""
        SELECT COALESCE(
            jsonb_agg(row_data ORDER BY size_bytes DESC),
            '[]'::jsonb
        )
        FROM (
            SELECT jsonb_build_object(
                'table', c.relname,
                'estimated_rows', c.reltuples,
                'size', pg_size_pretty(pg_total_relation_size(c.oid)),
                'size_bytes', pg_total_relation_size(c.oid)
            ) AS row_data,
            pg_total_relation_size(c.oid) AS size_bytes
            FROM pg_catalog.pg_class c
            JOIN pg_catalog.pg_namespace n
                ON n.oid = c.relnamespace
            WHERE n.nspname = {literal}
              AND c.relkind IN ('r', 'p')
            ORDER BY pg_total_relation_size(c.oid) DESC
            LIMIT {limit}
        ) AS ranked;
        """

        return self.execute_json(query)


def print_report(report: CatalogReport) -> None:
    print(f"Database: {report.database}")
    print(f"Schema:   {report.schema}")
    print(f"Tables:   {len(report.tables)}")
    print("=" * 75)

    for table in report.tables:
        print(f"\n{table.name} ({table.object_type})")
        print(f"Owner: {table.owner}")
        print(f"Estimated rows: {table.estimated_rows}")
        print(f"Total size: {table.total_size}")

        print("\nColumns:")
        for column in table.columns:
            nullable = "NULL" if column["nullable"] else "NOT NULL"
            print(
                f"  {column['position']}. "
                f"{column['name']} {column['data_type']} {nullable}"
            )

        print("\nIndexes:")
        for index in table.indexes:
            print(
                f"  {index['name']}: {index['definition']} "
                f"[valid={index['valid']}]"
            )

        print("\nConstraints:")
        for constraint in table.constraints:
            print(
                f"  {constraint['name']} "
                f"({constraint['type']}): {constraint['definition']}"
            )


def save_json(data: dict[str, Any], filename: str) -> None:
    """Write reports atomically to avoid partially written JSON files."""
    import tempfile

    destination = os.path.abspath(filename)
    directory = os.path.dirname(destination)

    os.makedirs(directory, exist_ok=True)

    fd, temporary = tempfile.mkstemp(
        prefix=".catalog-",
        suffix=".tmp",
        dir=directory,
        text=True,
    )

    try:
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump(data, file, indent=2, default=str)
            file.write("\n")

        os.replace(temporary, destination)

    except Exception:
        if os.path.exists(temporary):
            os.unlink(temporary)
        raise


def run_self_tests() -> None:
    assert PostgreSQLCatalogExplorer.sql_literal("public") == "'public'"
    assert PostgreSQLCatalogExplorer.sql_literal("owner's") == "'owner''s'"

    try:
        ConnectionConfig("postgres", port=70000).validate()
        raise AssertionError("Invalid port was accepted.")
    except ValueError:
        pass

    try:
        PostgreSQLCatalogExplorer.sql_literal("bad\x00name")
        raise AssertionError("Null character was accepted.")
    except ValueError:
        pass

    print("All local validation tests passed.")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Inspect PostgreSQL system catalogs."
    )

    parser.add_argument("--database", default="postgres")
    parser.add_argument("--schema", default="public")
    parser.add_argument("--host")
    parser.add_argument("--port", type=int)
    parser.add_argument("--user")
    parser.add_argument("--output")
    parser.add_argument("--indexes-only", action="store_true")
    parser.add_argument("--statistics", action="store_true")
    parser.add_argument("--self-test", action="store_true")

    args = parser.parse_args()

    if args.self_test:
        run_self_tests()
        return 0

    try:
        config = ConnectionConfig(
            database=args.database,
            host=args.host,
            port=args.port,
            username=args.user,
        )

        explorer = PostgreSQLCatalogExplorer(config)

        if args.statistics:
            data = explorer.database_statistics()
            print(json.dumps(data, indent=2))
            return 0

        if args.indexes_only:
            data = explorer.find_indexes(args.schema)
            print(json.dumps(data, indent=2))
            return 0

        report = explorer.inspect_schema(args.schema)
        print_report(report)

        large_tables = explorer.find_large_tables(args.schema)
        print("\nLargest tables:")
        print(json.dumps(large_tables, indent=2))

        if args.output:
            save_json(report.to_dict(), args.output)
            print(f"\nReport saved to {args.output}")

        return 0

    except (CatalogError, ValueError, OSError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
