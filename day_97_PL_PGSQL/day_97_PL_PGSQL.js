'use strict';

/*
 * PL/pgSQL Learning Model
 * Focus: Variables, IF, LOOP, Exceptions, and Control Flow.
 *
 * Engineering perspective:
 * Event-driven warehouse processing with asynchronous operations,
 * inventory validation, transaction-like rollback, and audit events.
 */

const { EventEmitter } = require('node:events');
const fs = require('node:fs/promises');

class DomainError extends Error {
    constructor(message) {
        super(message);
        this.name = 'DomainError';
    }
}

class InsufficientStockError extends DomainError {
    constructor(product, requested, available) {
        super(
            `${product}: requested ${requested}, available ${available}`
        );
        this.name = 'InsufficientStockError';
    }
}

class InventoryService extends EventEmitter {
    constructor() {
        super();

        this.products = new Map();
        this.orders = new Map();
        this.audit = [];
        this.processing = new Set();
    }

    addProduct({ id, name, stock, price }) {
        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new DomainError('Invalid product ID.');
        }

        if (typeof name !== 'string' || !name.trim()) {
            throw new DomainError('Product name is required.');
        }

        if (!Number.isSafeInteger(stock) || stock < 0) {
            throw new DomainError('Invalid inventory quantity.');
        }

        if (!Number.isFinite(price) || price < 0) {
            throw new DomainError('Invalid product price.');
        }

        if (this.products.has(id)) {
            throw new DomainError('Duplicate product ID.');
        }

        this.products.set(id, {
            id,
            name,
            stock,
            price
        });
    }

    addOrder({ id, customer, items }) {
        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new DomainError('Invalid order ID.');
        }

        if (this.orders.has(id)) {
            throw new DomainError('Duplicate order ID.');
        }

        if (typeof customer !== 'string' || !customer.trim()) {
            throw new DomainError('Customer is required.');
        }

        if (!Array.isArray(items) || items.length === 0) {
            throw new DomainError('Order items are required.');
        }

        const normalizedItems = items.map(item => {
            if (
                !Number.isSafeInteger(item.productId) ||
                !Number.isSafeInteger(item.quantity) ||
                item.quantity <= 0
            ) {
                throw new DomainError('Invalid order item.');
            }

            if (!this.products.has(item.productId)) {
                throw new DomainError('Unknown product.');
            }

            return Object.freeze({
                productId: item.productId,
                quantity: item.quantity
            });
        });

        this.orders.set(id, {
            id,
            customer,
            items: normalizedItems,
            status: 'PENDING',
            total: 0
        });
    }

    record(orderId, event, details) {
        const entry = Object.freeze({
            orderId,
            event,
            details,
            timestamp: new Date().toISOString()
        });

        this.audit.push(entry);
        this.emit('audit', entry);
    }

    async processOrder(orderId) {
        const order = this.orders.get(orderId);

        if (!order) {
            throw new DomainError('Order does not exist.');
        }

        if (this.processing.has(orderId)) {
            throw new DomainError('Order is already being processed.');
        }

        if (order.status !== 'PENDING') {
            throw new DomainError('Order is not pending.');
        }

        this.processing.add(orderId);

        const stockSnapshot = new Map(
            [...this.products].map(([id, product]) => [
                id,
                product.stock
            ])
        );

        order.status = 'PROCESSING';

        try {
            // Validate all items before applying any inventory changes.
            for (const item of order.items) {
                const product = this.products.get(item.productId);

                if (product.stock < item.quantity) {
                    throw new InsufficientStockError(
                        product.name,
                        item.quantity,
                        product.stock
                    );
                }
            }

            let total = 0;

            // Sequential processing preserves predictable state changes.
            for (const item of order.items) {
                const product = this.products.get(item.productId);

                product.stock -= item.quantity;
                total += product.price * item.quantity;

                await Promise.resolve();
            }

            order.total = Math.round((total + Number.EPSILON) * 100) / 100;
            order.status = 'COMPLETED';

            this.record(
                orderId,
                'COMPLETED',
                `Total: ${order.total.toFixed(2)}`
            );

            this.emit('orderCompleted', order);

            return order;

        } catch (error) {
            // Restore inventory when any processing operation fails.
            for (const [id, previousStock] of stockSnapshot) {
                this.products.get(id).stock = previousStock;
            }

            order.total = 0;

            if (error instanceof InsufficientStockError) {
                order.status = 'REJECTED';

                this.record(orderId, 'REJECTED', error.message);
                this.emit('orderRejected', {
                    orderId,
                    reason: error.message
                });

                return order;
            }

            order.status = 'PENDING';
            throw error;

        } finally {
            this.processing.delete(orderId);
        }
    }

    async saveAudit(filename) {
        const data = JSON.stringify(this.audit, null, 2);
        const temporary = `${filename}.tmp`;

        try {
            await fs.writeFile(temporary, data, {
                encoding: 'utf8',
                flag: 'w'
            });

            await fs.rename(temporary, filename);

        } catch (error) {
            await fs.rm(temporary, { force: true }).catch(() => {});
            throw new DomainError(`Audit persistence failed: ${error.message}`);
        }
    }

    report() {
        return [...this.products.values()].map(product => ({
            id: product.id,
            name: product.name,
            stock: product.stock,
            price: product.price
        }));
    }
}

