'use strict';

/**
 * PostgreSQL System Catalog Explorer
 *
 * Node.js 18+
 * Requires PostgreSQL psql client.
 *
 * Example:
 * node catalog_explorer.js --database postgres --schema public
 */

const { spawn } = require('node:child_process');
const fs = require('node:fs/promises');
const path = require('node:path');
const { EventEmitter } = require('node:events');
const { setTimeout: delay } = require('node:timers/promises');

class CatalogError extends Error {
    constructor(message, cause) {
        super(message, { cause });
        this.name = 'CatalogError';
    }
}

const OBJECT_TYPES = Object.freeze({
    r: 'ordinary table',
    p: 'partitioned table',
    v: 'view',
    m: 'materialized view',
    f: 'foreign table'
});

class CatalogRequest {
    constructor({ database, schema = 'public', host, port, user }) {
        if (!database || typeof database !== 'string') {
            throw new TypeError('Database name is required.');
        }

        if (!schema || typeof schema !== 'string') {
            throw new TypeError('Schema name is required.');
        }

        if (port !== undefined &&
            (!Number.isInteger(port) || port < 1 || port > 65535)) {
            throw new RangeError('Invalid PostgreSQL port.');
        }

        this.database = database;
        this.schema = schema;
        this.host = host;
        this.port = port;
        this.user = user;

        Object.freeze(this);
    }
}

function sqlLiteral(value) {
    if (typeof value !== 'string' || value.includes('\0')) {
        throw new TypeError('Invalid SQL string value.');
    }

    return "'" + value.replaceAll("'", "''") + "'";
}

function buildCatalogQuery(schema) {
    const literal = sqlLiteral(schema);

    return `
        WITH objects AS (
            SELECT
                c.oid,
                n.nspname AS schema_name,
                c.relname,
                c.relkind,
                c.relpersistence,
                c.reltuples,
                pg_get_userbyid(c.relowner) AS owner,
                pg_total_relation_size(c.oid) AS size_bytes
            FROM pg_catalog.pg_class c
            JOIN pg_catalog.pg_namespace n
                ON n.oid = c.relnamespace
            WHERE n.nspname = ${literal}
              AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
        ),
        column_data AS (
            SELECT
                a.attrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', a.attname,
                        'position', a.attnum,
                        'type', format_type(a.atttypid, a.atttypmod),
                        'nullable', NOT a.attnotnull,
                        'default', pg_get_expr(d.adbin, d.adrelid)
                    ) ORDER BY a.attnum
                ) AS columns
            FROM pg_catalog.pg_attribute a
            LEFT JOIN pg_catalog.pg_attrdef d
                ON d.adrelid = a.attrelid
               AND d.adnum = a.attnum
            JOIN objects o ON o.oid = a.attrelid
            WHERE a.attnum > 0
              AND NOT a.attisdropped
            GROUP BY a.attrelid
        ),
        index_data AS (
            SELECT
                i.indrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', c.relname,
                        'definition', pg_get_indexdef(i.indexrelid),
                        'unique', i.indisunique,
                        'primary', i.indisprimary,
                        'valid', i.indisvalid
                    ) ORDER BY c.relname
                ) AS indexes
            FROM pg_catalog.pg_index i
            JOIN pg_catalog.pg_class c ON c.oid = i.indexrelid
            JOIN objects o ON o.oid = i.indrelid
            GROUP BY i.indrelid
        ),
        constraint_data AS (
            SELECT
                con.conrelid,
                jsonb_agg(
                    jsonb_build_object(
                        'name', con.conname,
                        'type', con.contype,
                        'definition', pg_get_constraintdef(con.oid)
                    ) ORDER BY con.conname
                ) AS constraints
            FROM pg_catalog.pg_constraint con
            JOIN objects o ON o.oid = con.conrelid
            GROUP BY con.conrelid
        )
        SELECT jsonb_build_object(
            'database', current_database(),
            'schema', ${literal},
            'tables', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'name', o.relname,
                            'type', o.relkind,
                            'owner', o.owner,
                            'estimated_rows', o.reltuples,
                            'persistence', o.relpersistence,
                            'size_bytes', o.size_bytes,
                            'columns', COALESCE(c.columns, '[]'::jsonb),
                            'indexes', COALESCE(i.indexes, '[]'::jsonb),
                            'constraints',
                                COALESCE(k.constraints, '[]'::jsonb)
                        ) ORDER BY o.relname
                    )
                    FROM objects o
                    LEFT JOIN column_data c ON c.attrelid = o.oid
                    LEFT JOIN index_data i ON i.indrelid = o.oid
                    LEFT JOIN constraint_data k ON k.conrelid = o.oid
                ),
                '[]'::jsonb
            )
        );
    `;
}

