import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/*
 * PL/pgSQL Learning Model
 *
 * Enterprise perspective:
 * Warehouse transaction management, domain validation,
 * explicit state transitions, exception handling, and auditing.
 *
 * Java 17 features:
 * Records, enums, interfaces, collections, streams,
 * immutable data, and service-oriented design.
 */

public class Main {

    enum OrderStatus {
        PENDING,
        PROCESSING,
        COMPLETED,
        REJECTED
    }

    static class DomainException extends RuntimeException {
        DomainException(String message) {
            super(message);
        }
    }

    static class InsufficientStockException extends DomainException {
        InsufficientStockException(String message) {
            super(message);
        }
    }

    record OrderItem(int productId, int quantity) {
        OrderItem {
            if (productId <= 0 || quantity <= 0) {
                throw new DomainException("Invalid order item.");
            }
        }
    }

    record AuditEntry(
        int orderId,
        String event,
        String details
    ) {}

    static final class Product {
        private final int id;
        private final String name;
        private final double price;
        private int stock;

        Product(int id, String name, int stock, double price) {
            if (id <= 0 || name == null || name.isBlank()
                    || stock < 0 || !Double.isFinite(price)
                    || price < 0) {
                throw new DomainException("Invalid product.");
            }

            this.id = id;
            this.name = name;
            this.stock = stock;
            this.price = price;
        }

        int id() {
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

        void reduceStock(int quantity) {
            if (quantity <= 0 || stock < quantity) {
                throw new InsufficientStockException(
                    "Insufficient stock for " + name
                );
            }

            stock -= quantity;
        }

        void restoreStock(int previousStock) {
            stock = previousStock;
        }
    }

    static final class Order {
        private final int id;
        private final String customer;
        private final List<OrderItem> items;

        private OrderStatus status = OrderStatus.PENDING;
        private double total;

        Order(int id, String customer, List<OrderItem> items) {
            if (id <= 0 || customer == null || customer.isBlank()
                    || items == null || items.isEmpty()) {
                throw new DomainException("Invalid order.");
            }

            this.id = id;
            this.customer = customer;
            this.items = List.copyOf(items);
        }

        int id() {
            return id;
        }

        OrderStatus status() {
            return status;
        }

        double total() {
            return total;
        }

        List<OrderItem> items() {
            return items;
        }

        void transition(OrderStatus next) {
            boolean allowed = switch (status) {
                case PENDING -> next == OrderStatus.PROCESSING;
                case PROCESSING ->
                    next == OrderStatus.COMPLETED ||
                    next == OrderStatus.REJECTED ||
                    next == OrderStatus.PENDING;
                case COMPLETED, REJECTED -> false;
            };

            if (!allowed) {
                throw new DomainException(
                    "Invalid order state transition: "
                    + status + " -> " + next
                );
            }

            status = next;
        }

        void setTotal(double total) {
            if (!Double.isFinite(total) || total < 0) {
                throw new DomainException("Invalid order total.");
            }

            this.total = total;
        }
    }

    interface AuditService {
        void record(AuditEntry entry);
    }

    static final class InMemoryAuditService implements AuditService {
        private final List<AuditEntry> entries = new ArrayList<>();

        @Override
        public void record(AuditEntry entry) {
            entries.add(Objects.requireNonNull(entry));
        }

        List<AuditEntry> entries() {
            return List.copyOf(entries);
        }
    }

    static final class WarehouseService {
        private final Map<Integer, Product> products = new HashMap<>();
        private final Map<Integer, Order> orders = new HashMap<>();
        private final AuditService auditService;

        WarehouseService(AuditService auditService) {
            this.auditService = Objects.requireNonNull(auditService);
        }

        void addProduct(Product product) {
            if (products.putIfAbsent(product.id(), product) != null) {
                throw new DomainException("Duplicate product ID.");
            }
        }

        void addOrder(Order order) {
            if (orders.containsKey(order.id())) {
                throw new DomainException("Duplicate order ID.");
            }

            for (OrderItem item : order.items()) {
                if (!products.containsKey(item.productId())) {
                    throw new DomainException("Unknown product.");
                }
            }

            orders.put(order.id(), order);
        }

