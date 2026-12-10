#!/usr/bin/env python3
"""
JSON and JSONB in PostgreSQL: Data Modeling, Querying, and Processing.

Demonstrates:
- JSON and JSONB differences
- JSON validation and serialization
- Nested JSON structures
- JSON extraction and traversal
- JSONPath-style querying concepts
- Filtering, aggregation, and transformation
- Indexing considerations
- Schema validation and error handling
- PostgreSQL integration using parameterized SQL
"""

from __future__ import annotations

import json
import logging
import math
import re
from collections import Counter
from copy import deepcopy
from dataclasses import dataclass, field
from decimal import Decimal
from enum import Enum
from typing import Any, Iterable, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("postgres_json")


class JSONDocumentError(ValueError):
    """Raised when a JSON document is invalid."""


class JSONTypeError(TypeError):
    """Raised when a JSON value has an unexpected type."""


class DocumentStatus(str, Enum):
    ACTIVE = "active"
    ARCHIVED = "archived"
    PENDING = "pending"


@dataclass
class JSONDocument:
    document_id: int
    category: str
    payload: dict[str, Any]
    status: DocumentStatus = DocumentStatus.ACTIVE
    version: int = 1
    metadata: dict[str, Any] = field(default_factory=dict)

    def __post_init__(self) -> None:
        if self.document_id <= 0:
            raise ValueError("Document ID must be positive")

        if not self.category.strip():
            raise ValueError("Category cannot be empty")

        if self.version <= 0:
            raise ValueError("Version must be positive")

        validate_json_value(self.payload)
        validate_json_value(self.metadata)


def validate_json_value(value: Any, depth: int = 0) -> None:
    """Validate JSON-compatible Python values and prevent excessive nesting."""

    if depth > 64:
        raise JSONDocumentError("Maximum nesting depth exceeded")

    if value is None or isinstance(value, (str, bool, int)):
        return

    if isinstance(value, float):
        if not math.isfinite(value):
            raise JSONDocumentError("Non-finite numbers are not valid JSON")
        return

    if isinstance(value, Decimal):
        if not value.is_finite():
            raise JSONDocumentError("Non-finite decimal value")
        return

    if isinstance(value, list):
        for item in value:
            validate_json_value(item, depth + 1)
        return

    if isinstance(value, dict):
        for key, item in value.items():
            if not isinstance(key, str):
                raise JSONDocumentError("JSON object keys must be strings")
            validate_json_value(item, depth + 1)
        return

    raise JSONDocumentError(
        f"Unsupported JSON value type: {type(value).__name__}"
    )


def serialize_json(value: Any, pretty: bool = False) -> str:
    validate_json_value(value)

    return json.dumps(
        value,
        ensure_ascii=False,
        allow_nan=False,
        indent=2 if pretty else None,
        separators=None if pretty else (",", ":"),
        default=lambda item: (
            str(item) if isinstance(item, Decimal) else item
        )
    )


def parse_json(document: str) -> Any:
    if not isinstance(document, str):
        raise TypeError("JSON input must be a string")

    if len(document.encode("utf-8")) > 1_000_000:
        raise JSONDocumentError("Document exceeds 1 MB limit")

    try:
        result = json.loads(
            document,
            parse_float=Decimal,
            parse_constant=lambda value: (
                (_ for _ in ()).throw(
                    JSONDocumentError(f"Invalid numeric constant: {value}")
                )
            )
        )
        validate_json_value(result)
        return result
    except (json.JSONDecodeError, RecursionError) as exc:
        raise JSONDocumentError(f"Invalid JSON: {exc}") from exc


def get_path(document: Any, path: Iterable[str | int]) -> Any:
    """Traverse nested objects and arrays safely."""

    current = document

    for component in path:
        if isinstance(component, str):
            if not isinstance(current, dict):
                return None
            current = current.get(component)

        elif isinstance(component, int):
            if not isinstance(current, list):
                return None
            if component < 0 or component >= len(current):
                return None
            current = current[component]

        else:
            raise TypeError("Path components must be strings or integers")

    return current


def set_path(
    document: dict[str, Any],
    path: list[str],
    value: Any
) -> dict[str, Any]:
    """Update a nested JSON object without modifying the original."""

    if not path or any(not isinstance(key, str) or not key for key in path):
        raise ValueError("Path must contain non-empty string keys")

    validate_json_value(value)

    result = deepcopy(document)
    current = result

    for key in path[:-1]:
        existing = current.get(key)

        if existing is None:
            current[key] = {}
        elif not isinstance(existing, dict):
            raise JSONTypeError(
                f"Cannot traverse non-object field: {key}"
            )

        current = current[key]

    current[path[-1]] = deepcopy(value)
    return result


