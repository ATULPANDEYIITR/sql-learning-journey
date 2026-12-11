#!/usr/bin/env python3
"""
JSONB Indexing and Semi-Structured Data
----------------------------------------
A self-contained document-search engine demonstrating:

- JSON document validation and normalization
- Nested JSON path traversal
- JSONB-style containment semantics
- GIN-style inverted indexing
- Key-existence queries
- Equality and containment searches
- Index maintenance during document updates
- Full scans versus indexed searches
- Candidate filtering and exact verification
- Persistence using JSON Lines
- Performance measurement and consistency testing

Python implementation uses only the standard library.
The PostgreSQL implementation provides actual JSONB and GIN indexing.
"""

from __future__ import annotations

import json
import logging
import re
import time
from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Iterable


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("jsonb-indexing")


class DocumentError(Exception):
    """Raised when a document violates validation rules."""


class IndexErrorState(Exception):
    """Raised when index consistency is violated."""


class QueryOperator(Enum):
    CONTAINS = "contains"
    KEY_EXISTS = "key_exists"
    ANY_KEY_EXISTS = "any_key_exists"
    ALL_KEYS_EXIST = "all_keys_exist"
    EQUALS = "equals"


@dataclass
class Document:
    document_id: int
    data: dict[str, Any]
    version: int = 1
    updated_at: float = field(default_factory=time.time)

    def __post_init__(self) -> None:
        if self.document_id <= 0:
            raise DocumentError("Document ID must be positive.")
        if not isinstance(self.data, dict):
            raise DocumentError("Document root must be an object.")
        if self.version <= 0:
            raise DocumentError("Version must be positive.")


@dataclass(frozen=True)
class SearchResult:
    document_id: int
    matched: bool
    candidate_count: int
    verification_count: int


def validate_json_value(
    value: Any,
    depth: int = 0,
    max_depth: int = 32
) -> None:
    """Reject unsupported types, excessive nesting and non-finite numbers."""
    if depth > max_depth:
        raise DocumentError("Maximum JSON nesting depth exceeded.")

    if value is None or isinstance(value, (str, bool, int)):
        return

    if isinstance(value, float):
        if value != value or value in (float("inf"), float("-inf")):
            raise DocumentError("Non-finite numbers are not valid JSON.")
        return

    if isinstance(value, list):
        for item in value:
            validate_json_value(item, depth + 1, max_depth)
        return

    if isinstance(value, dict):
        for key, item in value.items():
            if not isinstance(key, str):
                raise DocumentError("JSON object keys must be strings.")
            validate_json_value(item, depth + 1, max_depth)
        return

    raise DocumentError(
        f"Unsupported JSON value type: {type(value).__name__}"
    )


def normalize_document(data: dict[str, Any]) -> dict[str, Any]:
    if not isinstance(data, dict):
        raise DocumentError("Document must be a JSON object.")

    validate_json_value(data)

    # Round-trip ensures a detached, JSON-compatible representation.
    return json.loads(
        json.dumps(
            data,
            ensure_ascii=False,
            allow_nan=False,
            separators=(",", ":")
        )
    )


def json_contains(document: Any, query: Any) -> bool:
    """
    Approximate PostgreSQL JSONB @> containment semantics.

    Objects: every query key/value must be contained.
    Arrays: every query element must match some document element.
    Scalars: equality with matching JSON types.
    """
    if isinstance(query, dict):
        if not isinstance(document, dict):
            return False

        return all(
            key in document and json_contains(document[key], value)
            for key, value in query.items()
        )

    if isinstance(query, list):
        if not isinstance(document, list):
            return False

        return all(
            any(json_contains(item, required) for item in document)
            for required in query
        )

    if isinstance(document, bool) or isinstance(query, bool):
        return type(document) is type(query) and document == query

    return type(document) is type(query) and document == query


def flatten_document(
    value: Any,
    path: tuple[str, ...] = ()
) -> Iterable[tuple[str, tuple[str, ...]]]:
    """
    Produce searchable tokens.

    Object keys are indexed with their paths.
    Scalar values are indexed with their paths.
    Array positions are intentionally omitted.
    """
    if isinstance(value, dict):
        for key, child in value.items():
            yield f"K:{key}", path
            yield from flatten_document(child, path + (key,))

    elif isinstance(value, list):
        for child in value:
            yield from flatten_document(child, path)

    else:
        encoded = json.dumps(
            value,
            ensure_ascii=False,
            sort_keys=True
        )
        yield f"V:{encoded}", path


