import java.util.*;
import java.util.concurrent.*;
import java.util.stream.Collectors;

/**
 * PostgreSQL Statistics: Enterprise Query Optimization Model
 *
 * Java 17 implementation covering:
 * - Statistics collection
 * - ANALYZE lifecycle
 * - MCV and histogram construction
 * - Column selectivity
 * - Cardinality estimation
 * - Extended statistics
 * - Join estimation
 * - Statistics versioning
 * - Asynchronous statistics collection
 * - Query diagnostics and Q-error
 *
 * Compile:
 * javac PostgreSQLStatistics.java
 *
 * Run:
 * java PostgreSQLStatistics
 */

public class PostgreSQLStatistics {

    // -----------------------------------------------------
    // 1. Enumerations
    // -----------------------------------------------------

    enum StatisticsState {
        NOT_ANALYZED,
        CURRENT,
        STALE
    }

    enum StatisticsKind {
        BASIC,
        MCV,
        HISTOGRAM,
        DEPENDENCIES,
        N_DISTINCT
    }

    enum Operator {
        EQUAL,
        NOT_EQUAL,
        GREATER,
        GREATER_EQUAL,
        LESS,
        LESS_EQUAL,
        IS_NULL
    }

    // -----------------------------------------------------
    // 2. Exceptions
    // -----------------------------------------------------

    static class StatisticsException extends RuntimeException {
        StatisticsException(String message) {
            super(message);
        }
    }

    static class ValidationException extends StatisticsException {
        ValidationException(String message) {
            super(message);
        }
    }

    // -----------------------------------------------------
    // 3. Immutable domain records
    // -----------------------------------------------------

    record Predicate(
        String column,
        Operator operator,
        Double value
    ) {
        Predicate {
            Objects.requireNonNull(column);
            Objects.requireNonNull(operator);
        }
    }

    record MCV(
        Double value,
        double frequency
    ) {}

    record ColumnStatistics(
        double nullFraction,
        int distinctCount,
        List<MCV> mostCommonValues,
        List<Double> histogram,
        double averageWidth,
        double correlation
    ) {
        ColumnStatistics {
            mostCommonValues = List.copyOf(mostCommonValues);
            histogram = List.copyOf(histogram);
        }
    }

    record TableStatistics(
        long analyzedVersion,
        int rowCount,
        int pageCount,
        Map<String, ColumnStatistics> columns,
        long analyzedAt
    ) {
        TableStatistics {
            columns = Map.copyOf(columns);
        }
    }

    record Estimate(
        double estimatedRows,
        long actualRows,
        double selectivity,
        double estimatedCost,
        double qError
    ) {}

    record ExtendedStatistics(
        Set<String> columns,
        StatisticsKind kind,
        int jointDistinctCount,
        Map<String, Double> dependencies
    ) {
        ExtendedStatistics {
            columns = Set.copyOf(columns);
            dependencies = Map.copyOf(dependencies);
        }
    }

    // -----------------------------------------------------
    // 4. Table and row model
    // -----------------------------------------------------

    record DataRow(
        int id,
        String region,
        String customerType,
        Double amount,
        Double score
    ) {
        DataRow {
            if (id <= 0) {
                throw new ValidationException(
                    "ID must be positive."
                );
            }

            Objects.requireNonNull(region);
            Objects.requireNonNull(customerType);
        }

        Object value(String column) {
            return switch (column) {
                case "id" -> id;
                case "region" -> region;
                case "customer_type" -> customerType;
                case "amount" -> amount;
                case "score" -> score;
                default -> throw new ValidationException(
                    "Unknown column: " + column
                );
            };
        }
    }

    static class DataTable {
        private final String name;
        private final List<DataRow> rows = new ArrayList<>();
        private final Set<String> columns = Set.of(
            "id",
            "region",
            "customer_type",
            "amount",
            "score"
        );

        private long version = 0;
        private TableStatistics statistics;

        DataTable(String name) {
            if (name == null || name.isBlank()) {
                throw new ValidationException(
                    "Table name is required."
                );
            }

            this.name = name;
        }

        synchronized void insert(DataRow row) {
            rows.add(Objects.requireNonNull(row));
            version++;
        }

