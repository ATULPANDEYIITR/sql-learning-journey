"use strict";

/*
 * Full-Text Search Engine
 *
 * Features:
 * - Text normalization and tokenization
 * - AND-based multi-term search
 * - Term-frequency relevance ranking
 * - Case-insensitive matching
 * - Inverted index
 * - Deterministic sorting
 *
 * Input:
 * First line: document count
 * Next N lines: document contents
 * Final line: search query
 *
 * Execution:
 * node full_text_search.js
 */

const readline = require("node:readline");

const MAX_DOCUMENTS = 100000;
const MAX_TEXT_LENGTH = 1000000;
const MAX_QUERY_LENGTH = 10000;

const TOKEN_PATTERN = /[a-z0-9]+/g;

function tokenize(text) {
    return text.toLowerCase().match(TOKEN_PATTERN) || [];
}

class SearchDocument {
    constructor(id, content) {
        this.id = id;
        this.content = content;
        this.tokens = tokenize(content);
        this.termFrequency = new Map();

        for (const token of this.tokens) {
            this.termFrequency.set(
                token,
                (this.termFrequency.get(token) || 0) + 1
            );
        }

        this.totalTerms = this.tokens.length;
    }
}

class FullTextSearchEngine {
    constructor() {
        this.documents = [];
        this.invertedIndex = new Map();
    }

    addDocument(id, content) {
        if (typeof content !== "string") {
            throw new TypeError("Document content must be a string.");
        }

        if (content.length > MAX_TEXT_LENGTH) {
            throw new RangeError("Document exceeds maximum length.");
        }

        const document = new SearchDocument(id, content);

        this.documents.push(document);

        for (const term of document.termFrequency.keys()) {
            if (!this.invertedIndex.has(term)) {
                this.invertedIndex.set(term, []);
            }

            this.invertedIndex.get(term).push(id);
        }
    }

    search(query) {
        if (typeof query !== "string") {
            throw new TypeError("Query must be a string.");
        }

        if (query.length > MAX_QUERY_LENGTH) {
            throw new RangeError("Query exceeds maximum length.");
        }

        const queryTerms = [...new Set(tokenize(query))];

        if (queryTerms.length === 0) {
            return [];
        }

        // Start with the shortest posting list.
        const postingLists = queryTerms.map(
            term => this.invertedIndex.get(term) || []
        );

        if (postingLists.some(list => list.length === 0)) {
            return [];
        }

        postingLists.sort((a, b) => a.length - b.length);

        const candidates = new Set(postingLists[0]);

        for (let i = 1; i < postingLists.length; i++) {
            const current = new Set(postingLists[i]);

            for (const id of candidates) {
                if (!current.has(id)) {
                    candidates.delete(id);
                }
            }

            if (candidates.size === 0) {
                return [];
            }
        }

        const results = [];

        for (const id of candidates) {
            const document = this.documents[id];

            if (!document || document.totalTerms === 0) {
                continue;
            }

            let frequencySum = 0;

            for (const term of queryTerms) {
                frequencySum += document.termFrequency.get(term) || 0;
            }

            const score = frequencySum /
                Math.sqrt(document.totalTerms);

            results.push({
                document_id: id,
                score: Number(score.toFixed(6)),
                content: document.content
            });
        }

        results.sort((a, b) =>
            (b.score - a.score) ||
            (a.document_id - b.document_id)
        );

        return results;
    }
}

async function main() {
    const rl = readline.createInterface({
        input: process.stdin,
        crlfDelay: Infinity
    });

    const lines = [];

    try {
        for await (const line of rl) {
            lines.push(line);
        }

        if (lines.length === 0) {
            throw new Error("Missing document count.");
        }

        const countText = lines[0].trim();

        if (!/^\d+$/.test(countText)) {
            throw new Error("Document count must be a non-negative integer.");
        }

        const documentCount = Number(countText);

        if (
            !Number.isSafeInteger(documentCount) ||
            documentCount > MAX_DOCUMENTS
        ) {
            throw new Error("Invalid document count.");
        }

        if (lines.length !== documentCount + 2) {
            throw new Error(
                "Expected document count, N documents, and one query line."
            );
        }

        const engine = new FullTextSearchEngine();

        for (let i = 0; i < documentCount; i++) {
            engine.addDocument(i, lines[i + 1]);
        }

        const query = lines[documentCount + 1];

        console.log(
            JSON.stringify(engine.search(query), null, 2)
        );

    } catch (error) {
        console.error(JSON.stringify({
            error: error.message
        }));

        process.exitCode = 1;
    } finally {
        rl.close();
    }
}

main();
