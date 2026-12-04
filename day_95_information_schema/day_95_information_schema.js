"use strict";

/*
 * INFORMATION_SCHEMA: Portable Metadata Query Engine
 *
 * JavaScript and Node.js standard library only.
 *
 * Demonstrates:
 * - Asynchronous metadata discovery
 * - Event-driven catalog monitoring
 * - Promise-based metadata providers
 * - Portable metadata filtering
 * - Capability negotiation
 * - Schema fingerprinting
 * - Metadata caching
 * - Schema drift detection
 * - Safe query construction
 * - Error handling and validation
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

class MetadataError extends Error {}
class UnsupportedFeatureError extends MetadataError {}
class ValidationError extends MetadataError {}

const DatabaseProduct = Object.freeze({
    POSTGRESQL: "POSTGRESQL",
    MYSQL: "MYSQL",
    SQL_SERVER: "SQL_SERVER",
    ORACLE: "ORACLE",
    SQLITE: "SQLITE"
});

const ObjectType = Object.freeze({
    TABLE: "BASE TABLE",
    VIEW: "VIEW"
});

const capabilities = {
    [DatabaseProduct.POSTGRESQL]: {
        informationSchema: true,
        schemas: true,
        views: true,
        routines: true,
        sequences: true
    },
    [DatabaseProduct.MYSQL]: {
        informationSchema: true,
        schemas: true,
        views: true,
        routines: true,
        sequences: true
    },
    [DatabaseProduct.SQL_SERVER]: {
        informationSchema: true,
        schemas: true,
        views: true,
        routines: true,
        sequences: true
    },
    [DatabaseProduct.ORACLE]: {
        informationSchema: false,
        schemas: true,
        views: true,
        routines: true,
        sequences: true
    },
    [DatabaseProduct.SQLITE]: {
        informationSchema: false,
        schemas: false,
        views: true,
        routines: false,
        sequences: false
    }
};

function validateIdentifier(value) {
    if (
        typeof value !== "string" ||
        !/^[A-Za-z_][A-Za-z0-9_]{0,62}$/.test(value)
    ) {
        throw new ValidationError(
            `Invalid metadata identifier: ${String(value)}`
        );
    }

    return value;
}

function normalizeColumn(column) {
    if (
        !Number.isInteger(column.ordinalPosition) ||
        column.ordinalPosition < 1
    ) {
        throw new ValidationError(
            "Column ordinal position must be positive."
        );
    }

    if (
        typeof column.columnName !== "string" ||
        typeof column.dataType !== "string"
    ) {
        throw new ValidationError("Invalid column metadata.");
    }

    return Object.freeze({ ...column });
}

class MetadataCache {
    constructor(ttlMilliseconds = 30000) {
        if (
            !Number.isFinite(ttlMilliseconds) ||
            ttlMilliseconds <= 0
        ) {
            throw new ValidationError("Invalid cache lifetime.");
        }

        this.ttl = ttlMilliseconds;
        this.entries = new Map();
    }

    get(key) {
        const entry = this.entries.get(key);

        if (!entry) return undefined;

        if (Date.now() >= entry.expiresAt) {
            this.entries.delete(key);
            return undefined;
        }

        return entry.value;
    }

    set(key, value) {
        this.entries.set(key, {
            value,
            expiresAt: Date.now() + this.ttl
        });
    }

    invalidate(key) {
        if (key) {
            this.entries.delete(key);
        } else {
            this.entries.clear();
        }
    }

    get size() {
        return this.entries.size;
    }
}

class InMemoryMetadataProvider extends EventEmitter {
    constructor(product, catalog) {
        super();

        this.product = product;
        this.catalog = catalog;

        if (!capabilities[product]) {
            throw new ValidationError(
                `Unknown database product: ${product}`
            );
        }

        this.validateCatalog();
    }

    validateCatalog() {
        const schemas = new Set(
            this.catalog.schemas.map(item => item.schemaName)
        );

        const tables = new Set();

        for (const table of this.catalog.tables) {
            const key = `${table.tableSchema}.${table.tableName}`;

            if (!schemas.has(table.tableSchema)) {
                throw new ValidationError(
                    `Unknown schema: ${table.tableSchema}`
                );
            }

            if (tables.has(key)) {
                throw new ValidationError(
                    `Duplicate table: ${key}`
                );
            }

            tables.add(key);
        }

        for (const column of this.catalog.columns) {
            const key = `${column.tableSchema}.${column.tableName}`;

            if (!tables.has(key)) {
                throw new ValidationError(
                    `Column references missing table: ${key}`
                );
            }
        }
    }

    async getSchemas() {
        await Promise.resolve();

        if (!capabilities[this.product].schemas) {
            throw new UnsupportedFeatureError(
                "Schema discovery is unavailable."
            );
        }

        return [...this.catalog.schemas];
    }

    async getTables(schema) {
        await Promise.resolve();

        return this.catalog.tables.filter(
            table => !schema || table.tableSchema === schema
        );
    }

    async getColumns(schema, tableName) {
        await Promise.resolve();

        validateIdentifier(schema);
        validateIdentifier(tableName);

        const exists = this.catalog.tables.some(
            table =>
                table.tableSchema === schema &&
                table.tableName === tableName
        );

        if (!exists) {
            throw new MetadataError(
                `Table not found: ${schema}.${tableName}`
            );
        }

        return this.catalog.columns
            .filter(
                column =>
                    column.tableSchema === schema &&
                    column.tableName === tableName
            )
            .sort(
                (a, b) =>
                    a.ordinalPosition - b.ordinalPosition
            );
    }

    async getConstraints(schema) {
        return this.catalog.constraints.filter(
            item => !schema || item.constraintSchema === schema
        );
    }

    publishSchemaChange(change) {
        this.emit("schemaChanged", Object.freeze({
            ...change,
            occurredAt: new Date().toISOString()
        }));
    }
}

class MetadataService {
    constructor(provider) {
        this.provider = provider;
        this.cache = new MetadataCache();

        provider.on("schemaChanged", event => {
            this.cache.invalidate();
            console.log(
                `Metadata cache invalidated: ${event.reason}`
            );
        });
    }

    async listTables(schema) {
        const key = `tables:${schema || "*"}`;

        const cached = this.cache.get(key);
        if (cached) return cached;

        const tables = await this.provider.getTables(schema);

        const result = Object.freeze(
            tables.map(table => Object.freeze({ ...table }))
        );

        this.cache.set(key, result);
        return result;
    }

    async describeTable(schema, tableName) {
        const key = `columns:${schema}.${tableName}`;

        const cached = this.cache.get(key);
        if (cached) return cached;

        const columns = await this.provider.getColumns(
            schema,
            tableName
        );

        const result = Object.freeze([...columns]);

        this.cache.set(key, result);
        return result;
    }

    async findColumnsByType(dataType) {
        const tables = await this.listTables();
        const results = [];

        for (const table of tables) {
            const columns = await this.describeTable(
                table.tableSchema,
                table.tableName
            );

            for (const column of columns) {
                if (
                    column.dataType.toLowerCase() ===
                    dataType.toLowerCase()
                ) {
                    results.push(column);
                }
            }
        }

        return results;
    }

    async buildSchemaReport(schema) {
        const tables = await this.listTables(schema);

        const objects = await Promise.all(
            tables.map(async table => {
                const columns = await this.describeTable(
                    table.tableSchema,
                    table.tableName
                );

                return {
                    tableName: table.tableName,
                    tableType: table.tableType,
                    columnCount: columns.length,
                    columns
                };
            })
        );

        return {
            schema,
            tableCount: objects.length,
            objects
        };
    }
}

function buildFingerprint(columns) {
    const canonical = [...columns]
        .sort(
            (a, b) =>
                a.ordinalPosition - b.ordinalPosition
        )
        .map(column => ({
            name: column.columnName,
            type: column.dataType,
            nullable: column.isNullable,
            position: column.ordinalPosition,
            length: column.characterMaximumLength ?? null
        }));

    return crypto
        .createHash("sha256")
        .update(JSON.stringify(canonical))
        .digest("hex");
}

function compareSnapshots(previous, current) {
    const toMap = columns =>
        new Map(
            columns.map(column => [
                column.columnName,
                column
            ])
        );

    const oldMap = toMap(previous);
    const newMap = toMap(current);

    const added = [];
    const removed = [];
    const changed = [];

    for (const [name, column] of newMap) {
        if (!oldMap.has(name)) {
            added.push(name);
            continue;
        }

        const old = oldMap.get(name);

        if (
            old.dataType !== column.dataType ||
            old.isNullable !== column.isNullable ||
            old.characterMaximumLength !==
                column.characterMaximumLength
        ) {
            changed.push(name);
        }
    }

    for (const name of oldMap.keys()) {
        if (!newMap.has(name)) removed.push(name);
    }

    return { added, removed, changed };
}

function buildPortableTableQuery() {
    return {
        sql: `
            SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_TYPE
            FROM INFORMATION_SCHEMA.TABLES
            WHERE TABLE_SCHEMA = ?
            ORDER BY TABLE_NAME
        `,
        parameters: []
    };
}

function buildPortableColumnQuery(schema, tableName) {
    validateIdentifier(schema);
    validateIdentifier(tableName);

    return {
        sql: `
            SELECT COLUMN_NAME,
                   ORDINAL_POSITION,
                   DATA_TYPE,
                   IS_NULLABLE
            FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = ?
              AND TABLE_NAME = ?
            ORDER BY ORDINAL_POSITION
        `,
        parameters: [schema, tableName]
    };
}

function createSampleCatalog() {
    return {
        schemas: [
            { schemaName: "sales" },
            { schemaName: "audit" }
        ],

        tables: [
            {
                tableSchema: "sales",
                tableName: "customers",
                tableType: ObjectType.TABLE
            },
            {
                tableSchema: "sales",
                tableName: "orders",
                tableType: ObjectType.TABLE
            },
            {
                tableSchema: "sales",
                tableName: "active_customers",
                tableType: ObjectType.VIEW
            },
            {
                tableSchema: "audit",
                tableName: "events",
                tableType: ObjectType.TABLE
            }
        ],

        columns: [
            {
                tableSchema: "sales",
                tableName: "customers",
                columnName: "customer_id",
                ordinalPosition: 1,
                dataType: "integer",
                isNullable: "NO"
            },
            {
                tableSchema: "sales",
                tableName: "customers",
                columnName: "email",
                ordinalPosition: 2,
                dataType: "character varying",
                isNullable: "NO",
                characterMaximumLength: 255
            },
            {
                tableSchema: "sales",
                tableName: "orders",
                columnName: "order_id",
                ordinalPosition: 1,
                dataType: "integer",
                isNullable: "NO"
            },
            {
                tableSchema: "sales",
                tableName: "orders",
                columnName: "total_amount",
                ordinalPosition: 2,
                dataType: "numeric",
                isNullable: "NO"
            },
            {
                tableSchema: "sales",
                tableName: "active_customers",
                columnName: "customer_id",
                ordinalPosition: 1,
                dataType: "integer",
                isNullable: "YES"
            },
            {
                tableSchema: "audit",
                tableName: "events",
                columnName: "event_id",
                ordinalPosition: 1,
                dataType: "bigint",
                isNullable: "NO"
            }
        ],

        constraints: [
            {
                constraintSchema: "sales",
                constraintName: "customers_pkey",
                tableName: "customers",
                constraintType: "PRIMARY KEY"
            },
            {
                constraintSchema: "sales",
                constraintName: "orders_customer_fk",
                tableName: "orders",
                constraintType: "FOREIGN KEY"
            }
        ]
    };
}

async function runTests(service, provider) {
    const tables = await service.listTables("sales");

    assert.equal(tables.length, 3);

    const columns = await service.describeTable(
        "sales",
        "customers"
    );

    assert.equal(columns.length, 2);

    const integerColumns =
        await service.findColumnsByType("integer");

    assert.equal(integerColumns.length, 3);

    const fingerprint = buildFingerprint(columns);
    assert.equal(fingerprint.length, 64);

    assert.throws(
        () => validateIdentifier("orders; DROP TABLE"),
        ValidationError
    );

    await assert.rejects(
        service.describeTable("sales", "missing"),
        MetadataError
    );

    provider.publishSchemaChange({
        reason: "DDL deployment"
    });

    console.log("All JavaScript assertions passed.");
}

async function main() {
    const provider = new InMemoryMetadataProvider(
        DatabaseProduct.POSTGRESQL,
        createSampleCatalog()
    );

    const service = new MetadataService(provider);

    console.log("\nINFORMATION_SCHEMA METADATA ENGINE");
    console.log("====================================");

    console.log("\n1. Schemas");
    console.log(await provider.getSchemas());

    console.log("\n2. Sales Objects");
    console.log(await service.listTables("sales"));

    console.log("\n3. Orders Columns");
    console.log(
        await service.describeTable("sales", "orders")
    );

    console.log("\n4. Numeric Columns");
    console.log(
        await service.findColumnsByType("numeric")
    );

    console.log("\n5. Schema Report");
    const report = await service.buildSchemaReport("sales");
    console.log(JSON.stringify(report, null, 2));

    console.log("\n6. Schema Fingerprint");
    const columns = await service.describeTable(
        "sales",
        "customers"
    );
    console.log(buildFingerprint(columns));

    console.log("\n7. Portable Query");
    console.log(buildPortableTableQuery());

    console.log("\n8. Portable Column Query");
    console.log(
        buildPortableColumnQuery("sales", "orders")
    );

    console.log("\n9. Schema Drift");
    const updated = [
        ...columns,
        {
            tableSchema: "sales",
            tableName: "customers",
            columnName: "phone",
            ordinalPosition: 3,
            dataType: "character varying",
            isNullable: "YES"
        }
    ];

    console.log(compareSnapshots(columns, updated));

    console.log("\n10. Validation");
    await runTests(service, provider);

    console.log("\nCache entries:", service.cache.size);
}

main().catch(error => {
    console.error("Metadata engine failure:", error.message);
    process.exitCode = 1;
});