def extract_query_tokens(query: Any) -> set[str]:
    return {
        token
        for token, _ in flatten_document(query)
    }


def extract_top_level_keys(data: dict[str, Any]) -> set[str]:
    return set(data.keys())


def get_nested_value(
    data: Any,
    path: Iterable[str]
) -> Any:
    current = data

    for component in path:
        if not isinstance(current, dict) or component not in current:
            raise KeyError(component)
        current = current[component]

    return current


class InvertedJSONIndex:
    """
    Educational inverted index.

    This is not PostgreSQL's internal GIN implementation.
    It demonstrates the candidate-generation and verification model.
    """

    def __init__(self) -> None:
        self.postings: dict[str, set[int]] = defaultdict(set)
        self.document_tokens: dict[int, set[str]] = {}
        self.key_postings: dict[str, set[int]] = defaultdict(set)

    def add(self, document: Document) -> None:
        if document.document_id in self.document_tokens:
            raise IndexErrorState("Document already indexed.")

        tokens = {
            token for token, _ in flatten_document(document.data)
        }

        self.document_tokens[document.document_id] = tokens

        for token in tokens:
            self.postings[token].add(document.document_id)

        for key in extract_top_level_keys(document.data):
            self.key_postings[key].add(document.document_id)

    def remove(self, document_id: int) -> None:
        tokens = self.document_tokens.pop(document_id, None)

        if tokens is None:
            raise IndexErrorState("Document is not indexed.")

        for token in tokens:
            posting = self.postings[token]
            posting.discard(document_id)

            if not posting:
                del self.postings[token]

        for key in list(self.key_postings):
            self.key_postings[key].discard(document_id)

            if not self.key_postings[key]:
                del self.key_postings[key]

    def update(self, old: Document, new: Document) -> None:
        self.remove(old.document_id)
        try:
            self.add(new)
        except Exception:
            self.add(old)
            raise

    def candidates_for_containment(self, query: Any) -> set[int]:
        tokens = extract_query_tokens(query)

        if not tokens:
            return set(self.document_tokens)

        posting_sets = [
            self.postings.get(token, set())
            for token in tokens
        ]

        if any(not posting for posting in posting_sets):
            return set()

        # Intersect the smallest posting lists first.
        posting_sets.sort(key=len)
        candidates = set(posting_sets[0])

        for posting in posting_sets[1:]:
            candidates.intersection_update(posting)

            if not candidates:
                break

        return candidates

    def candidates_for_key(self, key: str) -> set[int]:
        return set(self.key_postings.get(key, set()))


class DocumentStore:
    def __init__(self) -> None:
        self.documents: dict[int, Document] = {}
        self.index = InvertedJSONIndex()
        self.next_id = 1

    def insert(self, data: dict[str, Any]) -> Document:
        normalized = normalize_document(data)

        document = Document(
            document_id=self.next_id,
            data=normalized
        )

        self.documents[document.document_id] = document

        try:
            self.index.add(document)
        except Exception:
            del self.documents[document.document_id]
            raise

        self.next_id += 1
        return document

    def update(
        self,
        document_id: int,
        new_data: dict[str, Any]
    ) -> Document:
        old = self.documents.get(document_id)

        if old is None:
            raise DocumentError("Document does not exist.")

        updated = Document(
            document_id=document_id,
            data=normalize_document(new_data),
            version=old.version + 1
        )

        self.index.update(old, updated)
        self.documents[document_id] = updated

        return updated

    def delete(self, document_id: int) -> None:
        document = self.documents.get(document_id)

        if document is None:
            raise DocumentError("Document does not exist.")

        self.index.remove(document_id)
        del self.documents[document_id]

    def sequential_search(
        self,
        query: dict[str, Any]
    ) -> list[Document]:
        return [
            document
            for document in self.documents.values()
            if json_contains(document.data, query)
        ]

    def indexed_search(
        self,
        query: dict[str, Any]
    ) -> SearchResult:
        candidates = self.index.candidates_for_containment(query)

        matched = [
            self.documents[document_id]
            for document_id in candidates
            if json_contains(
                self.documents[document_id].data,
                query
            )
        ]

        return SearchResult(
            document_id=matched[0].document_id if matched else 0,
            matched=bool(matched),
            candidate_count=len(candidates),
            verification_count=len(candidates)
        )

    def key_exists(self, key: str) -> list[Document]:
        candidate_ids = self.index.candidates_for_key(key)

        return [
            self.documents[document_id]
            for document_id in candidate_ids
            if key in self.documents[document_id].data
        ]

    def persist(self, filename: str) -> None:
        path = Path(filename)
        temporary = path.with_suffix(path.suffix + ".tmp")

        try:
            with temporary.open("w", encoding="utf-8") as file:
                for document in self.documents.values():
                    record = {
                        "document_id": document.document_id,
                        "version": document.version,
                        "data": document.data
                    }
                    file.write(json.dumps(record) + "\n")

            temporary.replace(path)

        except OSError:
            temporary.unlink(missing_ok=True)
            raise

    def assert_index_consistency(self) -> None:
        expected = {
            document_id: {
                token
                for token, _ in flatten_document(document.data)
            }
            for document_id, document in self.documents.items()
        }

        if expected != self.index.document_tokens:
            raise IndexErrorState("Index and document store differ.")

        for document_id, tokens in expected.items():
            for token in tokens:
                if document_id not in self.index.postings[token]:
                    raise IndexErrorState(
                        f"Missing posting: {token}, {document_id}"
                    )