async function demonstrateControlFlow() {
    console.log('\nCONTROL FLOW DEMONSTRATION');

    let counter = 1;
    let total = 0;

    // LOOP with EXIT-style termination.
    while (true) {
        if (counter > 5) {
            break;
        }

        if (counter % 2 === 0) {
            console.log(counter, 'EVEN');
        } else {
            console.log(counter, 'ODD');
        }

        total += counter;
        counter++;
    }

    console.log('Total:', total);

    try {
        const divisor = 0;

        if (divisor === 0) {
            throw new RangeError('Division by zero is not permitted.');
        }

        console.log(10 / divisor);

    } catch (error) {
        console.log('EXCEPTION:', error.message);

    } finally {
        console.log('Control flow demonstration finished.');
    }
}

async function main() {
    const service = new InventoryService();

    service.on('audit', entry => {
        console.log(
            `[AUDIT] Order ${entry.orderId}: ${entry.event}`
        );
    });

    service.on('orderCompleted', order => {
        console.log(`Completed order ${order.id}.`);
    });

    service.on('orderRejected', event => {
        console.log(`Rejected order ${event.orderId}: ${event.reason}`);
    });

    service.addProduct({
        id: 101,
        name: 'Laptop',
        stock: 10,
        price: 55000
    });

    service.addProduct({
        id: 102,
        name: 'Keyboard',
        stock: 20,
        price: 1500
    });

    service.addProduct({
        id: 103,
        name: 'Mouse',
        stock: 30,
        price: 700
    });

    service.addOrder({
        id: 1001,
        customer: 'Customer A',
        items: [
            { productId: 101, quantity: 2 },
            { productId: 102, quantity: 3 }
        ]
    });

    service.addOrder({
        id: 1002,
        customer: 'Customer B',
        items: [
            { productId: 101, quantity: 50 },
            { productId: 103, quantity: 2 }
        ]
    });

    service.addOrder({
        id: 1003,
        customer: 'Customer C',
        items: [
            { productId: 102, quantity: 2 },
            { productId: 103, quantity: 4 }
        ]
    });

    console.log('\nORDER PROCESSING');

    for (const id of [1001, 1002, 1003]) {
        const order = await service.processOrder(id);

        console.log({
            id: order.id,
            status: order.status,
            total: order.total
        });
    }

    if (
        service.orders.get(1001).status !== 'COMPLETED' ||
        service.orders.get(1002).status !== 'REJECTED' ||
        service.orders.get(1003).status !== 'COMPLETED'
    ) {
        throw new Error('Order validation failed.');
    }

    console.log('\nINVENTORY REPORT');
    console.table(service.report());

    await service.saveAudit('warehouse_audit.json');

    await demonstrateControlFlow();

    console.log('\nALL VALIDATIONS PASSED.');
}

main().catch(error => {
    console.error('APPLICATION FAILURE:', error.message);
    process.exitCode = 1;
});
