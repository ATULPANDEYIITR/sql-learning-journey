"use strict";

/*
 * Advanced Query Tuning
 *
 * Event-driven query performance monitoring and optimization advisor.
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const { performance } = require("node:perf_hooks");
const crypto = require("node:crypto");
const fs = require("node:fs/promises");

const Severity = Object.freeze({
    INFO: "INFO",
    WARNING: "WARNING",
    HIGH: "HIGH",
    CRITICAL: "CRITICAL"
});

const QueryState = Object.freeze({
    REGISTERED: "REGISTERED",
    RUNNING: "RUNNING",
    COMPLETED: "COMPLETED",
    FAILED: "FAILED"
});

class QueryValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "QueryValidationError";
    }
}

class QueryExecutionError extends Error {
    constructor(message, cause) {
        super(message, { cause });
        this.name = "QueryExecutionError";
    }
}

class QueryRecord {
    constructor({ sql, parameters = [], tags = [] }) {
        if (typeof sql !== "string" || sql.trim().length === 0) {
            throw new QueryValidationError("SQL cannot be empty.");
        }

        if (sql.length > 100000) {
            throw new QueryValidationError("SQL exceeds the maximum size.");
        }

        if (!Array.isArray(parameters) || !Array.isArray(tags)) {
            throw new QueryValidationError(
                "Parameters and tags must be arrays."
            );
        }

        this.id = crypto.randomUUID();
        this.sql = sql.trim();
        this.parameters = [...parameters];
        this.tags = [...new Set(tags)];
        this.state = QueryState.REGISTERED;
        this.createdAt = new Date().toISOString();
        this.durationMs = null;
        this.rowsReturned = null;
        this.error = null;
    }

    transition(nextState) {
        const transitions = {
            REGISTERED: ["RUNNING"],
            RUNNING: ["COMPLETED", "FAILED"],
            COMPLETED: [],
            FAILED: []
        };

        if (!transitions[this.state].includes(nextState)) {
            throw new Error(
                `Invalid transition: ${this.state} -> ${nextState}`
            );
        }

        this.state = nextState;
    }
}

class QueryStatistics {
    constructor() {
        this.total = 0;
        this.failures = 0;
        this.durations = [];
        this.fingerprints = new Map();
    }

    fingerprint(sql) {
        // Normalizes whitespace for basic query grouping.
        // Production systems should use dialect-aware parsing.
        return crypto
            .createHash("sha256")
            .update(sql.replace(/\s+/g, " ").trim())
            .digest("hex")
            .slice(0, 16);
    }

    record(query) {
        this.total++;

        if (query.state === QueryState.FAILED) {
            this.failures++;
        }

        if (query.durationMs !== null) {
            this.durations.push(query.durationMs);
        }

        const key = this.fingerprint(query.sql);

        const previous = this.fingerprints.get(key) || {
            count: 0,
            totalDuration: 0,
            maximumDuration: 0,
            failures: 0
        };

        previous.count++;
        previous.failures +=
            query.state === QueryState.FAILED ? 1 : 0;

        previous.totalDuration += query.durationMs || 0;
        previous.maximumDuration = Math.max(
            previous.maximumDuration,
            query.durationMs || 0
        );

        this.fingerprints.set(key, previous);
    }

    percentile(percentile) {
        if (percentile < 0 || percentile > 100) {
            throw new RangeError("Invalid percentile.");
        }

        if (this.durations.length === 0) {
            return 0;
        }

        const sorted = [...this.durations].sort((a, b) => a - b);
        const index = Math.ceil(
            percentile / 100 * sorted.length
        ) - 1;

        return sorted[Math.max(0, index)];
    }

    report() {
        const average = this.durations.length
            ? this.durations.reduce((a, b) => a + b, 0)
                / this.durations.length
            : 0;

        return {
            totalQueries: this.total,
            failures: this.failures,
            averageMs: Number(average.toFixed(3)),
            p95Ms: Number(this.percentile(95).toFixed(3)),
            p99Ms: Number(this.percentile(99).toFixed(3)),
            fingerprints: Object.fromEntries(
                [...this.fingerprints.entries()].map(
                    ([key, value]) => [
                        key,
                        {
                            ...value,
                            averageDuration: value.count
                                ? value.totalDuration / value.count
                                : 0
                        }
                    ]
                )
            )
        };
    }
}

class ExecutionPlanAnalyzer {
    analyze(plan) {
        if (!Array.isArray(plan)) {
            throw new QueryValidationError(
                "Execution plan must be an array."
            );
        }

        const findings = [];

        for (const node of plan) {
            if (!node || typeof node.type !== "string") {
                throw new QueryValidationError(
                    "Every plan node requires a type."
                );
            }

            const estimatedRows = Number(node.estimatedRows ?? 0);
            const actualRows = Number(node.actualRows ?? 0);
            const cost = Number(node.cost ?? 0);

            if (
                !Number.isFinite(estimatedRows) ||
                !Number.isFinite(actualRows) ||
                !Number.isFinite(cost) ||
                estimatedRows < 0 ||
                actualRows < 0 ||
                cost < 0
            ) {
                throw new QueryValidationError(
                    "Invalid execution plan measurements."
                );
            }

            if (
                node.type === "Seq Scan" &&
                actualRows > 10000
            ) {
                findings.push({
                    severity: Severity.HIGH,
                    category: "SEQUENTIAL SCAN",
                    message: "Large sequential scan detected.",
                    recommendation:
                        "Evaluate a selective index and verify its usage."
                });
            }

            if (
                node.type === "Nested Loop" &&
                actualRows > 100000
            ) {
                findings.push({
                    severity: Severity.HIGH,
                    category: "JOIN BOTTLENECK",
                    message: "Nested-loop join processes many rows.",
                    recommendation:
                        "Inspect join cardinality, indexes and alternative join strategies."
                });
            }

            if (
                estimatedRows > 0 &&
                actualRows > estimatedRows * 10
            ) {
                findings.push({
                    severity: Severity.CRITICAL,
                    category: "CARDINALITY ESTIMATION",
                    message: "Actual row count significantly exceeds estimates.",
                    recommendation:
                        "Refresh statistics and investigate data skew or correlated predicates."
                });
            }

            if (
                estimatedRows > 0 &&
                estimatedRows > actualRows * 10
            ) {
                findings.push({
                    severity: Severity.WARNING,
                    category: "CARDINALITY OVERESTIMATION",
                    message: "The planner significantly overestimates row counts.",
                    recommendation:
                        "Inspect statistics, filters and predicate selectivity."
                });
            }

            if (node.type === "Sort" && node.spilledToDisk === true) {
                findings.push({
                    severity: Severity.HIGH,
                    category: "DISK SORT",
                    message: "Sort operation spilled to disk.",
                    recommendation:
                        "Review sort volume, memory settings and supporting indexes."
                });
            }

            if (
                node.type === "Hash Join" &&
                node.spilledToDisk === true
            ) {
                findings.push({
                    severity: Severity.HIGH,
                    category: "HASH SPILL",
                    message: "Hash join spilled to disk.",
                    recommendation:
                        "Inspect hash-table size, join cardinality and work memory."
                });
            }

            if (node.type === "Index Scan") {
                findings.push({
                    severity: Severity.INFO,
                    category: "INDEX ACCESS",
                    message: "Index access path detected.",
                    recommendation:
                        "Verify selectivity, heap fetches and actual buffer usage."
                });
            }
        }

        if (findings.length === 0) {
            findings.push({
                severity: Severity.INFO,
                category: "NO DETECTED PATTERN",
                message: "No configured plan warning was detected.",
                recommendation:
                    "Continue monitoring latency, buffers and workload behavior."
            });
        }

        return findings;
    }
}

class QueryMonitor extends EventEmitter {
    constructor(executor, options = {}) {
        super();

        if (typeof executor !== "function") {
            throw new TypeError("An executor function is required.");
        }

        this.executor = executor;
        this.statistics = new QueryStatistics();
        this.maxHistory = options.maxHistory ?? 1000;
        this.slowThresholdMs = options.slowThresholdMs ?? 100;

        if (
            !Number.isInteger(this.maxHistory) ||
            this.maxHistory < 1 ||
            !Number.isFinite(this.slowThresholdMs) ||
            this.slowThresholdMs < 0
        ) {
            throw new RangeError("Invalid monitoring configuration.");
        }

        this.history = [];
        this.running = 0;
    }

    async execute(input) {
        const query = new QueryRecord(input);

        query.transition(QueryState.RUNNING);
        this.running++;

        const started = performance.now();

        try {
            // Parameterized query execution is the responsibility
            // of the supplied database adapter.
            const result = await this.executor(
                query.sql,
                query.parameters
            );

            if (
                !result ||
                !Number.isInteger(result.rowCount) ||
                result.rowCount < 0
            ) {
                throw new QueryExecutionError(
                    "Executor returned an invalid result."
                );
            }

            query.rowsReturned = result.rowCount;
            query.durationMs = performance.now() - started;

            query.transition(QueryState.COMPLETED);

            if (query.durationMs >= this.slowThresholdMs) {
                this.emit("slowQuery", query);
            }

            this.emit("queryCompleted", query);

            return {
                id: query.id,
                rowsReturned: query.rowsReturned,
                durationMs: query.durationMs,
                state: query.state
            };

        } catch (error) {
            query.durationMs = performance.now() - started;
            query.error = error.message;
            query.transition(QueryState.FAILED);

            this.emit("queryFailed", query);

            throw new QueryExecutionError(
                "Query execution failed.",
                error
            );

        } finally {
            this.running--;
            this.statistics.record(query);

            this.history.push(query);

            if (this.history.length > this.maxHistory) {
                this.history.shift();
            }
        }
    }
}

class OptimizationAdvisor {
    constructor() {
        this.analyzer = new ExecutionPlanAnalyzer();
    }

    evaluate(plan, metrics) {
        const findings = this.analyzer.analyze(plan);

        if (metrics.durationMs > 1000) {
            findings.push({
                severity: Severity.CRITICAL,
                category: "LATENCY",
                message: "Query exceeds one second.",
                recommendation:
                    "Investigate execution time, I/O, locks and plan stability."
            });
        }

        if (metrics.bufferReads > 100000) {
            findings.push({
                severity: Severity.HIGH,
                category: "BUFFER READS",
                message: "High shared buffer reads detected.",
                recommendation:
                    "Inspect table access patterns and index coverage."
            });
        }

        if (metrics.rowsReturned > 1000000) {
            findings.push({
                severity: Severity.WARNING,
                category: "LARGE RESULT",
                message: "The query returns a very large result.",
                recommendation:
                    "Review projection, pagination and aggregation."
            });
        }

        return findings;
    }
}

async function saveReport(path, report) {
    // Exclusive file creation avoids silently overwriting an
    // existing report. The caller controls the destination.
    const safePath = path.replace(/[^\w./-]/g, "_");

    await fs.writeFile(
        safePath,
        JSON.stringify(report, null, 2),
        {
            encoding: "utf8",
            flag: "wx",
            mode: 0o600
        }
    );
}

function runAssertions() {
    const analyzer = new ExecutionPlanAnalyzer();

    const findings = analyzer.analyze([
        {
            type: "Seq Scan",
            estimatedRows: 100,
            actualRows: 50000,
            cost: 500
        },
        {
            type: "Sort",
            estimatedRows: 50000,
            actualRows: 50000,
            cost: 900,
            spilledToDisk: true
        }
    ]);

    if (!findings.some(f => f.category === "SEQUENTIAL SCAN")) {
        throw new Error("Sequential scan detection failed.");
    }

    if (!findings.some(f => f.category === "DISK SORT")) {
        throw new Error("Disk sort detection failed.");
    }

    try {
        new QueryRecord({ sql: "" });
        throw new Error("Empty SQL validation failed.");
    } catch (error) {
        if (!(error instanceof QueryValidationError)) {
            throw error;
        }
    }

    console.log("Validation assertions passed.");
}

async function main() {
    runAssertions();

    // Replace this demonstration adapter with a PostgreSQL,
    // MySQL or SQLite adapter using parameterized execution.
    const simulatedExecutor = async (sql, parameters) => {
        if (!sql.includes("$1") && parameters.length > 0) {
            throw new Error("Demonstration SQL expects $1 parameters.");
        }

        await new Promise(resolve =>
            setTimeout(resolve, sql.includes("orders") ? 120 : 10)
        );

        return {
            rowCount: sql.includes("orders") ? 15000 : 10
        };
    };

    const monitor = new QueryMonitor(simulatedExecutor, {
        maxHistory: 100,
        slowThresholdMs: 100
    });

    monitor.on("slowQuery", query => {
        console.warn(
            `[SLOW QUERY] ${query.id}: ${query.durationMs.toFixed(2)} ms`
        );
    });

    monitor.on("queryFailed", query => {
        console.error(`[FAILED QUERY] ${query.error}`);
    });

    const queries = [
        {
            sql: "SELECT * FROM orders WHERE customer_id = $1",
            parameters: [101],
            tags: ["orders", "customer"]
        },
        {
            sql: "SELECT COUNT(*) FROM customers WHERE region = $1",
            parameters: ["North"],
            tags: ["customers", "aggregation"]
        }
    ];

    const results = await Promise.allSettled(
        queries.map(query => monitor.execute(query))
    );

    console.log("\nEXECUTION RESULTS");

    for (const result of results) {
        console.log(
            result.status === "fulfilled"
                ? result.value
                : result.reason.message
        );
    }

    const advisor = new OptimizationAdvisor();

    const samplePlan = [
        {
            type: "Seq Scan",
            estimatedRows: 100,
            actualRows: 25000,
            cost: 850
        },
        {
            type: "Nested Loop",
            estimatedRows: 500,
            actualRows: 150000,
            cost: 1200
        },
        {
            type: "Sort",
            estimatedRows: 150000,
            actualRows: 150000,
            cost: 1800,
            spilledToDisk: true
        }
    ];

    const recommendations = advisor.evaluate(samplePlan, {
        durationMs: 1450,
        bufferReads: 125000,
        rowsReturned: 150000
    });

    console.log("\nOPTIMIZATION FINDINGS");
    console.log(JSON.stringify(recommendations, null, 2));

    console.log("\nWORKLOAD STATISTICS");
    console.log(JSON.stringify(monitor.statistics.report(), null, 2));

    const report = {
        generatedAt: new Date().toISOString(),
        findings: recommendations,
        statistics: monitor.statistics.report(),
        history: monitor.history.map(query => ({
            id: query.id,
            state: query.state,
            durationMs: query.durationMs,
            rowsReturned: query.rowsReturned
        }))
    };

    // Enable this line to create a new local report file.
    // await saveReport("query-tuning-report.json", report);

    console.log("\nQUERY MONITORING COMPLETED");
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
