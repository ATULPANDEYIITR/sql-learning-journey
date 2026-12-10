"use strict";

/*
 * JSON and JSONB in PostgreSQL.
 *
 * Event-driven document processing engine with:
 * - Nested JSON traversal
 * - JSONB containment
 * - Object merging
 * - JSONPath-inspired filtering
 * - Schema validation
 * - Event subscriptions
 * - Concurrent updates
 * - Document version management
 * - PostgreSQL parameterized query examples
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

class DocumentError extends Error {
    constructor(message, code = "DOCUMENT_ERROR") {
        super(message);
        this.name = "DocumentError";
        this.code = code;
    }
}

const Status = Object.freeze({
    ACTIVE: "active",
    ARCHIVED: "archived",
    PENDING: "pending"
});

function validateJSON(value, depth = 0) {
    if (depth > 64) {
        throw new DocumentError("Maximum nesting depth exceeded");
    }

    if (
        value === null ||
        typeof value === "string" ||
        typeof value === "boolean"
    ) {
        return;
    }

    if (typeof value === "number") {
        if (!Number.isFinite(value)) {
            throw new DocumentError("Non-finite numbers are invalid");
        }
        return;
    }

    if (Array.isArray(value)) {
        for (const item of value) {
            validateJSON(item, depth + 1);
        }
        return;
    }

    if (typeof value === "object") {
        if (
            Object.getPrototypeOf(value) !== Object.prototype &&
            Object.getPrototypeOf(value) !== null
        ) {
            throw new DocumentError("Only plain JSON objects are accepted");
        }

        for (const [key, item] of Object.entries(value)) {
            if (key === "__proto__" || key === "constructor" ||
                key === "prototype") {
                throw new DocumentError("Unsafe object key");
            }

            validateJSON(item, depth + 1);
        }
        return;
    }

    throw new DocumentError(
        `Unsupported JSON type: ${typeof value}`
    );
}

function cloneJSON(value) {
    validateJSON(value);
    return JSON.parse(JSON.stringify(value));
}

function parseJSON(input) {
    if (typeof input !== "string") {
        throw new DocumentError("Input must be a JSON string");
    }

    if (Buffer.byteLength(input, "utf8") > 1_000_000) {
        throw new DocumentError("Document exceeds 1 MB");
    }

    try {
        const result = JSON.parse(input);
        validateJSON(result);
        return result;
    } catch (error) {
        if (error instanceof DocumentError) {
            throw error;
        }
        throw new DocumentError(`JSON parsing failed: ${error.message}`);
    }
}

function extractPath(document, path) {
    if (!Array.isArray(path)) {
        throw new TypeError("Path must be an array");
    }

    let current = document;

    for (const key of path) {
        if (Array.isArray(current) && Number.isInteger(key)) {
            if (key < 0 || key >= current.length) {
                return undefined;
            }
            current = current[key];
        } else if (
            current !== null &&
            typeof current === "object" &&
            typeof key === "string"
        ) {
            current = current[key];
        } else {
            return undefined;
        }

        if (current === undefined) {
            return undefined;
        }
    }

    return current;
}

function setNestedValue(document, path, value) {
    if (
        !Array.isArray(path) ||
        path.length === 0 ||
        path.some(key => typeof key !== "string" || key.length === 0)
    ) {
        throw new DocumentError("Invalid nested object path");
    }

    validateJSON(value);

    const result = cloneJSON(document);
    let current = result;

    for (const key of path.slice(0, -1)) {
        if (current[key] === undefined) {
            current[key] = {};
        }

        if (
            current[key] === null ||
            typeof current[key] !== "object" ||
            Array.isArray(current[key])
        ) {
            throw new DocumentError(
                `Cannot traverse non-object key: ${key}`
            );
        }

        current = current[key];
    }

    current[path[path.length - 1]] = cloneJSON(value);
    return result;
}

function jsonbContains(container, candidate) {
    if (candidate === null || typeof candidate !== "object") {
        return Object.is(container, candidate);
    }

    if (Array.isArray(candidate)) {
        if (!Array.isArray(container)) {
            return false;
        }

        return candidate.every(expected =>
            container.some(actual =>
                jsonbContains(actual, expected)
            )
        );
    }

    if (
        container === null ||
        typeof container !== "object" ||
        Array.isArray(container)
    ) {
        return false;
    }

    return Object.entries(candidate).every(([key, expected]) =>
        Object.hasOwn(container, key) &&
        jsonbContains(container[key], expected)
    );
}

function mergeJSONB(left, right) {
    if (
        left === null ||
        right === null ||
        Array.isArray(left) ||
        Array.isArray(right) ||
        typeof left !== "object" ||
        typeof right !== "object"
    ) {
        throw new DocumentError("Object merge requires two objects");
    }

    return {
        ...cloneJSON(left),
        ...cloneJSON(right)
    };
}

class JSONPathQuery {
    constructor(path, predicate = () => true) {
        this.path = path;
        this.predicate = predicate;
    }

    execute(document) {
        const value = extractPath(document, this.path);

        if (value === undefined) {
            return false;
        }

        return this.predicate(value);
    }
}

class DocumentSchema {
    constructor({ required = [], allowedTypes = {} }) {
        this.required = new Set(required);
        this.allowedTypes = Object.freeze({ ...allowedTypes });
    }

    validate(document) {
        if (
            document === null ||
            typeof document !== "object" ||
            Array.isArray(document)
        ) {
            throw new DocumentError("Document root must be an object");
        }

        for (const field of this.required) {
            if (!Object.hasOwn(document, field)) {
                throw new DocumentError(
                    `Missing required field: ${field}`
                );
            }
        }

        for (const [field, expectedType] of Object.entries(
            this.allowedTypes
        )) {
            if (!Object.hasOwn(document, field)) {
                continue;
            }

            const actual = Array.isArray(document[field])
                ? "array"
                : document[field] === null
                    ? "null"
                    : typeof document[field];

            if (actual !== expectedType) {
                throw new DocumentError(
                    `Invalid type for ${field}: expected ${expectedType}`
                );
            }
        }

        validateJSON(document);
        return true;
    }
}

class JSONDocumentStore extends EventEmitter {
    #documents = new Map();
    #schema;

    constructor(schema) {
        super();
        this.#schema = schema;
    }

    async insert(document) {
        const copy = cloneJSON(document);

        this.#schema.validate(copy);

        const id = copy.id;

        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new DocumentError("ID must be a positive safe integer");
        }

        if (this.#documents.has(id)) {
            throw new DocumentError("Duplicate document ID");
        }

        const stored = Object.freeze({
            ...copy,
            version: 1,
            status: copy.status ?? Status.ACTIVE
        });

        if (!Object.values(Status).includes(stored.status)) {
            throw new DocumentError("Invalid document status");
        }

        this.#documents.set(id, stored);

        this.emit("document:inserted", {
            id,
            version: stored.version
        });

        return cloneJSON(stored);
    }

    async get(id) {
        const document = this.#documents.get(id);
        return document ? cloneJSON(document) : null;
    }

    async query(query) {
        const results = [];

        for (const document of this.#documents.values()) {
            if (query.execute(document)) {
                results.push(cloneJSON(document));
            }
        }

        return results;
    }

    async findContaining(candidate) {
        validateJSON(candidate);

        return [...this.#documents.values()]
            .filter(document => jsonbContains(document, candidate))
            .map(cloneJSON);
    }

    async update(id, updates, expectedVersion) {
        const current = this.#documents.get(id);

        if (!current) {
            throw new DocumentError("Document not found", "NOT_FOUND");
        }

        if (current.status === Status.ARCHIVED) {
            throw new DocumentError("Archived document is immutable");
        }

        if (current.version !== expectedVersion) {
            throw new DocumentError(
                "Version conflict",
                "CONCURRENT_MODIFICATION"
            );
        }

        const updated = mergeJSONB(current, updates);

        this.#schema.validate(updated);

        const next = Object.freeze({
            ...updated,
            id,
            version: current.version + 1
        });

        this.#documents.set(id, next);

        this.emit("document:updated", {
            id,
            previousVersion: current.version,
            version: next.version
        });

        return cloneJSON(next);
    }

    async archive(id, expectedVersion) {
        const current = this.#documents.get(id);

        if (!current) {
            throw new DocumentError("Document not found");
        }

        if (current.version !== expectedVersion) {
            throw new DocumentError("Version conflict");
        }

        const archived = Object.freeze({
            ...current,
            status: Status.ARCHIVED,
            version: current.version + 1
        });

        this.#documents.set(id, archived);

        this.emit("document:archived", { id });

        return cloneJSON(archived);
    }

    async aggregate(field) {
        const counts = new Map();

        for (const document of this.#documents.values()) {
            const value = extractPath(document, field);

            if (value !== undefined) {
                const key = JSON.stringify(value);
                counts.set(key, (counts.get(key) ?? 0) + 1);
            }
        }

        return Object.fromEntries(
            [...counts.entries()].map(([key, count]) => [
                JSON.parse(key),
                count
            ])
        );
    }
}

function demonstratePostgreSQLQueries() {
    const queries = {
        extract: `
SELECT payload -> 'address' AS address
FROM json_documents
WHERE id = $1;
        `.trim(),

        textExtraction: `
SELECT payload #>> '{address,city}' AS city
FROM json_documents;
        `.trim(),

        containment: `
SELECT id, payload
FROM json_documents
WHERE payload @> '{"department":"Engineering"}'::jsonb;
        `.trim(),

        arrayExpansion: `
SELECT d.id, skill.value
FROM json_documents AS d
CROSS JOIN LATERAL
    jsonb_array_elements_text(d.payload -> 'skills') AS skill(value);
        `.trim(),

        jsonPath: `
SELECT id
FROM json_documents
WHERE jsonb_path_exists(
    payload,
    '$.projects[*] ? (@.hours >= 100)'
);
        `.trim(),

        update: `
UPDATE json_documents
SET payload = jsonb_set(
    payload,
    '{address,city}',
    '"Bengaluru"'::jsonb,
    false
)
WHERE id = $1;
        `.trim()
    };

    for (const [name, sql] of Object.entries(queries)) {
        console.log(`\n${name.toUpperCase()}:\n${sql}`);
    }
}

async function main() {
    const schema = new DocumentSchema({
        required: ["id", "name", "department", "skills"],
        allowedTypes: {
            id: "number",
            name: "string",
            department: "string",
            skills: "array"
        }
    });

    const store = new JSONDocumentStore(schema);

    store.on("document:inserted", event => {
        console.log("INSERT EVENT:", event);
    });

    store.on("document:updated", event => {
        console.log("UPDATE EVENT:", event);
    });

    const employee = {
        id: 201,
        name: "Aarav Sharma",
        department: "Engineering",
        salary: 95000,
        skills: ["Python", "PostgreSQL", "Docker"],
        address: {
            city: "Lucknow",
            country: "India"
        },
        projects: [
            { name: "Platform", hours: 120 },
            { name: "Security", hours: 85 }
        ]
    };

    console.log("\n1. Insert JSON document");
    await store.insert(employee);

    console.log("\n2. Nested JSON extraction");
    const document = await store.get(201);
    console.log(extractPath(document, ["address", "city"]));

    console.log("\n3. JSONPath-style query");
    const query = new JSONPathQuery(
        ["salary"],
        salary => salary >= 90000
    );

    console.log(await store.query(query));

    console.log("\n4. JSONB containment");
    console.log(await store.findContaining({
        skills: ["Python"]
    }));

    console.log("\n5. JSONB merge");
    console.log(mergeJSONB(
        { name: "Aarav", department: "Engineering" },
        { department: "Security", active: true }
    ));

    console.log("\n6. Nested JSON update");
    console.log(setNestedValue(
        document,
        ["address", "city"],
        "Delhi"
    ));

    console.log("\n7. Concurrent update protection");
    await store.update(
        201,
        { verified: true },
        1
    );

    try {
        await store.update(
            201,
            { verified: false },
            1
        );
    } catch (error) {
        console.log("Expected failure:", error.code);
    }

    console.log("\n8. Aggregation");
    console.log(await store.aggregate(["department"]));

    console.log("\n9. Invalid schema");
    try {
        await store.insert({
            id: 202,
            name: "Invalid",
            department: "Engineering"
        });
    } catch (error) {
        console.log("Expected validation error:", error.message);
    }

    console.log("\n10. PostgreSQL SQL examples");
    demonstratePostgreSQLQueries();

    console.log("\n11. Document integrity");
    console.log(
        "SHA-256:",
        crypto.createHash("sha256")
            .update(JSON.stringify(employee))
            .digest("hex")
    );
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
