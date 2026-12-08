'use strict';

/*
 * Database Trigger Engine
 *
 * Node.js implementation of:
 * BEFORE triggers
 * AFTER triggers
 * INSTEAD OF triggers
 * Trigger functions
 * Event-driven execution
 * Transaction rollback
 * Trigger ordering
 * Failure isolation
 * Concurrent request serialization
 *
 * Run:
 * node database_triggers.js
 */

const { randomUUID } = require('node:crypto');
const { performance } = require('node:perf_hooks');

class TriggerError extends Error {
    constructor(message, code = 'TRIGGER_ERROR') {
        super(message);
        this.name = 'TriggerError';
        this.code = code;
    }
}

const EventType = Object.freeze({
    INSERT: 'INSERT',
    UPDATE: 'UPDATE',
    DELETE: 'DELETE'
});

const TriggerTiming = Object.freeze({
    BEFORE: 'BEFORE',
    AFTER: 'AFTER',
    INSTEAD_OF: 'INSTEAD_OF'
});

const clone = value => structuredClone(value);

function validateProduct(product) {
    if (!product || typeof product !== 'object') {
        throw new TriggerError('Product must be an object');
    }

    if (!Number.isInteger(product.id) || product.id <= 0) {
        throw new TriggerError('Product ID must be a positive integer');
    }

    if (
        typeof product.name !== 'string' ||
        product.name.trim().length === 0
    ) {
        throw new TriggerError('Product name cannot be empty');
    }

    if (
        typeof product.price !== 'number' ||
        !Number.isFinite(product.price) ||
        product.price <= 0
    ) {
        throw new TriggerError('Price must be a positive finite number');
    }

    if (
        !Number.isInteger(product.quantity) ||
        product.quantity < 0
    ) {
        throw new TriggerError('Quantity must be a non-negative integer');
    }

    if (product.name.length > 120) {
        throw new TriggerError('Product name exceeds 120 characters');
    }
}

class Trigger {
    constructor({
        name,
        event,
        timing,
        priority = 100,
        condition = () => true,
        execute
    }) {
        if (!name || typeof name !== 'string') {
            throw new TypeError('Trigger name is required');
        }

        if (!Object.values(EventType).includes(event)) {
            throw new TypeError('Unsupported trigger event');
        }

        if (!Object.values(TriggerTiming).includes(timing)) {
            throw new TypeError('Unsupported trigger timing');
        }

        if (typeof execute !== 'function') {
            throw new TypeError('Trigger execution function is required');
        }

        if (typeof condition !== 'function') {
            throw new TypeError('Trigger condition must be a function');
        }

        this.name = name;
        this.event = event;
        this.timing = timing;
        this.priority = priority;
        this.condition = condition;
        this.execute = execute;
    }
}

class TriggerRegistry {
    constructor() {
        this.triggers = [];
        this.names = new Set();
    }

    register(trigger) {
        if (!(trigger instanceof Trigger)) {
            throw new TypeError('Expected a Trigger instance');
        }

        if (this.names.has(trigger.name)) {
            throw new TriggerError(
                `Duplicate trigger: ${trigger.name}`
            );
        }

        this.names.add(trigger.name);
        this.triggers.push(trigger);

        this.triggers.sort(
            (a, b) => a.priority - b.priority ||
                a.name.localeCompare(b.name)
        );
    }

    find(event, timing) {
        return this.triggers.filter(
            trigger =>
                trigger.event === event &&
                trigger.timing === timing
        );
    }
}

class Transaction {
    constructor(database) {
        this.database = database;
        this.products = clone(database.products);
        this.audit = clone(database.audit);
        this.events = clone(database.events);
        this.committed = false;
    }

    commit() {
        if (this.committed) {
            throw new TriggerError('Transaction already committed');
        }

        this.database.products = this.products;
        this.database.audit = this.audit;
        this.database.events = this.events;
        this.committed = true;
    }

    rollback() {
        this.committed = false;
    }
}

class TriggerDatabase {
    constructor() {
        this.products = new Map();
        this.audit = [];
        this.events = [];
        this.registry = new TriggerRegistry();

        // Serializes mutations to prevent lost updates.
        this.queue = Promise.resolve();

        this.configureTriggers();
    }

