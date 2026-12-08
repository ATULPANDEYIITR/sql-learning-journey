import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * Enterprise Database Trigger Management System.
 *
 * Java 17 implementation of:
 * - BEFORE triggers
 * - AFTER triggers
 * - INSTEAD OF triggers
 * - Trigger functions and registries
 * - Transactional execution
 * - Trigger priorities
 * - Conditional triggers
 * - Audit management
 * - Validation and rollback
 *
 * Compile:
 * javac DatabaseTriggers.java
 *
 * Run:
 * java DatabaseTriggers
 */

public class DatabaseTriggers {

    enum Operation {
        INSERT,
        UPDATE,
        DELETE
    }

    enum Timing {
        BEFORE,
        AFTER,
        INSTEAD_OF
    }

    enum ExecutionMode {
        TABLE,
        VIEW
    }

    record Product(
        int id,
        String name,
        double price,
        int quantity,
        Instant createdAt,
        Instant updatedAt
    ) {
        Product {
            Objects.requireNonNull(name);
            Objects.requireNonNull(createdAt);
            Objects.requireNonNull(updatedAt);
        }

        Product withName(String newName) {
            return new Product(
                id,
                newName,
                price,
                quantity,
                createdAt,
                Instant.now()
            );
        }

        Product withPriceAndQuantity(
            double newPrice,
            int newQuantity
        ) {
            return new Product(
                id,
                name,
                newPrice,
                newQuantity,
                createdAt,
                Instant.now()
            );
        }
    }

    record AuditRecord(
        long id,
        Operation operation,
        Integer productId,
        Product oldRecord,
        Product newRecord,
        Instant timestamp
    ) {}

    record TriggerEvent(
        String triggerName,
        Operation operation,
        Timing timing,
        Instant timestamp
    ) {}

    static class TriggerException extends RuntimeException {
        TriggerException(String message) {
            super(message);
        }
    }

    static class ValidationException extends TriggerException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class Context {
        private final Operation operation;
        private final ExecutionMode mode;
        private final Product oldRecord;

        private Product newRecord;
        private boolean redirected;

        Context(
            Operation operation,
            ExecutionMode mode,
            Product oldRecord,
            Product newRecord
        ) {
            this.operation = operation;
            this.mode = mode;
            this.oldRecord = oldRecord;
            this.newRecord = newRecord;
        }

        Operation operation() {
            return operation;
        }

        ExecutionMode mode() {
            return mode;
        }

        Product oldRecord() {
            return oldRecord;
        }

        Product newRecord() {
            return newRecord;
        }

        void newRecord(Product product) {
            newRecord = product;
        }

        boolean redirected() {
            return redirected;
        }

        void redirected(boolean value) {
            redirected = value;
        }
    }

    @FunctionalInterface
    interface TriggerFunction {
        void execute(Context context, Transaction transaction);
    }

