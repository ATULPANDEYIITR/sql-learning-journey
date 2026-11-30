import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;

/**
 * Advanced Query Tuning
 *
 * Enterprise database performance assessment system.
 *
 * Java version: 17
 * Dependencies: Java standard library only.
 */
public class AdvancedQueryTuning {

    enum AccessMethod {
        SEQUENTIAL_SCAN,
        INDEX_SCAN,
        INDEX_ONLY_SCAN,
        BITMAP_SCAN
    }

    enum JoinMethod {
        NONE,
        NESTED_LOOP,
        HASH_JOIN,
        MERGE_JOIN
    }

    enum Severity {
        INFO,
        WARNING,
        HIGH,
        CRITICAL
    }

    enum QueryStatus {
        REGISTERED,
        RUNNING,
        COMPLETED,
        FAILED
    }

    record TableStatistics(
        String tableName,
        long estimatedRows,
        long actualRows,
        Instant lastAnalyzed,
        boolean statisticsAvailable
    ) {
        TableStatistics {
            Objects.requireNonNull(tableName);
            Objects.requireNonNull(lastAnalyzed);

            if (tableName.isBlank()) {
                throw new IllegalArgumentException(
                    "Table name cannot be blank."
                );
            }

            if (estimatedRows < 0 || actualRows < 0) {
                throw new IllegalArgumentException(
                    "Row estimates cannot be negative."
                );
            }
        }

        double estimationRatio() {
            if (estimatedRows == 0) {
                return actualRows == 0
                    ? 1.0
                    : Double.POSITIVE_INFINITY;
            }

            return (double) actualRows / estimatedRows;
        }
    }