    configureTriggers() {
        this.registry.register(new Trigger({
            name: 'validate_product',
            event: EventType.INSERT,
            timing: TriggerTiming.BEFORE,
            priority: 10,
            execute: async context => {
                validateProduct(context.newRecord);

                context.newRecord.name =
                    context.newRecord.name.trim();

                context.newRecord.createdAt =
                    new Date().toISOString();
            }
        }));

        this.registry.register(new Trigger({
            name: 'validate_product_update',
            event: EventType.UPDATE,
            timing: TriggerTiming.BEFORE,
            priority: 10,
            execute: async context => {
                validateProduct(context.newRecord);

                context.newRecord.name =
                    context.newRecord.name.trim();

                context.newRecord.updatedAt =
                    new Date().toISOString();
            }
        }));

        this.registry.register(new Trigger({
            name: 'audit_insert',
            event: EventType.INSERT,
            timing: TriggerTiming.AFTER,
            execute: async context => {
                context.transaction.audit.push({
                    id: randomUUID(),
                    operation: 'INSERT',
                    productId: context.newRecord.id,
                    oldRecord: null,
                    newRecord: clone(context.newRecord),
                    timestamp: new Date().toISOString()
                });
            }
        }));

        this.registry.register(new Trigger({
            name: 'audit_update',
            event: EventType.UPDATE,
            timing: TriggerTiming.AFTER,
            execute: async context => {
                context.transaction.audit.push({
                    id: randomUUID(),
                    operation: 'UPDATE',
                    productId: context.newRecord.id,
                    oldRecord: clone(context.oldRecord),
                    newRecord: clone(context.newRecord),
                    timestamp: new Date().toISOString()
                });
            }
        }));

        this.registry.register(new Trigger({
            name: 'audit_delete',
            event: EventType.DELETE,
            timing: TriggerTiming.AFTER,
            execute: async context => {
                context.transaction.audit.push({
                    id: randomUUID(),
                    operation: 'DELETE',
                    productId: context.oldRecord.id,
                    oldRecord: clone(context.oldRecord),
                    newRecord: null,
                    timestamp: new Date().toISOString()
                });
            }
        }));

        // A logical view exposes a restricted product interface.
        this.registry.register(new Trigger({
            name: 'catalog_insert',
            event: EventType.INSERT,
            timing: TriggerTiming.INSTEAD_OF,
            execute: async context => {
                const product = clone(context.newRecord);
                validateProduct(product);

                if (context.transaction.products.has(product.id)) {
                    throw new TriggerError('Duplicate product ID');
                }

                product.name = product.name.trim();
                product.createdAt = new Date().toISOString();

                context.transaction.products.set(
                    product.id,
                    product
                );

                context.redirected = true;
                context.newRecord = product;
            }
        }));

        this.registry.register(new Trigger({
            name: 'catalog_update',
            event: EventType.UPDATE,
            timing: TriggerTiming.INSTEAD_OF,
            execute: async context => {
                const existing = context.transaction.products.get(
                    context.oldRecord.id
                );

                if (!existing) {
                    throw new TriggerError('Product not found');
                }

                const updated = {
                    ...existing,
                    ...context.newRecord,
                    id: existing.id,
                    updatedAt: new Date().toISOString()
                };

                validateProduct(updated);

                context.transaction.products.set(
                    existing.id,
                    updated
                );

                context.redirected = true;
                context.newRecord = updated;
            }
        }));

        this.registry.register(new Trigger({
            name: 'catalog_delete',
            event: EventType.DELETE,
            timing: TriggerTiming.INSTEAD_OF,
            execute: async context => {
                context.transaction.products.delete(
                    context.oldRecord.id
                );

                context.redirected = true;
            }
        }));
    }

    async executeTriggers(event, timing, context) {
        const triggers = this.registry.find(event, timing);

        for (const trigger of triggers) {
            if (!trigger.condition(context)) {
                continue;
            }

            await trigger.execute(context);

            context.transaction.events.push({
                trigger: trigger.name,
                event,
                timing,
                timestamp: new Date().toISOString()
            });
        }
    }

    async executeOperation(event, timingMode, transaction, data) {
        const context = {
            event,
            timingMode,
            transaction,
            oldRecord: data.oldRecord
                ? clone(data.oldRecord)
                : null,
            newRecord: data.newRecord
                ? clone(data.newRecord)
                : null,
            redirected: false
        };

        const viewMode = timingMode === 'VIEW';

        if (viewMode) {
            await this.executeTriggers(
                event,
                TriggerTiming.INSTEAD_OF,
                context
            );
        } else {
            await this.executeTriggers(
                event,
                TriggerTiming.BEFORE,
                context
            );

            if (event === EventType.INSERT) {
                const product = clone(context.newRecord);

                if (transaction.products.has(product.id)) {
                    throw new TriggerError('Duplicate product ID');
                }

                transaction.products.set(product.id, product);
            }

            if (event === EventType.UPDATE) {
                const product = clone(context.newRecord);

                if (!transaction.products.has(product.id)) {
                    throw new TriggerError('Product not found');
                }

                transaction.products.set(product.id, product);
            }

            if (event === EventType.DELETE) {
                transaction.products.delete(
                    context.oldRecord.id
                );
            }
        }

        if (viewMode && !context.redirected) {
            throw new TriggerError(
                'INSTEAD OF trigger did not perform the operation'
            );
        }

        if (event === EventType.INSERT || event === EventType.UPDATE) {
            context.newRecord = transaction.products.get(
                context.newRecord.id
            ) || context.newRecord;
        }

        await this.executeTriggers(
            event,
            TriggerTiming.AFTER,
            context
        );

        return context;
    }

    async runExclusive(operation) {
        const result = this.queue.then(operation);

        this.queue = result.catch(() => undefined);

        return result;
    }