    record TriggerDefinition(
        String name,
        Operation operation,
        Timing timing,
        int priority,
        Predicate<Context> condition,
        TriggerFunction function
    ) {
        TriggerDefinition {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(
                    "Trigger name is required"
                );
            }

            Objects.requireNonNull(operation);
            Objects.requireNonNull(timing);
            Objects.requireNonNull(condition);
            Objects.requireNonNull(function);
        }
    }

    static class TriggerRegistry {
        private final List<TriggerDefinition> triggers =
            new ArrayList<>();

        private final Set<String> names = new HashSet<>();

        void register(TriggerDefinition trigger) {
            if (!names.add(trigger.name())) {
                throw new TriggerException(
                    "Duplicate trigger: " + trigger.name()
                );
            }

            triggers.add(trigger);

            triggers.sort(
                Comparator.comparingInt(
                    TriggerDefinition::priority
                ).thenComparing(TriggerDefinition::name)
            );
        }

        List<TriggerDefinition> find(
            Operation operation,
            Timing timing
        ) {
            return triggers.stream()
                .filter(t -> t.operation() == operation)
                .filter(t -> t.timing() == timing)
                .toList();
        }
    }

    static class Transaction {
        private final Map<Integer, Product> products;
        private final List<AuditRecord> audits;
        private final List<TriggerEvent> events;

        private long nextAuditId;

        private boolean committed;

        Transaction(Repository repository) {
            products = new HashMap<>(repository.products);
            audits = new ArrayList<>(repository.audits);
            events = new ArrayList<>(repository.events);
            nextAuditId = repository.nextAuditId;
        }

        void commit(Repository repository) {
            if (committed) {
                throw new TriggerException(
                    "Transaction already committed"
                );
            }

            repository.products.clear();
            repository.products.putAll(products);

            repository.audits.clear();
            repository.audits.addAll(audits);

            repository.events.clear();
            repository.events.addAll(events);

            repository.nextAuditId = nextAuditId;

            committed = true;
        }

        void rollback() {
            committed = false;
        }
    }

    static class Repository {
        private final Map<Integer, Product> products =
            new HashMap<>();

        private final List<AuditRecord> audits =
            new ArrayList<>();

        private final List<TriggerEvent> events =
            new ArrayList<>();

        private final TriggerRegistry registry =
            new TriggerRegistry();

        private long nextAuditId = 1;

        Repository() {
            configureTriggers();
        }

        private void validate(Product product) {
            Objects.requireNonNull(
                product,
                "Product cannot be null"
            );

            if (product.id() <= 0) {
                throw new ValidationException(
                    "Product ID must be positive"
                );
            }

            if (
                product.name().isBlank() ||
                product.name().length() > 120
            ) {
                throw new ValidationException(
                    "Invalid product name"
                );
            }

            if (
                !Double.isFinite(product.price()) ||
                product.price() <= 0
            ) {
                throw new ValidationException(
                    "Price must be positive and finite"
                );
            }

            if (product.quantity() < 0) {
                throw new ValidationException(
                    "Quantity cannot be negative"
                );
            }
        }

        private void register(
            String name,
            Operation operation,
            Timing timing,
            int priority,
            TriggerFunction function
        ) {
            registry.register(
                new TriggerDefinition(
                    name,
                    operation,
                    timing,
                    priority,
                    context -> true,
                    function
                )
            );
        }

        private void configureTriggers() {

            // BEFORE INSERT validation and normalization.
            register(
                "validate_insert",
                Operation.INSERT,
                Timing.BEFORE,
                10,
                (context, transaction) -> {
                    Product product = context.newRecord();

                    validate(product);

                    context.newRecord(
                        new Product(
                            product.id(),
                            product.name().trim(),
                            product.price(),
                            product.quantity(),
                            product.createdAt(),
                            product.updatedAt()
                        )
                    );
                }
            );

            // BEFORE UPDATE validation.
            register(
                "validate_update",
                Operation.UPDATE,
                Timing.BEFORE,
                10,
                (context, transaction) -> {
                    validate(context.newRecord());

                    if (
                        context.oldRecord().id() !=
                        context.newRecord().id()
                    ) {
                        throw new ValidationException(
                            "Primary key modification is prohibited"
                        );
                    }
                }
            );

            // AFTER INSERT audit.
            register(
                "audit_insert",
                Operation.INSERT,
                Timing.AFTER,
                100,
                (context, transaction) -> {
                    transaction.audits.add(
                        new AuditRecord(
                            transaction.nextAuditId++,
                            Operation.INSERT,
                            context.newRecord().id(),
                            null,
                            context.newRecord(),
                            Instant.now()
                        )
                    );
                }
            );

            // AFTER UPDATE audit.
            register(
                "audit_update",
                Operation.UPDATE,
                Timing.AFTER,
                100,
                (context, transaction) -> {
                    transaction.audits.add(
                        new AuditRecord(
                            transaction.nextAuditId++,
                            Operation.UPDATE,
                            context.newRecord().id(),
                            context.oldRecord(),
                            context.newRecord(),
                            Instant.now()
                        )
                    );
                }
            );

            // AFTER DELETE audit.
            register(
                "audit_delete",
                Operation.DELETE,
                Timing.AFTER,
                100,
                (context, transaction) -> {
                    transaction.audits.add(
                        new AuditRecord(
                            transaction.nextAuditId++,
                            Operation.DELETE,
                            context.oldRecord().id(),
                            context.oldRecord(),
                            null,
                            Instant.now()
                        )
                    );
                }
            );

            // INSTEAD OF INSERT on a logical catalog view.
            register(
                "catalog_insert",
                Operation.INSERT,
                Timing.INSTEAD_OF,
                10,
                (context, transaction) -> {
                    Product product = context.newRecord();

                    validate(product);

                    if (
                        transaction.products.containsKey(product.id())
                    ) {
                        throw new TriggerException(
                            "Duplicate product ID"
                        );
                    }

                    Product normalized = new Product(
                        product.id(),
                        product.name().trim(),
                        product.price(),
                        product.quantity(),
                        product.createdAt(),
                        product.updatedAt()
                    );

                    transaction.products.put(
                        normalized.id(),
                        normalized
                    );

                    context.newRecord(normalized);
                    context.redirected(true);
                }
            );

            // INSTEAD OF UPDATE.
            register(
                "catalog_update",
                Operation.UPDATE,
                Timing.INSTEAD_OF,
                10,
                (context, transaction) -> {
                    Product updated = context.newRecord();

                    validate(updated);

                    if (
                        !transaction.products.containsKey(updated.id())
                    ) {
                        throw new TriggerException(
                            "Product not found"
                        );
                    }

                    transaction.products.put(
                        updated.id(),
                        updated
                    );

                    context.redirected(true);
                }
            );

            // INSTEAD OF DELETE.
            register(
                "catalog_delete",
                Operation.DELETE,
                Timing.INSTEAD_OF,
                10,
                (context, transaction) -> {
                    int id = context.oldRecord().id();

                    if (transaction.products.remove(id) == null) {
                        throw new TriggerException(
                            "Product not found"
                        );
                    }

                    context.redirected(true);
                }
            );
        }

        private void executeTriggers(
            Context context,
            Timing timing,
            Transaction transaction
        ) {
            for (
                TriggerDefinition trigger :
                registry.find(context.operation(), timing)
            ) {
                if (!trigger.condition().test(context)) {
                    continue;
                }

                trigger.function().execute(
                    context,
                    transaction
                );

                transaction.events.add(
                    new TriggerEvent(
                        trigger.name(),
                        context.operation(),
                        timing,
                        Instant.now()
                    )
                );
            }
        }

        private void execute(
            Context context,
            Transaction transaction
        ) {
            if (context.mode() == ExecutionMode.TABLE) {
                executeTriggers(
                    context,
                    Timing.BEFORE,
                    transaction
                );

                switch (context.operation()) {
                    case INSERT -> {
                        Product product = context.newRecord();

                        if (
                            transaction.products.putIfAbsent(
                                product.id(),
                                product
                            ) != null
                        ) {
                            throw new TriggerException(
                                "Duplicate product ID"
                            );
                        }
                    }

                    case UPDATE -> {
                        Product product = context.newRecord();

                        if (
                            !transaction.products.containsKey(
                                product.id()
                            )
                        ) {
                            throw new TriggerException(
                                "Product not found"
                            );
                        }

                        transaction.products.put(
                            product.id(),
                            product
                        );
                    }

                    case DELETE -> {
                        int id = context.oldRecord().id();

                        if (
                            transaction.products.remove(id) == null
                        ) {
                            throw new TriggerException(
                                "Product not found"
                            );
                        }
                    }
                }

            } else {
                executeTriggers(
                    context,
                    Timing.INSTEAD_OF,
                    transaction
                );

                if (!context.redirected()) {
                    throw new TriggerException(
                        "INSTEAD OF trigger did not execute operation"
                    );
                }
            }

            if (
                context.operation() != Operation.DELETE
            ) {
                context.newRecord(
                    transaction.products.get(
                        context.newRecord().id()
                    )
                );
            }

            executeTriggers(
                context,
                Timing.AFTER,
                transaction
            );
        }

        private void transact(Context context) {
            Transaction transaction = new Transaction(this);

            try {
                execute(context, transaction);
                transaction.commit(this);

            } catch (RuntimeException exception) {
                transaction.rollback();
                throw exception;
            }
        }

        Product create(
            int id,
            String name,
            double price,
            int quantity
        ) {
            Instant now = Instant.now();

            Product product = new Product(
                id,
                name,
                price,
                quantity,
                now,
                now
            );

            transact(
                new Context(
                    Operation.INSERT,
                    ExecutionMode.TABLE,
                    null,
                    product
                )
            );

            return products.get(id);
        }

        Product update(
            int id,
            double price,
            int quantity
        ) {
            Product old = products.get(id);

            if (old == null) {
                throw new TriggerException("Product not found");
            }

            Product updated = old.withPriceAndQuantity(
                price,
                quantity
            );

            transact(
                new Context(
                    Operation.UPDATE,
                    ExecutionMode.TABLE,
                    old,
                    updated
                )
            );

            return products.get(id);
        }

        Product createThroughView(
            int id,
            String name,
            double price,
            int quantity
        ) {
            Instant now = Instant.now();

            Product product = new Product(
                id,
                name,
                price,
                quantity,
                now,
                now
            );

            transact(
                new Context(
                    Operation.INSERT,
                    ExecutionMode.VIEW,
                    null,
                    product
                )
            );

            return products.get(id);
        }

        Product updateThroughView(
            int id,
            double price,
            int quantity
        ) {
            Product old = products.get(id);

            if (old == null) {
                throw new TriggerException("Product not found");
            }

            Product updated = old.withPriceAndQuantity(
                price,
                quantity
            );

            transact(
                new Context(
                    Operation.UPDATE,
                    ExecutionMode.VIEW,
                    old,
                    updated
                )
            );

            return products.get(id);
        }

        void deleteThroughView(int id) {
            Product old = products.get(id);

            if (old == null) {
                throw new TriggerException("Product not found");
            }

            transact(
                new Context(
                    Operation.DELETE,
                    ExecutionMode.VIEW,
                    old,
                    null
                )
            );
        }

        List<Product> getProducts() {
            return products.values().stream()
                .sorted(Comparator.comparingInt(Product::id))
                .toList();
        }

        List<AuditRecord> getAudits() {
            return List.copyOf(audits);
        }

        List<TriggerEvent> getEvents() {
            return List.copyOf(events);
        }

        Map<Operation, Long> getReport() {
            EnumMap<Operation, Long> result =
                new EnumMap<>(Operation.class);

            for (Operation operation : Operation.values()) {
                result.put(
                    operation,
                    audits.stream()
                        .filter(a -> a.operation() == operation)
                        .count()
                );
            }

            return result;
        }

        void runTests() {
            create(
                1,
                "Enterprise Database Server",
                125000,
                10
            );

            update(1, 130000, 8);

            createThroughView(
                2,
                "Network Router",
                35000,
                15
            );

            updateThroughView(2, 39000, 12);

            deleteThroughView(2);

            if (getProducts().size() != 1) {
                throw new AssertionError(
                    "Unexpected product count"
                );
            }

            if (getAudits().size() != 5) {
                throw new AssertionError(
                    "Unexpected audit count"
                );
            }

            int previousAuditCount = getAudits().size();

            try {
                create(3, "Invalid Product", -500, 10);

                throw new AssertionError(
                    "Invalid price accepted"
                );

            } catch (ValidationException expected) {
                System.out.println(
                    "Invalid price correctly rejected"
                );
            }

            if (getAudits().size() != previousAuditCount) {
                throw new AssertionError(
                    "Failed transaction modified audit"
                );
            }

            try {
                update(1, 130000, -5);

                throw new AssertionError(
                    "Negative quantity accepted"
                );

            } catch (ValidationException expected) {
                System.out.println(
                    "Negative quantity correctly rejected"
                );
            }

            try {
                create(1, "Duplicate", 1000, 2);

                throw new AssertionError(
                    "Duplicate ID accepted"
                );

            } catch (TriggerException expected) {
                System.out.println(
                    "Duplicate ID correctly rejected"
                );
            }

            try {
                update(999, 1000, 2);

                throw new AssertionError(
                    "Missing product accepted"
                );

            } catch (TriggerException expected) {
                System.out.println(
                    "Missing product correctly rejected"
                );
            }
        }
    }

    public static void main(String[] args) {
        long start = System.nanoTime();

        try {
            Repository repository = new Repository();

            repository.runTests();

            System.out.println("\nPRODUCTS");

            repository.getProducts().forEach(
                System.out::println
            );

            System.out.println("\nAUDIT RECORDS");

            repository.getAudits().forEach(
                System.out::println
            );

            System.out.println("\nTRIGGER EVENTS");

            repository.getEvents().forEach(
                System.out::println
            );

            System.out.println("\nOPERATION REPORT");

            repository.getReport().forEach(
                (operation, count) ->
                    System.out.println(
                        operation + ": " + count
                    )
            );

            long elapsed = System.nanoTime() - start;

            System.out.printf(
                "\nExecution time: %.3f ms%n",
                elapsed / 1_000_000.0
            );

            System.out.println(
                "\nAll enterprise trigger tests passed."
            );

        } catch (Exception exception) {
            System.err.println(
                "Application failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
