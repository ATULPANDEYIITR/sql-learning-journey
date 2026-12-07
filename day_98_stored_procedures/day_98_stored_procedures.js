'use strict';

/**
 * Stored Procedure Execution and Workflow Engine.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 *
 * Demonstrates:
 * - Procedural database-operation modeling.
 * - Promise-based procedure execution.
 * - Transaction snapshots and rollback.
 * - Event-driven procedure monitoring.
 * - Inventory reservation and shipment.
 * - Idempotency keys.
 * - Procedure permissions and execution policies.
 * - Validation and failure handling.
 */

const { EventEmitter } = require('node:events');
const crypto = require('node:crypto');

const OrderStatus = Object.freeze({
    PENDING: 'PENDING',
    RESERVED: 'RESERVED',
    SHIPPED: 'SHIPPED',
    CANCELLED: 'CANCELLED'
});

class ProcedureError extends Error {
    constructor(message, code = 'PROCEDURE_ERROR') {
        super(message);
        this.name = 'ProcedureError';
        this.code = code;
    }
}

class ValidationError extends ProcedureError {
    constructor(message) {
        super(message, 'VALIDATION_ERROR');
    }
}

class InventoryError extends ProcedureError {
    constructor(message) {
        super(message, 'INSUFFICIENT_INVENTORY');
    }
}

class StateError extends ProcedureError {
    constructor(message) {
        super(message, 'INVALID_STATE');
    }
}

class AuthorizationError extends ProcedureError {
    constructor(message) {
        super(message, 'ACCESS_DENIED');
    }
}

class AsyncMutex {
    constructor() {
        this.locked = false;
        this.waiters = [];
    }

    async acquire() {
        if (!this.locked) {
            this.locked = true;
            return this.releaseFunction();
        }

        return new Promise(resolve => {
            this.waiters.push(resolve);
        });
    }

    releaseFunction() {
        let released = false;

        return () => {
            if (released) {
                throw new Error('Mutex released more than once.');
            }

            released = true;

            const next = this.waiters.shift();

            if (next) {
                next(this.releaseFunction());
            } else {
                this.locked = false;
            }
        };
    }
}

class EventBus extends EventEmitter {
    publish(eventName, payload) {
        this.emit(eventName, Object.freeze({
            ...payload,
            timestamp: new Date().toISOString()
        }));
    }
}

class DatabaseState {
    constructor() {
        this.products = new Map();
        this.orders = new Map();
        this.orderItems = new Map();
        this.movements = [];
        this.audit = [];
        this.idempotency = new Map();
        this.nextOrderId = 1;
    }

    snapshot() {
        return structuredClone({
            products: this.products,
            orders: this.orders,
            orderItems: this.orderItems,
            movements: this.movements,
            audit: this.audit,
            idempotency: this.idempotency,
            nextOrderId: this.nextOrderId
        });
    }

    restore(snapshot) {
        this.products = snapshot.products;
        this.orders = snapshot.orders;
        this.orderItems = snapshot.orderItems;
        this.movements = snapshot.movements;
        this.audit = snapshot.audit;
        this.idempotency = snapshot.idempotency;
        this.nextOrderId = snapshot.nextOrderId;
    }
}

class StoredProcedureEngine {
    constructor() {
        this.state = new DatabaseState();
        this.events = new EventBus();
        this.mutex = new AsyncMutex();

        this.procedurePermissions = new Map([
            ['createOrder', new Set(['ADMIN', 'ORDER_MANAGER'])],
            ['reserveInventory', new Set(['ADMIN', 'INVENTORY_MANAGER'])],
            ['shipOrder', new Set(['ADMIN', 'SHIPPING_MANAGER'])],
            ['cancelOrder', new Set(['ADMIN', 'ORDER_MANAGER'])]
        ]);

        this.registerListeners();
    }