class PsqlExecutor {
    constructor(config) {
        this.config = config;
        this.binary = process.env.PSQL_BIN || 'psql';
    }

    execute(query, timeoutMs = 60000) {
        return new Promise((resolve, reject) => {
            const args = [
                '-X', '-A', '-t', '-q',
                '-v', 'ON_ERROR_STOP=1',
                '-d', this.config.database
            ];

            if (this.config.host) {
                args.push('-h', this.config.host);
            }

            if (this.config.port) {
                args.push('-p', String(this.config.port));
            }

            if (this.config.user) {
                args.push('-U', this.config.user);
            }

            let stdout = '';
            let stderr = '';
            let settled = false;

            const child = spawn(this.binary, args, {
                stdio: ['pipe', 'pipe', 'pipe'],
                env: process.env,
                windowsHide: true
            });

            const timer = setTimeout(() => {
                child.kill();
                finish(new CatalogError('PostgreSQL query timed out.'));
            }, timeoutMs);

            function finish(error, result) {
                if (settled) return;
                settled = true;
                clearTimeout(timer);

                if (error) reject(error);
                else resolve(result);
            }

            child.stdout.setEncoding('utf8');
            child.stderr.setEncoding('utf8');

            child.stdout.on('data', chunk => {
                stdout += chunk;
                if (stdout.length > 20 * 1024 * 1024) {
                    child.kill();
                    finish(new CatalogError('Output size limit exceeded.'));
                }
            });

            child.stderr.on('data', chunk => {
                stderr += chunk;
            });

            child.on('error', error => {
                finish(new CatalogError(
                    'Could not start PostgreSQL client.', error
                ));
            });

            child.on('close', code => {
                if (code !== 0) {
                    finish(new CatalogError(
                        stderr.trim() || `psql exited with code ${code}`
                    ));
                    return;
                }

                try {
                    finish(null, JSON.parse(stdout.trim()));
                } catch (error) {
                    finish(new CatalogError(
                        'Invalid JSON returned by PostgreSQL.', error
                    ));
                }
            });

            child.stdin.on('error', error => {
                finish(new CatalogError('Could not send SQL query.', error));
            });

            child.stdin.end(query);
        });
    }
}

class CatalogExplorer extends EventEmitter {
    constructor(config) {
        super();
        this.config = config;
        this.executor = new PsqlExecutor(config);
    }

    async inspect() {
        this.emit('inspectionStarted', this.config.schema);

        try {
            const query = buildCatalogQuery(this.config.schema);
            const report = await this.executor.execute(query);

            const normalized = {
                ...report,
                tables: report.tables.map(table => ({
                    ...table,
                    typeName: OBJECT_TYPES[table.type] || 'unknown',
                    columns: table.columns || [],
                    indexes: table.indexes || [],
                    constraints: table.constraints || []
                }))
            };

            this.emit('inspectionCompleted', normalized);
            return normalized;

        } catch (error) {
            this.emit('inspectionFailed', error);
            throw error;
        }
    }

    async databaseStatistics() {
        const query = `
            SELECT jsonb_build_object(
                'database', current_database(),
                'size', pg_size_pretty(
                    pg_database_size(current_database())
                ),
                'server_version', current_setting('server_version'),
                'schema_count', (
                    SELECT count(*)
                    FROM pg_catalog.pg_namespace
                    WHERE nspname NOT LIKE 'pg_%'
                      AND nspname <> 'information_schema'
                ),
                'table_count', (
                    SELECT count(*)
                    FROM pg_catalog.pg_class c
                    JOIN pg_catalog.pg_namespace n
                        ON n.oid = c.relnamespace
                    WHERE c.relkind IN ('r', 'p')
                      AND n.nspname NOT LIKE 'pg_%'
                      AND n.nspname <> 'information_schema'
                )
            );
        `;

        return this.executor.execute(query);
    }

    async indexReport() {
        const literal = sqlLiteral(this.config.schema);

        return this.executor.execute(`
            SELECT COALESCE(
                jsonb_agg(
                    jsonb_build_object(
                        'table', t.relname,
                        'index', i.relname,
                        'definition', pg_get_indexdef(i.oid),
                        'unique', x.indisunique,
                        'valid', x.indisvalid,
                        'ready', x.indisready
                    ) ORDER BY t.relname, i.relname
                ),
                '[]'::jsonb
            )
            FROM pg_catalog.pg_index x
            JOIN pg_catalog.pg_class t ON t.oid = x.indrelid
            JOIN pg_catalog.pg_class i ON i.oid = x.indexrelid
            JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace
            WHERE n.nspname = ${literal};
        `);
    }

