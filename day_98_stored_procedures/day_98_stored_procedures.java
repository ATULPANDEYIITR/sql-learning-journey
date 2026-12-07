import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Supplier;

/**
 * Enterprise Stored Procedure Governance System.
 *
 * Java 17
 *
 * Demonstrates:
 * - Stored procedure domain modeling.
 * - Procedure contracts and execution permissions.
 * - Transaction management and rollback.
 * - Inventory reservation.
 * - Procedure execution auditing.
 * - Typed domain exceptions.
 * - Immutable execution results.
 * - State transition policies.
 * - Service-oriented database architecture.
 *
 * Compile:
 * javac StoredProcedureEnterprise.java
 *
 * Run:
 * java StoredProcedureEnterprise
 */

public class StoredProcedureEnterprise {

    enum OrderStatus {
        PENDING,
        RESERVED,
        SHIPPED,
        CANCELLED
    }

    enum Role {
        ADMIN,
        ORDER_MANAGER,
        INVENTORY_MANAGER,
        SHIPPING_MANAGER,
        VIEWER
    }

    enum ProcedureStatus {
        SUCCESS,
        FAILURE
    }

    enum MovementType {
        RESERVE,
        SHIP,
        RELEASE
    }

    record ProcedureResult(
        boolean success,
        String message,
        long orderId
    ) {}

    record OrderItem(
        long productId,
        int quantity,
        double unitPrice
    ) {
        OrderItem {
            if (productId <= 0 || quantity <= 0 ||
                !Double.isFinite(unitPrice) || unitPrice < 0) {
                throw new IllegalArgumentException(
                    "Invalid order item."
                );
            }
        }
    }

    record InventoryMovement(
        long orderId,
        long productId,
        MovementType type,
        int quantity,
        Instant timestamp
    ) {}

    record AuditEntry(
        long executionId,
        String procedure,
        long orderId,
        ProcedureStatus status,
        String details,
        Instant timestamp
    ) {}

    record OrderReport(
        long orderId,
        String customer,
        OrderStatus status,
        double total,
        List<OrderItem> items
    ) {
        OrderReport {
            items = List.copyOf(items);
        }
    }

    static class ProcedureException extends RuntimeException {
        ProcedureException(String message) {
            super(message);
        }
    }

    static class InventoryException extends ProcedureException {
        InventoryException(String message) {
            super(message);
        }
    }

    static class StateException extends ProcedureException {
        StateException(String message) {
            super(message);
        }
    }

    static class AuthorizationException extends ProcedureException {
        AuthorizationException(String message) {
            super(message);
        }
    }

    static class ValidationException extends ProcedureException {
        ValidationException(String message) {
            super(message);
        }
    }

    static final class Product {
        private final long id;
        private final String name;
        private final double price;
        private int stock;

        Product(long id, String name, int stock, double price) {
            if (id <= 0 || name == null || name.isBlank() ||
                stock < 0 || !Double.isFinite(price) || price < 0) {
                throw new ValidationException("Invalid product.");
            }

            this.id = id;
            this.name = name;
            this.stock = stock;
            this.price = price;
        }

        Product(Product other) {
            this.id = other.id;
            this.name = other.name;
            this.stock = other.stock;
            this.price = other.price;
        }

        long id() {
            return id;
        }

        String name() {
            return name;
        }

        int stock() {
            return stock;
        }

        double price() {
            return price;
        }

        void decreaseStock(int quantity) {
            if (quantity <= 0 || stock < quantity) {
                throw new InventoryException(
                    "Insufficient stock for " + name
                );
            }

            stock -= quantity;
        }

        void increaseStock(int quantity) {
            if (quantity <= 0 ||
                stock > Integer.MAX_VALUE - quantity) {
                throw new ValidationException(
                    "Invalid inventory release."
                );
            }

            stock += quantity;
        }
    }

    static final class Order {
        private final long id;
        private final String customer;
        private final double total;
        private final List<OrderItem> items;
        private OrderStatus status;

        Order(
            long id,
            String customer,
            double total,
            List<OrderItem> items
        ) {
            this.id = id;
            this.customer = customer;
            this.total = total;
            this.items = List.copyOf(items);
            this.status = OrderStatus.PENDING;
        }

        Order(Order other) {
            this.id = other.id;
            this.customer = other.customer;
            this.total = other.total;
            this.items = List.copyOf(other.items);
            this.status = other.status;
        }

        long id() {
            return id;
        }

        String customer() {
            return customer;
        }

        double total() {
            return total;
        }