        synchronized void bulkInsert(Collection<DataRow> records) {
            for (DataRow row : records) {
                insert(row);
            }
        }

        synchronized List<DataRow> snapshot() {
            return List.copyOf(rows);
        }

        synchronized long version() {
            return version;
        }

        synchronized int size() {
            return rows.size();
        }

        String name() {
            return name;
        }

        boolean hasColumn(String column) {
            return columns.contains(column);
        }

        synchronized StatisticsState state() {
            if (statistics == null) {
                return StatisticsState.NOT_ANALYZED;
            }

            return statistics.analyzedVersion() == version
                ? StatisticsState.CURRENT
                : StatisticsState.STALE;
        }

        synchronized TableStatistics getStatistics() {
            if (statistics == null) {
                throw new StatisticsException(
                    "ANALYZE required for " + name
                );
            }

            if (state() != StatisticsState.CURRENT) {
                throw new StatisticsException(
                    "Statistics are stale for " + name
                );
            }

            return statistics;
        }

        synchronized void updateStatistics(
            TableStatistics statistics
        ) {
            this.statistics = statistics;
        }
    }

    // -----------------------------------------------------
    // 5. Statistics collector
    // -----------------------------------------------------

    static class StatisticsCollector {

        private final int target;

        StatisticsCollector(int target) {
            if (target < 2) {
                throw new ValidationException(
                    "Statistics target must be at least 2."
                );
            }

            this.target = target;
        }

        private ColumnStatistics collectColumn(
            List<Object> values
        ) {
            int total = values.size();

            List<Object> nonNull = values.stream()
                .filter(Objects::nonNull)
                .toList();

            double nullFraction = total == 0
                ? 0.0
                : (double) (total - nonNull.size()) / total;

            Map<Double, Long> frequencies = new HashMap<>();

            List<Double> numeric = new ArrayList<>();

            for (Object value : nonNull) {
                if (value instanceof Number number) {
                    double numericValue = number.doubleValue();

                    if (!Double.isFinite(numericValue)) {
                        throw new ValidationException(
                            "Non-finite numeric value."
                        );
                    }

                    numeric.add(numericValue);

                    frequencies.merge(
                        numericValue,
                        1L,
                        Long::sum
                    );
                }
            }

            List<MCV> mcv = frequencies.entrySet()
                .stream()
                .sorted(
                    Map.Entry.<Double, Long>comparingByValue()
                        .reversed()
                )
                .limit(target)
                .map(entry -> new MCV(
                    entry.getKey(),
                    (double) entry.getValue() /
                        Math.max(numeric.size(), 1)
                ))
                .toList();

            numeric.sort(Double::compare);

            List<Double> histogram = new ArrayList<>();

            int bucketCount = Math.min(
                target,
                numeric.size()
            );

            for (int i = 0; i < bucketCount; i++) {
                int position = bucketCount == 1
                    ? 0
                    : (int) Math.round(
                        (double) i * (numeric.size() - 1) /
                        (bucketCount - 1)
                    );

                histogram.add(numeric.get(position));
            }

            double averageWidth = nonNull.isEmpty()
                ? 0.0
                : nonNull.stream()
                    .mapToInt(value ->
                        value.toString().length()
                    )
                    .average()
                    .orElse(0.0);

            return new ColumnStatistics(
                nullFraction,
                frequencies.size(),
                mcv,
                histogram,
                averageWidth,
                calculateCorrelation(numeric)
            );
        }

        private double calculateCorrelation(List<Double> values) {
            if (values.size() < 2) {
                return 0.0;
            }

            double meanX = (values.size() - 1) / 2.0;

            double meanY = values.stream()
                .mapToDouble(Double::doubleValue)
                .average()
                .orElse(0.0);

            double numerator = 0.0;
            double sumX = 0.0;
            double sumY = 0.0;

            for (int i = 0; i < values.size(); i++) {
                double dx = i - meanX;
                double dy = values.get(i) - meanY;

                numerator += dx * dy;
                sumX += dx * dx;
                sumY += dy * dy;
            }

            double denominator = Math.sqrt(sumX * sumY);

            return denominator == 0
                ? 0
                : numerator / denominator;
        }

