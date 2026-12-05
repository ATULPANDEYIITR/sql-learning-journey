import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

/*
 * Stored Functions: Enterprise Function Management System
 *
 * Java 17 implementation.
 *
 * Features:
 * - Explicit function definitions
 * - Parameter metadata and data types
 * - IN, OUT and INOUT parameter modeling
 * - Scalar and collection return values
 * - Function registration and execution
 * - Function composition
 * - Immutable execution records
 * - Validation and exception handling
 * - Enterprise execution auditing
 */

public class Main {

    enum DataType {
        INTEGER,
        NUMERIC,
        TEXT,
        BOOLEAN,
        JSON,
        RECORD_SET
    }

    enum ParameterMode {
        IN,
        OUT,
        INOUT
    }

    enum ExecutionStatus {
        SUCCESS,
        FAILURE
    }

    record Parameter(
        String name,
        DataType type,
        ParameterMode mode,
        boolean required
    ) {
        Parameter {
            if (name == null || !name.matches("[a-z][a-z0-9_]*")) {
                throw new IllegalArgumentException(
                    "Invalid parameter name."
                );
            }

            Objects.requireNonNull(type);
            Objects.requireNonNull(mode);
        }
    }

    record FunctionDefinition(
        String name,
        List<Parameter> parameters,
        DataType returnType,
        String description,
        int version
    ) {
        FunctionDefinition {
            if (name == null ||
                !name.matches("[a-z][a-z0-9_]*")) {
                throw new IllegalArgumentException(
                    "Invalid function name."
                );
            }

            parameters = List.copyOf(parameters);

            Objects.requireNonNull(returnType);

            if (version <= 0) {
                throw new IllegalArgumentException(
                    "Version must be positive."
                );
            }

            long distinct = parameters.stream()
                .map(Parameter::name)
                .distinct()
                .count();

            if (distinct != parameters.size()) {
                throw new IllegalArgumentException(
                    "Duplicate parameter names."
                );
            }
        }
    }

    record ExecutionRecord(
        UUID executionId,
        String functionName,
        int functionVersion,
        ExecutionStatus status,
        long durationNanos,
        String resultDescription,
        String errorMessage
    ) {}

    record Account(
        long accountId,
        String accountName,
        BigDecimal balance
    ) {
        Account {
            if (accountId <= 0) {
                throw new IllegalArgumentException(
                    "Account ID must be positive."
                );
            }

            if (accountName == null || accountName.isBlank()) {
                throw new IllegalArgumentException(
                    "Account name is required."
                );
            }

            if (balance == null || balance.signum() < 0) {
                throw new IllegalArgumentException(
                    "Balance cannot be negative."
                );
            }

            balance = balance.setScale(2, RoundingMode.HALF_UP);
        }
    }

    @FunctionalInterface
    interface StoredFunction {
        Object execute(Map<String, Object> arguments);
    }

    static class FunctionExecutionException
        extends RuntimeException {

        FunctionExecutionException(String message) {
            super(message);
        }

        FunctionExecutionException(
            String message,
            Throwable cause
        ) {
            super(message, cause);
        }
    }

    static class FunctionRegistry {

        private final Map<String, FunctionDefinition> definitions =
            new LinkedHashMap<>();

        private final Map<String, StoredFunction> implementations =
            new LinkedHashMap<>();

        private final List<ExecutionRecord> auditRecords =
            new ArrayList<>();

        public void register(
            FunctionDefinition definition,
            StoredFunction implementation
        ) {
            Objects.requireNonNull(definition);
            Objects.requireNonNull(implementation);

            if (definitions.containsKey(definition.name())) {
                throw new FunctionExecutionException(
                    "Function already registered: " +
                    definition.name()
                );
            }

            definitions.put(definition.name(), definition);
            implementations.put(definition.name(), implementation);
        }