        List<OrderItem> items() {
            return items;
        }

        OrderStatus status() {
            return status;
        }

        void transition(OrderStatus next) {
            boolean valid = switch (status) {
                case PENDING ->
                    next == OrderStatus.RESERVED ||
                    next == OrderStatus.CANCELLED;

                case RESERVED ->
                    next == OrderStatus.SHIPPED ||
                    next == OrderStatus.CANCELLED;

                case SHIPPED, CANCELLED -> false;
            };

            if (!valid) {
                throw new StateException(
                    "Invalid order transition: " +
                    status + " -> " + next
                );
            }

            status = next;
        }
    }

    static final class DatabaseState {
        private Map<Long, Product> products = new HashMap<>();
        private Map<Long, Order> orders = new HashMap<>();

        private List<InventoryMovement> movements =
            new ArrayList<>();

        private List<AuditEntry> audit =
            new ArrayList<>();

        private long nextOrderId = 1;

        DatabaseState copy() {
            DatabaseState copy = new DatabaseState();

            products.forEach(
                (id, product) ->
                    copy.products.put(id, new Product(product))
            );

            orders.forEach(
                (id, order) ->
                    copy.orders.put(id, new Order(order))
            );

            copy.movements = new ArrayList<>(movements);
            copy.audit = new ArrayList<>(audit);
            copy.nextOrderId = nextOrderId;

            return copy;
        }
    }

    interface Procedure<T> {
        T execute();
    }

    static final class ProcedurePolicy {
        private final Map<String, Set<Role>> permissions =
            new HashMap<>();

        ProcedurePolicy() {
            permissions.put(
                "createOrder",
                Set.of(Role.ADMIN, Role.ORDER_MANAGER)
            );

            permissions.put(
                "reserveInventory",
                Set.of(Role.ADMIN, Role.INVENTORY_MANAGER)
            );

            permissions.put(
                "shipOrder",
                Set.of(Role.ADMIN, Role.SHIPPING_MANAGER)
            );

            permissions.put(
                "cancelOrder",
                Set.of(Role.ADMIN, Role.ORDER_MANAGER)
            );
        }

        void authorize(String procedure, Role role) {
            Set<Role> allowed = permissions.get(procedure);

            if (allowed == null || !allowed.contains(role)) {
                throw new AuthorizationException(
                    "Permission denied for " + procedure
                );
            }
        }
    }

    static final class TransactionManager {
        private final AtomicLong executionCounter =
            new AtomicLong(1);

        <T> T execute(
            DatabaseState state,
            String procedure,
            long orderId,
            Procedure<T> operation
        ) {
            synchronized (state) {
                DatabaseState snapshot = state.copy();

                long executionId = executionCounter.getAndIncrement();

                try {
                    T result = operation();

                    state.audit.add(new AuditEntry(
                        executionId,
                        procedure,
                        orderId,
                        ProcedureStatus.SUCCESS,
                        "Procedure committed.",
                        Instant.now()
                    ));

                    return result;

                } catch (RuntimeException error) {
                    restore(state, snapshot);

                    state.audit.add(new AuditEntry(
                        executionId,
                        procedure,
                        orderId,
                        ProcedureStatus.FAILURE,
                        error.getMessage(),
                        Instant.now()
                    ));

                    throw error;
                }
            }
        }

        private void restore(
            DatabaseState target,
            DatabaseState snapshot
        ) {
            target.products = snapshot.products;
            target.orders = snapshot.orders;
            target.movements = snapshot.movements;
            target.audit = snapshot.audit;
            target.nextOrderId = snapshot.nextOrderId;
        }
    }

    static final class StoredProcedureService {
        private final DatabaseState state = new DatabaseState();

        private final ProcedurePolicy policy =
            new ProcedurePolicy();

        private final TransactionManager transactions =
            new TransactionManager();

        void registerProduct(Product product) {
            synchronized (state) {
                if (state.products.containsKey(product.id())) {
                    throw new ValidationException(
                        "Duplicate product identifier."
                    );
                }

                state.products.put(
                    product.id(),
                    new Product(product)
                );
            }
        }

        private Product getProduct(long productId) {
            Product product = state.products.get(productId);

            if (product == null) {
                throw new ValidationException(
                    "Product does not exist: " + productId
                );
            }

            return product;
        }

        private Order getOrder(long orderId) {
            Order order = state.orders.get(orderId);

            if (order == null) {
                throw new ValidationException(
                    "Order does not exist: " + orderId
                );
            }

            return order;
        }