        TableStatistics analyze(DataTable table) {
            List<DataRow> snapshot = table.snapshot();
            long version = table.version();

            Map<String, ColumnStatistics> statistics =
                new HashMap<>();

            for (String column : List.of(
                "id",
                "amount",
                "score"
            )) {
                List<Object> values = snapshot.stream()
                    .map(row -> row.value(column))
                    .collect(Collectors.toList());

                statistics.put(
                    column,
                    collectColumn(values)
                );
            }

            TableStatistics result = new TableStatistics(
                version,
                snapshot.size(),
                (snapshot.size() + 99) / 100,
                statistics,
                System.currentTimeMillis()
            );

            // Do not publish a snapshot if concurrent writes occurred.
            if (table.version() != version) {
                throw new StatisticsException(
                    "Table changed during ANALYZE; retry required."
                );
            }

            table.updateStatistics(result);

            return result;
        }
    }

    // -----------------------------------------------------
    // 6. Extended statistics service
    // -----------------------------------------------------

    static class ExtendedStatisticsService {

        ExtendedStatistics collect(
            DataTable table,
            String firstColumn,
            String secondColumn,
            StatisticsKind kind
        ) {
            if (!table.hasColumn(firstColumn) ||
                !table.hasColumn(secondColumn)) {

                throw new ValidationException(
                    "Invalid extended statistics columns."
                );
            }

            if (firstColumn.equals(secondColumn)) {
                throw new ValidationException(
                    "Columns must be different."
                );
            }

            Map<Object, Set<Object>> dependencies =
                new HashMap<>();

            Set<List<Object>> combinations = new HashSet<>();

            for (DataRow row : table.snapshot()) {
                Object first = row.value(firstColumn);
                Object second = row.value(secondColumn);

                dependencies.computeIfAbsent(
                    first,
                    ignored -> new HashSet<>()
                ).add(second);

                combinations.add(List.of(
                    String.valueOf(first),
                    String.valueOf(second)
                ));
            }

            long deterministic = dependencies.values()
                .stream()
                .filter(values -> values.size() == 1)
                .count();

            double dependencyStrength =
                dependencies.isEmpty()
                ? 0
                : (double) deterministic / dependencies.size();

            return new ExtendedStatistics(
                Set.of(firstColumn, secondColumn),
                kind,
                combinations.size(),
                Map.of(
                    firstColumn + "->" + secondColumn,
                    dependencyStrength
                )
            );
        }
    }

    // -----------------------------------------------------
    // 7. Query evaluation
    // -----------------------------------------------------

    static class QueryPlanner {

        private boolean evaluate(
            DataRow row,
            Predicate predicate
        ) {
            Object raw = row.value(predicate.column());

            if (predicate.operator() == Operator.IS_NULL) {
                return raw == null;
            }

            if (!(raw instanceof Number actualNumber) ||
                predicate.value() == null) {
                return false;
            }

            double actual = actualNumber.doubleValue();
            double expected = predicate.value();

            return switch (predicate.operator()) {
                case EQUAL -> actual == expected;
                case NOT_EQUAL -> actual != expected;
                case GREATER -> actual > expected;
                case GREATER_EQUAL -> actual >= expected;
                case LESS -> actual < expected;
                case LESS_EQUAL -> actual <= expected;
                case IS_NULL -> raw == null;
            };
        }

