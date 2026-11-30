#!/usr/bin/env python3
"""
PostgreSQL Statistics: ANALYZE, Planner Statistics, and Cardinality Estimation

A self-contained simulator demonstrating:
- Table and column statistics
- ANALYZE operations
- Null fractions and distinct-value estimates
- Most Common Values (MCV)
- Histograms and selectivity estimation
- Cardinality estimation for filters and joins
- Correlation between columns
- Extended statistics
- Statistics freshness and staleness
- Query planner cost estimation
- Statistics validation and reporting

Run:
    python postgresql_statistics.py
"""

from __future__ import annotations

import math
import random
from collections import Counter
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Optional


# ---------------------------------------------------------
# 1. Domain models
# ---------------------------------------------------------

class StatisticsStatus(Enum):
    NOT_ANALYZED = "not_analyzed"
    CURRENT = "current"
    STALE = "stale"


class StatisticsKind(Enum):
    BASIC = "basic"
    MCV = "mcv"
    HISTOGRAM = "histogram"
    EXTENDED = "extended"


@dataclass
class ColumnStatistics:
    column_name: str
    null_fraction: float
    distinct_count: int
    most_common_values: dict[Any, float]
    histogram_bounds: list[float]
    average_width: float
    correlation: float


@dataclass
class ExtendedStatistics:
    columns: tuple[str, ...]
    dependencies: dict[str, float] = field(default_factory=dict)
    joint_distinct_count: int = 0
    kind: str = "dependencies"


@dataclass
class TableStatistics:
    table_name: str
    row_count: int
    page_count: int
    columns: dict[str, ColumnStatistics]
    analyzed_at_version: int
    status: StatisticsStatus


@dataclass
class Predicate:
    column: str
    operator: str
    value: Any


@dataclass
class QueryEstimate:
    estimated_rows: float
    actual_rows: int
    selectivity: float
    estimated_cost: float


# ---------------------------------------------------------
# 2. Exceptions
# ---------------------------------------------------------

class StatisticsError(Exception):
    """Base exception for statistics operations."""


class UnknownTableError(StatisticsError):
    pass


class UnknownColumnError(StatisticsError):
    pass


class InvalidPredicateError(StatisticsError):
    pass


# ---------------------------------------------------------
# 3. Table storage simulator
# ---------------------------------------------------------

class DataTable:
    def __init__(self, name: str, columns: list[str]):
        if not name or not columns:
            raise ValueError("Table name and columns are required.")

        if len(columns) != len(set(columns)):
            raise ValueError("Duplicate column names are not allowed.")

        self.name = name
        self.columns = columns
        self.rows: list[dict[str, Any]] = []
        self.version = 0
        self.statistics: Optional[TableStatistics] = None
        self.extended_statistics: list[ExtendedStatistics] = []

    def insert(self, row: dict[str, Any]) -> None:
        if set(row) != set(self.columns):
            raise ValueError("Inserted row must contain exactly the table columns.")

        self.rows.append(dict(row))
        self.version += 1

    def bulk_insert(self, rows: list[dict[str, Any]]) -> None:
        for row in rows:
            self.insert(row)

    @property
    def row_count(self) -> int:
        return len(self.rows)

    @property
    def status(self) -> StatisticsStatus:
        if self.statistics is None:
            return StatisticsStatus.NOT_ANALYZED

        if self.statistics.analyzed_at_version != self.version:
            return StatisticsStatus.STALE

        return StatisticsStatus.CURRENT


# ---------------------------------------------------------
# 4. Statistics collector
# ---------------------------------------------------------