        private void movement(
            long orderId,
            long productId,
            MovementType type,
            int quantity
        ) {
            state.movements.add(new InventoryMovement(
                orderId,
                productId,
                type,
                quantity,
                Instant.now()
            ));
        }

        ProcedureResult createOrder(
            String customer,
            Map<Long, Integer> requestedItems,
            Role role
        ) {
            policy.authorize("createOrder", role);

            if (customer == null || customer.isBlank() ||
                requestedItems == null ||
                requestedItems.isEmpty()) {
                throw new ValidationException(
                    "Customer and items are required."
                );
            }

            return transactions.execute(
                state,
                "createOrder",
                0,
                () -> {
                    List<OrderItem> items = new ArrayList<>();
                    double total = 0;

                    // Sorting creates deterministic processing order.
                    Map<Long, Integer> sorted =
                        new java.util.TreeMap<>(requestedItems);

                    for (var entry : sorted.entrySet()) {
                        long productId = entry.getKey();
                        int quantity = entry.getValue();

                        if (quantity <= 0) {
                            throw new ValidationException(
                                "Quantity must be positive."
                            );
                        }

                        Product product = getProduct(productId);

                        double lineTotal =
                            product.price() * quantity;

                        if (!Double.isFinite(lineTotal)) {
                            throw new ValidationException(
                                "Invalid order amount."
                            );
                        }

                        total += lineTotal;

                        items.add(new OrderItem(
                            productId,
                            quantity,
                            product.price()
                        ));
                    }

                    total = Math.round(total * 100.0) / 100.0;

                    long id = state.nextOrderId++;

                    Order order = new Order(
                        id,
                        customer.trim(),
                        total,
                        items
                    );

                    state.orders.put(id, order);

                    return new ProcedureResult(
                        true,
                        "Order created.",
                        id
                    );
                }
            );
        }

        ProcedureResult reserveInventory(
            long orderId,
            Role role
        ) {
            policy.authorize("reserveInventory", role);

            return transactions.execute(
                state,
                "reserveInventory",
                orderId,
                () -> {
                    Order order = getOrder(orderId);

                    if (order.status() != OrderStatus.PENDING) {
                        throw new StateException(
                            "Order is not pending."
                        );
                    }

                    // Pre-validation avoids partial inventory updates.
                    for (OrderItem item : order.items()) {
                        Product product = getProduct(item.productId());

                        if (product.stock() < item.quantity()) {
                            throw new InventoryException(
                                "Insufficient inventory: " +
                                product.name()
                            );
                        }
                    }

                    for (OrderItem item : order.items()) {
                        Product product = getProduct(item.productId());

                        product.decreaseStock(item.quantity());

                        movement(
                            orderId,
                            item.productId(),
                            MovementType.RESERVE,
                            item.quantity()
                        );
                    }

                    order.transition(OrderStatus.RESERVED);

                    return new ProcedureResult(
                        true,
                        "Inventory reserved.",
                        orderId
                    );
                }
            );
        }

        ProcedureResult shipOrder(long orderId, Role role) {
            policy.authorize("shipOrder", role);

            return transactions.execute(
                state,
                "shipOrder",
                orderId,
                () -> {
                    Order order = getOrder(orderId);

                    if (order.status() != OrderStatus.RESERVED) {
                        throw new StateException(
                            "Order must be reserved before shipping."
                        );
                    }

                    for (OrderItem item : order.items()) {
                        movement(
                            orderId,
                            item.productId(),
                            MovementType.SHIP,
                            item.quantity()
                        );
                    }

                    order.transition(OrderStatus.SHIPPED);

                    return new ProcedureResult(
                        true,
                        "Shipment completed.",
                        orderId
                    );
                }
            );
        }

        ProcedureResult cancelOrder(long orderId, Role role) {
            policy.authorize("cancelOrder", role);

            return transactions.execute(
                state,
                "cancelOrder",
                orderId,
                () -> {
                    Order order = getOrder(orderId);

                    if (
                        order.status() != OrderStatus.PENDING &&
                        order.status() != OrderStatus.RESERVED
                    ) {
                        throw new StateException(
                            "Order cannot be cancelled."
                        );
                    }

                    if (order.status() == OrderStatus.RESERVED) {
                        for (OrderItem item : order.items()) {
                            Product product =
                                getProduct(item.productId());

                            product.increaseStock(item.quantity());

                            movement(
                                orderId,
                                item.productId(),
                                MovementType.RELEASE,
                                item.quantity()
                            );
                        }
                    }

                    order.transition(OrderStatus.CANCELLED);

                    return new ProcedureResult(
                        true,
                        "Order cancelled.",
                        orderId
                    );
                }
            );
        }