        private Map<String, Object> validateArguments(
            FunctionDefinition definition,
            Map<String, Object> arguments
        ) {
            Map<String, Object> validated = new LinkedHashMap<>();

            for (String supplied : arguments.keySet()) {
                boolean recognized = definition.parameters()
                    .stream()
                    .anyMatch(p -> p.name().equals(supplied));

                if (!recognized) {
                    throw new FunctionExecutionException(
                        "Unknown parameter: " + supplied
                    );
                }
            }

            for (Parameter parameter : definition.parameters()) {
                if (parameter.mode() == ParameterMode.OUT) {
                    continue;
                }

                if (!arguments.containsKey(parameter.name())) {
                    if (parameter.required()) {
                        throw new FunctionExecutionException(
                            "Missing parameter: " + parameter.name()
                        );
                    }

                    continue;
                }

                Object value = arguments.get(parameter.name());

                validateType(parameter, value);
                validated.put(parameter.name(), value);
            }

            return validated;
        }

        private void validateType(
            Parameter parameter,
            Object value
        ) {
            boolean valid = switch (parameter.type()) {
                case INTEGER ->
                    value instanceof Integer ||
                    value instanceof Long;

                case NUMERIC ->
                    value instanceof BigDecimal;

                case TEXT ->
                    value instanceof String;

                case BOOLEAN ->
                    value instanceof Boolean;

                case JSON ->
                    value instanceof Map<?, ?> ||
                    value instanceof List<?>;

                case RECORD_SET ->
                    value instanceof List<?>;
            };

            if (!valid) {
                throw new FunctionExecutionException(
                    "Incorrect type for parameter: " +
                    parameter.name()
                );
            }
        }

        private boolean validReturnType(
            DataType type,
            Object value
        ) {
            if (value == null) {
                return false;
            }

            return switch (type) {
                case INTEGER ->
                    value instanceof Integer ||
                    value instanceof Long;

                case NUMERIC ->
                    value instanceof BigDecimal;

                case TEXT ->
                    value instanceof String;

                case BOOLEAN ->
                    value instanceof Boolean;

                case JSON ->
                    value instanceof Map<?, ?> ||
                    value instanceof List<?>;

                case RECORD_SET ->
                    value instanceof List<?>;
            };
        }

        public Object execute(
            String name,
            Map<String, Object> arguments
        ) {
            FunctionDefinition definition = definitions.get(name);
            StoredFunction implementation = implementations.get(name);

            if (definition == null || implementation == null) {
                throw new FunctionExecutionException(
                    "Function not found: " + name
                );
            }

            UUID executionId = UUID.randomUUID();
            long started = System.nanoTime();

            try {
                Map<String, Object> validated =
                    validateArguments(definition, arguments);

                Object result = implementation.execute(
                    Collections.unmodifiableMap(validated)
                );

                if (!validReturnType(
                    definition.returnType(),
                    result
                )) {
                    throw new FunctionExecutionException(
                        "Function return type mismatch."
                    );
                }

                long duration = System.nanoTime() - started;

                auditRecords.add(new ExecutionRecord(
                    executionId,
                    name,
                    definition.version(),
                    ExecutionStatus.SUCCESS,
                    duration,
                    result.toString(),
                    null
                ));

                return result;

            } catch (RuntimeException error) {
                long duration = System.nanoTime() - started;

                auditRecords.add(new ExecutionRecord(
                    executionId,
                    name,
                    definition.version(),
                    ExecutionStatus.FAILURE,
                    duration,
                    null,
                    error.getMessage()
                ));

                throw error;
            }
        }

        public List<ExecutionRecord> auditRecords() {
            return List.copyOf(auditRecords);
        }

        public List<FunctionDefinition> definitions() {
            return List.copyOf(definitions.values());
        }
    }

    static class FunctionService {

        private final FunctionRegistry registry;

        FunctionService(FunctionRegistry registry) {
            this.registry = registry;
        }

        private static BigDecimal decimal(
            Map<String, Object> arguments,
            String key
        ) {
            return (BigDecimal) arguments.get(key);
        }

        private static void validateAmount(BigDecimal amount) {
            if (amount == null ||
                amount.signum() < 0 ||
                amount.scale() > 4 ||
                amount.precision() > 18) {
                throw new FunctionExecutionException(
                    "Invalid monetary amount."
                );
            }
        }