        double selectivity(
            DataTable table,
            Predicate predicate
        ) {
            TableStatistics tableStatistics =
                table.getStatistics();

            ColumnStatistics column =
                tableStatistics.columns().get(
                    predicate.column()
                );

            if (column == null) {
                throw new ValidationException(
                    "No numeric statistics for " +
                    predicate.column()
                );
            }

            if (predicate.operator() == Operator.IS_NULL) {
                return column.nullFraction();
            }

            if (predicate.operator() == Operator.EQUAL) {
                if (predicate.value() == null) {
                    return 0;
                }

                Optional<MCV> common = column
                    .mostCommonValues()
                    .stream()
                    .filter(mcv ->
                        Objects.equals(
                            mcv.value(),
                            predicate.value()
                        )
                    )
                    .findFirst();

                if (common.isPresent()) {
                    return (1 - column.nullFraction()) *
                        common.get().frequency();
                }

                return column.distinctCount() == 0
                    ? 0
                    : (1 - column.nullFraction()) /
                        column.distinctCount();
            }

            if (predicate.operator() == Operator.NOT_EQUAL) {
                return Math.max(
                    0,
                    1 - column.nullFraction() -
                    selectivity(
                        table,
                        new Predicate(
                            predicate.column(),
                            Operator.EQUAL,
                            predicate.value()
                        )
                    )
                );
            }

            if (predicate.value() == null) {
                throw new ValidationException(
                    "Range value cannot be null."
                );
            }

            List<Double> histogram = column.histogram();

            if (histogram.isEmpty()) {
                return 0.333333;
            }

            double fraction = histogram.stream()
                .filter(value -> value < predicate.value())
                .count() / (double) histogram.size();

            return switch (predicate.operator()) {
                case LESS, LESS_EQUAL ->
                    fraction * (1 - column.nullFraction());

                case GREATER, GREATER_EQUAL ->
                    (1 - fraction) * (1 - column.nullFraction());

                default -> throw new ValidationException(
                    "Unsupported operator."
                );
            };
        }

        Estimate estimate(
            DataTable table,
            List<Predicate> predicates
        ) {
            TableStatistics statistics =
                table.getStatistics();

            double selectivity = 1.0;

            // This is the independence approximation.
            for (Predicate predicate : predicates) {
                selectivity *= selectivity(
                    table,
                    predicate
                );
            }

            selectivity = Math.max(
                0,
                Math.min(1, selectivity)
            );

            double estimatedRows =
                statistics.rowCount() * selectivity;

            long actualRows = table.snapshot()
                .stream()
                .filter(row -> predicates.stream()
                    .allMatch(predicate ->
                        evaluate(row, predicate)
                    )
                )
                .count();

            double estimatedCost =
                statistics.pageCount() +
                estimatedRows * 0.01;

            double qError = Math.max(
                Math.max(estimatedRows, 1) /
                    Math.max(actualRows, 1),
                Math.max(actualRows, 1) /
                    Math.max(estimatedRows, 1)
            );

            return new Estimate(
                estimatedRows,
                actualRows,
                selectivity,
                estimatedCost,
                qError
            );
        }

        double estimateJoin(
            DataTable left,
            DataTable right,
            String leftColumn,
            String rightColumn
        ) {
            TableStatistics leftStatistics =
                left.getStatistics();

            TableStatistics rightStatistics =
                right.getStatistics();

            ColumnStatistics leftColumnStatistics =
                leftStatistics.columns().get(leftColumn);

            ColumnStatistics rightColumnStatistics =
                rightStatistics.columns().get(rightColumn);

            if (leftColumnStatistics == null ||
                rightColumnStatistics == null) {

                throw new ValidationException(
                    "Join statistics are unavailable."
                );
            }

            int denominator = Math.max(
                1,
                Math.max(
                    leftColumnStatistics.distinctCount(),
                    rightColumnStatistics.distinctCount()
                )
            );

            return (
                (double) leftStatistics.rowCount() *
                rightStatistics.rowCount()
            ) / denominator;
        }
    }

    // -----------------------------------------------------
    // 8. Enterprise reporting
    // -----------------------------------------------------

    static class StatisticsReport {

        static void print(
            String title,
            Estimate estimate
        ) {
            System.out.println("\n" + title);
            System.out.println("--------------------------------");

            System.out.printf(
                "Estimated rows: %.2f%n",
                estimate.estimatedRows()
            );

            System.out.println(
                "Actual rows: " + estimate.actualRows()
            );

            System.out.printf(
                "Selectivity: %.4f%n",
                estimate.selectivity()
            );

            System.out.printf(
                "Q-error: %.4f%n",
                estimate.qError()
            );

            System.out.printf(
                "Estimated cost: %.4f%n",
                estimate.estimatedCost()
            );
        }
    }

    // -----------------------------------------------------
    // 9. Workload creation
    // -----------------------------------------------------

