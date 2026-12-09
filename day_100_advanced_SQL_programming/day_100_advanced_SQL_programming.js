"use strict";

/*
 * Advanced SQL Programming
 * Dynamic SQL construction, query execution planning,
 * reusable query definitions, exception handling and auditing.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");


class SQLValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "SQLValidationError";
    }
}

class SQLExecutionError extends Error {
    constructor(message, code = "SQL_EXECUTION_ERROR") {
        super(message);
        this.name = "SQLExecutionError";
        this.code = code;
    }
}

class SQLPolicyError extends Error {
    constructor(message) {
        super(message);
        this.name = "SQLPolicyError";
    }
}


const OPERATIONS = Object.freeze({
    SELECT: "SELECT",
    INSERT: "INSERT",
    UPDATE: "UPDATE",
    DELETE: "DELETE"
});


class IdentifierPolicy {
    constructor(definitions) {
        this.definitions = new Map();

        for (const definition of definitions) {
            if (
                typeof definition.table !== "string" ||
                !/^[A-Za-z_][A-Za-z0-9_]*$/.test(definition.table)
            ) {
                throw new SQLValidationError("Invalid table definition.");
            }

            const columns = new Set(definition.columns);

            if (columns.size === 0) {
                throw new SQLValidationError(
                    "A table must define authorized columns."
                );
            }

            for (const column of columns) {
                this.validateIdentifier(column);
            }

            this.definitions.set(definition.table, columns);
        }
    }

    validateIdentifier(identifier) {
        if (
            typeof identifier !== "string" ||
            !/^[A-Za-z_][A-Za-z0-9_]*$/.test(identifier)
        ) {
            throw new SQLValidationError(
                `Invalid SQL identifier: ${String(identifier)}`
            );
        }

        return identifier;
    }

    authorize(table, column) {
        const columns = this.definitions.get(table);

        if (!columns || !columns.has(column)) {
            throw new SQLPolicyError(
                `Unauthorized identifier: ${table}.${column}`
            );
        }

        return `"${column}"`;
    }

    authorizeTable(table) {
        if (!this.definitions.has(table)) {
            throw new SQLPolicyError(
                `Unauthorized table: ${table}`
            );
        }

        return `"${table}"`;
    }
}


class ParameterSet {
    constructor() {
        this.values = [];
    }

    add(value) {
        const valid =
            value === null ||
            typeof value === "string" ||
            typeof value === "number" ||
            typeof value === "boolean" ||
            value instanceof Date;

        if (!valid) {
            throw new SQLValidationError(
                "Unsupported parameter type."
            );
        }

        if (typeof value === "number" && !Number.isFinite(value)) {
            throw new SQLValidationError(
                "Non-finite numeric parameters are prohibited."
            );
        }

        this.values.push(value);
        return `$${this.values.length}`;
    }

    snapshot() {
        return Object.freeze([...this.values]);
    }
}


class QueryPlan {
    constructor({
        name,
        operation,
        sql,
        parameters,
        createdAt = new Date()
    }) {
        this.id = crypto.randomUUID();
        this.name = name;
        this.operation = operation;
        this.sql = sql;
        this.parameters = Object.freeze([...parameters]);
        this.createdAt = createdAt;
        Object.freeze(this);
    }

    inspect() {
        return {
            id: this.id,
            name: this.name,
            operation: this.operation,
            parameterCount: this.parameters.length,
            createdAt: this.createdAt.toISOString()
        };
    }
}


class QueryBuilder {
    constructor(policy) {
        this.policy = policy;
    }

    select({
        name,
        table,
        columns,
        filters = [],
        orderBy = null,
        descending = false,
        limit = 100
    }) {
        if (!name || typeof name !== "string") {
            throw new SQLValidationError(
                "Query name is required."
            );
        }

        if (!Array.isArray(columns) || columns.length === 0) {
            throw new SQLValidationError(
                "At least one selected column is required."
            );
        }

        if (!Number.isInteger(limit) || limit < 1 || limit > 1000) {
            throw new SQLValidationError(
                "Limit must be an integer between 1 and 1000."
            );
        }

        if (!Array.isArray(filters)) {
            throw new SQLValidationError(
                "Filters must be an array."
            );
        }

        const quotedTable = this.policy.authorizeTable(table);

        const quotedColumns = [
            ...new Set(columns)
        ].map(column => this.policy.authorize(table, column));

        const parameters = new ParameterSet();
        const conditions = [];

        for (const filter of filters) {
            if (!filter || typeof filter !== "object") {
                throw new SQLValidationError("Invalid filter.");
            }

            const column = this.policy.authorize(
                table,
                filter.column
            );

            const operator = filter.operator || "=";

            if (!["=", "<>", ">", ">=", "<", "<=", "LIKE"].includes(operator)) {
                throw new SQLPolicyError(
                    `Unsupported comparison operator: ${operator}`
                );
            }

            if (filter.value === null) {
                if (operator === "=") {
                    conditions.push(`${column} IS NULL`);
                } else if (operator === "<>") {
                    conditions.push(`${column} IS NOT NULL`);
                } else {
                    throw new SQLValidationError(
                        "NULL supports only equality or inequality."
                    );
                }
            } else {
                conditions.push(
                    `${column} ${operator} ${parameters.add(filter.value)}`
                );
            }
        }

        let sql = `SELECT ${quotedColumns.join(", ")} FROM ${quotedTable}`;

        if (conditions.length) {
            sql += ` WHERE ${conditions.join(" AND ")}`;
        }

        if (orderBy !== null) {
            const column = this.policy.authorize(table, orderBy);
            sql += ` ORDER BY ${column} ${descending ? "DESC" : "ASC"}`;
        }

        sql += ` LIMIT ${parameters.add(limit)}`;

        return new QueryPlan({
            name,
            operation: OPERATIONS.SELECT,
            sql,
            parameters: parameters.snapshot()
        });
    }

    update({
        name,
        table,
        changes,
        filters
    }) {
        if (
            !changes ||
            typeof changes !== "object" ||
            Array.isArray(changes) ||
            Object.keys(changes).length === 0
        ) {
            throw new SQLValidationError(
                "Update values cannot be empty."
            );
        }

        if (!Array.isArray(filters) || filters.length === 0) {
            throw new SQLPolicyError(
                "Unrestricted UPDATE statements are prohibited."
            );
        }

        const parameters = new ParameterSet();
        const assignments = [];

        for (const [columnName, value] of Object.entries(changes)) {
            const column = this.policy.authorize(table, columnName);
            assignments.push(
                `${column} = ${parameters.add(value)}`
            );
        }

        const conditions = filters.map(filter => {
            const column = this.policy.authorize(
                table,
                filter.column
            );

            if (filter.operator && filter.operator !== "=") {
                throw new SQLPolicyError(
                    "UPDATE filters support equality only."
                );
            }

            if (filter.value === null) {
                return `${column} IS NULL`;
            }

            return `${column} = ${parameters.add(filter.value)}`;
        });

        const sql =
            `UPDATE ${this.policy.authorizeTable(table)} ` +
            `SET ${assignments.join(", ")} ` +
            `WHERE ${conditions.join(" AND ")}`;

        return new QueryPlan({
            name,
            operation: OPERATIONS.UPDATE,
            sql,
            parameters: parameters.snapshot()
        });
    }
}


class ExecutionAudit extends EventEmitter {
    constructor() {
        super();
        this.records = [];
        this.maximumRecords = 10000;
    }

    record(event) {
        const record = Object.freeze({
            id: crypto.randomUUID(),
            timestamp: new Date().toISOString(),
            ...event
        });

        if (this.records.length >= this.maximumRecords) {
            this.records.shift();
        }

        this.records.push(record);
        this.emit("execution", record);

        return record;
    }

    getFailures() {
        return this.records.filter(
            record => record.status === "FAILED"
        );
    }
}


class QueryExecutor {
    constructor(adapter, audit) {
        if (!adapter || typeof adapter.query !== "function") {
            throw new SQLValidationError(
                "Database adapter must provide query()."
            );
        }

        this.adapter = adapter;
        this.audit = audit;
    }

    async execute(plan, options = {}) {
        if (!(plan instanceof QueryPlan)) {
            throw new SQLValidationError(
                "A validated QueryPlan is required."
            );
        }

        const start = process.hrtime.bigint();

        try {
            const result = await this.adapter.query(
                plan.sql,
                plan.parameters,
                {
                    timeout: options.timeout ?? 5000
                }
            );

            if (result === undefined || result === null) {
                throw new SQLExecutionError(
                    "Database adapter returned no result."
                );
            }

            const elapsedMilliseconds = Number(
                process.hrtime.bigint() - start
            ) / 1e6;

            this.audit.record({
                planId: plan.id,
                operation: plan.operation,
                status: "SUCCESS",
                elapsedMilliseconds
            });

            return Object.freeze({
                planId: plan.id,
                rows: result.rows ?? [],
                rowCount: result.rowCount ?? 0,
                elapsedMilliseconds
            });

        } catch (error) {
            this.audit.record({
                planId: plan.id,
                operation: plan.operation,
                status: "FAILED",
                errorCode: error.code || "UNKNOWN",
                message: error.message
            });

            throw new SQLExecutionError(
                "Query execution failed.",
                error.code || "DATABASE_FAILURE"
            );
        }
    }
}


class EmployeeQueryService {
    constructor(executor, builder) {
        this.executor = executor;
        this.builder = builder;
    }

    async findByDepartment(departmentId) {
        if (
            !Number.isInteger(departmentId) ||
            departmentId <= 0
        ) {
            throw new SQLValidationError(
                "Department ID must be a positive integer."
            );
        }

        const plan = this.builder.select({
            name: "employees_by_department",
            table: "employees",
            columns: [
                "id",
                "name",
                "email",
                "salary"
            ],
            filters: [
                {
                    column: "department_id",
                    value: departmentId
                },
                {
                    column: "active",
                    value: true
                }
            ],
            orderBy: "salary",
            descending: true,
            limit: 100
        });

        return this.executor.execute(plan);
    }

    async updateSalary(employeeId, salary) {
        if (!Number.isInteger(employeeId) || employeeId <= 0) {
            throw new SQLValidationError("Invalid employee ID.");
        }

        if (!Number.isFinite(salary) || salary < 0) {
            throw new SQLValidationError("Invalid salary.");
        }

        const plan = this.builder.update({
            name: "employee_salary_update",
            table: "employees",
            changes: { salary },
            filters: [
                {
                    column: "id",
                    value: employeeId
                },
                {
                    column: "active",
                    value: true
                }
            ]
        });

        return this.executor.execute(plan);
    }
}


/*
 * An asynchronous adapter simulates a database driver.
 * The SQL plans remain PostgreSQL-compatible.
 */