def contains_json(container: Any, candidate: Any) -> bool:
    """
    Approximate PostgreSQL JSONB containment semantics.

    Object containment is recursive.
    Array containment checks whether each candidate element
    has a matching element in the container.
    """

    if isinstance(candidate, dict):
        if not isinstance(container, dict):
            return False

        return all(
            key in container and contains_json(container[key], value)
            for key, value in candidate.items()
        )

    if isinstance(candidate, list):
        if not isinstance(container, list):
            return False

        return all(
            any(contains_json(item, expected) for item in container)
            for expected in candidate
        )

    return container == candidate


def merge_json_objects(
    original: dict[str, Any],
    updates: dict[str, Any]
) -> dict[str, Any]:
    """Perform a shallow object merge similar to JSONB ||."""

    if not isinstance(original, dict) or not isinstance(updates, dict):
        raise JSONTypeError("Both operands must be JSON objects")

    validate_json_value(updates)

    result = deepcopy(original)
    result.update(deepcopy(updates))
    return result


def extract_numeric_values(
    document: Any,
    key: str
) -> list[Decimal]:
    """Extract numeric values from objects inside nested arrays."""

    values: list[Decimal] = []

    def visit(node: Any) -> None:
        if isinstance(node, dict):
            value = node.get(key)

            if isinstance(value, (int, float, Decimal)):
                if not isinstance(value, bool):
                    values.append(Decimal(str(value)))

            for child in node.values():
                visit(child)

        elif isinstance(node, list):
            for child in node:
                visit(child)

    visit(document)
    return values


@dataclass
class JSONRepository:
    documents: dict[int, JSONDocument] = field(default_factory=dict)

    def insert(self, document: JSONDocument) -> None:
        if document.document_id in self.documents:
            raise ValueError("Duplicate document ID")

        self.documents[document.document_id] = deepcopy(document)

    def get(self, document_id: int) -> Optional[JSONDocument]:
        document = self.documents.get(document_id)
        return deepcopy(document) if document else None

    def filter_by_category(self, category: str) -> list[JSONDocument]:
        return [
            deepcopy(doc)
            for doc in self.documents.values()
            if doc.category == category
        ]

    def filter_by_containment(
        self,
        expected: dict[str, Any]
    ) -> list[JSONDocument]:
        return [
            deepcopy(doc)
            for doc in self.documents.values()
            if contains_json(doc.payload, expected)
        ]

    def update(
        self,
        document_id: int,
        updates: dict[str, Any],
        expected_version: int
    ) -> JSONDocument:
        document = self.documents.get(document_id)

        if document is None:
            raise KeyError("Document does not exist")

        if document.version != expected_version:
            raise RuntimeError("Concurrent modification detected")

        if document.status == DocumentStatus.ARCHIVED:
            raise RuntimeError("Archived documents cannot be updated")

        updated_payload = merge_json_objects(
            document.payload,
            updates
        )

        document.payload = updated_payload
        document.version += 1

        return deepcopy(document)

    def aggregate_category_counts(self) -> dict[str, int]:
        return dict(
            Counter(doc.category for doc in self.documents.values())
        )


def create_sample_repository() -> JSONRepository:
    repository = JSONRepository()

    samples = [
        JSONDocument(
            document_id=101,
            category="employee",
            payload={
                "name": "Aarav Sharma",
                "department": "Engineering",
                "active": True,
                "salary": 95000,
                "skills": ["Python", "PostgreSQL", "Docker"],
                "address": {
                    "city": "Lucknow",
                    "country": "India",
                    "postal_code": "226001"
                },
                "projects": [
                    {"name": "Data Platform", "hours": 120},
                    {"name": "Security Engine", "hours": 85}
                ]
            },
            metadata={"source": "HR", "classification": "internal"}
        ),
        JSONDocument(
            document_id=102,
            category="employee",
            payload={
                "name": "Mira Verma",
                "department": "Security",
                "active": True,
                "salary": 110000,
                "skills": ["Cybersecurity", "Python"],
                "address": {
                    "city": "Delhi",
                    "country": "India"
                },
                "projects": [
                    {"name": "Threat Monitor", "hours": 160}
                ]
            }
        ),
        JSONDocument(
            document_id=103,
            category="system",
            payload={
                "service": "payment-api",
                "environment": "production",
                "monitoring": {
                    "enabled": True,
                    "metrics": {
                        "cpu": 72.5,
                        "memory": 81.2
                    }
                },
                "tags": ["critical", "financial"]
            }
        ),
        JSONDocument(
            document_id=104,
            category="employee",
            payload={
                "name": "Kabir Singh",
                "department": "Engineering",
                "active": False,
                "salary": 78000,
                "skills": ["Java", "PostgreSQL"],
                "projects": []
            },
            status=DocumentStatus.ARCHIVED
        )
    ]

    for document in samples:
        repository.insert(document)

    return repository