    registerListeners() {
        this.events.on('procedure:start', event => {
            console.log(`[START] ${event.procedure}`);
        });

        this.events.on('procedure:success', event => {
            console.log(`[SUCCESS] ${event.procedure}: ${event.message}`);
        });

        this.events.on('procedure:failure', event => {
            console.log(`[FAILURE] ${event.procedure}: ${event.message}`);
        });
    }

    authorize(procedure, role) {
        const allowed = this.procedurePermissions.get(procedure);

        if (!allowed || !allowed.has(role)) {
            throw new AuthorizationError(
                `${role} cannot execute ${procedure}.`
            );
        }
    }

    validateOrder(customer, items) {
        if (typeof customer !== 'string' || !customer.trim()) {
            throw new ValidationError('Customer name is required.');
        }

        if (!Array.isArray(items) || items.length === 0) {
            throw new ValidationError('Order items are required.');
        }

        const aggregated = new Map();

        for (const item of items) {
            if (
                !Number.isSafeInteger(item.productId) ||
                item.productId <= 0 ||
                !Number.isSafeInteger(item.quantity) ||
                item.quantity <= 0
            ) {
                throw new ValidationError('Invalid order item.');
            }

            const previous = aggregated.get(item.productId) || 0;
            const quantity = previous + item.quantity;

            if (!Number.isSafeInteger(quantity)) {
                throw new ValidationError('Quantity exceeds safe integer range.');
            }

            aggregated.set(item.productId, quantity);
        }

        return aggregated;
    }

    async execute(procedure, operation, role, options = {}) {
        this.authorize(procedure, role);

        const release = await this.mutex.acquire();

        const snapshot = this.state.snapshot();

        this.events.publish('procedure:start', {
            procedure
        });

        try {
            const result = await operation();

            this.events.publish('procedure:success', {
                procedure,
                message: 'Execution committed.'
            });

            return result;

        } catch (error) {
            this.state.restore(snapshot);

            this.events.publish('procedure:failure', {
                procedure,
                message: error.message,
                code: error.code || 'UNEXPECTED_ERROR'
            });

            if (options.suppressError) {
                return {
                    success: false,
                    error: error.message,
                    code: error.code || 'UNEXPECTED_ERROR'
                };
            }

            throw error;

        } finally {
            release();
        }
    }

    addProduct(product) {
        const {
            id,
            name,
            stock,
            price
        } = product;

        if (
            !Number.isSafeInteger(id) ||
            id <= 0 ||
            typeof name !== 'string' ||
            !name.trim() ||
            !Number.isSafeInteger(stock) ||
            stock < 0 ||
            !Number.isFinite(price) ||
            price < 0
        ) {
            throw new ValidationError('Invalid product information.');
        }

        if (this.state.products.has(id)) {
            throw new ValidationError('Product already exists.');
        }

        this.state.products.set(id, {
            id,
            name: name.trim(),
            stock,
            price
        });
    }

    async createOrder(customer, items, role, idempotencyKey) {
        if (
            typeof idempotencyKey !== 'string' ||
            idempotencyKey.length < 8 ||
            idempotencyKey.length > 128
        ) {
            throw new ValidationError('A valid idempotency key is required.');
        }

        const aggregated = this.validateOrder(customer, items);

        return this.execute(
            'createOrder',
            async () => {
                if (this.state.idempotency.has(idempotencyKey)) {
                    return this.state.idempotency.get(idempotencyKey);
                }

                let total = 0;

                const normalizedItems = [];

                for (const [productId, quantity] of aggregated) {
                    const product = this.state.products.get(productId);

                    if (!product) {
                        throw new ValidationError(
                            `Product ${productId} does not exist.`
                        );
                    }

                    const lineTotal = product.price * quantity;

                    if (!Number.isFinite(lineTotal)) {
                        throw new ValidationError('Invalid order calculation.');
                    }

                    total += lineTotal;

                    normalizedItems.push({
                        productId,
                        quantity,
                        unitPrice: product.price
                    });
                }

                const orderId = this.state.nextOrderId++;

                const order = {
                    id: orderId,
                    customer: customer.trim(),
                    status: OrderStatus.PENDING,
                    total: Math.round(total * 100) / 100,
                    createdAt: new Date().toISOString()
                };

                this.state.orders.set(orderId, order);
                this.state.orderItems.set(orderId, normalizedItems);

                const result = Object.freeze({
                    success: true,
                    orderId,
                    total: order.total
                });

                this.state.idempotency.set(idempotencyKey, result);

                this.audit(
                    'createOrder',
                    orderId,
                    'SUCCESS',
                    'Order created.'
                );

                return result;
            },
            role
        );
    }

