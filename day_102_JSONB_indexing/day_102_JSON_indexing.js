"use strict";

/**
 * JSONB Indexing and Semi-Structured Data
 *
 * Node.js implementation of a document ingestion and query engine.
 *
 * Demonstrates:
 * - Asynchronous ingestion
 * - Event-driven index maintenance
 * - Map-based inverted indexes
 * - Set-based candidate intersection
 * - JSON containment semantics
 * - Query planning
 * - Batch processing
 * - Index consistency checks
 * - Atomic in-memory document updates
 * - Input validation and resource limits
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { EventEmitter } = require("node:events");
const { performance } = require("node:perf_hooks");
const fs = require("node:fs/promises");

class ValidationError extends Error {}
class DocumentNotFoundError extends Error {}
class IndexConsistencyError extends Error {}

const LIMITS = Object.freeze({
    maxDocuments: 100000,
    maxDepth: 32,
    maxArrayLength: 10000,
    maxStringLength: 100000,
    maxBatchSize: 5000
});

function validateJSON(value, depth = 0) {
    if (depth > LIMITS.maxDepth) {
        throw new ValidationError("Maximum nesting depth exceeded.");
    }

    if (
        value === null ||
        typeof value === "boolean" ||
        typeof value === "string"
    ) {
        if (
            typeof value === "string" &&
            value.length > LIMITS.maxStringLength
        ) {
            throw new ValidationError("String is too large.");
        }
        return;
    }

    if (typeof value === "number") {
        if (!Number.isFinite(value)) {
            throw new ValidationError("Non-finite number.");
        }
        return;
    }

    if (Array.isArray(value)) {
        if (value.length > LIMITS.maxArrayLength) {
            throw new ValidationError("Array exceeds size limit.");
        }

        for (const item of value) {
            validateJSON(item, depth + 1);
        }
        return;
    }

    if (typeof value === "object") {
        const prototype = Object.getPrototypeOf(value);

        if (
            prototype !== Object.prototype &&
            prototype !== null
        ) {
            throw new ValidationError("Only plain JSON objects are accepted.");
        }

        for (const key of Object.keys(value)) {
            validateJSON(value[key], depth + 1);
        }
        return;
    }

    throw new ValidationError(
        `Unsupported JSON type: ${typeof value}`
    );
}

function cloneJSON(value) {
    return JSON.parse(JSON.stringify(value));
}

function scalarEqual(left, right) {
    if (
        typeof left !== typeof right ||
        left === null ||
        right === null
    ) {
        return left === right;
    }

    return left === right;
}

function contains(document, query) {
    if (query === null || typeof query !== "object") {
        return scalarEqual(document, query);
    }

    if (Array.isArray(query)) {
        if (!Array.isArray(document)) {
            return false;
        }

        return query.every(required =>
            document.some(actual => contains(actual, required))
        );
    }

    if (
        document === null ||
        typeof document !== "object" ||
        Array.isArray(document)
    ) {
        return false;
    }

    return Object.entries(query).every(([key, value]) =>
        Object.hasOwn(document, key) &&
        contains(document[key], value)
    );
}

function flatten(value, tokens = new Set()) {
    if (Array.isArray(value)) {
        for (const child of value) {
            flatten(child, tokens);
        }
    } else if (value !== null && typeof value === "object") {
        for (const [key, child] of Object.entries(value)) {
            tokens.add(`K:${key}`);
            flatten(child, tokens);
        }
    } else {
        tokens.add(
            `V:${JSON.stringify(value)}`
        );
    }

    return tokens;
}

function queryTokens(query) {
    return flatten(query);
}

class DocumentIndex {
    constructor() {
        this.postings = new Map();
        this.keyPostings = new Map();
        this.documentTokens = new Map();
    }

    addPosting(map, token, id) {
        if (!map.has(token)) {
            map.set(token, new Set());
        }

        map.get(token).add(id);
    }

    add(document) {
        const id = document.id;

        if (this.documentTokens.has(id)) {
            throw new IndexConsistencyError(
                `Document ${id} is already indexed.`
            );
        }

        const tokens = flatten(document.data);
        this.documentTokens.set(id, tokens);

        for (const token of tokens) {
            this.addPosting(this.postings, token, id);
        }

        for (const key of Object.keys(document.data)) {
            this.addPosting(this.keyPostings, key, id);
        }
    }

    removeFromMap(map, token, id) {
        const posting = map.get(token);

        if (!posting) {
            return;
        }

        posting.delete(id);

        if (posting.size === 0) {
            map.delete(token);
        }
    }

    remove(document) {
        const tokens = this.documentTokens.get(document.id);

        if (!tokens) {
            throw new IndexConsistencyError(
                "Document missing from index."
            );
        }

        for (const token of tokens) {
            this.removeFromMap(this.postings, token, document.id);
        }

        for (const key of Object.keys(document.data)) {
            this.removeFromMap(
                this.keyPostings,
                key,
                document.id
            );
        }

        this.documentTokens.delete(document.id);
    }

    findCandidates(query) {
        const tokens = [...queryTokens(query)];

        if (tokens.length === 0) {
            return new Set(this.documentTokens.keys());
        }

        const postings = tokens.map(token =>
            this.postings.get(token) || new Set()
        );

        if (postings.some(set => set.size === 0)) {
            return new Set();
        }

        postings.sort((a, b) => a.size - b.size);

        const candidates = new Set(postings[0]);

        for (const posting of postings.slice(1)) {
            for (const id of candidates) {
                if (!posting.has(id)) {
                    candidates.delete(id);
                }
            }

            if (candidates.size === 0) {
                break;
            }
        }

        return candidates;
    }

    findByKey(key) {
        return new Set(this.keyPostings.get(key) || []);
    }
}

class Repository extends EventEmitter {
    constructor() {
        super();

        this.documents = new Map();
        this.index = new DocumentIndex();
        this.nextId = 1;
        this.revision = 0;
        this.processing = false;
    }

    insert(data) {
        validateJSON(data);

        if (
            data === null ||
            Array.isArray(data) ||
            typeof data !== "object"
        ) {
            throw new ValidationError("Root document must be an object.");
        }

        if (this.documents.size >= LIMITS.maxDocuments) {
            throw new ValidationError("Document capacity exceeded.");
        }

        const document = Object.freeze({
            id: this.nextId,
            version: 1,
            data: cloneJSON(data),
            createdAt: new Date().toISOString()
        });

        this.index.add(document);

        this.documents.set(document.id, document);
        this.nextId++;
        this.revision++;

        this.emit("document:inserted", {
            id: document.id,
            revision: this.revision
        });

        return document;
    }

    update(id, data) {
        validateJSON(data);

        if (
            data === null ||
            Array.isArray(data) ||
            typeof data !== "object"
        ) {
            throw new ValidationError("Root must be an object.");
        }

        const oldDocument = this.documents.get(id);

        if (!oldDocument) {
            throw new DocumentNotFoundError(`Document ${id} not found.`);
        }

        const updated = Object.freeze({
            id,
            version: oldDocument.version + 1,
            data: cloneJSON(data),
            createdAt: oldDocument.createdAt,
            updatedAt: new Date().toISOString()
        });

        // Prepare the replacement index before changing visible state.
        this.index.remove(oldDocument);

        try {
            this.index.add(updated);
        } catch (error) {
            this.index.add(oldDocument);
            throw error;
        }

        this.documents.set(id, updated);
        this.revision++;

        this.emit("document:updated", {
            id,
            version: updated.version,
            revision: this.revision
        });

        return updated;
    }

    delete(id) {
        const document = this.documents.get(id);

        if (!document) {
            throw new DocumentNotFoundError(`Document ${id} not found.`);
        }

        this.index.remove(document);
        this.documents.delete(id);
        this.revision++;

        this.emit("document:deleted", {
            id,
            revision: this.revision
        });
    }

    search(query) {
        validateJSON(query);

        const start = performance.now();
        const candidates = this.index.findCandidates(query);
        const matched = [];

        // The index generates candidates; containment verifies correctness.
        for (const id of candidates) {
            const document = this.documents.get(id);

            if (document && contains(document.data, query)) {
                matched.push(document);
            }
        }

        return {
            matched,
            candidates: candidates.size,
            verified: candidates.size,
            elapsedMs: performance.now() - start,
            revision: this.revision
        };
    }

    searchByKey(key) {
        if (typeof key !== "string" || key.length === 0) {
            throw new ValidationError("A valid key is required.");
        }

        return [...this.index.findByKey(key)]
            .map(id => this.documents.get(id))
            .filter(Boolean)
            .filter(document => Object.hasOwn(document.data, key));
    }

    async ingestBatch(records) {
        if (!Array.isArray(records)) {
            throw new ValidationError("Batch must be an array.");
        }

        if (records.length > LIMITS.maxBatchSize) {
            throw new ValidationError("Batch exceeds maximum size.");
        }

        if (this.processing) {
            throw new Error("Another batch is currently processing.");
        }

        this.processing = true;

        const inserted = [];

        try {
            for (let offset = 0; offset < records.length; offset += 100) {
                const chunk = records.slice(offset, offset + 100);

                for (const record of chunk) {
                    inserted.push(this.insert(record));
                }

                await new Promise(resolve => setImmediate(resolve));
            }

            this.emit("batch:completed", {
                count: inserted.length,
                revision: this.revision
            });

            return inserted;
        } catch (error) {
            // Roll back documents created by this batch.
            for (const document of inserted.reverse()) {
                this.delete(document.id);
            }

            this.emit("batch:failed", {
                insertedBeforeFailure: inserted.length,
                error: error.message
            });

            throw error;
        } finally {
            this.processing = false;
        }
    }

    assertConsistency() {
        if (this.documents.size !== this.index.documentTokens.size) {
            throw new IndexConsistencyError("Index size mismatch.");
        }

        for (const [id, document] of this.documents) {
            const expected = flatten(document.data);
            const actual = this.index.documentTokens.get(id);

            if (
                !actual ||
                expected.size !== actual.size ||
                [...expected].some(token => !actual.has(token))
            ) {
                throw new IndexConsistencyError(
                    `Index mismatch for document ${id}.`
                );
            }
        }

        return true;
    }

    async exportJSONLines(filename) {
        const lines = [...this.documents.values()]
            .map(document => JSON.stringify(document))
            .join("\n");

        await fs.writeFile(filename, lines + "\n", {
            encoding: "utf8",
            mode: 0o600
        });
    }
}

async function main() {
    const repository = new Repository();

    repository.on("document:inserted", event => {
        console.log("Inserted:", event.id);
    });

    repository.on("document:updated", event => {
        console.log("Updated:", event.id, "version:", event.version);
    });

    repository.on("document:deleted", event => {
        console.log("Deleted:", event.id);
    });

    repository.on("batch:completed", event => {
        console.log("Batch completed:", event.count);
    });

    repository.on("batch:failed", event => {
        console.error("Batch failed:", event.error);
    });

    const products = [
        {
            type: "laptop",
            brand: "Lenovo",
            specifications: {
                ram: 16,
                storage: "512GB"
            },
            tags: ["business", "portable"],
            active: true
        },
        {
            type: "laptop",
            brand: "Dell",
            specifications: {
                ram: 32,
                storage: "1TB"
            },
            tags: ["business", "workstation"],
            active: true
        },
        {
            type: "phone",
            brand: "Samsung",
            specifications: {
                ram: 12,
                storage: "256GB"
            },
            tags: ["mobile"],
            active: true
        }
    ];

    console.log("\nASYNC INGESTION");

    await repository.ingestBatch(products);

    const query = {
        type: "laptop",
        specifications: {
            ram: 16
        }
    };

    console.log("\nCONTAINMENT SEARCH");

    const result = repository.search(query);

    console.log({
        matchedDocuments: result.matched.map(item => item.data.brand),
        candidates: result.candidates,
        verified: result.verified,
        elapsedMs: result.elapsedMs.toFixed(5)
    });

    console.log("\nKEY EXISTENCE SEARCH");

    console.log(
        repository.searchByKey("specifications")
            .map(document => document.data.brand)
    );

    console.log("\nUPDATE");

    repository.update(1, {
        type: "laptop",
        brand: "Lenovo",
        specifications: {
            ram: 32,
            storage: "1TB"
        },
        active: true
    });

    console.log(
        repository.search({
            brand: "Lenovo",
            specifications: { ram: 32 }
        }).matched.length
    );

    console.log("\nCONSISTENCY");

    console.log(repository.assertConsistency());

    console.log("\nVALIDATION");

    for (const invalid of [
        { price: Infinity },
        { value: undefined },
        { value: new Date() }
    ]) {
        try {
            repository.insert(invalid);
        } catch (error) {
            console.log("Rejected:", error.message);
        }
    }

    console.log("\nEXPORT");

    await repository.exportJSONLines("jsonb_documents.jsonl");
    console.log("Export completed.");

    console.log("\nFINAL DOCUMENT COUNT");
    console.log(repository.documents.size);
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
