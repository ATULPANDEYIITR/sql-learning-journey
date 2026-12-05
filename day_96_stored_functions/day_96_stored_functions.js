"use strict";

/*
 * Stored Functions: Event-Driven Function Execution Engine
 *
 * Demonstrates:
 * - Function definitions and parameter validation
 * - Named and positional arguments
 * - Scalar and set-returning functions
 * - Asynchronous function execution
 * - Function composition
 * - Execution events and audit records
 * - Function versioning
 * - Error handling and execution timeouts
 *
 * Runtime: Node.js 18+
 */

const { EventEmitter } = require("node:events");
const { performance } = require("node:perf_hooks");
const crypto = require("node:crypto");

class FunctionExecutionError extends Error {
    constructor(message, code = "FUNCTION_EXECUTION_ERROR") {
        super(message);
        this.name = "FunctionExecutionError";
        this.code = code;
    }
}

class ParameterError extends FunctionExecutionError {
    constructor(message) {
        super(message, "INVALID_PARAMETER");
        this.name = "ParameterError";
    }
}

class FunctionCatalog {
    #functions = new Map();

    register(definition) {
        const {
            name,
            parameters,
            returnType,
            implementation,
            version = 1
        } = definition;

        if (!/^[a-z][a-z0-9_]*$/.test(name)) {
            throw new ParameterError("Invalid function name.");
        }

        if (this.#functions.has(name)) {
            throw new ParameterError(
                `Function ${name} is already registered.`
            );
        }

        if (!Array.isArray(parameters)) {
            throw new ParameterError("Parameters must be an array.");
        }

        if (typeof implementation !== "function") {
            throw new ParameterError("Implementation must be callable.");
        }

        const parameterNames = parameters.map(p => p.name);

        if (new Set(parameterNames).size !== parameterNames.length) {
            throw new ParameterError("Duplicate parameter names.");
        }

        this.#functions.set(name, Object.freeze({
            name,
            parameters: Object.freeze(
                parameters.map(p => Object.freeze({ ...p }))
            ),
            returnType,
            implementation,
            version
        }));
    }

    get(name) {
        const definition = this.#functions.get(name);

        if (!definition) {
            throw new FunctionExecutionError(
                `Function not found: ${name}`,
                "FUNCTION_NOT_FOUND"
            );
        }

        return definition;
    }

    list() {
        return [...this.#functions.values()].map(definition => ({
            name: definition.name,
            parameters: definition.parameters,
            returnType: definition.returnType,
            version: definition.version
        }));
    }
}

class FunctionEngine extends EventEmitter {
    #catalog;
    #auditLog = [];
    #maximumExecutionTime;

    constructor(catalog, maximumExecutionTime = 5000) {
        super();

        this.#catalog = catalog;
        this.#maximumExecutionTime = maximumExecutionTime;
    }

    #validateArguments(definition, input) {
        const parameters = definition.parameters;

        if (Array.isArray(input)) {
            if (input.length !== parameters.length) {
                throw new ParameterError(
                    `Expected ${parameters.length} arguments; received ${input.length}.`
                );
            }

            return input;
        }

        if (input === null || typeof input !== "object") {
            throw new ParameterError("Arguments must be an array or object.");
        }

        const allowed = new Set(parameters.map(p => p.name));

        for (const key of Object.keys(input)) {
            if (!allowed.has(key)) {
                throw new ParameterError(
                    `Unknown parameter: ${key}`
                );
            }
        }

        return parameters.map(parameter => {
            if (!(parameter.name in input)) {
                throw new ParameterError(
                    `Missing parameter: ${parameter.name}`
                );
            }

            return input[parameter.name];
        });
    }

    #validateReturn(value, expectedType) {
        const valid = {
            INTEGER: Number.isSafeInteger(value),
            NUMERIC: typeof value === "number" &&
                Number.isFinite(value),
            TEXT: typeof value === "string",
            BOOLEAN: typeof value === "boolean",
            JSON: value !== undefined
        };

        if (!(expectedType in valid) || !valid[expectedType]) {
            throw new FunctionExecutionError(
                `Return type mismatch. Expected ${expectedType}.`,
                "RETURN_TYPE_MISMATCH"
            );
        }

        return value;
    }

    async execute(name, input = []) {
        const definition = this.#catalog.get(name);
        const args = this.#validateArguments(definition, input);

        const executionId = crypto.randomUUID();
        const started = performance.now();

        this.emit("executionStarted", {
            executionId,
            functionName: name
        });

        try {
            // Promise.race prevents an indefinitely pending asynchronous function.
            const timeout = new Promise((_, reject) => {
                const timer = setTimeout(() => {
                    reject(new FunctionExecutionError(
                        `Execution timeout: ${name}`,
                        "EXECUTION_TIMEOUT"
                    ));
                }, this.#maximumExecutionTime);

                timer.unref?.();
            });

            const result = await Promise.race([
                Promise.resolve().then(
                    () => definition.implementation(...args)
                ),
                timeout
            ]);

            const validatedResult = this.#validateReturn(
                result,
                definition.returnType
            );

            const duration = performance.now() - started;

            const record = {
                executionId,
                functionName: name,
                version: definition.version,
                status: "SUCCESS",
                durationMs: Number(duration.toFixed(3)),
                timestamp: new Date().toISOString()
            };

            this.#auditLog.push(record);
            this.emit("executionCompleted", record);

            return validatedResult;

        } catch (error) {
            const record = {
                executionId,
                functionName: name,
                status: "FAILED",
                errorCode: error.code || "INTERNAL_ERROR",
                durationMs: Number(
                    (performance.now() - started).toFixed(3)
                ),
                timestamp: new Date().toISOString()
            };

            this.#auditLog.push(record);
            this.emit("executionFailed", record);

            throw error;
        }
    }

    getAuditLog() {
        return this.#auditLog.map(record => ({ ...record }));
    }
}

