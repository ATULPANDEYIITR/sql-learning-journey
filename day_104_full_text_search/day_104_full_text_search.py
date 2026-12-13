#!/usr/bin/env python3
"""
Full-Text Search Engine
Features:
- Text normalization and tokenization
- AND-based multi-term search
- Term-frequency ranking
- Case-insensitive matching
- Deterministic result ordering
- Input validation and error handling

Input:
  First line: number of documents
  Next N lines: document text
  Final line: search query
"""

from collections import Counter
import json
import math
import re
import sys
from typing import Dict, List, Tuple


MAX_DOCUMENTS = 100_000
MAX_TEXT_LENGTH = 1_000_000
MAX_QUERY_LENGTH = 10_000
TOKEN_PATTERN = re.compile(r"[a-z0-9]+")


def tokenize(text: str) -> List[str]:
    """Convert text into normalized alphanumeric tokens."""
    return TOKEN_PATTERN.findall(text.lower())


class SearchDocument:
    def __init__(self, document_id: int, content: str):
        self.document_id = document_id
        self.content = content
        self.tokens = tokenize(content)
        self.term_frequency = Counter(self.tokens)
        self.total_terms = len(self.tokens)


class FullTextSearchEngine:
    def __init__(self):
        self.documents: List[SearchDocument] = []
        self.inverted_index: Dict[str, List[int]] = {}

    def add_document(self, document_id: int, content: str) -> None:
        if not isinstance(content, str):
            raise ValueError("Document content must be a string.")

        if len(content) > MAX_TEXT_LENGTH:
            raise ValueError("Document exceeds maximum allowed length.")

        document = SearchDocument(document_id, content)
        self.documents.append(document)

        for term in document.term_frequency:
            self.inverted_index.setdefault(term, []).append(document_id)

    def search(self, query: str) -> List[dict]:
        if not isinstance(query, str):
            raise ValueError("Query must be a string.")

        if len(query) > MAX_QUERY_LENGTH:
            raise ValueError("Query exceeds maximum allowed length.")

        query_terms = list(dict.fromkeys(tokenize(query)))

        if not query_terms:
            return []

        # AND semantics: every distinct query term must occur.
        candidate_ids = set(
            self.inverted_index.get(query_terms[0], [])
        )

        for term in query_terms[1:]:
            candidate_ids.intersection_update(
                self.inverted_index.get(term, [])
            )

            if not candidate_ids:
                return []

        results = []

        for document_id in candidate_ids:
            document = self.documents[document_id]

            if document.total_terms == 0:
                continue

            # Frequency-based normalized relevance score.
            score = sum(
                document.term_frequency[term]
                for term in query_terms
            ) / math.sqrt(document.total_terms)

            results.append({
                "document_id": document.document_id,
                "score": round(score, 6),
                "content": document.content
            })

        results.sort(
            key=lambda result: (
                -result["score"],
                result["document_id"]
            )
        )

        return results


def main() -> int:
    try:
        first_line = sys.stdin.readline()

        if not first_line:
            raise ValueError("Missing document count.")

        document_count = int(first_line.strip())

        if not 0 <= document_count <= MAX_DOCUMENTS:
            raise ValueError("Invalid document count.")

        engine = FullTextSearchEngine()

        for document_id in range(document_count):
            content = sys.stdin.readline()

            if content == "":
                raise ValueError("Insufficient document input.")

            engine.add_document(
                document_id,
                content.rstrip("\r\n")
            )

        query = sys.stdin.readline()

        if query == "":
            raise ValueError("Missing search query.")

        results = engine.search(query.rstrip("\r\n"))

        print(json.dumps(
            results,
            ensure_ascii=False,
            indent=2
        ))

        return 0

    except (ValueError, OverflowError) as error:
        print(
            json.dumps({"error": str(error)}),
            file=sys.stderr
        )
        return 1

    except (OSError, UnicodeError) as error:
        print(
            json.dumps({"error": "Input/output failure: " + str(error)}),
            file=sys.stderr
        )
        return 1


if __name__ == "__main__":
    sys.exit(main())