        Order processOrder(int orderId) {
            Order order = orders.get(orderId);

            if (order == null) {
                throw new DomainException("Order not found.");
            }

            order.transition(OrderStatus.PROCESSING);

            // Store the original inventory state for rollback.
            Map<Integer, Integer> snapshot = new HashMap<>();

            products.forEach(
                (id, product) -> snapshot.put(id, product.stock())
            );

            try {
                // Validation phase.
                for (OrderItem item : order.items()) {
                    Product product = products.get(item.productId());

                    if (product.stock() < item.quantity()) {
                        throw new InsufficientStockException(
                            product.name() + ": insufficient stock."
                        );
                    }
                }

                double total = 0;

                // Execution phase.
                for (OrderItem item : order.items()) {
                    Product product = products.get(item.productId());

                    product.reduceStock(item.quantity());

                    total += product.price() * item.quantity();
                }

                total = Math.round(total * 100.0) / 100.0;

                order.setTotal(total);
                order.transition(OrderStatus.COMPLETED);

                auditService.record(new AuditEntry(
                    orderId,
                    "COMPLETED",
                    "Order total: " + total
                ));

                return order;

            } catch (InsufficientStockException error) {
                restore(snapshot);

                order.setTotal(0);
                order.transition(OrderStatus.REJECTED);

                auditService.record(new AuditEntry(
                    orderId,
                    "REJECTED",
                    error.getMessage()
                ));

                return order;

            } catch (RuntimeException error) {
                restore(snapshot);

                order.setTotal(0);
                order.transition(OrderStatus.PENDING);

                throw error;
            }
        }

        private void restore(Map<Integer, Integer> snapshot) {
            snapshot.forEach((id, quantity) ->
                products.get(id).restoreStock(quantity)
            );
        }

        List<String> inventoryReport() {
            return products.values()
                .stream()
                .sorted((a, b) -> Integer.compare(a.id(), b.id()))
                .map(product ->
                    product.id() + " | " +
                    product.name() + " | " +
                    product.stock() + " | " +
                    product.price()
                )
                .toList();
        }

        Order getOrder(int id) {
            return orders.get(id);
        }
    }

    static void demonstrateControlFlow() {
        System.out.println("\nCONTROL FLOW DEMONSTRATION");

        int counter = 1;
        int total = 0;

        while (true) {
            if (counter > 5) {
                break;
            }

            if (counter % 2 == 0) {
                System.out.println(counter + " EVEN");
            } else {
                System.out.println(counter + " ODD");
            }

            total += counter;
            counter++;
        }

        System.out.println("Total: " + total);

        try {
            int divisor = 0;

            if (divisor == 0) {
                throw new ArithmeticException("Division by zero.");
            }

            System.out.println(10 / divisor);

        } catch (ArithmeticException error) {
            System.out.println("EXCEPTION: " + error.getMessage());

        } finally {
            System.out.println("Control flow demonstration finished.");
        }
    }

    public static void main(String[] args) {
        try {
            InMemoryAuditService audit = new InMemoryAuditService();
            WarehouseService warehouse = new WarehouseService(audit);

            warehouse.addProduct(
                new Product(101, "Laptop", 10, 55000)
            );

            warehouse.addProduct(
                new Product(102, "Keyboard", 20, 1500)
            );

            warehouse.addProduct(
                new Product(103, "Mouse", 30, 700)
            );

            warehouse.addOrder(
                new Order(
                    1001,
                    "Customer A",
                    List.of(
                        new OrderItem(101, 2),
                        new OrderItem(102, 3)
                    )
                )
            );

            warehouse.addOrder(
                new Order(
                    1002,
                    "Customer B",
                    List.of(
                        new OrderItem(101, 50),
                        new OrderItem(103, 2)
                    )
                )
            );

            warehouse.addOrder(
                new Order(
                    1003,
                    "Customer C",
                    List.of(
                        new OrderItem(102, 2),
                        new OrderItem(103, 4)
                    )
                )
            );

            System.out.println("WAREHOUSE PROCESSING");

            for (int id : List.of(1001, 1002, 1003)) {
                Order order = warehouse.processOrder(id);

                System.out.printf(
                    "Order %d | %s | Total: %.2f%n",
                    id,
                    order.status(),
                    order.total()
                );
            }

            if (warehouse.getOrder(1001).status()
                    != OrderStatus.COMPLETED ||
                warehouse.getOrder(1002).status()
                    != OrderStatus.REJECTED ||
                warehouse.getOrder(1003).status()
                    != OrderStatus.COMPLETED) {
                throw new DomainException("Order validation failed.");
            }

            System.out.println("\nINVENTORY REPORT");

            warehouse.inventoryReport().forEach(System.out::println);

            System.out.println("\nAUDIT REPORT");

            audit.entries().forEach(System.out::println);

            demonstrateControlFlow();

            System.out.println("\nALL VALIDATIONS PASSED.");

        } catch (DomainException error) {
            System.err.println("APPLICATION ERROR: " + error.getMessage());
            System.exit(1);
        }
    }
}