        void registerBusinessFunctions() {

            registry.register(
                new FunctionDefinition(
                    "calculate_total",
                    List.of(
                        new Parameter(
                            "unit_price",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        ),
                        new Parameter(
                            "quantity",
                            DataType.INTEGER,
                            ParameterMode.IN,
                            true
                        )
                    ),
                    DataType.NUMERIC,
                    "Calculate order total.",
                    1
                ),
                arguments -> {
                    BigDecimal price = decimal(
                        arguments, "unit_price"
                    );

                    validateAmount(price);

                    long quantity = ((Number)
                        arguments.get("quantity")).longValue();

                    if (quantity < 0 || quantity > 1_000_000) {
                        throw new FunctionExecutionException(
                            "Invalid quantity."
                        );
                    }

                    return price.multiply(
                        BigDecimal.valueOf(quantity)
                    ).setScale(2, RoundingMode.HALF_UP);
                }
            );

            registry.register(
                new FunctionDefinition(
                    "calculate_tax",
                    List.of(
                        new Parameter(
                            "amount",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        ),
                        new Parameter(
                            "tax_rate",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        )
                    ),
                    DataType.NUMERIC,
                    "Calculate applicable tax.",
                    1
                ),
                arguments -> {
                    BigDecimal amount = decimal(
                        arguments, "amount"
                    );

                    BigDecimal rate = decimal(
                        arguments, "tax_rate"
                    );

                    validateAmount(amount);

                    if (rate.signum() < 0 ||
                        rate.compareTo(new BigDecimal("100")) > 0) {
                        throw new FunctionExecutionException(
                            "Tax rate must be between 0 and 100."
                        );
                    }

                    return amount.multiply(rate)
                        .divide(
                            new BigDecimal("100"),
                            2,
                            RoundingMode.HALF_UP
                        );
                }
            );

            registry.register(
                new FunctionDefinition(
                    "calculate_invoice",
                    List.of(
                        new Parameter(
                            "amount",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        ),
                        new Parameter(
                            "tax_rate",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        )
                    ),
                    DataType.NUMERIC,
                    "Compose amount and tax functions.",
                    1
                ),
                arguments -> {
                    BigDecimal amount = decimal(
                        arguments, "amount"
                    );

                    BigDecimal tax = (BigDecimal) registry.execute(
                        "calculate_tax",
                        Map.of(
                            "amount", amount,
                            "tax_rate", decimal(
                                arguments, "tax_rate"
                            )
                        )
                    );

                    return amount.add(tax).setScale(2);
                }
            );

            registry.register(
                new FunctionDefinition(
                    "classify_transaction",
                    List.of(
                        new Parameter(
                            "amount",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        )
                    ),
                    DataType.TEXT,
                    "Classify transaction exposure.",
                    1
                ),
                arguments -> {
                    BigDecimal amount = decimal(
                        arguments, "amount"
                    );

                    validateAmount(amount);

                    if (amount.compareTo(
                        new BigDecimal("100000")
                    ) >= 0) {
                        return "HIGH_VALUE";
                    }

                    if (amount.compareTo(
                        new BigDecimal("10000")
                    ) >= 0) {
                        return "MEDIUM_VALUE";
                    }

                    return "STANDARD";
                }
            );

            registry.register(
                new FunctionDefinition(
                    "calculate_balance",
                    List.of(
                        new Parameter(
                            "opening_balance",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        ),
                        new Parameter(
                            "credit",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        ),
                        new Parameter(
                            "debit",
                            DataType.NUMERIC,
                            ParameterMode.IN,
                            true
                        )
                    ),
                    DataType.NUMERIC,
                    "Return the calculated account balance.",
                    1
                ),
                arguments -> {
                    BigDecimal opening = decimal(
                        arguments, "opening_balance"
                    );

                    BigDecimal credit = decimal(
                        arguments, "credit"
                    );

                    BigDecimal debit = decimal(
                        arguments, "debit"
                    );

                    validateAmount(opening);
                    validateAmount(credit);
                    validateAmount(debit);

                    BigDecimal balance = opening
                        .add(credit)
                        .subtract(debit);

                    if (balance.signum() < 0) {
                        throw new FunctionExecutionException(
                            "Insufficient balance."
                        );
                    }

                    return balance.setScale(2);
                }
            );
        }
    }

