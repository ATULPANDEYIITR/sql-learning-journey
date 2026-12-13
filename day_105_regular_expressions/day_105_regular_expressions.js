"use strict";

/**
 * Regular Expression Toolkit.
 * Supports matching, extraction, validation and transformation.
 */

const MAX_PATTERN_LENGTH = 4096;
const MAX_TEXT_LENGTH = 1_000_000;
const MAX_REPLACEMENT_LENGTH = 1_000_000;

function validateInputs(pattern, text, replacement) {
    if (typeof pattern !== "string" || pattern.length === 0) {
        throw new Error("Pattern must be a non-empty string.");
    }

    if (pattern.length > MAX_PATTERN_LENGTH) {
        throw new Error("Pattern exceeds maximum length.");
    }

    if (typeof text !== "string" || text.length > MAX_TEXT_LENGTH) {
        throw new Error("Input text is invalid or exceeds maximum length.");
    }

    if (
        replacement !== undefined &&
        replacement.length > MAX_REPLACEMENT_LENGTH
    ) {
        throw new Error("Replacement exceeds maximum length.");
    }
}

function execute(operation, pattern, text, replacement) {
    validateInputs(pattern, text, replacement);

    let regex;

    try {
        regex = new RegExp(pattern);
    } catch (error) {
        throw new Error(`Invalid regular expression: ${error.message}`);
    }

    if (operation === "match") {
        const result = regex.exec(text);

        return {
            operation,
            matched: result !== null,
            match: result ? result[0] : null,
            span: result
                ? [result.index, result.index + result[0].length]
                : null,
            groups: result ? Array.from(result).slice(1) : []
        };
    }

    if (operation === "validate") {
        // Anchors enforce complete-string validation.
        const validationRegex = new RegExp(
            `^(?:${pattern})$(?![\\s\\S])`,
            regex.flags.replace(/[gy]/g, "")
        );

        return {
            operation,
            valid: validationRegex.test(text)
        };
    }

    if (operation === "extract") {
        const globalRegex = new RegExp(
            pattern,
            regex.flags.includes("g")
                ? regex.flags
                : regex.flags + "g"
        );

        const matches = [];
        let result;

        while ((result = globalRegex.exec(text)) !== null) {
            matches.push({
                match: result[0],
                span: [result.index, result.index + result[0].length],
                groups: Array.from(result).slice(1)
            });

            // Prevent infinite loops for zero-length matches.
            if (result[0].length === 0) {
                globalRegex.lastIndex++;
            }
        }

        return {
            operation,
            count: matches.length,
            matches
        };
    }

    if (operation === "transform") {
        if (replacement === undefined) {
            throw new Error("Transformation requires a replacement string.");
        }

        const globalRegex = new RegExp(
            pattern,
            regex.flags.includes("g")
                ? regex.flags
                : regex.flags + "g"
        );

        let count = 0;

        const transformed = text.replace(globalRegex, (...args) => {
            count++;
            return replacement.replace(/\$(\$|&|`|')/g, (token, symbol) => {
                switch (symbol) {
                    case "$":
                        return "$";
                    case "&":
                        return args[0];
                    case "`":
                        return text.slice(0, args[args.length - 2] || 0);
                    case "'":
                        return "";
                    default:
                        return token;
                }
            });
        });

        return {
            operation,
            original: text,
            transformed,
            replacements: count
        };
    }

    throw new Error(`Unsupported operation: ${operation}`);
}

function main() {
    const [, , operation, pattern, text, replacement] = process.argv;

    const validOperations = [
        "match",
        "extract",
        "validate",
        "transform"
    ];

    try {
        if (!validOperations.includes(operation)) {
            throw new Error(
                "Usage: node regex.js <match|extract|validate|transform> <pattern> <text> [replacement]"
            );
        }

        if (pattern === undefined || text === undefined) {
            throw new Error("Pattern and input text are required.");
        }

        const result = execute(
            operation,
            pattern,
            text,
            replacement
        );

        console.log(JSON.stringify(result, null, 2));
    } catch (error) {
        console.error(JSON.stringify({ error: error.message }));
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = { execute };