class StatisticsCollector:

    def __init__(self, target: int = 100):
        if target < 2:
            raise ValueError("Statistics target must be at least 2.")

        self.target = target

    @staticmethod
    def correlation(values: list[float], indexes: list[int]) -> float:
        if len(values) < 2:
            return 0.0

        mean_x = sum(indexes) / len(indexes)
        mean_y = sum(values) / len(values)

        numerator = sum(
            (x - mean_x) * (y - mean_y)
            for x, y in zip(indexes, values)
        )

        denominator_x = sum((x - mean_x) ** 2 for x in indexes)
        denominator_y = sum((y - mean_y) ** 2 for y in values)

        denominator = math.sqrt(denominator_x * denominator_y)

        return numerator / denominator if denominator else 0.0

    def analyze_column(
        self,
        column_name: str,
        values: list[Any]
    ) -> ColumnStatistics:

        total = len(values)

        if total == 0:
            return ColumnStatistics(
                column_name,
                0.0,
                0,
                {},
                [],
                0.0,
                0.0
            )

        non_null = [value for value in values if value is not None]

        null_fraction = (total - len(non_null)) / total

        frequencies = Counter(non_null)

        distinct_count = len(frequencies)

        # MCV stores the most frequent values and their frequencies.
        mcv_items = frequencies.most_common(self.target)

        mcv = {
            value: count / len(non_null)
            for value, count in mcv_items
        } if non_null else {}

        numeric_values = [
            float(value)
            for value in non_null
            if isinstance(value, (int, float))
            and not isinstance(value, bool)
        ]

        histogram = []

        if numeric_values:
            sorted_values = sorted(numeric_values)

            bucket_count = min(self.target, len(sorted_values))

            for i in range(bucket_count):
                position = round(
                    i * (len(sorted_values) - 1) /
                    max(bucket_count - 1, 1)
                )
                histogram.append(sorted_values[position])

        average_width = (
            sum(len(str(value)) for value in non_null) /
            len(non_null)
            if non_null else 0.0
        )

        correlation = 0.0

        if len(numeric_values) > 1:
            correlation = self.correlation(
                numeric_values,
                list(range(len(numeric_values)))
            )

        return ColumnStatistics(
            column_name=column_name,
            null_fraction=null_fraction,
            distinct_count=distinct_count,
            most_common_values=mcv,
            histogram_bounds=histogram,
            average_width=average_width,
            correlation=correlation
        )

    def analyze(self, table: DataTable) -> TableStatistics:

        columns = {}

        for column in table.columns:
            values = [
                row[column]
                for row in table.rows
            ]

            columns[column] = self.analyze_column(column, values)

        # A simplified page estimate based on a fixed row capacity.
        page_count = math.ceil(table.row_count / 100) if table.row_count else 0

        table.statistics = TableStatistics(
            table_name=table.name,
            row_count=table.row_count,
            page_count=page_count,
            columns=columns,
            analyzed_at_version=table.version,
            status=StatisticsStatus.CURRENT
        )

        return table.statistics


# ---------------------------------------------------------
# 5. Extended statistics
# ---------------------------------------------------------

class ExtendedStatisticsCollector:

    @staticmethod
    def collect(
        table: DataTable,
        columns: tuple[str, ...],
        kind: str = "dependencies"
    ) -> ExtendedStatistics:

        if not columns or any(c not in table.columns for c in columns):
            raise UnknownColumnError("Invalid extended statistics columns.")

        if kind not in {"dependencies", "ndistinct", "mcv"}:
            raise ValueError("Unsupported extended statistics type.")

        combinations = Counter(
            tuple(row[column] for column in columns)
            for row in table.rows
        )

        joint_distinct = len(combinations)

        dependencies = {}

        if kind == "dependencies" and len(columns) == 2:
            first, second = columns

            first_to_second = {}

            for row in table.rows:
                key = row[first]
                value = row[second]

                first_to_second.setdefault(key, set()).add(value)

            deterministic = sum(
                1 for values in first_to_second.values()
                if len(values) == 1
            )

            dependencies[f"{first}->{second}"] = (
                deterministic / len(first_to_second)
                if first_to_second else 0.0
            )

        result = ExtendedStatistics(
            columns=columns,
            dependencies=dependencies,
            joint_distinct_count=joint_distinct,
            kind=kind
        )

        table.extended_statistics.append(result)

        return result


# ---------------------------------------------------------
# 6. Query planner simulator
# ---------------------------------------------------------

