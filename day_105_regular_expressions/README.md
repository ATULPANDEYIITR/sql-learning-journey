# Regular Expressions Toolkit

## 1. Overview

This project implements a Regular Expressions (Regex) Toolkit in six independent implementations:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL
6. README documentation

The toolkit demonstrates four fundamental regular expression operations:

- **Matching:** Find whether a pattern occurs in a string.
- **Extraction:** Retrieve all matching substrings and captured groups.
- **Validation:** Determine whether an entire input string satisfies a pattern.
- **Transformation:** Replace matching substrings with replacement text.

All implementations solve the same underlying problem using their respective language-native regular expression engines.

## 2. Problem Statement

Regular expressions provide a flexible mechanism for identifying and manipulating text based on predefined patterns.

Applications include:

- Email format validation.
- Phone number identification.
- Date format validation.
- URL pattern recognition.
- Log analysis.
- Data extraction.
- Input sanitization.
- Text normalization.
- Information retrieval.
- Security-related input inspection.

The objective is to build reusable implementations that support these operations while handling invalid patterns, malformed inputs and boundary conditions.

## 3. Core Operations

### 3.1 Matching

Find the first occurrence of a pattern.

Example:

Pattern: `[0-9]+`

Input: `Order 12345 received`

Expected match: `12345`

### 3.2 Extraction

Retrieve every occurrence of a pattern.

Pattern: `[0-9]+`

Input: `Order 123, quantity 20, price 500`

Expected matches:

- 123
- 20
- 500

Captured groups are returned separately when the pattern contains capturing groups.

### 3.3 Validation

Determine whether the entire input matches a pattern.

Pattern: `[A-Z]{3}[0-9]{4}`

Input: `ABC1234`

Result: VALID

Input: `ABC12345`

Result: INVALID

Validation differs from searching because the complete input must satisfy the expression.

### 3.4 Transformation

Replace all occurrences of a pattern.

Pattern: `[0-9]+`

Input: `Order 123, quantity 20`

Replacement: `[NUMBER]`

Expected output:

`Order [NUMBER], quantity [NUMBER]`

## 4. Implementation Architecture

Each implementation follows a common processing sequence:

1. Receive operation, pattern and input text.
2. Validate input arguments.
3. Check pattern and text length limits.
4. Compile the regular expression.
5. Execute the selected operation.
6. Capture matching information.
7. Return structured JSON output.
8. Handle invalid patterns and execution errors.

The Python, JavaScript, C++17 and Java 17 implementations use their native regex libraries.

The PostgreSQL implementation exposes reusable database functions through the `regex_toolkit` schema.

## 5. Implementation Details

### Python

Library: `re`

Important methods:

- `re.compile()`
- `re.search()`
- `re.fullmatch()`
- `re.finditer()`
- `re.subn()`

Advantages:

- Simple regex processing.
- Convenient capture-group handling.
- Iterator-based extraction.
- Direct replacement counting.

### JavaScript

Library: `RegExp`

Important methods:

- `RegExp()`
- `exec()`
- `test()`
- `String.replace()`

The implementation uses global matching for extraction and transformation.

### C++17

Library: `<regex>`

Important components:

- `std::regex`
- `std::regex_search`
- `std::regex_match`
- `std::sregex_iterator`
- `std::regex_replace`

The implementation uses the ECMAScript regular expression grammar.

### Java 17

Library: `java.util.regex`

Important classes:

- `Pattern`
- `Matcher`
- `PatternSyntaxException`

Important methods:

- `Pattern.compile()`
- `Matcher.find()`
- `Matcher.matches()`
- `Matcher.group()`
- `Matcher.replaceAll()`

Compiled patterns can be reused when processing multiple inputs.

### PostgreSQL

Native regex functionality:

- `substring()`
- `~`
- `regexp_matches()`
- `regexp_replace()`

The SQL implementation provides reusable functions:

| Function | Purpose |
|---|---|
| `regex_match()` | Find the first occurrence |
| `regex_validate()` | Validate the complete input |
| `regex_extract()` | Extract matching values |
| `regex_transform()` | Replace all occurrences |
| `validate_inputs()` | Check input constraints |

All functions are located in the `regex_toolkit` schema.

## 6. Execution Instructions

### 6.1 Python

Save the first implementation as `regex_toolkit.py`.

Run:

    python regex_toolkit.py match "[0-9]+" "Order 12345"

Extract:

    python regex_toolkit.py extract "[0-9]+" "Order 123 quantity 20"

Validate:

    python regex_toolkit.py validate "[A-Z]{3}[0-9]{4}" "ABC1234"

Transform:

    python regex_toolkit.py transform "[0-9]+" "Order 123" "[NUMBER]"

### 6.2 JavaScript

Save the second implementation as `regex.js`.

Requirements: Node.js.

Run:

    node regex.js match "[0-9]+" "Order 12345"

    node regex.js extract "[0-9]+" "Order 123 quantity 20"

    node regex.js validate "[A-Z]{3}[0-9]{4}" "ABC1234"

    node regex.js transform "[0-9]+" "Order 123" "[NUMBER]"

### 6.3 C++17

Save the third implementation as `regex.cpp`.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic regex.cpp -o regex

Run:

    ./regex match "[0-9]+" "Order 12345"

    ./regex extract "[0-9]+" "Order 123 quantity 20"

    ./regex validate "[A-Z]{3}[0-9]{4}" "ABC1234"

    ./regex transform "[0-9]+" "Order 123" "[NUMBER]"

On Windows:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic regex.cpp -o regex.exe

    .\regex.exe match "[0-9]+" "Order 12345"

### 6.4 Java 17

Save the fourth implementation as `RegexToolkit.java`.

Compile:

    javac RegexToolkit.java

Run:

    java RegexToolkit match "[0-9]+" "Order 12345"

    java RegexToolkit extract "[0-9]+" "Order 123 quantity 20"

    java RegexToolkit validate "[A-Z]{3}[0-9]{4}" "ABC1234"

    java RegexToolkit transform "[0-9]+" "Order 123" "[NUMBER]"

### 6.5 PostgreSQL

Save the fifth implementation as `regex_toolkit.sql`.

Execute:

    psql -U postgres -d postgres -f regex_toolkit.sql

Example queries:

    SELECT regex_toolkit.regex_match(
        '[0-9]+',
        'Order 12345'
    );

    SELECT regex_toolkit.regex_validate(
        '[A-Z]{3}[0-9]{4}',
        'ABC1234'
    );

    SELECT *
    FROM regex_toolkit.regex_extract(
        '[0-9]+',
        'Order 123 quantity 20'
    );

    SELECT regex_toolkit.regex_transform(
        '[0-9]+',
        'Order 123',
        '[NUMBER]'
    );

## 7. Input Validation and Security

The implementations incorporate the following safeguards:

| Validation | Maximum or requirement |
|---|---|
| Pattern | Non-empty |
| Pattern length | 4,096 characters |
| Input text | 1,000,000 characters |
| Replacement | 1,000,000 characters |
| Operation | One of four supported operations |
| Invalid regex | Explicit error handling |
| Missing arguments | Rejected |
| Missing replacement | Rejected for transformation |

### Security Considerations

1. Avoid accepting arbitrary regular expressions from untrusted users without additional controls.
2. Avoid excessively complex nested quantifiers.
3. Consider Regular Expression Denial of Service (ReDoS).
4. Use execution timeouts or isolated execution environments when processing untrusted patterns.
5. Avoid exposing sensitive input data through application logs.
6. Use parameterized SQL statements when integrating these functions into database applications.
7. Validate extracted information before using it in downstream systems.
8. Treat successful regex validation as format validation, not proof that the supplied information is genuine.

**Important:** Input-length limits do not guarantee protection against ReDoS. The native engines have different execution characteristics and do not all provide equivalent timeout controls.