    record QueryMetrics(
        double executionTimeMs,
        long rowsReturned,
        long sharedBufferHits,
        long sharedBufferReads,
        long tempBlocksWritten
    ) {
        QueryMetrics {
            if (
                !Double.isFinite(executionTimeMs) ||
                executionTimeMs < 0 ||
                rowsReturned < 0 ||
                sharedBufferHits < 0 ||
                sharedBufferReads < 0 ||
                tempBlocksWritten < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid query execution metrics."
                );
            }
        }
    }

    record Finding(
        Severity severity,
        String category,
        String description,
        String recommendation
    ) {
        Finding {
            Objects.requireNonNull(severity);
            Objects.requireNonNull(category);
            Objects.requireNonNull(description);
            Objects.requireNonNull(recommendation);
        }
    }

    record TuningPolicy(
        double maximumLatencyMs,
        double maximumEstimationRatio,
        long sequentialScanThreshold,
        long bufferReadThreshold,
        boolean blockCriticalQueries
    ) {
        TuningPolicy {
            if (
                maximumLatencyMs <= 0 ||
                maximumEstimationRatio <= 1 ||
                sequentialScanThreshold < 0 ||
                bufferReadThreshold < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid tuning policy."
                );
            }
        }

        static TuningPolicy enterpriseDefault() {
            return new TuningPolicy(
                1000,
                10,
                10000,
                100000,
                true
            );
        }
    }

    static final class PlanNode {
        private final String name;
        private final AccessMethod accessMethod;
        private final JoinMethod joinMethod;
        private final double estimatedRows;
        private final double actualRows;
        private final double estimatedCost;
        private final boolean diskSpill;
        private final List<PlanNode> children;

        PlanNode(
            String name,
            AccessMethod accessMethod,
            JoinMethod joinMethod,
            double estimatedRows,
            double actualRows,
            double estimatedCost,
            boolean diskSpill,
            List<PlanNode> children
        ) {
            this.name = Objects.requireNonNull(name);
            this.accessMethod = Objects.requireNonNull(accessMethod);
            this.joinMethod = Objects.requireNonNull(joinMethod);

            if (
                !Double.isFinite(estimatedRows) ||
                !Double.isFinite(actualRows) ||
                !Double.isFinite(estimatedCost) ||
                estimatedRows < 0 ||
                actualRows < 0 ||
                estimatedCost < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid plan node measurements."
                );
            }

            this.estimatedRows = estimatedRows;
            this.actualRows = actualRows;
            this.estimatedCost = estimatedCost;
            this.diskSpill = diskSpill;

            this.children = List.copyOf(
                Objects.requireNonNull(children)
            );
        }

        String name() {
            return name;
        }

        AccessMethod accessMethod() {
            return accessMethod;
        }

        JoinMethod joinMethod() {
            return joinMethod;
        }

        double estimatedRows() {
            return estimatedRows;
        }

        double actualRows() {
            return actualRows;
        }

        boolean diskSpill() {
            return diskSpill;
        }

        List<PlanNode> children() {
            return children;
        }
    }

    static final class QueryExecution {
        private final UUID id;
        private final String sql;
        private final String fingerprint;
        private QueryStatus status;
        private final Instant createdAt;
        private Optional<QueryMetrics> metrics;
        private Optional<String> failure;

        QueryExecution(String sql) {
            if (sql == null || sql.isBlank()) {
                throw new IllegalArgumentException(
                    "SQL cannot be empty."
                );
            }

            if (sql.length() > 100000) {
                throw new IllegalArgumentException(
                    "SQL exceeds maximum size."
                );
            }

            this.id = UUID.randomUUID();
            this.sql = sql;
            this.fingerprint = Integer.toHexString(
                sql.replaceAll("\\s+", " ").trim().hashCode()
            );
            this.status = QueryStatus.REGISTERED;
            this.createdAt = Instant.now();
            this.metrics = Optional.empty();
            this.failure = Optional.empty();
        }

        void transition(QueryStatus next) {
            Map<QueryStatus, EnumSet<QueryStatus>> allowed =
                Map.of(
                    QueryStatus.REGISTERED,
                    EnumSet.of(QueryStatus.RUNNING),
                    QueryStatus.RUNNING,
                    EnumSet.of(
                        QueryStatus.COMPLETED,
                        QueryStatus.FAILED
                    ),
                    QueryStatus.COMPLETED,
                    EnumSet.noneOf(QueryStatus.class),
                    QueryStatus.FAILED,
                    EnumSet.noneOf(QueryStatus.class)
                );

            if (!allowed.get(status).contains(next)) {
                throw new IllegalStateException(
                    "Invalid query state transition."
                );
            }

            status = next;
        }

        void complete(QueryMetrics metrics) {
            this.metrics = Optional.of(metrics);
            transition(QueryStatus.COMPLETED);
        }

        void fail(String reason) {
            if (reason == null || reason.isBlank()) {
                throw new IllegalArgumentException(
                    "Failure reason is required."
                );
            }

            failure = Optional.of(reason);
            transition(QueryStatus.FAILED);
        }

        UUID id() {
            return id;
        }

        String sql() {
            return sql;
        }

        String fingerprint() {
            return fingerprint;
        }

        QueryStatus status() {
            return status;
        }

        Instant createdAt() {
            return createdAt;
        }
    }

    interface PlanEvaluator {
        List<Finding> evaluate(
            PlanNode root,
            QueryMetrics metrics
        );
    }

    static final class EnterprisePlanEvaluator
        implements PlanEvaluator {

        private final TuningPolicy policy;

        EnterprisePlanEvaluator(TuningPolicy policy) {
            this.policy = Objects.requireNonNull(policy);
        }

        @Override
        public List<Finding> evaluate(
            PlanNode root,
            QueryMetrics metrics
        ) {
            List<Finding> findings = new ArrayList<>();

            inspectNode(root, findings);

            if (
                metrics.executionTimeMs() >
                policy.maximumLatencyMs()
            ) {
                findings.add(new Finding(
                    Severity.CRITICAL,
                    "LATENCY",
                    "Query exceeds the enterprise latency limit.",
                    "Inspect I/O, plan operators, locks and cardinality."
                ));
            }

            if (
                metrics.sharedBufferReads() >
                policy.bufferReadThreshold()
            ) {
                findings.add(new Finding(
                    Severity.HIGH,
                    "BUFFER READS",
                    "Excessive shared buffer reads detected.",
                    "Inspect the working set and physical I/O."
                ));
            }

            if (metrics.tempBlocksWritten() > 0) {
                findings.add(new Finding(
                    Severity.HIGH,
                    "TEMPORARY I/O",
                    "Temporary blocks were written to disk.",
                    "Inspect sort and hash operations and memory limits."
                ));
            }

            if (findings.isEmpty()) {
                findings.add(new Finding(
                    Severity.INFO,
                    "PLAN REVIEW",
                    "No configured performance issue detected.",
                    "Continue observing actual workload behavior."
                ));
            }

            return List.copyOf(findings);
        }

        private void inspectNode(
            PlanNode node,
            List<Finding> findings
        ) {
            if (
                node.accessMethod() ==
                    AccessMethod.SEQUENTIAL_SCAN &&
                node.actualRows() >
                    policy.sequentialScanThreshold()
            ) {
                findings.add(new Finding(
                    Severity.HIGH,
                    "SEQUENTIAL SCAN",
                    "A large relation is scanned sequentially.",
                    "Evaluate selective indexes and predicate design."
                ));
            }

            if (
                node.estimatedRows() > 0 &&
                node.actualRows() >
                    node.estimatedRows() *
                    policy.maximumEstimationRatio()
            ) {
                findings.add(new Finding(
                    Severity.CRITICAL,
                    "CARDINALITY ERROR",
                    "Actual rows greatly exceed planner estimates.",
                    "Refresh statistics and investigate data skew."
                ));
            }

            if (
                node.estimatedRows() > 0 &&
                node.estimatedRows() >
                    node.actualRows() *
                    policy.maximumEstimationRatio()
            ) {
                findings.add(new Finding(
                    Severity.WARNING,
                    "OVERESTIMATION",
                    "The planner overestimates cardinality.",
                    "Inspect statistics and filter selectivity."
                ));
            }

            if (
                node.joinMethod() == JoinMethod.NESTED_LOOP &&
                node.actualRows() > 100000
            ) {
                findings.add(new Finding(
                    Severity.HIGH,
                    "JOIN PERFORMANCE",
                    "Large nested-loop join detected.",
                    "Evaluate inner-side indexes and join alternatives."
                ));
            }

            if (node.diskSpill()) {
                findings.add(new Finding(
                    Severity.HIGH,
                    "DISK SPILL",
                    "A plan operation spills intermediate data.",
                    "Review memory allocation and intermediate result size."
                ));
            }

            node.children().forEach(
                child -> inspectNode(child, findings)
            );
        }
    }

    static final class StatisticsService {
        private final Map<String, TableStatistics> catalog =
            new HashMap<>();

        void register(TableStatistics statistics) {
            catalog.put(statistics.tableName(), statistics);
        }

        boolean requiresAnalyze(
            String tableName,
            double maximumAgeHours
        ) {
            if (
                !Double.isFinite(maximumAgeHours) ||
                maximumAgeHours < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid statistics age threshold."
                );
            }

            TableStatistics statistics = catalog.get(tableName);

            if (statistics == null) {
                throw new IllegalArgumentException(
                    "Unknown table: " + tableName
                );
            }

            if (!statistics.statisticsAvailable()) {
                return true;
            }

            double ageHours =
                java.time.Duration.between(
                    statistics.lastAnalyzed(),
                    Instant.now()
                ).toSeconds() / 3600.0;

            double changeRatio =
                statistics.estimatedRows() == 0
                    ? (statistics.actualRows() == 0 ? 0 : 1)
                    : Math.abs(
                        (double) statistics.actualRows()
                            - statistics.estimatedRows()
                    ) / statistics.estimatedRows();

            return ageHours > maximumAgeHours ||
                   changeRatio > 0.20;
        }

        List<TableStatistics> snapshot() {
            return List.copyOf(catalog.values());
        }
    }

    static final class WorkloadRepository {
        private final Map<String, List<Double>> samples =
            new HashMap<>();

        void record(String fingerprint, double durationMs) {
            if (
                fingerprint == null ||
                fingerprint.isBlank() ||
                !Double.isFinite(durationMs) ||
                durationMs < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid workload measurement."
                );
            }

            samples.computeIfAbsent(
                fingerprint,
                key -> new ArrayList<>()
            ).add(durationMs);
        }

        double average(String fingerprint) {
            List<Double> values = requireSamples(fingerprint);

            return values.stream()
                .mapToDouble(Double::doubleValue)
                .average()
                .orElse(0);
        }

        double percentile(String fingerprint, double percentile) {
            if (percentile < 0 || percentile > 100) {
                throw new IllegalArgumentException(
                    "Invalid percentile."
                );
            }

            List<Double> sorted = requireSamples(fingerprint)
                .stream()
                .sorted()
                .collect(Collectors.toList());

            int index = Math.max(
                0,
                (int) Math.ceil(
                    percentile / 100.0 * sorted.size()
                ) - 1
            );

            return sorted.get(index);
        }

        private List<Double> requireSamples(String fingerprint) {
            List<Double> values = samples.get(fingerprint);

            if (values == null || values.isEmpty()) {
                throw new IllegalArgumentException(
                    "No measurements for fingerprint."
                );
            }

            return values;
        }

        Map<String, Double> slowestQueries() {
            return samples.entrySet().stream()
                .collect(Collectors.toMap(
                    Map.Entry::getKey,
                    entry -> entry.getValue().stream()
                        .mapToDouble(Double::doubleValue)
                        .average()
                        .orElse(0)
                ))
                .entrySet()
                .stream()
                .sorted(
                    Map.Entry.<String, Double>comparingByValue()
                        .reversed()
                )
                .limit(10)
                .collect(Collectors.toMap(
                    Map.Entry::getKey,
                    Map.Entry::getValue,
                    (first, second) -> first,
                    java.util.LinkedHashMap::new
                ));
        }
    }

    static final class QueryTuningService {
        private final PlanEvaluator evaluator;
        private final StatisticsService statistics;
        private final WorkloadRepository workload;

        QueryTuningService(
            PlanEvaluator evaluator,
            StatisticsService statistics,
            WorkloadRepository workload
        ) {
            this.evaluator = Objects.requireNonNull(evaluator);
            this.statistics = Objects.requireNonNull(statistics);
            this.workload = Objects.requireNonNull(workload);
        }

        List<Finding> evaluate(
            QueryExecution query,
            PlanNode plan,
            QueryMetrics metrics
        ) {
            Objects.requireNonNull(query);
            Objects.requireNonNull(plan);
            Objects.requireNonNull(metrics);

            return evaluator.evaluate(plan, metrics);
        }

        void recordExecution(
            QueryExecution query,
            QueryMetrics metrics
        ) {
            workload.record(
                query.fingerprint(),
                metrics.executionTimeMs()
            );
        }

        void displayStatistics(String table) {
            System.out.println(
                table + " requires ANALYZE: " +
                statistics.requiresAnalyze(table, 24)
            );
        }

        void displayWorkload(QueryExecution query) {
            System.out.println(
                "Average execution: " +
                workload.average(query.fingerprint()) + " ms"
            );

            System.out.println(
                "P95 execution: " +
                workload.percentile(query.fingerprint(), 95) + " ms"
            );

            System.out.println(
                "Slow query rankings: " +
                workload.slowestQueries()
            );
        }
    }

    private static void validateDomain() {
        try {
            new QueryMetrics(-1, 10, 0, 0, 0);

            throw new AssertionError(
                "Negative execution time was accepted."
            );
        } catch (IllegalArgumentException expected) {
            System.out.println("Metrics validation passed.");
        }

        QueryExecution query = new QueryExecution(
            "SELECT * FROM orders WHERE customer_id = $1"
        );

        query.transition(QueryStatus.RUNNING);

        try {
            query.transition(QueryStatus.REGISTERED);

            throw new AssertionError(
                "Invalid state transition was accepted."
            );
        } catch (IllegalStateException expected) {
            System.out.println("State validation passed.");
        }
    }

    public static void main(String[] args) {
        try {
            validateDomain();

            TuningPolicy policy =
                TuningPolicy.enterpriseDefault();

            PlanEvaluator evaluator =
                new EnterprisePlanEvaluator(policy);

            StatisticsService statistics =
                new StatisticsService();

            WorkloadRepository workload =
                new WorkloadRepository();

            statistics.register(new TableStatistics(
                "orders",
                1000,
                250000,
                Instant.now().minusSeconds(172800),
                true
            ));

            statistics.register(new TableStatistics(
                "customers",
                50000,
                52000,
                Instant.now().minusSeconds(7200),
                true
            ));

            QueryExecution query = new QueryExecution(
                """
                SELECT c.region, SUM(o.total_amount)
                FROM customers c
                JOIN orders o
                    ON o.customer_id = c.customer_id
                WHERE c.region = $1
                  AND o.status = $2
                GROUP BY c.region
                """
            );

            query.transition(QueryStatus.RUNNING);

            PlanNode scan = new PlanNode(
                "orders",
                AccessMethod.SEQUENTIAL_SCAN,
                JoinMethod.NONE,
                1000,
                250000,
                15000,
                false,
                List.of()
            );

            PlanNode join = new PlanNode(
                "customer_order_join",
                AccessMethod.INDEX_SCAN,
                JoinMethod.NESTED_LOOP,
                500,
                150000,
                5000,
                false,
                List.of(scan)
            );

            PlanNode root = new PlanNode(
                "regional_revenue",
                AccessMethod.SEQUENTIAL_SCAN,
                JoinMethod.HASH_JOIN,
                500,
                150000,
                18000,
                true,
                List.of(join)
            );

            QueryMetrics metrics = new QueryMetrics(
                1450,
                150000,
                12000,
                125000,
                3500
            );

            query.complete(metrics);

            QueryTuningService service =
                new QueryTuningService(
                    evaluator,
                    statistics,
                    workload
                );

            System.out.println("\nENTERPRISE QUERY ANALYSIS");

            System.out.println("Query ID: " + query.id());
            System.out.println("Status: " + query.status());
            System.out.println("Created: " + query.createdAt());

            List<Finding> findings = service.evaluate(
                query,
                root,
                metrics
            );

            findings.forEach(finding -> {
                System.out.println(
                    "\n[" + finding.severity() + "] " +
                    finding.category()
                );

                System.out.println(finding.description());
                System.out.println(
                    "Recommendation: " +
                    finding.recommendation()
                );
            });

            service.recordExecution(query, metrics);

            service.recordExecution(
                query,
                new QueryMetrics(1200, 140000, 10000, 90000, 1200)
            );

            service.recordExecution(
                query,
                new QueryMetrics(980, 120000, 9000, 70000, 0)
            );

            System.out.println("\nSTATISTICS REVIEW");
            service.displayStatistics("orders");
            service.displayStatistics("customers");

            System.out.println("\nWORKLOAD REVIEW");
            service.displayWorkload(query);

            System.out.println(
                "\nENTERPRISE QUERY TUNING COMPLETED"
            );

        } catch (Exception exception) {
            System.err.println(
                "Query tuning failure: " + exception.getMessage()
            );

            exception.printStackTrace(System.err);
            System.exit(1);
        }
    }
}
