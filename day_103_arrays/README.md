# Arrays: Data Types, Indexing, Searching and Unnesting

## 1. Project Overview

This project demonstrates fundamental array operations using five technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

The implementations solve the same problem independently.

The program accepts a two-dimensional integer array and performs the following operations:

- Identifies the array data type.
- Determines the number of rows and columns.
- Calculates the total number of elements.
- Accesses elements using indexes.
- Searches for a specified value.
- Identifies all matching positions.
- Converts a two-dimensional array into a one-dimensional array.
- Displays the flattened array and its indexes.

## 2. Understanding Array Data Types

An array is a data structure that stores multiple values in an ordered collection.

### One-dimensional array

A one-dimensional array stores elements in a single sequence.

Example:

    [10, 20, 30, 40, 50]

Indexes:

    Index 0 = 10
    Index 1 = 20
    Index 2 = 30
    Index 3 = 40
    Index 4 = 50

### Two-dimensional array

A two-dimensional array stores elements in rows and columns.

Example:

    [
        [10, 20, 30],
        [40, 50, 60],
        [70, 80, 90]
    ]

Dimensions:

    Rows    = 3
    Columns = 3
    Total   = 9

### Array data types across languages

| Language | Array representation |
|---|---|
| Python | list of lists |
| JavaScript | nested Array objects |
| C++17 | vector<vector<int32_t>> |
| Java 17 | int[][] |
| PostgreSQL | INTEGER[][] |

The implementations use signed 32-bit integers to maintain consistent element ranges.

## 3. Array Indexing

Indexing accesses a specific element using its position.

The Python, JavaScript, C++17 and Java implementations use zero-based indexing.

Example:

    matrix[1][2]

For the example matrix, this returns:

    60

PostgreSQL normally uses one-based indexing.

Example:

    matrix[2][3]

This also returns:

    60

### Indexing comparison

| Language | First row, first column |
|---|---|
| Python | matrix[0][0] |
| JavaScript | matrix[0][0] |
| C++17 | matrix[0][0] |
| Java 17 | matrix[0][0] |
| PostgreSQL | matrix[1][1] |

Accessing an invalid index produces an error or an explicit bounds-validation result.

## 4. Array Searching

Searching identifies whether a particular value exists in an array.

The implementations use linear search.

Example:

    Target = 50

Input:

    [
        [10, 20, 30],
        [40, 50, 60],
        [70, 80, 90]
    ]

Output:

    Value 50 found at:
    Row 1, Column 1

The implementations return every matching position rather than stopping after the first occurrence.

This also handles duplicate values.

## 5. Array Unnesting

Unnesting converts a multidimensional array into a one-dimensional sequence.

Original array:

    [
        [10, 20, 30],
        [40, 50, 60],
        [70, 80, 90]
    ]

Flattened array:

    [10, 20, 30, 40, 50, 60, 70, 80, 90]

### Language-specific approaches

| Language | Unnesting approach |
|---|---|
| Python | List comprehension |
| JavaScript | Array.flat() |
| C++17 | vector insertion |
| Java 17 | Single-dimensional array |
| PostgreSQL | UNNEST() |

PostgreSQL additionally supports WITH ORDINALITY to generate a position for each unnested element.

For multidimensional PostgreSQL arrays, UNNEST returns elements in storage order.

## 6. Project Structure

Save the six deliverables using the following filenames:

    arrays-project/
    |
    |-- arrays.py
    |-- arrays.js
    |-- arrays.cpp
    |-- ArrayOperations.java
    |-- arrays.sql
    |-- README.md

Each implementation is independent and does not require another language implementation to run.

## 7. Execution Instructions

### Python 3

Requirements:

- Python 3.9 or newer.
- No external dependencies.

Run:

    python arrays.py

### JavaScript

Requirements:

- Node.js 18 or newer.
- No external packages.

Run:

    node arrays.js

### C++17

Requirements:

- C++17-compatible compiler.
- GCC, Clang or MSVC.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic arrays.cpp -o arrays

Run:

    ./arrays

On Windows PowerShell:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic arrays.cpp -o arrays.exe

    .\arrays.exe

### Java 17

Requirements:

- JDK 17 or newer.

Compile:

    javac ArrayOperations.java

Run:

    java ArrayOperations

### PostgreSQL

Requirements:

- PostgreSQL 14 or newer.
- A PostgreSQL database connection.

Execute:

    psql -U postgres -d postgres -f arrays.sql

The SQL script creates a temporary demonstration table, executes the array operations and removes the table within a transaction.

## 8. Input Format

The four console applications follow the same input sequence.

Example:

    Enter number of rows: 3
    Enter number of columns: 3

    Element [0][0]: 10
    Element [0][1]: 20
    Element [0][2]: 30

    Element [1][0]: 40
    Element [1][1]: 50
    Element [1][2]: 60

    Element [2][0]: 70
    Element [2][1]: 80
    Element [2][2]: 90

    Enter row index (zero-based): 1
    Enter column index (zero-based): 1

    Enter value to search: 50