class DemonstrationAdapter {
    async query(sql, parameters, options) {
        if (options.timeout <= 0) {
            throw new SQLExecutionError(
                "Query timeout must be positive.",
                "INVALID_TIMEOUT"
            );
        }

        await new Promise(resolve => setImmediate(resolve));

        if (sql.includes("SIMULATED_FAILURE")) {
            throw new SQLExecutionError(
                "Simulated database error.",
                "SIMULATED_FAILURE"
            );
        }

        return {
            rows: [
                {
                    executed: true,
                    parameterCount: parameters.length,
                    statement: sql
                }
            ],
            rowCount: 1
        };
    }
}


async function run() {
    const policy = new IdentifierPolicy([
        {
            table: "employees",
            columns: [
                "id",
                "name",
                "email",
                "salary",
                "department_id",
                "active"
            ]
        },
        {
            table: "departments",
            columns: [
                "id",
                "name"
            ]
        }
    ]);

    const builder = new QueryBuilder(policy);
    const audit = new ExecutionAudit();
    const adapter = new DemonstrationAdapter();

    const executor = new QueryExecutor(adapter, audit);

    const service = new EmployeeQueryService(
        executor,
        builder
    );

    audit.on("execution", event => {
        console.log(
            `[${event.status}] ${event.operation}: ${event.planId}`
        );
    });

    console.log("\n1. Dynamic SELECT");

    const searchResult = await service.findByDepartment(1);
    console.log(searchResult);

    console.log("\n2. Dynamic UPDATE");

    const updateResult = await service.updateSalary(
        10,
        95000
    );
    console.log(updateResult);

    console.log("\n3. Query plan inspection");

    const plan = builder.select({
        name: "employee_filter",
        table: "employees",
        columns: ["id", "name"],
        filters: [
            {
                column: "name",
                operator: "LIKE",
                value: "A%"
            }
        ],
        limit: 20
    });

    console.log(plan.inspect());
    console.log("SQL:", plan.sql);
    console.log("Parameters:", plan.parameters);

    console.log("\n4. Injection prevention");

    try {
        builder.select({
            name: "unsafe_query",
            table: "employees",
            columns: ["id"],
            orderBy: "id; DROP TABLE employees"
        });
    } catch (error) {
        console.log(error.name, error.message);
    }

    console.log("\n5. Failure handling");

    try {
        await executor.execute(
            new QueryPlan({
                name: "failure_test",
                operation: OPERATIONS.SELECT,
                sql: "SIMULATED_FAILURE",
                parameters: []
            })
        );
    } catch (error) {
        console.log(error.name, error.code);
    }

    console.log("\n6. Execution audit");

    console.log("Total events:", audit.records.length);
    console.log("Failed events:", audit.getFailures().length);
}


run().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
