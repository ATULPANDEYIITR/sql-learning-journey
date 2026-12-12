"use strict";

/**
 * Array data types, indexing, searching, and unnesting.
 * Runtime: Node.js 18+
 */

const readline = require("node:readline");

const INT32_MIN = -2147483648;
const INT32_MAX = 2147483647;
const MAX_ELEMENTS = 1_000_000;

function validateInteger(value) {
    if (!Number.isInteger(value) ||
        value < INT32_MIN ||
        value > INT32_MAX) {
        throw new TypeError(
            "Array elements must be signed 32-bit integers."
        );
    }
}

function validateMatrix(matrix) {
    if (!Array.isArray(matrix) || matrix.length === 0) {
        throw new TypeError("Matrix must contain at least one row.");
    }

    if (!Array.isArray(matrix[0]) || matrix[0].length === 0) {
        throw new TypeError("Matrix rows cannot be empty.");
    }

    const columns = matrix[0].length;

    for (const row of matrix) {
        if (!Array.isArray(row) || row.length !== columns) {
            throw new TypeError("Matrix must be rectangular.");
        }

        for (const value of row) {
            validateInteger(value);
        }
    }

    return {
        rows: matrix.length,
        columns
    };
}

function getElement(matrix, row, column) {
    const dimensions = validateMatrix(matrix);

    if (!Number.isInteger(row) ||
        !Number.isInteger(column)) {
        throw new TypeError("Indexes must be integers.");
    }

    if (row < 0 || row >= dimensions.rows ||
        column < 0 || column >= dimensions.columns) {
        throw new RangeError("Array index out of bounds.");
    }

    return matrix[row][column];
}

function searchElement(matrix, target) {
    validateMatrix(matrix);
    validateInteger(target);

    const positions = [];

    for (let row = 0; row < matrix.length; row++) {
        for (let column = 0; column < matrix[row].length; column++) {
            if (matrix[row][column] === target) {
                positions.push({ row, column });
            }
        }
    }

    return positions;
}

function unnestArray(matrix) {
    validateMatrix(matrix);

    return matrix.flat();
}

function displayInformation(matrix, target) {
    const { rows, columns } = validateMatrix(matrix);

    console.log("\nARRAY INFORMATION");
    console.log("-----------------");
    console.log("Data type      : 2D integer array (int32)");
    console.log(`Dimensions     : ${rows} x ${columns}`);
    console.log(`Total elements : ${rows * columns}`);
    console.log(`JavaScript type: ${Array.isArray(matrix) ? "Array" : typeof matrix}`);

    console.log("\nORIGINAL ARRAY");
    console.table(matrix);

    console.log("\nSEARCH RESULTS");

    const positions = searchElement(matrix, target);

    if (positions.length === 0) {
        console.log(`Value ${target} not found.`);
    } else {
        console.log(`Value ${target} found at:`);
        for (const position of positions) {
            console.log(
                `Row ${position.row}, Column ${position.column}`
            );
        }
    }

    console.log("\nUNNESTED ARRAY");

    const flattened = unnestArray(matrix);
    console.log(flattened);

    console.log("\nUNNESTED ELEMENT INDEXING");

    flattened.forEach((value, index) => {
        console.log(`Index ${index}: ${value}`);
    });
}

function parseInteger(value, fieldName) {
    const trimmed = value.trim();

    if (!/^-?\d+$/.test(trimmed)) {
        throw new TypeError(`${fieldName} must be an integer.`);
    }

    const parsed = Number(trimmed);
    validateInteger(parsed);

    return parsed;
}

async function main() {
    const rl = readline.createInterface({
        input: process.stdin,
        output: process.stdout
    });

    function question(prompt) {
        return new Promise((resolve) => {
            rl.question(prompt, resolve);
        });
    }

    try {
        const rows = parseInteger(
            await question("Enter number of rows: "),
            "Rows"
        );

        const columns = parseInteger(
            await question("Enter number of columns: "),
            "Columns"
        );

        if (rows <= 0 || columns <= 0) {
            throw new RangeError("Dimensions must be positive.");
        }

        if (rows * columns > MAX_ELEMENTS) {
            throw new RangeError("Matrix exceeds maximum allowed size.");
        }

        const matrix = [];

        console.log(`Enter ${rows * columns} integer elements:`);

        for (let row = 0; row < rows; row++) {
            const currentRow = [];

            for (let column = 0; column < columns; column++) {
                const value = parseInteger(
                    await question(`Element [${row}][${column}]: `),
                    "Element"
                );

                currentRow.push(value);
            }

            matrix.push(currentRow);
        }

        const selectedRow = parseInteger(
            await question("Enter row index (zero-based): "),
            "Row index"
        );

        const selectedColumn = parseInteger(
            await question("Enter column index (zero-based): "),
            "Column index"
        );

        try {
            console.log(
                "\nSelected element:",
                getElement(matrix, selectedRow, selectedColumn)
            );
        } catch (error) {
            if (error instanceof RangeError) {
                console.log("\nIndexing error:", error.message);
            } else {
                throw error;
            }
        }

        const target = parseInteger(
            await question("Enter value to search: "),
            "Search value"
        );

        displayInformation(matrix, target);

    } catch (error) {
        console.error("Error:", error.message);
        process.exitCode = 1;
    } finally {
        rl.close();
    }
}

main();