// Business-specific stored function definitions.

const catalog = new FunctionCatalog();

catalog.register({
    name: "calculate_order_total",
    parameters: [
        { name: "unit_price", type: "NUMERIC" },
        { name: "quantity", type: "INTEGER" }
    ],
    returnType: "NUMERIC",
    version: 1,

    implementation(unitPrice, quantity) {
        if (!Number.isFinite(unitPrice) || unitPrice < 0) {
            throw new ParameterError("Invalid unit price.");
        }

        if (!Number.isSafeInteger(quantity) ||
            quantity < 0 || quantity > 1000000) {
            throw new ParameterError("Invalid quantity.");
        }

        return Number((unitPrice * quantity).toFixed(2));
    }
});

catalog.register({
    name: "calculate_tax",
    parameters: [
        { name: "amount", type: "NUMERIC" },
        { name: "tax_rate", type: "NUMERIC" }
    ],
    returnType: "NUMERIC",

    implementation(amount, taxRate) {
        if (!Number.isFinite(amount) || amount < 0) {
            throw new ParameterError("Invalid amount.");
        }

        if (!Number.isFinite(taxRate) ||
            taxRate < 0 || taxRate > 100) {
            throw new ParameterError("Invalid tax rate.");
        }

        return Number((amount * taxRate / 100).toFixed(2));
    }
});

catalog.register({
    name: "calculate_invoice",
    parameters: [
        { name: "amount", type: "NUMERIC" },
        { name: "tax_rate", type: "NUMERIC" }
    ],
    returnType: "NUMERIC",

    async implementation(amount, taxRate) {
        // Function composition using another registered function.
        const tax = await engine.execute(
            "calculate_tax",
            { amount, tax_rate: taxRate }
        );

        return Number((amount + tax).toFixed(2));
    }
});

catalog.register({
    name: "classify_order",
    parameters: [
        { name: "amount", type: "NUMERIC" }
    ],
    returnType: "TEXT",

    implementation(amount) {
        if (!Number.isFinite(amount) || amount < 0) {
            throw new ParameterError("Invalid order amount.");
        }

        if (amount >= 100000) return "ENTERPRISE";
        if (amount >= 10000) return "BUSINESS";
        return "STANDARD";
    }
});

catalog.register({
    name: "find_orders",
    parameters: [
        { name: "orders", type: "JSON" },
        { name: "minimum", type: "NUMERIC" }
    ],
    returnType: "JSON",

    implementation(orders, minimum) {
        if (!Array.isArray(orders)) {
            throw new ParameterError("Orders must be an array.");
        }

        if (!Number.isFinite(minimum) || minimum < 0) {
            throw new ParameterError("Invalid minimum amount.");
        }

        return orders.filter(order =>
            order &&
            Number.isFinite(order.amount) &&
            order.amount >= minimum
        );
    }
});

const engine = new FunctionEngine(catalog, 5000);

// Operational event listeners.

engine.on("executionStarted", event => {
    console.log(
        `[START] ${event.functionName} (${event.executionId})`
    );
});

engine.on("executionCompleted", event => {
    console.log(
        `[SUCCESS] ${event.functionName}: ${event.durationMs} ms`
    );
});

engine.on("executionFailed", event => {
    console.error(
        `[FAILED] ${event.functionName}: ${event.errorCode}`
    );
});

// Demonstration and automated assertions.

async function main() {
    const assert = require("node:assert/strict");

    console.log("\nSTORED FUNCTION EXECUTION ENGINE");
    console.log("================================");

    const total = await engine.execute(
        "calculate_order_total",
        {
            unit_price: 250,
            quantity: 8
        }
    );

    assert.equal(total, 2000);
    console.log("Order total:", total);

    const invoice = await engine.execute(
        "calculate_invoice",
        [2000, 18]
    );

    assert.equal(invoice, 2360);
    console.log("Invoice including tax:", invoice);

    const category = await engine.execute(
        "classify_order",
        [150000]
    );

    console.log("Order category:", category);

    const orders = await engine.execute(
        "find_orders",
        {
            orders: [
                { id: 1, amount: 500 },
                { id: 2, amount: 15000 },
                { id: 3, amount: 50000 }
            ],
            minimum: 10000
        }
    );

    console.log("Filtered orders:", orders);

    // Invalid parameters must be rejected.
    await assert.rejects(
        engine.execute("calculate_tax", [100, 150]),
        ParameterError
    );

    await assert.rejects(
        engine.execute("unknown_function", []),
        FunctionExecutionError
    );

    console.log("\nRegistered functions:");
    console.log(JSON.stringify(catalog.list(), null, 2));

    console.log("\nExecution audit:");
    console.log(JSON.stringify(engine.getAuditLog(), null, 2));

    console.log("\nAll execution tests completed.");
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