class QueryPlanner:

    def __init__(self, collector: StatisticsCollector):
        self.collector = collector

    @staticmethod
    def validate_operator(operator: str) -> None:
        if operator not in {"=", "!=", ">", ">=", "<", "<=", "IS NULL"}:
            raise InvalidPredicateError(
                f"Unsupported operator: {operator}"
            )

    def estimate_selectivity(
        self,
        table: DataTable,
        predicate: Predicate
    ) -> float:

        if table.statistics is None:
            raise StatisticsError(
                f"Run ANALYZE before estimating {table.name}."
            )

        if table.status == StatisticsStatus.STALE:
            raise StatisticsError(
                f"Statistics for {table.name} are stale."
            )

        if predicate.column not in table.columns:
            raise UnknownColumnError(predicate.column)

        self.validate_operator(predicate.operator)

        stats = table.statistics.columns[predicate.column]

        if predicate.operator == "IS NULL":
            return stats.null_fraction

        if predicate.operator == "=":
            if predicate.value is None:
                return 0.0

            if predicate.value in stats.most_common_values:
                return (
                    1.0 - stats.null_fraction
                ) * stats.most_common_values[predicate.value]

            if stats.distinct_count == 0:
                return 0.0

            return (
                (1.0 - stats.null_fraction) /
                stats.distinct_count
            )

        if predicate.operator == "!=":
            return max(
                0.0,
                1.0 - stats.null_fraction -
                self.estimate_selectivity(
                    table,
                    Predicate(
                        predicate.column,
                        "=",
                        predicate.value
                    )
                )
            )

        if predicate.operator in {">", ">=", "<", "<="}:

            bounds = stats.histogram_bounds

            if not bounds:
                return 0.333333

            if predicate.operator in {">", ">="}:
                if predicate.value < bounds[0]:
                    return 1.0 - stats.null_fraction

                if predicate.value > bounds[-1]:
                    return 0.0

                proportion = sum(
                    1 for bound in bounds
                    if bound <= predicate.value
                ) / len(bounds)

                return (
                    1.0 - stats.null_fraction
                ) * (1.0 - proportion)

            if predicate.value < bounds[0]:
                return 0.0

            if predicate.value > bounds[-1]:
                return 1.0 - stats.null_fraction

            proportion = sum(
                1 for bound in bounds
                if bound < predicate.value
            ) / len(bounds)

            return (
                1.0 - stats.null_fraction
            ) * proportion

        raise InvalidPredicateError(predicate.operator)

    def estimate_rows(
        self,
        table: DataTable,
        predicates: list[Predicate]
    ) -> QueryEstimate:

        if table.statistics is None:
            raise StatisticsError("Table has not been analyzed.")

        if table.status == StatisticsStatus.STALE:
            raise StatisticsError("Statistics are stale.")

        selectivity = 1.0

        # Independence is an approximation, not a universal rule.
        for predicate in predicates:
            selectivity *= self.estimate_selectivity(
                table,
                predicate
            )

        selectivity = min(1.0, max(0.0, selectivity))

        estimated_rows = (
            table.statistics.row_count * selectivity
        )

        actual_rows = sum(
            1 for row in table.rows
            if all(
                self.evaluate_predicate(row, predicate)
                for predicate in predicates
            )
        )

        # Simplified illustrative cost model.
        estimated_cost = (
            table.statistics.page_count +
            estimated_rows * 0.01
        )

        return QueryEstimate(
            estimated_rows=estimated_rows,
            actual_rows=actual_rows,
            selectivity=selectivity,
            estimated_cost=estimated_cost
        )

    @staticmethod
    def evaluate_predicate(
        row: dict[str, Any],
        predicate: Predicate
    ) -> bool:

        value = row[predicate.column]
        expected = predicate.value
        operator = predicate.operator

        if operator == "IS NULL":
            return value is None

        if value is None or expected is None:
            return False

        if operator == "=":
            return value == expected
        if operator == "!=":
            return value != expected
        if operator == ">":
            return value > expected
        if operator == ">=":
            return value >= expected
        if operator == "<":
            return value < expected
        if operator == "<=":
            return value <= expected

        raise InvalidPredicateError(operator)

    @staticmethod
    def estimation_error(estimate: QueryEstimate) -> float:
        return abs(
            estimate.estimated_rows - estimate.actual_rows
        )

    @staticmethod
    def q_error(estimate: QueryEstimate) -> float:
        # A value of 1 indicates a perfect estimate.
        estimated = max(estimate.estimated_rows, 1.0)
        actual = max(float(estimate.actual_rows), 1.0)

        return max(
            estimated / actual,
            actual / estimated
        )