def create_sample_store() -> DocumentStore:
    store = DocumentStore()

    samples = [
        {
            "type": "laptop",
            "brand": "Lenovo",
            "price": 75000,
            "specifications": {
                "ram": 16,
                "storage": "512GB",
                "processor": "Intel"
            },
            "tags": ["business", "portable"],
            "active": True
        },
        {
            "type": "laptop",
            "brand": "Dell",
            "price": 95000,
            "specifications": {
                "ram": 32,
                "storage": "1TB",
                "processor": "Intel"
            },
            "tags": ["business", "workstation"],
            "active": True
        },
        {
            "type": "phone",
            "brand": "Samsung",
            "price": 55000,
            "specifications": {
                "ram": 12,
                "storage": "256GB"
            },
            "tags": ["mobile", "business"],
            "active": True
        },
        {
            "type": "laptop",
            "brand": "Apple",
            "price": 150000,
            "specifications": {
                "ram": 16,
                "storage": "1TB"
            },
            "tags": ["premium"],
            "active": False
        }
    ]

    for sample in samples:
        store.insert(sample)

    return store


def demonstrate() -> None:
    store = create_sample_store()

    print("\nJSON DOCUMENT STORE")
    print("=" * 55)

    print(f"Total documents: {len(store.documents)}")

    query = {
        "type": "laptop",
        "specifications": {
            "ram": 16
        }
    }

    sequential_start = time.perf_counter()
    sequential = store.sequential_search(query)
    sequential_time = time.perf_counter() - sequential_start

    indexed_start = time.perf_counter()
    indexed = store.indexed_search(query)
    indexed_time = time.perf_counter() - indexed_start

    print("\nContainment query:")
    print(json.dumps(query, indent=2))

    print(f"Sequential matches: {len(sequential)}")
    print(f"Indexed matches: {indexed.matched}")
    print(f"Index candidates: {indexed.candidate_count}")
    print(f"Verification operations: {indexed.verification_count}")

    print(f"Sequential time: {sequential_time:.8f}s")
    print(f"Indexed time: {indexed_time:.8f}s")

    print("\nTop-level key existence:")
    for document in store.key_exists("specifications"):
        print(document.document_id, document.data["brand"])

    print("\nNested value:")
    print(
        get_nested_value(
            store.documents[1].data,
            ["specifications", "ram"]
        )
    )

    print("\nUpdating document:")
    store.update(
        1,
        {
            "type": "laptop",
            "brand": "Lenovo",
            "price": 82000,
            "specifications": {
                "ram": 32,
                "storage": "1TB"
            },
            "tags": ["business", "updated"],
            "active": True
        }
    )

    updated_query = {
        "brand": "Lenovo",
        "specifications": {"ram": 32}
    }

    result = store.indexed_search(updated_query)
    print(f"Updated document found: {result.matched}")

    store.assert_index_consistency()

    print("\nPersistence:")
    store.persist("jsonb_documents.jsonl")
    print("Saved jsonb_documents.jsonl")

    print("\nEdge-case validation:")

    invalid_values = [
        {"price": float("nan")},
        {"value": object()},
        {"nested": {"deep": {"value": object()}}}
    ]

    for value in invalid_values:
        try:
            normalize_document(value)
        except (DocumentError, ValueError, TypeError) as error:
            print(f"Rejected invalid document: {error}")

    try:
        store.update(999, {"brand": "Unknown"})
    except DocumentError as error:
        print(f"Rejected invalid update: {error}")

    print("\nIndex consistency: verified")


if __name__ == "__main__":
    demonstrate()