    async insert(product) {
        return this.runExclusive(async () => {
            const transaction = new Transaction(this);

            try {
                await this.executeOperation(
                    EventType.INSERT,
                    'TABLE',
                    transaction,
                    { newRecord: product }
                );

                transaction.commit();
                return this.getProduct(product.id);

            } catch (error) {
                transaction.rollback();
                throw error;
            }
        });
    }

    async update(id, changes) {
        return this.runExclusive(async () => {
            const transaction = new Transaction(this);

            try {
                const oldRecord = transaction.products.get(id);

                if (!oldRecord) {
                    throw new TriggerError('Product not found');
                }

                const newRecord = {
                    ...oldRecord,
                    ...changes,
                    id
                };

                await this.executeOperation(
                    EventType.UPDATE,
                    'TABLE',
                    transaction,
                    { oldRecord, newRecord }
                );

                transaction.commit();

                return this.getProduct(id);

            } catch (error) {
                transaction.rollback();
                throw error;
            }
        });
    }

    async insertThroughView(product) {
        return this.runExclusive(async () => {
            const transaction = new Transaction(this);

            try {
                await this.executeOperation(
                    EventType.INSERT,
                    'VIEW',
                    transaction,
                    { newRecord: product }
                );

                transaction.commit();
                return this.getProduct(product.id);

            } catch (error) {
                transaction.rollback();
                throw error;
            }
        });
    }

    async updateThroughView(id, changes) {
        return this.runExclusive(async () => {
            const transaction = new Transaction(this);

            try {
                const oldRecord = transaction.products.get(id);

                if (!oldRecord) {
                    throw new TriggerError('Product not found');
                }

                await this.executeOperation(
                    EventType.UPDATE,
                    'VIEW',
                    transaction,
                    {
                        oldRecord,
                        newRecord: { ...oldRecord, ...changes, id }
                    }
                );

                transaction.commit();
                return this.getProduct(id);

            } catch (error) {
                transaction.rollback();
                throw error;
            }
        });
    }

    async deleteThroughView(id) {
        return this.runExclusive(async () => {
            const transaction = new Transaction(this);

            try {
                const oldRecord = transaction.products.get(id);

                if (!oldRecord) {
                    throw new TriggerError('Product not found');
                }

                await this.executeOperation(
                    EventType.DELETE,
                    'VIEW',
                    transaction,
                    { oldRecord }
                );

                transaction.commit();

            } catch (error) {
                transaction.rollback();
                throw error;
            }
        });
    }

    getProduct(id) {
        const product = this.products.get(id);
        return product ? clone(product) : null;
    }

    getReport() {
        const counts = new Map();

        for (const record of this.audit) {
            counts.set(
                record.operation,
                (counts.get(record.operation) || 0) + 1
            );
        }

        return Object.fromEntries(counts);
    }
}

async function main() {
    const database = new TriggerDatabase();

    const start = performance.now();

    await database.insert({
        id: 1,
        name: 'Enterprise Server',
        price: 125000,
        quantity: 10
    });

    await database.update(1, {
        price: 130000,
        quantity: 8
    });

    await database.insertThroughView({
        id: 2,
        name: 'Network Router',
        price: 35000,
        quantity: 15
    });

    await database.updateThroughView(2, {
        name: 'Enterprise Network Router',
        price: 39000,
        quantity: 12
    });

    await database.deleteThroughView(2);

    // Concurrent calls are serialized by the mutation queue.
    await Promise.all([
        database.insert({
            id: 3,
            name: 'Storage Device A',
            price: 10000,
            quantity: 20
        }),
        database.insert({
            id: 4,
            name: 'Storage Device B',
            price: 15000,
            quantity: 25
        })
    ]);

    const previousAuditCount = database.audit.length;

    try {
        await database.insert({
            id: 5,
            name: 'Invalid Device',
            price: -500,
            quantity: 10
        });
    } catch (error) {
        console.log('Expected rejection:', error.message);
    }

    if (database.audit.length !== previousAuditCount) {
        throw new Error('Failed transaction changed audit records');
    }

    try {
        await database.insert({
            id: 3,
            name: 'Duplicate Device',
            price: 1000,
            quantity: 2
        });
    } catch (error) {
        console.log('Duplicate rejected:', error.message);
    }

    try {
        await database.update(999, { price: 100 });
    } catch (error) {
        console.log('Missing record rejected:', error.message);
    }

    console.log('\nPRODUCTS');

    console.table([...database.products.values()]);

    console.log('\nAUDIT');

    console.table(database.audit.map(record => ({
        operation: record.operation,
        productId: record.productId,
        timestamp: record.timestamp
    })));

    console.log('\nTRIGGER EXECUTION EVENTS');

    console.table(database.events);

    console.log('\nOPERATION REPORT');

    console.log(database.getReport());

    console.log(
        '\nExecution time:',
        (performance.now() - start).toFixed(2),
        'ms'
    );

    console.log('\nAll trigger demonstrations completed.');
}

main().catch(error => {
    console.error('Application failure:', error);
    process.exitCode = 1;
});