# ---------------------------------------------------------
# 7. Join cardinality estimation
# ---------------------------------------------------------

def estimate_join_rows(
    left: DataTable,
    right: DataTable,
    left_column: str,
    right_column: str
) -> float:

    if left.statistics is None or right.statistics is None:
        raise StatisticsError("Both tables require ANALYZE.")

    if left.status != StatisticsStatus.CURRENT:
        raise StatisticsError("Left table statistics are stale.")

    if right.status != StatisticsStatus.CURRENT:
        raise StatisticsError("Right table statistics are stale.")

    if left_column not in left.columns:
        raise UnknownColumnError(left_column)

    if right_column not in right.columns:
        raise UnknownColumnError(right_column)

    left_distinct = left.statistics.columns[
        left_column
    ].distinct_count

    right_distinct = right.statistics.columns[
        right_column
    ].distinct_count

    denominator = max(left_distinct, right_distinct, 1)

    return (
        left.row_count * right.row_count / denominator
    )


# ---------------------------------------------------------
# 8. Statistics reporting
# ---------------------------------------------------------

def print_statistics(table: DataTable) -> None:

    print(f"\nSTATISTICS REPORT: {table.name}")
    print("-" * 65)

    if table.statistics is None:
        print("ANALYZE has not been executed.")
        return

    print(f"Rows: {table.statistics.row_count}")
    print(f"Estimated pages: {table.statistics.page_count}")
    print(f"Statistics status: {table.status.value}")

    for name, stats in table.statistics.columns.items():
        print(f"\nColumn: {name}")
        print(f"  Null fraction: {stats.null_fraction:.4f}")
        print(f"  Distinct values: {stats.distinct_count}")
        print(f"  Average width: {stats.average_width:.2f}")
        print(f"  Correlation: {stats.correlation:.4f}")
        print(f"  MCV: {stats.most_common_values}")
        print(f"  Histogram: {stats.histogram_bounds}")


# ---------------------------------------------------------
# 9. Realistic workload
# ---------------------------------------------------------

def build_sample_database() -> tuple[DataTable, DataTable]:

    customers = DataTable(
        "customers",
        ["customer_id", "region", "customer_type", "credit_limit"]
    )

    orders = DataTable(
        "orders",
        ["order_id", "customer_id", "amount", "status"]
    )

    random.seed(42)

    regions = ["North", "South", "East", "West"]
    customer_types = ["Retail", "Corporate"]

    for customer_id in range(1, 1001):

        # Introduce a relationship between region and customer type.
        region = regions[(customer_id - 1) % 4]

        customer_type = (
            "Corporate"
            if region in {"North", "West"}
            else "Retail"
        )

        credit_limit = random.choice(
            [10000, 20000, 30000, 50000]
        )

        customers.insert({
            "customer_id": customer_id,
            "region": region,
            "customer_type": customer_type,
            "credit_limit": credit_limit
        })

    statuses = ["Completed", "Pending", "Cancelled"]

    for order_id in range(1, 5001):

        customer_id = random.randint(1, 1000)

        amount = round(random.uniform(100, 50000), 2)

        status = random.choices(
            statuses,
            weights=[70, 20, 10]
        )[0]

        orders.insert({
            "order_id": order_id,
            "customer_id": customer_id,
            "amount": amount,
            "status": status
        })

    return customers, orders


# ---------------------------------------------------------
# 10. Execution and testing
# ---------------------------------------------------------