    private static Map<String, Object> arguments(
        Object... values
    ) {
        if (values.length % 2 != 0) {
            throw new IllegalArgumentException(
                "Arguments must be key-value pairs."
            );
        }

        Map<String, Object> result = new LinkedHashMap<>();

        for (int i = 0; i < values.length; i += 2) {
            result.put(
                (String) values[i],
                values[i + 1]
            );
        }

        return result;
    }

    private static void runTests(FunctionRegistry registry) {
        BigDecimal total = (BigDecimal) registry.execute(
            "calculate_total",
            arguments(
                "unit_price", new BigDecimal("250.00"),
                "quantity", 4
            )
        );

        if (total.compareTo(new BigDecimal("1000.00")) != 0) {
            throw new AssertionError("Total calculation failed.");
        }

        BigDecimal invoice = (BigDecimal) registry.execute(
            "calculate_invoice",
            arguments(
                "amount", new BigDecimal("1000.00"),
                "tax_rate", new BigDecimal("18")
            )
        );

        if (invoice.compareTo(new BigDecimal("1180.00")) != 0) {
            throw new AssertionError("Invoice calculation failed.");
        }

        boolean rejected = false;

        try {
            registry.execute(
                "calculate_tax",
                arguments(
                    "amount", new BigDecimal("1000"),
                    "tax_rate", new BigDecimal("150")
                )
            );
        } catch (FunctionExecutionException exception) {
            rejected = true;
        }

        if (!rejected) {
            throw new AssertionError(
                "Invalid tax rate was accepted."
            );
        }

        System.out.println("All Java 17 tests passed.");
    }

    public static void main(String[] args) {

        FunctionRegistry registry = new FunctionRegistry();

        FunctionService service = new FunctionService(registry);
        service.registerBusinessFunctions();

        System.out.println("ENTERPRISE STORED FUNCTION SYSTEM");
        System.out.println("=================================");

        System.out.println("\n1. Function definitions");

        registry.definitions().forEach(definition -> {
            System.out.println(
                definition.name() +
                " -> " + definition.returnType() +
                " | Version " + definition.version()
            );
        });

        System.out.println("\n2. Function execution");

        BigDecimal total = (BigDecimal) registry.execute(
            "calculate_total",
            arguments(
                "unit_price", new BigDecimal("450.50"),
                "quantity", 6
            )
        );

        System.out.println("Order total: " + total);

        BigDecimal invoice = (BigDecimal) registry.execute(
            "calculate_invoice",
            arguments(
                "amount", new BigDecimal("10000.00"),
                "tax_rate", new BigDecimal("18")
            )
        );

        System.out.println("Invoice: " + invoice);

        String classification = (String) registry.execute(
            "classify_transaction",
            arguments(
                "amount", new BigDecimal("150000")
            )
        );

        System.out.println("Classification: " + classification);

        BigDecimal balance = (BigDecimal) registry.execute(
            "calculate_balance",
            arguments(
                "opening_balance", new BigDecimal("50000"),
                "credit", new BigDecimal("15000"),
                "debit", new BigDecimal("10000")
            )
        );

        System.out.println("Closing balance: " + balance);

        System.out.println("\n3. Automated validation");
        runTests(registry);

        System.out.println("\n4. Execution audit");

        registry.auditRecords().forEach(record ->
            System.out.println(
                record.functionName() +
                " | " + record.status() +
                " | " + record.durationNanos() + " ns"
            )
        );

        System.out.println("\n5. Execution statistics");

        Map<ExecutionStatus, Long> statistics =
            registry.auditRecords()
                .stream()
                .collect(Collectors.groupingBy(
                    ExecutionRecord::status,
                    Collectors.counting()
                ));

        System.out.println(statistics);

        System.out.println("\nExecution completed.");
    }
}
