#!/usr/bin/env python3
"""Regular Expression Toolkit: matching, extraction, validation and transformation."""

import argparse
import json
import re
import sys

MAX_PATTERN_LENGTH = 4096
MAX_TEXT_LENGTH = 1_000_000
MAX_REPLACEMENT_LENGTH = 1_000_000


def validate_inputs(pattern, text, replacement=None):
    if not isinstance(pattern, str) or not pattern:
        raise ValueError("Pattern must be a non-empty string.")

    if len(pattern) > MAX_PATTERN_LENGTH:
        raise ValueError("Pattern exceeds maximum length.")

    if len(text) > MAX_TEXT_LENGTH:
        raise ValueError("Input text exceeds maximum length.")

    if replacement is not None and len(replacement) > MAX_REPLACEMENT_LENGTH:
        raise ValueError("Replacement exceeds maximum length.")


def execute(operation, pattern, text, replacement=None):
    validate_inputs(pattern, text, replacement)

    try:
        regex = re.compile(pattern)

        if operation == "match":
            result = regex.search(text)
            return {
                "operation": operation,
                "matched": result is not None,
                "match": result.group(0) if result else None,
                "span": list(result.span()) if result else None,
                "groups": list(result.groups()) if result else []
            }

        if operation == "validate":
            result = regex.fullmatch(text)
            return {
                "operation": operation,
                "valid": result is not None
            }

        if operation == "extract":
            matches = []

            for result in regex.finditer(text):
                matches.append({
                    "match": result.group(0),
                    "span": list(result.span()),
                    "groups": list(result.groups())
                })

            return {
                "operation": operation,
                "count": len(matches),
                "matches": matches
            }

        if operation == "transform":
            if replacement is None:
                raise ValueError("Transformation requires a replacement string.")

            transformed, count = regex.subn(replacement, text)

            return {
                "operation": operation,
                "original": text,
                "transformed": transformed,
                "replacements": count
            }

        raise ValueError(f"Unsupported operation: {operation}")

    except re.error as exc:
        raise ValueError(f"Invalid regular expression: {exc}") from exc


def main():
    parser = argparse.ArgumentParser(
        description="Regex matching, extraction, validation and transformation."
    )

    parser.add_argument(
        "operation",
        choices=["match", "extract", "validate", "transform"]
    )
    parser.add_argument("pattern")
    parser.add_argument("text")
    parser.add_argument(
        "replacement",
        nargs="?",
        help="Replacement string required for transform."
    )

    args = parser.parse_args()

    try:
        result = execute(
            args.operation,
            args.pattern,
            args.text,
            args.replacement
        )
        print(json.dumps(result, ensure_ascii=False, indent=2))
    except (ValueError, RecursionError) as exc:
        print(json.dumps({"error": str(exc)}, ensure_ascii=False), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