Expected selected element:

    50

Expected search position:

    Row 1, Column 1

Expected flattened array:

    [10, 20, 30, 40, 50, 60, 70, 80, 90]

## 9. Validation and Error Handling

The implementations include the following validation rules:

| Validation | Purpose |
|---|---|
| Positive dimensions | Prevent invalid matrix sizes |
| Non-empty arrays | Prevent empty matrix operations |
| Rectangular matrix | Ensure consistent row lengths |
| Integer validation | Maintain the selected data type |
| 32-bit integer range | Maintain cross-language consistency |
| Index bounds | Prevent invalid element access |
| Maximum element count | Limit excessive memory allocation |
| Input validation | Reject malformed console input |
| Missing search values | Return an appropriate not-found result |

The maximum supported matrix size in the console applications is 1,000,000 elements.

PostgreSQL uses a cardinality constraint to enforce its demonstration table's maximum array size.

The SQL demonstration uses integer arrays and PostgreSQL's native array functions.

## 10. Complexity Analysis

Let:

- R = Number of rows.
- C = Number of columns.
- N = R × C = Total number of elements.

| Operation | Time complexity | Auxiliary space |
|---|---|---|
| Array declaration | O(N) | O(N) |
| Dimension calculation | O(1) | O(1) |
| Element indexing | O(1) | O(1) |
| Linear searching | O(N) | O(K) |
| Unnesting | O(N) | O(N) |
| Displaying elements | O(N) | O(1) |

K represents the number of matching positions.

### Performance considerations

1. Direct indexing provides constant-time element access.
2. Linear search examines each element at most once.
3. Python list comprehension provides a concise flattening operation.
4. JavaScript uses the native flat() method.
5. C++ reserves flattened-array capacity before insertion.
6. Java allocates the flattened array once using its known dimensions.
7. PostgreSQL uses native UNNEST and array functions.

The search operation is not binary search because the matrix is not assumed to be sorted.

## 11. PostgreSQL Technical Considerations

PostgreSQL supports arrays of built-in and user-defined data types.

Examples:

    INTEGER[]
    TEXT[]
    BOOLEAN[]
    NUMERIC[]
    DATE[]

Useful PostgreSQL array functions include:

| Function | Purpose |
|---|---|
| ARRAY | Constructs an array |
| ARRAY_LENGTH | Returns the length of a dimension |
| ARRAY_NDIMS | Returns the number of dimensions |
| ARRAY_DIMS | Returns dimension boundaries |
| CARDINALITY | Returns the total element count |
| ARRAY_POSITION | Finds the first matching element in a one-dimensional array |
| UNNEST | Expands array elements into rows |
| GENERATE_SUBSCRIPTS | Generates valid array indexes |

Important considerations:

- PostgreSQL array indexes normally start at 1.
- PostgreSQL supports multidimensional arrays.
- Multidimensional arrays must have compatible dimensions.
- UNNEST expands multidimensional arrays in storage order.
- ARRAY_POSITION is intended for one-dimensional arrays.
- GENERATE_SUBSCRIPTS can retrieve actual array indexes.
- NULL arrays and empty arrays are different values.

## 12. Testing Scenarios

The following scenarios can be used to verify the implementations.

| Test case | Expected behavior |
|---|---|
| 1 × 1 matrix | Single-element array works |
| 2 × 2 matrix | Standard indexing works |
| 3 × 3 matrix | All operations work |
| Duplicate elements | Every matching position is returned |
| Negative integers | Valid values are accepted |
| Zero values | Valid values are accepted |
| Missing search value | Not-found message is displayed |
| Negative index | Index validation rejects access |
| Index greater than dimensions | Bounds error is displayed |
| Zero rows | Input is rejected |
| Zero columns | Input is rejected |
| Excessive dimensions | Size validation rejects input |
| Malformed input | Input error is displayed |
| Maximum signed integer | Accepted |
| Integer outside 32-bit range | Rejected |

## 13. Learning Outcomes

After completing this project, the learner should understand:

1. One-dimensional and multidimensional arrays.
2. Array data types across programming languages.
3. Zero-based and one-based indexing.
4. Direct array element access.
5. Linear search algorithms.
6. Duplicate element identification.
7. Array flattening and unnesting.
8. PostgreSQL array declarations and operations.
9. Input validation and bounds checking.
10. Time and space complexity of array operations.

## 14. Final Technical Summary

This project provides five independent implementations of the same array-processing problem.

Python, JavaScript, C++17 and Java 17 demonstrate native programming-language array operations.

PostgreSQL demonstrates database-oriented array storage, indexing, searching, dimensional metadata and unnesting.

The common implementation objective is to understand how arrays are represented, accessed, searched and transformed across programming languages and relational database systems.