    async reserveInventory(orderId, role) {
        return this.execute(
            'reserveInventory',
            async () => {
                const order = this.getOrder(orderId);

                if (order.status !== OrderStatus.PENDING) {
                    throw new StateError(
                        'Only pending orders can reserve inventory.'
                    );
                }

                const items = this.getItems(orderId);

                if (items.length === 0) {
                    throw new ValidationError('Order has no items.');
                }

                // Validate the complete request before any stock changes.
                for (const item of items) {
                    const product = this.state.products.get(item.productId);

                    if (!product || product.stock < item.quantity) {
                        throw new InventoryError(
                            `Insufficient inventory for product ${item.productId}.`
                        );
                    }
                }

                for (const item of items) {
                    const product = this.state.products.get(item.productId);

                    product.stock -= item.quantity;

                    this.state.movements.push({
                        orderId,
                        productId: item.productId,
                        type: 'RESERVE',
                        quantity: item.quantity
                    });
                }

                order.status = OrderStatus.RESERVED;

                this.audit(
                    'reserveInventory',
                    orderId,
                    'SUCCESS',
                    'Inventory reserved.'
                );

                return {
                    success: true,
                    orderId,
                    status: order.status
                };
            },
            role
        );
    }

    async shipOrder(orderId, role) {
        return this.execute(
            'shipOrder',
            async () => {
                const order = this.getOrder(orderId);

                if (order.status !== OrderStatus.RESERVED) {
                    throw new StateError(
                        'Order must be reserved before shipping.'
                    );
                }

                for (const item of this.getItems(orderId)) {
                    this.state.movements.push({
                        orderId,
                        productId: item.productId,
                        type: 'SHIP',
                        quantity: item.quantity
                    });
                }

                order.status = OrderStatus.SHIPPED;

                this.audit(
                    'shipOrder',
                    orderId,
                    'SUCCESS',
                    'Shipment recorded.'
                );

                return {
                    success: true,
                    orderId,
                    status: order.status
                };
            },
            role
        );
    }

    async cancelOrder(orderId, role) {
        return this.execute(
            'cancelOrder',
            async () => {
                const order = this.getOrder(orderId);

                if (
                    ![
                        OrderStatus.PENDING,
                        OrderStatus.RESERVED
                    ].includes(order.status)
                ) {
                    throw new StateError(
                        'This order cannot be cancelled.'
                    );
                }

                if (order.status === OrderStatus.RESERVED) {
                    for (const item of this.getItems(orderId)) {
                        const product = this.state.products.get(item.productId);

                        product.stock += item.quantity;

                        this.state.movements.push({
                            orderId,
                            productId: item.productId,
                            type: 'RELEASE',
                            quantity: item.quantity
                        });
                    }
                }

                order.status = OrderStatus.CANCELLED;

                this.audit(
                    'cancelOrder',
                    orderId,
                    'SUCCESS',
                    'Order cancelled.'
                );

                return {
                    success: true,
                    orderId,
                    status: order.status
                };
            },
            role
        );
    }

    getOrder(orderId) {
        if (!Number.isSafeInteger(orderId) || orderId <= 0) {
            throw new ValidationError('Invalid order identifier.');
        }

        const order = this.state.orders.get(orderId);

        if (!order) {
            throw new ValidationError('Order does not exist.');
        }

        return order;
    }