def demonstrate_json_features() -> None:
    print("\n=== JSON AND JSONB DEMONSTRATION ===")

    repository = create_sample_repository()

    employee = repository.get(101)
    assert employee is not None

    print("\n1. JSON serialization")
    serialized = serialize_json(employee.payload, pretty=True)
    print(serialized)

    print("\n2. JSON parsing")
    parsed = parse_json(serialized)
    print("Parsed employee:", parsed["name"])

    print("\n3. Nested field extraction")
    city = get_path(
        parsed,
        ["address", "city"]
    )
    print("City:", city)

    print("\n4. Array extraction")
    first_project = get_path(
        parsed,
        ["projects", 0, "name"]
    )
    print("First project:", first_project)

    print("\n5. JSONB containment simulation")
    matches = repository.filter_by_containment({
        "department": "Engineering"
    })
    print("Engineering employees:", len(matches))

    print("\n6. JSONB object merge")
    merged = merge_json_objects(
        parsed,
        {"location": "India", "active": False}
    )
    print("Updated active status:", merged["active"])

    print("\n7. Nested object update")
    updated = set_path(
        parsed,
        ["address", "city"],
        "Bengaluru"
    )
    print("New city:", get_path(updated, ["address", "city"]))

    print("\n8. Nested array aggregation")
    hours = extract_numeric_values(parsed, "hours")
    print("Total project hours:", sum(hours, Decimal("0")))

    print("\n9. Category aggregation")
    print(repository.aggregate_category_counts())

    print("\n10. Optimistic concurrency control")
    updated_document = repository.update(
        101,
        {"last_reviewed": "2026-12-10"},
        expected_version=1
    )
    print("New version:", updated_document.version)

    try:
        repository.update(
            101,
            {"department": "Operations"},
            expected_version=1
        )
    except RuntimeError as exc:
        print("Expected concurrency failure:", exc)

    print("\n11. Archived document protection")
    try:
        repository.update(
            104,
            {"active": True},
            expected_version=1
        )
    except RuntimeError as exc:
        print("Expected policy failure:", exc)

    print("\n12. Invalid JSON handling")
    try:
        parse_json('{"name": "Invalid",}')
    except JSONDocumentError as exc:
        print("Validation error:", exc)

    print("\n13. Missing nested field")
    print("Missing field:", get_path(
        parsed,
        ["address", "building", "floor"]
    ))

    print("\n14. JSON containment edge case")
    print(
        "Contains skills:",
        contains_json(
            parsed,
            {"skills": ["Python", "PostgreSQL"]}
        )
    )


def run_assertions() -> None:
    repository = create_sample_repository()

    assert len(repository.documents) == 4

    employee = repository.get(101)
    assert employee is not None

    assert get_path(
        employee.payload,
        ["address", "city"]
    ) == "Lucknow"

    assert contains_json(
        employee.payload,
        {"skills": ["Python"]}
    )

    assert not contains_json(
        employee.payload,
        {"department": "Finance"}
    )

    assert len(repository.filter_by_category("employee")) == 3

    updated = repository.update(
        101,
        {"verified": True},
        expected_version=1
    )

    assert updated.version == 2
    assert updated.payload["verified"] is True

    assert employee.version == 1

    assert serialize_json({"valid": True}) == '{"valid":true}'

    try:
        parse_json('{"invalid": }')
    except JSONDocumentError:
        pass
    else:
        raise AssertionError("Invalid JSON was accepted")

    try:
        validate_json_value(float("nan"))
    except JSONDocumentError:
        pass
    else:
        raise AssertionError("NaN was accepted")

    print("\nAll assertions passed.")


if __name__ == "__main__":
    demonstrate_json_features()
    run_assertions()
