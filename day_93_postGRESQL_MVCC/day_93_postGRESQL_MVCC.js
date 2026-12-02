'use strict';

/*
 * PostgreSQL MVCC: Event-driven concurrency model
 *
 * Demonstrates:
 * - Transaction identifiers
 * - Immutable snapshots
 * - Tuple version chains
 * - Visibility evaluation
 * - Asynchronous transaction execution
 * - Optimistic write conflict detection
 * - Commit and rollback
 * - Read Committed and Repeatable Read
 * - Version garbage collection
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');

const Isolation = Object.freeze({
    READ_COMMITTED: 'READ COMMITTED',
    REPEATABLE_READ: 'REPEATABLE READ',
});

const Status = Object.freeze({
    ACTIVE: 'ACTIVE',
    COMMITTED: 'COMMITTED',
    ABORTED: 'ABORTED',
});

class MVCCError extends Error {}
class WriteConflictError extends MVCCError {}
class TransactionStateError extends MVCCError {}

class EventBus extends EventEmitter {
    publish(event, payload) {
        this.emit(event, Object.freeze({ ...payload }));
    }
}

class Snapshot {
    constructor(owner, active, nextXid) {
        this.owner = owner;
        this.xmin = active.length
            ? Math.min(...active)
            : nextXid;
        this.xmax = nextXid;
        this.active = new Set(active);
        Object.freeze(this);
    }

    sees(xid) {
        if (xid === this.owner) return true;
        if (xid < this.xmin || xid >= this.xmax) return false;
        return !this.active.has(xid);
    }
}

class VersionedTable {
    constructor(events) {
        this.rows = new Map();
        this.events = events;
        this.nextVersion = 1;
    }

    versions(key) {
        return this.rows.get(key) ?? [];
    }

    append(key, data, xid) {
        const version = {
            id: this.nextVersion++,
            key,
            data: structuredClone(data),
            xmin: xid,
            xmax: null,
        };

        if (!this.rows.has(key)) {
            this.rows.set(key, []);
        }

        this.rows.get(key).push(version);

        this.events.publish('tuple.created', {
            xid,
            key,
            versionId: version.id,
        });

        return version;
    }

    visible(key, snapshot, status) {
        const chain = this.versions(key);

        for (let i = chain.length - 1; i >= 0; i--) {
            const version = chain[i];

            const inserted = (
                version.xmin === snapshot.owner ||
                (
                    status(version.xmin) === Status.COMMITTED &&
                    snapshot.sees(version.xmin)
                )
            );

            if (!inserted) continue;

            if (version.xmax === null) return version;

            const deleted = (
                version.xmax === snapshot.owner ||
                (
                    status(version.xmax) === Status.COMMITTED &&
                    snapshot.sees(version.xmax)
                )
            );

            if (!deleted) return version;
        }

        return null;
    }

    collect(horizon, status) {
        let removed = 0;

        for (const [key, chain] of this.rows) {
            const retained = chain.filter(version => {
                const abortedInsert =
                    status(version.xmin) === Status.ABORTED;

                const committedDelete =
                    version.xmax !== null &&
                    version.xmax < horizon &&
                    status(version.xmax) === Status.COMMITTED;

                if (abortedInsert || committedDelete) {
                    removed++;
                    return false;
                }

                return true;
            });

            if (retained.length) {
                this.rows.set(key, retained);
            } else {
                this.rows.delete(key);
            }
        }

        return removed;
    }
}

class Transaction {
    constructor(database, xid, isolation) {
        this.database = database;
        this.xid = xid;
        this.isolation = isolation;
        this.snapshot = database.snapshot(xid);
        this.status = Status.ACTIVE;
        this.writeKeys = new Set();
        this.originalVersions = new Map();
    }

    ensureActive() {
        if (this.status !== Status.ACTIVE) {
            throw new TransactionStateError(
                `Transaction ${this.xid} is ${this.status}`
            );
        }
    }

    getSnapshot() {
        this.ensureActive();

        return this.isolation === Isolation.READ_COMMITTED
            ? this.database.snapshot(this.xid)
            : this.snapshot;
    }

    get(key) {
        const version = this.database.table.visible(
            key,
            this.getSnapshot(),
            xid => this.database.statusOf(xid)
        );

        if (!version) return null;

        return structuredClone(version.data);
    }

    insert(key, data) {
        this.ensureActive();

        if (
            key === null ||
            key === undefined ||
            typeof key !== 'string' ||
            !key.trim()
        ) {
            throw new TypeError('Key must be a nonempty string.');
        }

        if (!data || typeof data !== 'object' || Array.isArray(data)) {
            throw new TypeError('Record must be a plain object.');
        }

        if (this.get(key) !== null) {
            throw new MVCCError(`Duplicate key: ${key}`);
        }

        this.database.table.append(key, data, this.xid);
        this.writeKeys.add(key);
        this.originalVersions.set(key, null);
    }

    update(key, changes) {
        this.ensureActive();

        if (!changes || Object.keys(changes).length === 0) {
            throw new TypeError('Update must contain changes.');
        }

        const snapshot = this.getSnapshot();
        const old = this.database.table.visible(
            key,
            snapshot,
            xid => this.database.statusOf(xid)
        );

        if (!old) {
            throw new MVCCError(`Missing key: ${key}`);
        }

        if (
            old.xmax !== null &&
            old.xmax !== this.xid
        ) {
            throw new WriteConflictError(
                `Version ${old.id} already has an updater.`
            );
        }

        if (!this.originalVersions.has(key)) {
            this.originalVersions.set(key, old.id);
        }

        old.xmax = this.xid;

        this.database.table.append(
            key,
            { ...old.data, ...structuredClone(changes) },
            this.xid
        );

        this.writeKeys.add(key);
    }

    delete(key) {
        this.ensureActive();

        const snapshot = this.getSnapshot();
        const old = this.database.table.visible(
            key,
            snapshot,
            xid => this.database.statusOf(xid)
        );

        if (!old) return false;

        if (
            old.xmax !== null &&
            old.xmax !== this.xid
        ) {
            throw new WriteConflictError('Tuple already modified.');
        }

        if (!this.originalVersions.has(key)) {
            this.originalVersions.set(key, old.id);
        }

        old.xmax = this.xid;
        this.writeKeys.add(key);

        return true;
    }

    commit() {
        this.ensureActive();

        try {
            for (const key of this.writeKeys) {
                const expected = this.originalVersions.get(key);

                if (expected === null) {
                    continue;
                }

                const chain = this.database.table.versions(key);

                const original = chain.find(v => v.id === expected);

                if (!original || original.xmax !== this.xid) {
                    throw new WriteConflictError(
                        `Concurrent update detected for ${key}`
                    );
                }

                if (
                    original.xmin !== this.xid &&
                    this.database.statusOf(original.xmin) !== Status.COMMITTED
                ) {
                    throw new WriteConflictError(
                        `Original version of ${key} is not committed`
                    );
                }
            }

            this.database.finish(this, Status.COMMITTED);
        } catch (error) {
            this.database.finish(this, Status.ABORTED);
            throw error;
        }
    }

    rollback() {
        this.ensureActive();
        this.database.finish(this, Status.ABORTED);
    }
}

class MVCCDatabase {
    constructor() {
        this.nextXid = 1;
        this.status = new Map();
        this.active = new Map();
        this.events = new EventBus();
        this.table = new VersionedTable(this.events);
    }

    statusOf(xid) {
        return this.status.get(xid);
    }

    snapshot(owner) {
        return new Snapshot(
            owner,
            [...this.active.keys()],
            this.nextXid
        );
    }

    begin(isolation = Isolation.READ_COMMITTED) {
        if (!Object.values(Isolation).includes(isolation)) {
            throw new TypeError('Unsupported isolation level.');
        }

        const xid = this.nextXid++;

        this.status.set(xid, Status.ACTIVE);

        const tx = new Transaction(this, xid, isolation);
        this.active.set(xid, tx);

        this.events.publish('transaction.begin', {
            xid,
            isolation,
        });

        return tx;
    }

    finish(tx, state) {
        if (tx.status !== Status.ACTIVE) {
            throw new TransactionStateError('Transaction already finished.');
        }

        tx.status = state;
        this.status.set(tx.xid, state);
        this.active.delete(tx.xid);

        this.events.publish('transaction.finish', {
            xid: tx.xid,
            state,
        });
    }

    vacuum() {
        const horizon = this.active.size
            ? Math.min(...this.active.keys())
            : this.nextXid;

        const removed = this.table.collect(
            horizon,
            xid => this.statusOf(xid)
        );

        this.events.publish('vacuum.complete', {
            horizon,
            removed,
        });

        return removed;
    }
}

async function main() {
    const db = new MVCCDatabase();

    db.events.on('transaction.finish', event => {
        console.log(
            `[EVENT] Transaction ${event.xid}: ${event.state}`
        );
    });

    db.events.on('vacuum.complete', event => {
        console.log(
            `[VACUUM] horizon=${event.horizon}, removed=${event.removed}`
        );
    });

    // Initial insertion.
    const seed = db.begin();
    seed.insert('account-1', {
        owner: 'Alice',
        balance: 5000,
    });
    seed.commit();

    // Snapshot remains stable under Repeatable Read.
    const reader = db.begin(Isolation.REPEATABLE_READ);

    assert.equal(reader.get('account-1').balance, 5000);

    const writer = db.begin();
    writer.update('account-1', { balance: 7500 });
    writer.commit();

    assert.equal(reader.get('account-1').balance, 5000);

    reader.commit();

    // A new transaction sees the latest committed version.
    const current = db.begin();
    assert.equal(current.get('account-1').balance, 7500);
    current.commit();

    // Read Committed refreshes the snapshot on each statement.
    const rc = db.begin(Isolation.READ_COMMITTED);
    assert.equal(rc.get('account-1').balance, 7500);

    const secondWriter = db.begin();
    secondWriter.update('account-1', { balance: 9000 });
    secondWriter.commit();

    assert.equal(rc.get('account-1').balance, 9000);
    rc.commit();

    // Aborted transaction must not expose its insertion.
    const failed = db.begin();
    failed.insert('temporary', { value: 100 });
    failed.rollback();

    const verify = db.begin();
    assert.equal(verify.get('temporary'), null);
    verify.commit();

    // Deletion is represented by xmax.
    const deletion = db.begin();
    deletion.delete('account-1');
    deletion.commit();

    const finalReader = db.begin();
    assert.equal(finalReader.get('account-1'), null);
    finalReader.commit();

    console.log('\nPhysical version chains:');

    for (const [key, versions] of db.table.rows) {
        console.log(key, versions);
    }

    console.log('\nVacuum execution:');
    db.vacuum();

    console.log('\nAll JavaScript MVCC assertions passed.');
}

main().catch(error => {
    console.error('[FATAL]', error.message);
    process.exitCode = 1;
});