    getItems(orderId) {
        return this.state.orderItems.get(orderId) || [];
    }

    audit(procedure, orderId, outcome, message) {
        this.state.audit.push({
            id: crypto.randomUUID(),
            procedure,
            orderId,
            outcome,
            message,
            timestamp: new Date().toISOString()
        });
    }

    report(orderId) {
        const order = this.getOrder(orderId);

        return {
            ...order,
            items: this.getItems(orderId).map(item => ({
                ...item,
                product: this.state.products.get(item.productId).name
            }))
        };
    }
}

async function main() {
    const engine = new StoredProcedureEngine();

    engine.addProduct({
        id: 1,
        name: 'Industrial Sensor',
        stock: 100,
        price: 2500
    });

    engine.addProduct({
        id: 2,
        name: 'Network Controller',
        stock: 40,
        price: 7500
    });

    engine.addProduct({
        id: 3,
        name: 'Security Camera',
        stock: 25,
        price: 4500
    });

    engine.events.on('procedure:success', event => {
        console.log('Execution time:', event.timestamp);
    });

    console.log('\n--- STORED PROCEDURE ENGINE ---');

    const order = await engine.createOrder(
        'Infrastructure Services',
        [
            { productId: 1, quantity: 3 },
            { productId: 2, quantity: 1 }
        ],
        'ORDER_MANAGER',
        'ORDER-REQUEST-0001'
    );

    console.log('\nCreated:', order);

    // Repeating the same request returns the original result.
    const duplicate = await engine.createOrder(
        'Infrastructure Services',
        [
            { productId: 1, quantity: 3 },
            { productId: 2, quantity: 1 }
        ],
        'ORDER_MANAGER',
        'ORDER-REQUEST-0001'
    );

    console.log('Idempotent result:', duplicate);

    await engine.reserveInventory(
        order.orderId,
        'INVENTORY_MANAGER'
    );

    console.log('\nReserved order:', engine.report(order.orderId));

    await engine.shipOrder(
        order.orderId,
        'SHIPPING_MANAGER'
    );

    console.log('\nShipped order:', engine.report(order.orderId));

    const failedOrder = await engine.createOrder(
        'Another Customer',
        [{ productId: 3, quantity: 1000 }],
        'ORDER_MANAGER',
        'ORDER-REQUEST-0002'
    );

    const failure = await engine.execute(
        'reserveInventory',
        async () => {
            const items = engine.getItems(failedOrder.orderId);

            for (const item of items) {
                const product = engine.state.products.get(item.productId);

                if (product.stock < item.quantity) {
                    throw new InventoryError(
                        'Inventory requirement cannot be satisfied.'
                    );
                }
            }
        },
        'INVENTORY_MANAGER',
        { suppressError: true }
    );

    console.log('\nExpected inventory failure:', failure);

    // Permission failure.
    try {
        await engine.shipOrder(
            failedOrder.orderId,
            'VIEWER'
        );
    } catch (error) {
        console.log('\nExpected permission failure:', error.message);
    }

    // Concurrent requests are serialized by the mutex.
    const concurrentOrder = await engine.createOrder(
        'Concurrent Processing Customer',
        [{ productId: 1, quantity: 2 }],
        'ORDER_MANAGER',
        'ORDER-REQUEST-0003'
    );

    const concurrentResults = await Promise.all([
        engine.reserveInventory(
            concurrentOrder.orderId,
            'INVENTORY_MANAGER'
        ),
        engine.cancelOrder(
            concurrentOrder.orderId,
            'ORDER_MANAGER'
        ).catch(error => ({
            success: false,
            error: error.message
        }))
    ]);

    console.log('\nConcurrent execution:', concurrentResults);

    console.log('\nAudit records:', engine.state.audit.length);

    console.log(
        '\nInventory:',
        Array.from(engine.state.products.values())
    );

    console.log('\nAll demonstrations completed.');
}

main().catch(error => {
    console.error('Application failure:', error);
    process.exitCode = 1;
});