def main() -> None:

    print("=" * 65)
    print("POSTGRESQL STATISTICS AND CARDINALITY ESTIMATION")
    print("=" * 65)

    customers, orders = build_sample_database()

    collector = StatisticsCollector(target=20)
    planner = QueryPlanner(collector)

    # Before ANALYZE, planner statistics are unavailable.
    try:
        planner.estimate_rows(
            customers,
            [Predicate("region", "=", "North")]
        )
    except StatisticsError as error:
        print(f"\nExpected failure: {error}")

    # Collect statistics.
    collector.analyze(customers)
    collector.analyze(orders)

    print_statistics(customers)

    # Estimate a single-column predicate.
    region_query = planner.estimate_rows(
        customers,
        [Predicate("region", "=", "North")]
    )

    print("\nREGION QUERY")
    print(f"Estimated rows: {region_query.estimated_rows:.2f}")
    print(f"Actual rows: {region_query.actual_rows}")
    print(f"Q-error: {planner.q_error(region_query):.2f}")

    # Estimate a numeric range.
    amount_query = planner.estimate_rows(
        orders,
        [Predicate("amount", ">", 25000)]
    )

    print("\nORDER AMOUNT QUERY")
    print(f"Estimated rows: {amount_query.estimated_rows:.2f}")
    print(f"Actual rows: {amount_query.actual_rows}")
    print(f"Selectivity: {amount_query.selectivity:.4f}")

    # Demonstrate the independence assumption.
    combined_query = planner.estimate_rows(
        customers,
        [
            Predicate("region", "=", "North"),
            Predicate("customer_type", "=", "Corporate")
        ]
    )

    print("\nCOMBINED PREDICATE QUERY")
    print(f"Estimated rows: {combined_query.estimated_rows:.2f}")
    print(f"Actual rows: {combined_query.actual_rows}")

    # Extended statistics capture cross-column relationships.
    extended = ExtendedStatisticsCollector.collect(
        customers,
        ("region", "customer_type"),
        "dependencies"
    )

    print("\nEXTENDED STATISTICS")
    print(f"Columns: {extended.columns}")
    print(f"Dependencies: {extended.dependencies}")
    print(f"Joint distinct count: {extended.joint_distinct_count}")

    # Join estimation.
    join_rows = estimate_join_rows(
        customers,
        orders,
        "customer_id",
        "customer_id"
    )

    print("\nJOIN CARDINALITY")
    print(f"Estimated join rows: {join_rows:.2f}")

    # Demonstrate stale statistics.
    customers.insert({
        "customer_id": 1001,
        "region": "North",
        "customer_type": "Corporate",
        "credit_limit": 50000
    })

    print(f"\nAfter insertion: {customers.status.value}")

    try:
        planner.estimate_rows(
            customers,
            [Predicate("region", "=", "North")]
        )
    except StatisticsError as error:
        print(f"Expected stale-statistics failure: {error}")

    # Refresh statistics.
    collector.analyze(customers)

    print(f"After ANALYZE: {customers.status.value}")

    # Null handling edge case.
    nullable = DataTable("nullable_data", ["id", "category"])

    nullable.bulk_insert([
        {"id": 1, "category": "A"},
        {"id": 2, "category": None},
        {"id": 3, "category": "A"},
        {"id": 4, "category": "B"}
    ])

    collector.analyze(nullable)

    null_estimate = planner.estimate_rows(
        nullable,
        [Predicate("category", "IS NULL", None)]
    )

    print("\nNULL FRACTION TEST")
    print(f"Estimated null rows: {null_estimate.estimated_rows:.2f}")
    print(f"Actual null rows: {null_estimate.actual_rows}")

    # Basic assertions.
    assert customers.status == StatisticsStatus.CURRENT
    assert orders.status == StatisticsStatus.CURRENT
    assert null_estimate.actual_rows == 1
    assert 0 <= region_query.selectivity <= 1
    assert join_rows > 0

    print("\nAll validation assertions passed.")


if __name__ == "__main__":
    main()