        OrderReport report(long orderId) {
            synchronized (state) {
                Order order = getOrder(orderId);

                return new OrderReport(
                    order.id(),
                    order.customer(),
                    order.status(),
                    order.total(),
                    order.items()
                );
            }
        }

        void printInventory() {
            synchronized (state) {
                System.out.println("\nInventory:");

                state.products.values().stream()
                    .sorted(
                        java.util.Comparator.comparingLong(Product::id)
                    )
                    .forEach(product ->
                        System.out.printf(
                            "%s | stock=%d | price=%.2f%n",
                            product.name(),
                            product.stock(),
                            product.price()
                        )
                    );
            }
        }

        void printAudit() {
            synchronized (state) {
                System.out.println("\nProcedure audit:");

                state.audit.forEach(entry ->
                    System.out.printf(
                        "%s | order=%d | %s | %s%n",
                        entry.procedure(),
                        entry.orderId(),
                        entry.status(),
                        entry.details()
                    )
                );
            }
        }

        void printMovements() {
            synchronized (state) {
                System.out.println("\nInventory movements:");

                state.movements.forEach(movement ->
                    System.out.printf(
                        "Order=%d Product=%d Type=%s Quantity=%d%n",
                        movement.orderId(),
                        movement.productId(),
                        movement.type(),
                        movement.quantity()
                    )
                );
            }
        }
    }

    public static void main(String[] args) {
        StoredProcedureService service =
            new StoredProcedureService();

        try {
            service.registerProduct(
                new Product(1, "Industrial Sensor", 100, 2500)
            );

            service.registerProduct(
                new Product(2, "Network Controller", 40, 7500)
            );

            service.registerProduct(
                new Product(3, "Security Camera", 25, 4500)
            );

            service.registerProduct(
                new Product(4, "Power Supply", 60, 1200)
            );

            System.out.println(
                "--- ENTERPRISE STORED PROCEDURE SYSTEM ---"
            );

            Map<Long, Integer> items = new HashMap<>();

            items.put(1L, 3);
            items.put(2L, 1);
            items.put(4L, 2);

            ProcedureResult created = service.createOrder(
                "National Infrastructure Services",
                items,
                Role.ORDER_MANAGER
            );

            long orderId = created.orderId();

            System.out.println("\n" + created.message());

            System.out.println("\n1. Inventory reservation");

            service.reserveInventory(
                orderId,
                Role.INVENTORY_MANAGER
            );

            System.out.println(service.report(orderId));

            System.out.println("\n2. Shipment");

            service.shipOrder(
                orderId,
                Role.SHIPPING_MANAGER
            );

            System.out.println(service.report(orderId));

            System.out.println("\n3. Invalid cancellation");

            try {
                service.cancelOrder(
                    orderId,
                    Role.ORDER_MANAGER
                );
            } catch (StateException error) {
                System.out.println(
                    "Expected failure: " + error.getMessage()
                );
            }

            System.out.println("\n4. Insufficient inventory");

            ProcedureResult failedOrder = service.createOrder(
                "Regional Operations",
                Map.of(3L, 1000),
                Role.ORDER_MANAGER
            );

            try {
                service.reserveInventory(
                    failedOrder.orderId(),
                    Role.INVENTORY_MANAGER
                );
            } catch (InventoryException error) {
                System.out.println(
                    "Expected rollback: " + error.getMessage()
                );
            }

            System.out.println("\n5. Permission enforcement");

            try {
                service.shipOrder(
                    failedOrder.orderId(),
                    Role.VIEWER
                );
            } catch (AuthorizationException error) {
                System.out.println(
                    "Expected denial: " + error.getMessage()
                );
            }

            System.out.println("\n6. Cancellation and stock release");

            ProcedureResult cancellable = service.createOrder(
                "Maintenance Department",
                Map.of(4L, 5),
                Role.ORDER_MANAGER
            );

            service.reserveInventory(
                cancellable.orderId(),
                Role.INVENTORY_MANAGER
            );

            service.cancelOrder(
                cancellable.orderId(),
                Role.ORDER_MANAGER
            );

            service.printInventory();
            service.printMovements();
            service.printAudit();

            System.out.println("\nExecution completed.");

        } catch (ProcedureException error) {
            System.err.println(
                "Procedure failure: " + error.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
