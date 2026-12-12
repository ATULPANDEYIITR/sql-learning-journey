#!/usr/bin/env python3
"""Array data types, indexing, searching, and unnesting."""

from typing import List, Tuple

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1


def validate_integer(value: int) -> None:
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError("Array elements must be integers.")
    if not INT32_MIN <= value <= INT32_MAX:
        raise ValueError("Value exceeds the signed 32-bit integer range.")


def validate_matrix(matrix: List[List[int]]) -> Tuple[int, int]:
    if not isinstance(matrix, list) or not matrix:
        raise ValueError("Matrix must contain at least one row.")

    if not all(isinstance(row, list) for row in matrix):
        raise ValueError("Every matrix row must be a list.")

    columns = len(matrix[0])

    if columns == 0:
        raise ValueError("Matrix rows cannot be empty.")

    for row in matrix:
        if len(row) != columns:
            raise ValueError("Matrix must be rectangular.")

        for value in row:
            validate_integer(value)

    return len(matrix), columns


def get_element(matrix: List[List[int]], row: int, column: int) -> int:
    """Access an element using zero-based indexing."""
    rows, columns = validate_matrix(matrix)

    if not 0 <= row < rows:
        raise IndexError("Row index out of bounds.")

    if not 0 <= column < columns:
        raise IndexError("Column index out of bounds.")

    return matrix[row][column]


def search_element(matrix: List[List[int]], target: int) -> List[Tuple[int, int]]:
    """Return all matching positions using zero-based indexing."""
    validate_matrix(matrix)
    validate_integer(target)

    positions = []

    for row_index, row in enumerate(matrix):
        for column_index, value in enumerate(row):
            if value == target:
                positions.append((row_index, column_index))

    return positions


def unnest_array(matrix: List[List[int]]) -> List[int]:
    """Convert a two-dimensional array into a one-dimensional array."""
    validate_matrix(matrix)
    return [value for row in matrix for value in row]


def display_array_information(matrix: List[List[int]]) -> None:
    rows, columns = validate_matrix(matrix)

    print("\nARRAY INFORMATION")
    print("-----------------")
    print(f"Data type       : 2D integer array (int32)")
    print(f"Dimensions      : {rows} x {columns}")
    print(f"Total elements  : {rows * columns}")
    print(f"Python type     : {type(matrix).__name__}")

    print("\nORIGINAL ARRAY")
    for row in matrix:
        print(row)

    print("\nINDEXING")
    print("Indexing convention: zero-based")

    print("\nSEARCHING")
    target = read_integer("Enter value to search: ")
    positions = search_element(matrix, target)

    if positions:
        print(f"Value {target} found at:")
        for row, column in positions:
            print(f"  Row {row}, Column {column}")
    else:
        print(f"Value {target} not found.")

    print("\nUNNESTED ARRAY")
    flattened = unnest_array(matrix)
    print(flattened)

    print("\nUNNESTED ELEMENT INDEXING")
    for index, value in enumerate(flattened):
        print(f"Index {index}: {value}")


def read_integer(prompt: str) -> int:
    try:
        value = int(input(prompt).strip())
        validate_integer(value)
        return value
    except ValueError as exc:
        raise ValueError(f"Invalid integer input: {exc}") from exc


def main() -> None:
    try:
        rows = read_integer("Enter number of rows: ")
        columns = read_integer("Enter number of columns: ")

        if rows <= 0 or columns <= 0:
            raise ValueError("Dimensions must be positive.")

        if rows * columns > 1_000_000:
            raise ValueError("Matrix exceeds the maximum allowed size.")

        matrix = []

        print(f"Enter {rows * columns} integer elements:")

        for row_index in range(rows):
            row = []
            for column_index in range(columns):
                value = read_integer(
                    f"Element [{row_index}][{column_index}]: "
                )
                row.append(value)
            matrix.append(row)

        row_index = read_integer("Enter row index (zero-based): ")
        column_index = read_integer("Enter column index (zero-based): ")

        try:
            selected = get_element(matrix, row_index, column_index)
            print(f"\nSelected element: {selected}")
        except IndexError as exc:
            print(f"\nIndexing error: {exc}")

        display_array_information(matrix)

    except (ValueError, EOFError) as exc:
        print(f"Error: {exc}")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