    static DataTable createCustomers() {
        DataTable customers = new DataTable("customers");

        String[] regions = {
            "North", "South", "East", "West"
        };

        for (int id = 1; id <= 1000; id++) {
            String region = regions[(id - 1) % 4];

            String type =
                region.equals("North") || region.equals("West")
                ? "Corporate"
                : "Retail";

            customers.insert(new DataRow(
                id,
                region,
                type,
                (double) ((id % 4 + 1) * 10000),
                id % 10 == 0 ? null : (double) (id % 100)
            ));
        }

        return customers;
    }

    static DataTable createOrders() {
        DataTable orders = new DataTable("orders");

        Random random = new Random(42);

        String[] regions = {
            "North", "South", "East", "West"
        };

        String[] types = {
            "Corporate", "Retail"
        };

        for (int id = 1; id <= 5000; id++) {
            orders.insert(new DataRow(
                id,
                regions[(id - 1) % 4],
                types[(id - 1) % 2],
                100 + random.nextDouble() * 49900,
                null
            ));
        }

        return orders;
    }

    // -----------------------------------------------------
    // 10. Main execution
    // -----------------------------------------------------

    public static void main(String[] args)
        throws InterruptedException {

        DataTable customers = createCustomers();
        DataTable orders = createOrders();

        StatisticsCollector collector =
            new StatisticsCollector(20);

        QueryPlanner planner = new QueryPlanner();

        // Missing statistics are treated as a planning failure.
        try {
            planner.estimate(customers, List.of());
        } catch (StatisticsException exception) {
            System.out.println(
                "Expected failure: " + exception.getMessage()
            );
        }

        // Independent tables can be analyzed concurrently.
        ExecutorService executor =
            Executors.newFixedThreadPool(2);

        try {
            Future<TableStatistics> customerJob =
                executor.submit(() ->
                    collector.analyze(customers)
                );

            Future<TableStatistics> orderJob =
                executor.submit(() ->
                    collector.analyze(orders)
                );

            customerJob.get();
            orderJob.get();

        } catch (ExecutionException exception) {
            throw new StatisticsException(
                "ANALYZE job failed: " +
                exception.getCause().getMessage()
            );
        } finally {
            executor.shutdown();
        }

        System.out.println("\nANALYZE completed.");

        Estimate regionEstimate = planner.estimate(
            customers,
            List.of(
                new Predicate(
                    "id",
                    Operator.GREATER,
                    500.0
                )
            )
        );

        StatisticsReport.print(
            "CUSTOMER ID QUERY",
            regionEstimate
        );

        Estimate amountEstimate = planner.estimate(
            orders,
            List.of(
                new Predicate(
                    "amount",
                    Operator.GREATER,
                    25000.0
                )
            )
        );

        StatisticsReport.print(
            "ORDER AMOUNT QUERY",
            amountEstimate
        );

        ExtendedStatisticsService extendedService =
            new ExtendedStatisticsService();

        ExtendedStatistics extended =
            extendedService.collect(
                customers,
                "region",
                "customer_type",
                StatisticsKind.DEPENDENCIES
            );

        System.out.println("\nEXTENDED STATISTICS");
        System.out.println(
            "Joint distinct count: " +
            extended.jointDistinctCount()
        );

        System.out.println(
            "Dependencies: " +
            extended.dependencies()
        );

        double joinEstimate = planner.estimateJoin(
            customers,
            orders,
            "id",
            "id"
        );

        System.out.printf(
            "%nEstimated join cardinality: %.2f%n",
            joinEstimate
        );

        // Insert invalidates the old statistics version.
        customers.insert(new DataRow(
            1001,
            "North",
            "Corporate",
            50000.0,
            95.0
        ));

        System.out.println(
            "\nStatistics state after insertion: " +
            customers.state()
        );

        try {
            planner.estimate(
                customers,
                List.of()
            );
        } catch (StatisticsException exception) {
            System.out.println(
                "Expected stale-statistics failure: " +
                exception.getMessage()
            );
        }

        collector.analyze(customers);

        if (customers.state() != StatisticsState.CURRENT) {
            throw new StatisticsException(
                "Statistics refresh failed."
            );
        }

        System.out.println(
            "Statistics refreshed: " + customers.state()
        );

        if (regionEstimate.actualRows() != 500) {
            throw new StatisticsException(
                "Customer validation failed."
            );
        }

        System.out.println(
            "\nAll enterprise validation checks passed."
        );
    }
}
