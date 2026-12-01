'use strict';

/**
 * PostgreSQL VACUUM and Maintenance.
 *
 * Event-driven maintenance model covering:
 * - MVCC tuple-version lifecycle
 * - Dead tuple accumulation
 * - Transaction visibility horizons
 * - VACUUM eligibility
 * - VACUUM ANALYZE
 * - Autovacuum thresholds
 * - Transaction ID freezing
 * - Maintenance scheduling and failure handling
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { EventEmitter } = require('node:events');
const { randomUUID } = require('node:crypto');

const TransactionStatus = Object.freeze({
    ACTIVE: 'ACTIVE',
    COMMITTED: 'COMMITTED',
    ABORTED: 'ABORTED'
});

const MaintenanceType = Object.freeze({
    VACUUM: 'VACUUM',
    ANALYZE: 'ANALYZE',
    VACUUM_ANALYZE: 'VACUUM_ANALYZE',
    FREEZE: 'FREEZE'
});

class MaintenanceError extends Error {}
class TransactionError extends Error {}
class ValidationError extends Error {}

function requireNonNegativeInteger(value, field) {
    if (!Number.isSafeInteger(value) || value < 0) {
        throw new ValidationError(`${field} must be a non-negative integer`);
    }
}

class Transaction {
    constructor(xid) {
        this.xid = xid;
        this.status = TransactionStatus.ACTIVE;
        this.startedAt = Date.now();
    }
}

class TupleVersion {
    constructor(key, value, xmin) {
        this.id = randomUUID();
        this.key = key;
        this.value = value;
        this.xmin = xmin;
        this.xmax = null;
        this.frozen = false;
        this.createdAt = Date.now();
    }
}

class MVCCStore extends EventEmitter {
    constructor() {
        super();

        this.nextXid = 1;
        this.transactions = new Map();
        this.tables = new Map();
        this.statistics = new Map();
    }

    createTable(name) {
        if (typeof name !== 'string' || !/^[a-z][a-z0-9_]*$/.test(name)) {
            throw new ValidationError('Invalid table name');
        }

        if (this.tables.has(name)) {
            throw new MaintenanceError(`Table ${name} already exists`);
        }

        this.tables.set(name, []);
        this.statistics.set(name, {
            liveTuples: 0,
            deadTuples: 0,
            modifications: 0,
            lastVacuum: null,
            lastAnalyze: null,
            frozenTuples: 0,
            analyzedColumns: new Map()
        });

        this.emit('tableCreated', { name });
    }

    begin() {
        const tx = new Transaction(this.nextXid++);
        this.transactions.set(tx.xid, tx);

        this.emit('transactionStarted', { xid: tx.xid });
        return tx;
    }

    assertActive(tx) {
        if (
            !(tx instanceof Transaction) ||
            this.transactions.get(tx.xid) !== tx ||
            tx.status !== TransactionStatus.ACTIVE
        ) {
            throw new TransactionError('Transaction is not active');
        }
    }

    commit(tx) {
        this.assertActive(tx);
        tx.status = TransactionStatus.COMMITTED;

        this.emit('transactionCommitted', { xid: tx.xid });
    }

    rollback(tx) {
        this.assertActive(tx);
        tx.status = TransactionStatus.ABORTED;

        this.emit('transactionAborted', { xid: tx.xid });
    }

    insert(tx, table, key, value) {
        this.assertActive(tx);

        const rows = this.tables.get(table);

        if (!rows) {
            throw new MaintenanceError(`Unknown table: ${table}`);
        }

        if (typeof key !== 'string' || key.length === 0) {
            throw new ValidationError('A non-empty key is required');
        }

        if (rows.some(
            row => row.key === key && row.xmax === null &&
                this.isCommitted(row.xmin)
        )) {
            // This simplified store enforces unique active keys.
            throw new MaintenanceError(`Duplicate key: ${key}`);
        }

        const row = new TupleVersion(key, value, tx.xid);
        rows.push(row);

        this.statistics.get(table).modifications++;
        this.emit('tupleInserted', { table, key, xid: tx.xid });

        return row.id;
    }

    isCommitted(xid) {
        return this.transactions.get(xid)?.status ===
            TransactionStatus.COMMITTED;
    }

    isAborted(xid) {
        return this.transactions.get(xid)?.status ===
            TransactionStatus.ABORTED;
    }

    getVisible(tx, table, key) {
        this.assertActive(tx);

        const rows = this.tables.get(table);

        if (!rows) {
            throw new MaintenanceError(`Unknown table: ${table}`);
        }

        const candidates = rows.filter(row => {
            if (row.key !== key || this.isAborted(row.xmin)) {
                return false;
            }

            const createdVisible =
                row.xmin === tx.xid || this.isCommitted(row.xmin);

            if (!createdVisible) return false;

            if (row.xmax === null) return true;

            if (row.xmax === tx.xid) return false;

            const deletion = this.transactions.get(row.xmax);

            return (
                !deletion ||
                deletion.status !== TransactionStatus.COMMITTED
            );
        });

        return candidates.at(-1) ?? null;
    }

    update(tx, table, key, newValue) {
        this.assertActive(tx);

        const current = this.getVisible(tx, table, key);

        if (!current) {
            throw new MaintenanceError(`Record ${key} does not exist`);
        }

        current.xmax = tx.xid;
        this.statistics.get(table).modifications++;

        const replacement = new TupleVersion(key, newValue, tx.xid);
        this.tables.get(table).push(replacement);

        this.emit('tupleUpdated', {
            table,
            key,
            xid: tx.xid
        });
    }

    delete(tx, table, key) {
        this.assertActive(tx);

        const current = this.getVisible(tx, table, key);

        if (!current) {
            throw new MaintenanceError(`Record ${key} does not exist`);
        }

        current.xmax = tx.xid;
        this.statistics.get(table).modifications++;

        this.emit('tupleDeleted', {
            table,
            key,
            xid: tx.xid
        });
    }

    oldestActiveXid() {
        const active = [...this.transactions.values()]
            .filter(tx => tx.status === TransactionStatus.ACTIVE)
            .map(tx => tx.xid);

        return active.length ? Math.min(...active) : this.nextXid;
    }

    async maintenance(table, type = MaintenanceType.VACUUM_ANALYZE) {
        const rows = this.tables.get(table);
        const stats = this.statistics.get(table);

        if (!rows || !stats) {
            throw new MaintenanceError(`Unknown table: ${table}`);
        }

        if (!Object.values(MaintenanceType).includes(type)) {
            throw new ValidationError('Unsupported maintenance type');
        }

        const start = performance.now();
        const oldestXid = this.oldestActiveXid();

        let removed = 0;
        let retainedDead = 0;
        let frozen = 0;
        let scanned = 0;

        if (
            type === MaintenanceType.VACUUM ||
            type === MaintenanceType.VACUUM_ANALYZE ||
            type === MaintenanceType.FREEZE
        ) {
            const survivors = [];

            for (const row of rows) {
                scanned++;

                if (this.isAborted(row.xmin)) {
                    removed++;
                    continue;
                }

                const deletion = row.xmax === null
                    ? null
                    : this.transactions.get(row.xmax);

                const reclaimable = (
                    deletion?.status === TransactionStatus.COMMITTED &&
                    row.xmax < oldestXid
                );

                if (reclaimable) {
                    removed++;
                    continue;
                }

                if (
                    type === MaintenanceType.FREEZE ||
                    type === MaintenanceType.VACUUM ||
                    type === MaintenanceType.VACUUM_ANALYZE
                ) {
                    if (
                        this.isCommitted(row.xmin) &&
                        this.nextXid - row.xmin >= 50 &&
                        !row.frozen
                    ) {
                        row.frozen = true;
                        frozen++;
                    }
                }

                if (row.xmax !== null) retainedDead++;
                survivors.push(row);
            }

            this.tables.set(table, survivors);
            stats.lastVacuum = new Date().toISOString();
            stats.liveTuples = survivors.filter(
                row => row.xmax === null
            ).length;
            stats.deadTuples = retainedDead;
            stats.frozenTuples = survivors.filter(
                row => row.frozen
            ).length;
        }

        let analysis = null;

        if (
            type === MaintenanceType.ANALYZE ||
            type === MaintenanceType.VACUUM_ANALYZE
        ) {
            analysis = this.analyze(table);
        }

        const report = {
            operation: type,
            table,
            scanned,
            removed,
            retainedDead,
            frozen,
            analysis,
            elapsedMilliseconds: Number(
                (performance.now() - start).toFixed(3)
            )
        };

        this.emit('maintenanceCompleted', report);
        return report;
    }

    analyze(table) {
        const rows = this.tables.get(table);
        const stats = this.statistics.get(table);

        if (!rows || !stats) {
            throw new MaintenanceError(`Unknown table: ${table}`);
        }

        const live = rows.filter(
            row => row.xmax === null && this.isCommitted(row.xmin)
        );

        const frequency = new Map();

        for (const row of live) {
            const value = String(row.value);
            frequency.set(value, (frequency.get(value) ?? 0) + 1);
        }

        const numericValues = live
            .map(row => row.value)
            .filter(value => typeof value === 'number' && Number.isFinite(value));

        const average = numericValues.length
            ? numericValues.reduce((sum, value) => sum + value, 0) /
                numericValues.length
            : null;

        stats.liveTuples = live.length;
        stats.deadTuples = rows.filter(
            row => row.xmax !== null
        ).length;
        stats.modifications = 0;
        stats.lastAnalyze = new Date().toISOString();

        stats.analyzedColumns.set('value', {
            distinctValues: frequency.size,
            average,
            frequencies: Object.fromEntries(frequency)
        });

        return {
            liveTuples: live.length,
            deadTuples: stats.deadTuples,
            distinctValues: frequency.size,
            average
        };
    }

    health(table) {
        const stats = this.statistics.get(table);

        if (!stats) {
            throw new MaintenanceError(`Unknown table: ${table}`);
        }

        const total = stats.liveTuples + stats.deadTuples;

        return {
            table,
            ...stats,
            deadTupleRatio: total
                ? Number((stats.deadTuples / total).toFixed(4))
                : 0
        };
    }
}

class AutovacuumPolicy {
    constructor({
        vacuumThreshold = 50,
        vacuumScaleFactor = 0.20,
        analyzeThreshold = 50,
        analyzeScaleFactor = 0.10,
        insertThreshold = 1000,
        insertScaleFactor = 0.20
    } = {}) {
        for (const [name, value] of Object.entries({
            vacuumThreshold,
            analyzeThreshold,
            insertThreshold
        })) {
            requireNonNegativeInteger(value, name);
        }

        for (const [name, value] of Object.entries({
            vacuumScaleFactor,
            analyzeScaleFactor,
            insertScaleFactor
        })) {
            if (!Number.isFinite(value) || value < 0 || value > 1) {
                throw new ValidationError(`${name} must be between 0 and 1`);
            }
        }

        Object.assign(this, {
            vacuumThreshold,
            vacuumScaleFactor,
            analyzeThreshold,
            analyzeScaleFactor,
            insertThreshold,
            insertScaleFactor
        });
    }

    evaluate({
        liveTuples,
        deadTuples,
        modifications,
        inserts = 0
    }) {
        for (const [name, value] of Object.entries({
            liveTuples,
            deadTuples,
            modifications,
            inserts
        })) {
            requireNonNegativeInteger(value, name);
        }

        const vacuumLimit =
            this.vacuumThreshold +
            this.vacuumScaleFactor * liveTuples;

        const analyzeLimit =
            this.analyzeThreshold +
            this.analyzeScaleFactor * liveTuples;

        const insertLimit =
            this.insertThreshold +
            this.insertScaleFactor * liveTuples;

        return {
            vacuumDue: deadTuples > vacuumLimit,
            analyzeDue: modifications > analyzeLimit,
            insertVacuumDue: inserts > insertLimit,
            thresholds: {
                vacuumLimit,
                analyzeLimit,
                insertLimit
            }
        };
    }
}

class MaintenanceCoordinator extends EventEmitter {
    constructor(store, policy) {
        super();
        this.store = store;
        this.policy = policy;
        this.running = new Set();
    }

    async run(table, type) {
        // Prevent duplicate concurrent maintenance of the same table
        // in this coordinator.
        if (this.running.has(table)) {
            throw new MaintenanceError(
                `Maintenance already running for ${table}`
            );
        }

        this.running.add(table);

        try {
            const report = await this.store.maintenance(table, type);
            this.emit('completed', report);
            return report;
        } catch (error) {
            this.emit('failed', {
                table,
                message: error.message
            });
            throw error;
        } finally {
            this.running.delete(table);
        }
    }

    async schedule(table, metrics) {
        const decision = this.policy.evaluate(metrics);

        if (decision.vacuumDue || decision.insertVacuumDue) {
            return this.run(
                table,
                decision.vacuumDue
                    ? MaintenanceType.VACUUM_ANALYZE
                    : MaintenanceType.VACUUM
            );
        }

        if (decision.analyzeDue) {
            return this.run(table, MaintenanceType.ANALYZE);
        }

        return {
            table,
            operation: 'NONE',
            decision
        };
    }
}

async function main() {
    const store = new MVCCStore();

    store.on('maintenanceCompleted', report => {
        console.log('[EVENT] Maintenance completed:', report.operation);
    });

    store.on('tupleUpdated', event => {
        console.log('[EVENT] Tuple updated:', event.key);
    });

    store.createTable('orders');

    const initial = store.begin();

    for (let i = 1; i <= 40; i++) {
        store.insert(initial, 'orders', `ORD-${i}`, i * 250);
    }

    store.commit(initial);

    // An active reader prevents reclamation of older tuple versions.
    const reader = store.begin();

    const writer = store.begin();

    for (let i = 1; i <= 20; i++) {
        store.update(writer, 'orders', `ORD-${i}`, i * 300);
    }

    store.commit(writer);

    const visible = store.getVisible(reader, 'orders', 'ORD-1');

    console.log('\nOld reader sees:', visible.value);

    const coordinator = new MaintenanceCoordinator(
        store,
        new AutovacuumPolicy({
            vacuumThreshold: 5,
            vacuumScaleFactor: 0.20,
            analyzeThreshold: 5,
            analyzeScaleFactor: 0.10
        })
    );

    console.log('\nFirst maintenance run:');

    const first = await coordinator.run(
        'orders',
        MaintenanceType.VACUUM_ANALYZE
    );

    console.log(first);

    // Closing the reader advances the reclamation horizon.
    store.commit(reader);

    console.log('\nSecond maintenance run:');

    const second = await coordinator.run(
        'orders',
        MaintenanceType.VACUUM_ANALYZE
    );

    console.log(second);

    const aborted = store.begin();
    store.insert(aborted, 'orders', 'ORD-ABORTED', 99999);
    store.rollback(aborted);

    console.log('\nRollback cleanup:');

    console.log(
        await coordinator.run('orders', MaintenanceType.FREEZE)
    );

    console.log('\nAutovacuum policy evaluation:');

    console.log(
        await coordinator.schedule('orders', {
            liveTuples: 1000,
            deadTuples: 300,
            modifications: 250,
            inserts: 1500
        })
    );

    console.log('\nTable health:');
    console.log(store.health('orders'));

    try {
        store.commit(aborted);
    } catch (error) {
        console.log('\nExpected failure:', error.message);
    }
}

main().catch(error => {
    console.error('Application failure:', error.message);
    process.exitCode = 1;
});