    async saveReport(report, filename) {
        const destination = path.resolve(filename);
        const temporary = destination + '.tmp';

        await fs.writeFile(
            temporary,
            JSON.stringify(report, null, 2) + '\n',
            { encoding: 'utf8', mode: 0o600, flag: 'w' }
        );

        try {
            await fs.rename(temporary, destination);
        } catch (error) {
            await fs.rm(temporary, { force: true });
            throw error;
        }
    }
}

function validateReport(report) {
    if (!Array.isArray(report.tables)) {
        throw new TypeError('Invalid catalog report.');
    }

    const names = new Set();

    for (const table of report.tables) {
        if (!table.name || names.has(table.name)) {
            throw new Error('Missing or duplicate relation name.');
        }

        names.add(table.name);

        for (const column of table.columns) {
            if (!column.name || !Number.isInteger(column.position)) {
                throw new Error(`Invalid column in ${table.name}.`);
            }
        }

        for (const index of table.indexes) {
            if (typeof index.valid !== 'boolean') {
                throw new Error(`Invalid index metadata in ${table.name}.`);
            }
        }
    }

    return true;
}

async function retry(operation, attempts = 3) {
    if (!Number.isInteger(attempts) || attempts < 1 || attempts > 5) {
        throw new RangeError('Retry attempts must be between 1 and 5.');
    }

    for (let attempt = 1; ; attempt++) {
        try {
            return await operation();
        } catch (error) {
            if (attempt >= attempts) throw error;

            // Bounded exponential backoff for transient connection failures.
            await delay(200 * (2 ** (attempt - 1)));
        }
    }
}

function parseArguments(argv) {
    const options = {
        database: 'postgres',
        schema: 'public'
    };

    for (let i = 0; i < argv.length; i++) {
        const argument = argv[i];

        if (argument === '--database') options.database = argv[++i];
        else if (argument === '--schema') options.schema = argv[++i];
        else if (argument === '--host') options.host = argv[++i];
        else if (argument === '--user') options.user = argv[++i];
        else if (argument === '--port') {
            options.port = Number(argv[++i]);
        } else if (argument === '--output') {
            options.output = argv[++i];
        } else if (argument === '--indexes-only') {
            options.indexesOnly = true;
        } else if (argument === '--statistics') {
            options.statistics = true;
        } else {
            throw new Error(`Unknown argument: ${argument}`);
        }
    }

    return options;
}

async function main() {
    try {
        const options = parseArguments(process.argv.slice(2));
        const config = new CatalogRequest(options);
        const explorer = new CatalogExplorer(config);

        explorer.on('inspectionStarted', schema => {
            process.stdout.write(`Inspecting schema: ${schema}\n`);
        });

        explorer.on('inspectionCompleted', report => {
            process.stdout.write(
                `Inspection completed: ${report.tables.length} objects\n`
            );
        });

        explorer.on('inspectionFailed', error => {
            process.stderr.write(`Inspection failed: ${error.message}\n`);
        });

        if (options.statistics) {
            const statistics = await explorer.databaseStatistics();
            console.log(JSON.stringify(statistics, null, 2));
            return;
        }

        if (options.indexesOnly) {
            const indexes = await explorer.indexReport();
            console.log(JSON.stringify(indexes, null, 2));
            return;
        }

        const report = await retry(() => explorer.inspect());
        validateReport(report);

        for (const table of report.tables) {
            console.log(`\n${table.name} (${table.typeName})`);
            console.log(`Owner: ${table.owner}`);
            console.log(`Estimated rows: ${table.estimated_rows}`);

            console.log('Columns:');
            for (const column of table.columns) {
                console.log(
                    `  ${column.name}: ${column.type}, ` +
                    `nullable=${column.nullable}`
                );
            }

            console.log('Indexes:');
            for (const index of table.indexes) {
                console.log(
                    `  ${index.name}, unique=${index.unique}, ` +
                    `valid=${index.valid}`
                );
            }

            console.log('Constraints:');
            for (const constraint of table.constraints) {
                console.log(
                    `  ${constraint.name}: ${constraint.definition}`
                );
            }
        }

        if (options.output) {
            await explorer.saveReport(report, options.output);
            console.log(`Report saved: ${path.resolve(options.output)}`);
        }

    } catch (error) {
        console.error(`ERROR: ${error.message}`);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = {
    CatalogRequest,
    CatalogExplorer,
    PsqlExecutor,
    sqlLiteral,
    buildCatalogQuery,
    validateReport,
    retry
};
