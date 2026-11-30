"use strict";

/**
 * PostgreSQL Statistics: Event-driven Planner Statistics Simulator
 *
 * Demonstrates:
 * - ANALYZE and statistics refresh
 * - MCV and histogram estimation
 * - Column selectivity
 * - Cardinality estimation
 * - Correlated predicates
 * - Extended statistics
 * - Statistics invalidation
 * - Asynchronous analysis jobs
 * - Planner diagnostics
 *
 * Runtime: Node.js 18+
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

// ---------------------------------------------------------
// 1. Errors and validation
// ---------------------------------------------------------

class StatisticsError extends Error {}
class ValidationError extends StatisticsError {}
class StaleStatisticsError extends StatisticsError {}
class MissingStatisticsError extends StatisticsError {}

function requireCondition(condition, message) {
    if (!condition) {
        throw new ValidationError(message);
    }
}

function validateIdentifier(name) {
    requireCondition(
        typeof name === "string" &&
        /^[a-z_][a-z0-9_]*$/i.test(name),
        `Invalid identifier: ${name}`
    );
}

// ---------------------------------------------------------
// 2. Table model
// ---------------------------------------------------------

class Table {
    constructor(name, columns) {
        validateIdentifier(name);

        requireCondition(
            Array.isArray(columns) && columns.length > 0,
            "At least one column is required."
        );

        columns.forEach(validateIdentifier);

        requireCondition(
            new Set(columns).size === columns.length,
            "Duplicate column names."
        );

        this.name = name;
        this.columns = [...columns];
        this.rows = [];
        this.version = 0;
        this.statistics = null;
        this.extendedStatistics = new Map();
    }

    insert(row) {
        const keys = Object.keys(row);

        requireCondition(
            keys.length === this.columns.length &&
            this.columns.every(column =>
                Object.hasOwn(row, column)
            ),
            "Row must contain exactly the declared columns."
        );

        this.rows.push(Object.freeze({ ...row }));
        this.version += 1;
    }

    bulkInsert(rows) {
        for (const row of rows) {
            this.insert(row);
        }
    }

    get statisticsStatus() {
        if (!this.statistics) return "NOT_ANALYZED";

        return this.statistics.version === this.version
            ? "CURRENT"
            : "STALE";
    }
}

// ---------------------------------------------------------
// 3. Statistics collection
// ---------------------------------------------------------

class StatisticsCollector extends EventEmitter {
    constructor(target = 100) {
        super();

        requireCondition(
            Number.isInteger(target) && target >= 2,
            "Statistics target must be at least 2."
        );

        this.target = target;
        this.analysisJobs = new Map();
    }

    analyzeColumn(values) {
        const total = values.length;
        const nonNull = values.filter(v => v !== null && v !== undefined);

        const nullFraction = total === 0
            ? 0
            : (total - nonNull.length) / total;

        const frequency = new Map();

        for (const value of nonNull) {
            frequency.set(
                value,
                (frequency.get(value) || 0) + 1
            );
        }

        const distinctCount = frequency.size;

        const mcv = [...frequency.entries()]
            .sort((a, b) => b[1] - a[1])
            .slice(0, this.target)
            .map(([value, count]) => ({
                value,
                frequency: count / Math.max(nonNull.length, 1)
            }));

        const numeric = nonNull.filter(
            value => typeof value === "number" &&
                Number.isFinite(value)
        );

        const sorted = [...numeric].sort((a, b) => a - b);

        const bucketCount = Math.min(
            this.target,
            sorted.length
        );

        const histogram = [];

        for (let i = 0; i < bucketCount; i++) {
            const position = Math.round(
                i * (sorted.length - 1) /
                Math.max(bucketCount - 1, 1)
            );

            histogram.push(sorted[position]);
        }

        const averageWidth = nonNull.length
            ? nonNull.reduce(
                (sum, value) =>
                    sum + Buffer.byteLength(String(value)),
                0
            ) / nonNull.length
            : 0;

        return Object.freeze({
            nullFraction,
            distinctCount,
            mcv,
            histogram,
            minimum: sorted.length ? sorted[0] : null,
            maximum: sorted.length ? sorted.at(-1) : null,
            averageWidth
        });
    }

    analyze(table) {
        requireCondition(table instanceof Table, "Invalid table.");

        const columnStatistics = {};

        for (const column of table.columns) {
            columnStatistics[column] = this.analyzeColumn(
                table.rows.map(row => row[column])
            );
        }

        const statistics = Object.freeze({
            id: randomUUID(),
            version: table.version,
            rowCount: table.rows.length,
            pageCount: Math.ceil(table.rows.length / 100),
            collectedAt: new Date().toISOString(),
            columns: Object.freeze(columnStatistics)
        });

        table.statistics = statistics;

        this.emit("statistics:updated", {
            table: table.name,
            statisticsId: statistics.id,
            rowCount: statistics.rowCount
        });

        return statistics;
    }

    async analyzeAsync(table) {
        const jobId = randomUUID();

        const job = {
            id: jobId,
            table: table.name,
            status: "RUNNING",
            startedAt: new Date().toISOString()
        };

        this.analysisJobs.set(jobId, job);
        this.emit("analysis:started", job);

        try {
            // Yield control so other event-loop work can proceed.
            await new Promise(resolve => setImmediate(resolve));

            const statistics = this.analyze(table);

            job.status = "COMPLETED";
            job.statisticsId = statistics.id;
            job.finishedAt = new Date().toISOString();

            this.emit("analysis:completed", job);

            return { ...job };
        } catch (error) {
            job.status = "FAILED";
            job.error = error.message;

            this.emit("analysis:failed", job);

            throw error;
        }
    }
}

// ---------------------------------------------------------
// 4. Extended statistics
// ---------------------------------------------------------

class ExtendedStatistics {
    static collect(table, columns, kind = "dependencies") {
        requireCondition(
            columns.length >= 2 &&
            columns.every(column => table.columns.includes(column)),
            "Extended statistics require valid columns."
        );

        requireCondition(
            ["dependencies", "ndistinct", "mcv"].includes(kind),
            "Unsupported extended statistics kind."
        );

        const combinations = new Map();

        for (const row of table.rows) {
            const key = JSON.stringify(
                columns.map(column => row[column])
            );

            combinations.set(
                key,
                (combinations.get(key) || 0) + 1
            );
        }

        const result = Object.freeze({
            columns: [...columns],
            kind,
            jointDistinctCount: combinations.size,
            mostCommonCombinations: kind === "mcv"
                ? [...combinations.entries()]
                    .sort((a, b) => b[1] - a[1])
                    .slice(0, 10)
                : []
        });

        const key = `${columns.join(",")}:${kind}`;

        table.extendedStatistics.set(key, result);

        return result;
    }
}

// ---------------------------------------------------------
// 5. Predicate evaluation
// ---------------------------------------------------------

const OPERATORS = new Set([
    "=", ">", ">=", "<", "<=", "!=", "IS NULL"
]);

function matches(row, predicate) {
    const { column, operator, value } = predicate;
    const actual = row[column];

    if (!OPERATORS.has(operator)) {
        throw new ValidationError(`Unsupported operator: ${operator}`);
    }

    if (operator === "IS NULL") {
        return actual === null || actual === undefined;
    }

    // SQL comparisons with NULL do not evaluate to TRUE.
    if (actual === null || actual === undefined || value === null) {
        return false;
    }

    switch (operator) {
        case "=": return actual === value;
        case "!=": return actual !== value;
        case ">": return actual > value;
        case ">=": return actual >= value;
        case "<": return actual < value;
        case "<=": return actual <= value;
        default: throw new ValidationError(operator);
    }
}

// ---------------------------------------------------------
// 6. Query planner
// ---------------------------------------------------------

class QueryPlanner {
    constructor() {
        this.defaultEqualitySelectivity = 0.005;
        this.defaultRangeSelectivity = 0.333333;
    }

    getStatistics(table) {
        if (!table.statistics) {
            throw new MissingStatisticsError(
                `${table.name} requires ANALYZE.`
            );
        }

        if (table.statisticsStatus !== "CURRENT") {
            throw new StaleStatisticsError(
                `${table.name} has stale statistics.`
            );
        }

        return table.statistics;
    }

    selectivity(table, predicate) {
        const statistics = this.getStatistics(table);

        requireCondition(
            table.columns.includes(predicate.column),
            `Unknown column: ${predicate.column}`
        );

        requireCondition(
            OPERATORS.has(predicate.operator),
            `Unsupported operator: ${predicate.operator}`
        );

        const column = statistics.columns[predicate.column];

        if (predicate.operator === "IS NULL") {
            return column.nullFraction;
        }

        if (predicate.operator === "=") {
            if (predicate.value === null) return 0;

            const common = column.mcv.find(
                item => item.value === predicate.value
            );

            if (common) {
                return (
                    1 - column.nullFraction
                ) * common.frequency;
            }

            return column.distinctCount
                ? (1 - column.nullFraction) / column.distinctCount
                : 0;
        }

        if (predicate.operator === "!=") {
            return Math.max(
                0,
                1 - column.nullFraction -
                this.selectivity(table, {
                    ...predicate,
                    operator: "="
                })
            );
        }

        const histogram = column.histogram;

        if (!histogram.length) {
            return this.defaultRangeSelectivity;
        }

        const numericValue = Number(predicate.value);

        if (!Number.isFinite(numericValue)) {
            throw new ValidationError(
                "Range estimation requires a numeric value."
            );
        }

        const fraction = histogram.filter(
            value => value < numericValue
        ).length / histogram.length;

        const result = ["<", "<="].includes(predicate.operator)
            ? fraction
            : 1 - fraction;

        return result * (1 - column.nullFraction);
    }

    estimate(table, predicates, options = {}) {
        const statistics = this.getStatistics(table);

        requireCondition(
            Array.isArray(predicates),
            "Predicates must be an array."
        );

        let selectivity = 1;

        // Independence is assumed unless an explicit extended
        // statistics adjustment is supplied.
        for (const predicate of predicates) {
            selectivity *= this.selectivity(table, predicate);
        }

        selectivity = Math.min(1, Math.max(0, selectivity));

        const estimatedRows = statistics.rowCount * selectivity;

        const actualRows = table.rows.filter(
            row => predicates.every(predicate =>
                matches(row, predicate)
            )
        ).length;

        const qError = Math.max(
            Math.max(estimatedRows, 1) / Math.max(actualRows, 1),
            Math.max(actualRows, 1) / Math.max(estimatedRows, 1)
        );

        const estimatedCost =
            statistics.pageCount + estimatedRows * 0.01;

        return Object.freeze({
            table: table.name,
            estimatedRows,
            actualRows,
            selectivity,
            qError,
            estimatedCost,
            method: options.method || "INDEPENDENCE"
        });
    }

    estimateJoin(left, right, leftColumn, rightColumn) {
        const leftStats = this.getStatistics(left);
        const rightStats = this.getStatistics(right);

        requireCondition(
            left.columns.includes(leftColumn) &&
            right.columns.includes(rightColumn),
            "Join columns do not exist."
        );

        const denominator = Math.max(
            leftStats.columns[leftColumn].distinctCount,
            rightStats.columns[rightColumn].distinctCount,
            1
        );

        return (
            leftStats.rowCount *
            rightStats.rowCount /
            denominator
        );
    }
}

// ---------------------------------------------------------
// 7. Workload generation
// ---------------------------------------------------------

function createDatabase() {
    const customers = new Table(
        "customers",
        ["customer_id", "region", "customer_type", "credit_limit"]
    );

    const orders = new Table(
        "orders",
        ["order_id", "customer_id", "amount", "status"]
    );

    const regions = ["North", "South", "East", "West"];
    const random = (min, max) =>
        Math.floor(Math.random() * (max - min + 1)) + min;

    // Deterministic customer data.
    for (let id = 1; id <= 1000; id++) {
        const region = regions[(id - 1) % 4];

        customers.insert({
            customer_id: id,
            region,
            customer_type:
                ["North", "West"].includes(region)
                    ? "Corporate"
                    : "Retail",
            credit_limit: [10000, 20000, 30000, 50000][id % 4]
        });
    }

    const statuses = ["Completed", "Pending", "Cancelled"];

    for (let id = 1; id <= 5000; id++) {
        orders.insert({
            order_id: id,
            customer_id: random(1, 1000),
            amount: random(100, 50000),
            status: statuses[random(0, 2)]
        });
    }

    return { customers, orders };
}

// ---------------------------------------------------------
// 8. Application execution
// ---------------------------------------------------------

async function main() {
    const { customers, orders } = createDatabase();

    const collector = new StatisticsCollector(20);
    const planner = new QueryPlanner();

    collector.on("statistics:updated", event => {
        console.log(
            `[ANALYZE] ${event.table}: ${event.rowCount} rows`
        );
    });

    collector.on("analysis:started", event => {
        console.log(`[JOB STARTED] ${event.table}`);
    });

    collector.on("analysis:completed", event => {
        console.log(`[JOB COMPLETED] ${event.table}`);
    });

    try {
        // Demonstrate missing-statistics failure.
        try {
            planner.estimate(
                customers,
                [{ column: "region", operator: "=", value: "North" }]
            );
        } catch (error) {
            console.log(`Expected failure: ${error.message}`);
        }

        await Promise.all([
            collector.analyzeAsync(customers),
            collector.analyzeAsync(orders)
        ]);

        const regionEstimate = planner.estimate(
            customers,
            [{ column: "region", operator: "=", value: "North" }]
        );

        console.log("\nREGION ESTIMATION");
        console.table(regionEstimate);

        const amountEstimate = planner.estimate(
            orders,
            [{ column: "amount", operator: ">", value: 25000 }]
        );

        console.log("\nAMOUNT ESTIMATION");
        console.table(amountEstimate);

        const extended = ExtendedStatistics.collect(
            customers,
            ["region", "customer_type"],
            "dependencies"
        );

        console.log("\nEXTENDED STATISTICS");
        console.log(extended);

        const joinEstimate = planner.estimateJoin(
            customers,
            orders,
            "customer_id",
            "customer_id"
        );

        console.log(`\nEstimated join rows: ${joinEstimate.toFixed(2)}`);

        // Modifying the table invalidates its previous statistics.
        customers.insert({
            customer_id: 1001,
            region: "North",
            customer_type: "Corporate",
            credit_limit: 50000
        });

        console.log(
            `\nStatistics after insert: ${customers.statisticsStatus}`
        );

        try {
            planner.estimate(
                customers,
                [{ column: "region", operator: "=", value: "North" }]
            );
        } catch (error) {
            console.log(`Expected stale-statistics failure: ${error.message}`);
        }

        await collector.analyzeAsync(customers);

        console.log(
            `Statistics after refresh: ${customers.statisticsStatus}`
        );

        requireCondition(
            regionEstimate.actualRows === 250,
            "Unexpected regional row count."
        );

        requireCondition(
            joinEstimate > 0,
            "Join estimate must be positive."
        );

        console.log("\nAll application validations passed.");

    } catch (error) {
        console.error("Execution failed:", error.message);
        process.exitCode = 1;
    }
}

main();