## 8. Edge Cases

The implementations account for:

- Empty patterns.
- Empty input strings.
- No matching occurrence.
- Multiple matching occurrences.
- Capturing groups.
- Invalid regular expressions.
- Missing replacement arguments.
- Special characters.
- Unicode input supported by the respective regex engine.
- Zero-length matches.
- Replacement operations with no matching occurrence.

Some advanced regex features and Unicode behaviors differ across engines. Patterns should be tested separately before being shared across programming languages.

## 9. Complexity Analysis

Let:

- `n` = input text length.
- `m` = regular expression pattern length.
- `k` = number of matching occurrences.
- `r` = output length after transformation.

| Operation | Typical complexity |
|---|---|
| Pattern compilation | Depends on regex engine and pattern |
| Matching | O(n × m) in a simplified model |
| Extraction | O(n × m + output size) |
| Validation | O(n × m) in a simplified model |
| Transformation | O(n × m + r) in a simplified model |

These are simplified analytical estimates, not universal worst-case guarantees.

Actual complexity depends on the regex engine, pattern structure, backtracking behavior and input characteristics.

Patterns involving ambiguous nested quantifiers can have exponential worst-case execution time in backtracking engines.

## 10. Technical Considerations

### Regex Engine Differences

The implementations use different regex grammars:

| Language | Regex engine | Main considerations |
|---|---|---|
| Python | `re` | Python-specific regex syntax |
| JavaScript | ECMAScript RegExp | JavaScript-specific replacement semantics |
| C++17 | ECMAScript `std::regex` | Standard-library implementation differences |
| Java | `java.util.regex` | Java-specific advanced regex features |
| PostgreSQL | POSIX-derived ARE | PostgreSQL-specific regex behavior |

Not every pattern is portable between all five environments.

### Capture Groups

Parenthesized expressions capture matching substrings.

Example:

    ([A-Za-z]+)@([A-Za-z]+\.[A-Za-z]+)

For:

    user@example.com

Captured groups:

- Group 1: user
- Group 2: example.com

### Greedy and Lazy Matching

Greedy:

    <.*>

Lazy:

    <.*?>

Greedy matching attempts to consume as much text as possible. Lazy matching attempts to consume as little as possible.

### Anchors

Common anchors:

- `^` matches the beginning of a string or line, depending on mode.
- `$` matches an ending position, with engine-specific newline behavior.
- `\b` identifies a word boundary.

Full-string validation should use the language's dedicated full-match operation where available.

## 11. Testing Recommendations

Use the following test cases:

| Test | Pattern | Input | Expected |
|---|---|---|---|
| Numeric matching | `[0-9]+` | Order 123 | Match |
| No match | `[0-9]+` | Order ABC | No match |
| Alphabetic validation | `[A-Za-z]+` | Regular | Valid |
| Invalid validation | `[A-Za-z]+` | Test123 | Invalid |
| Multiple extraction | `[0-9]+` | A12 B34 C56 | 3 matches |
| Email-like validation | `^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$` | user@example.com | Valid |
| Transformation | `[0-9]+` | Order 123 | Order [NUMBER] |
| Invalid regex | `[` | sample | Error |

These tests provide a basic correctness check. Additional tests should cover Unicode, multiline text, empty matches, escaping, replacement syntax and engine-specific behavior.

## 12. Future Applications

The toolkit can serve as a foundation for:

- Log parsing systems.
- Email and phone extraction.
- Data cleaning pipelines.
- Text classification preprocessing.
- Security log inspection.
- Document processing.
- Input validation middleware.
- Database text-processing functions.
- Information extraction applications.
- ETL pipelines.

## 13. Conclusion

This project demonstrates regular expression processing across five technologies and provides a common set of operations for matching, extraction, validation and transformation.

The implementations demonstrate language-native regex APIs, structured output, input validation, error handling and practical complexity considerations.

The resulting toolkit provides a foundation for further development in text processing, data engineering, application development and cybersecurity.
