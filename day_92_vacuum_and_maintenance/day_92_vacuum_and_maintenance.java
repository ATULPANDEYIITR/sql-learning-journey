import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.atomic.AtomicLong;
import java.util.stream.Collectors;

/**
 * PostgreSQL VACUUM and Maintenance.
 *
 * Enterprise-oriented MVCC and maintenance model.
 *
 * Features:
 * - Transaction lifecycle
 * - Tuple version management
 * - MVCC visibility
 * - Dead tuple reclamation
 * - VACUUM and VACUUM FREEZE
 * - ANALYZE statistics
 * - Autovacuum policy
 * - Maintenance coordination
 *
 * Java 17, no third-party dependencies.
 *
 * Compile:
 * javac VacuumMaintenance.java
 *
 * Run:
 * java VacuumMaintenance
 */

public class VacuumMaintenance {

    enum TransactionStatus {
        ACTIVE,
        COMMITTED,
        ABORTED
    }

    enum MaintenanceMode {
        VACUUM,
        ANALYZE,
        VACUUM_ANALYZE,
        FREEZE
    }

    static final class MaintenanceException extends RuntimeException {
        MaintenanceException(String message) {
            super(message);
        }
    }

    static final class TransactionException extends RuntimeException {
        TransactionException(String message) {
            super(message);
        }
    }

    record TupleSnapshot(
        long tupleId,
        String key,
        double value,
        long xmin,
        Long xmax,
        boolean frozen
    ) {}

    record VacuumReport(
        String table,
        int scanned,
        int removed,
        int retainedDead,
        int frozen,
        long durationMilliseconds
    ) {}

    record AnalysisReport(
        String table,
        long liveTuples,
        long deadTuples,
        long distinctValues,
        double averageValue,
        Instant analyzedAt
    ) {}

    record MaintenanceDecision(
        boolean vacuumDue,
        boolean analyzeDue,
        double vacuumThreshold,
        double analyzeThreshold
    ) {}

    static final class Transaction {
        private final long xid;
        private final Instant startedAt;
        private TransactionStatus status;

        Transaction(long xid) {
            this.xid = xid;
            this.startedAt = Instant.now();
            this.status = TransactionStatus.ACTIVE;
        }

        long xid() {
            return xid;
        }

        TransactionStatus status() {
            return status;
        }

        Instant startedAt() {
            return startedAt;
        }

        void setStatus(TransactionStatus status) {
            this.status = status;
        }
    }

    static final class TupleVersion {
        private final long tupleId;
        private final String key;
        private final double value;
        private final long xmin;

        private Long xmax;
        private boolean frozen;

        TupleVersion(
            long tupleId,
            String key,
            double value,
            long xmin
        ) {
            this.tupleId = tupleId;
            this.key = key;
            this.value = value;
            this.xmin = xmin;
        }

        TupleSnapshot snapshot() {
            return new TupleSnapshot(
                tupleId,
                key,
                value,
                xmin,
                xmax,
                frozen
            );
        }
    }

    static final class TableStatistics {
        private long liveTuples;
        private long deadTuples;
        private long modifications;
        private long frozenTuples;
        private Instant lastVacuum;
        private Instant lastAnalyze;
        private Map<String, Long> valueFrequency = Map.of();

        void updateVacuum(
            long live,
            long dead,
            long frozen
        ) {
            this.liveTuples = live;
            this.deadTuples = dead;
            this.frozenTuples = frozen;
            this.lastVacuum = Instant.now();
        }

        void updateAnalysis(
            long live,
            long dead,
            Map<String, Long> frequency
        ) {
            this.liveTuples = live;
            this.deadTuples = dead;
            this.valueFrequency = Map.copyOf(frequency);
            this.modifications = 0;
            this.lastAnalyze = Instant.now();
        }
    }

    static final class MVCCStore {
        private static final long FREEZE_AGE = 50;

        private final AtomicLong xidSequence = new AtomicLong(1);
        private final AtomicLong tupleSequence = new AtomicLong(1);

        private final Map<Long, Transaction> transactions =
            new HashMap<>();

        private final Map<String, List<TupleVersion>> tables =
            new HashMap<>();

        private final Map<String, TableStatistics> statistics =
            new HashMap<>();

        void createTable(String name) {
            if (
                name == null ||
                !name.matches("[a-z][a-z0-9_]*")
            ) {
                throw new IllegalArgumentException(
                    "Invalid table name"
                );
            }

            if (tables.containsKey(name)) {
                throw new MaintenanceException(
                    "Table already exists: " + name
                );
            }

            tables.put(name, new ArrayList<>());
            statistics.put(name, new TableStatistics());
        }

        Transaction begin() {
            Transaction tx = new Transaction(
                xidSequence.getAndIncrement()
            );

            transactions.put(tx.xid(), tx);

            System.out.println(
                "BEGIN xid=" + tx.xid()
            );

            return tx;
        }

        private void validateActive(Transaction tx) {
            Objects.requireNonNull(tx, "Transaction is required");

            Transaction stored = transactions.get(tx.xid());

            if (
                stored != tx ||
                tx.status() != TransactionStatus.ACTIVE
            ) {
                throw new TransactionException(
                    "Transaction is not active"
                );
            }
        }

        void commit(Transaction tx) {
            validateActive(tx);
            tx.setStatus(TransactionStatus.COMMITTED);
        }

        void rollback(Transaction tx) {
            validateActive(tx);
            tx.setStatus(TransactionStatus.ABORTED);
        }

        private List<TupleVersion> table(String name) {
            List<TupleVersion> rows = tables.get(name);

            if (rows == null) {
                throw new MaintenanceException(
                    "Unknown table: " + name
                );
            }

            return rows;
        }

        private TableStatistics stats(String name) {
            TableStatistics result = statistics.get(name);

            if (result == null) {
                throw new MaintenanceException(
                    "Unknown statistics: " + name
                );
            }

            return result;
        }

        private boolean committed(long xid) {
            Transaction tx = transactions.get(xid);

            return tx != null &&
                tx.status() == TransactionStatus.COMMITTED;
        }

        private boolean aborted(long xid) {
            Transaction tx = transactions.get(xid);

            return tx != null &&
                tx.status() == TransactionStatus.ABORTED;
        }

        void insert(
            Transaction tx,
            String table,
            String key,
            double value
        ) {
            validateActive(tx);

            if (
                key == null ||
                key.isBlank() ||
                !Double.isFinite(value)
            ) {
                throw new IllegalArgumentException(
                    "Invalid tuple data"
                );
            }

            List<TupleVersion> rows = table(table);

            boolean duplicate = rows.stream().anyMatch(row ->
                row.key.equals(key) &&
                row.xmax == null &&
                committed(row.xmin)
            );

            if (duplicate) {
                throw new MaintenanceException(
                    "Duplicate key: " + key
                );
            }

            rows.add(new TupleVersion(
                tupleSequence.getAndIncrement(),
                key,
                value,
                tx.xid()
            ));

            stats(table).modifications++;
        }

        private boolean visible(
            TupleVersion row,
            Transaction reader
        ) {
            if (aborted(row.xmin)) {
                return false;
            }

            if (
                row.xmin != reader.xid() &&
                !committed(row.xmin)
            ) {
                return false;
            }

            if (row.xmax == null) {
                return true;
            }

            if (row.xmax == reader.xid()) {
                return false;
            }

            Transaction deleting = transactions.get(row.xmax);

            return deleting == null ||
                deleting.status() != TransactionStatus.COMMITTED;
        }

        Optional<TupleSnapshot> read(
            Transaction tx,
            String table,
            String key
        ) {
            validateActive(tx);

            return table(table).stream()
                .filter(row -> row.key.equals(key))
                .filter(row -> visible(row, tx))
                .max(Comparator.comparingLong(row -> row.tupleId))
                .map(TupleVersion::snapshot);
        }

        void update(
            Transaction tx,
            String table,
            String key,
            double value
        ) {
            validateActive(tx);

            TupleSnapshot old = read(tx, table, key)
                .orElseThrow(() ->
                    new MaintenanceException(
                        "Record does not exist: " + key
                    )
                );

            TupleVersion original = table(table).stream()
                .filter(row -> row.tupleId == old.tupleId())
                .findFirst()
                .orElseThrow(() ->
                    new MaintenanceException(
                        "Tuple version disappeared"
                    )
                );

            original.xmax = tx.xid();

            insert(tx, table, key, value);
        }

        void delete(
            Transaction tx,
            String table,
            String key
        ) {
            validateActive(tx);

            TupleSnapshot old = read(tx, table, key)
                .orElseThrow(() ->
                    new MaintenanceException(
                        "Record does not exist: " + key
                    )
                );

            TupleVersion original = table(table).stream()
                .filter(row -> row.tupleId == old.tupleId())
                .findFirst()
                .orElseThrow(() ->
                    new MaintenanceException(
                        "Tuple version disappeared"
                    )
                );

            original.xmax = tx.xid();
            stats(table).modifications++;
        }

        long oldestActiveXid() {
            return transactions.values().stream()
                .filter(tx ->
                    tx.status() == TransactionStatus.ACTIVE
                )
                .mapToLong(Transaction::xid)
                .min()
                .orElse(xidSequence.get());
        }

        VacuumReport vacuum(
            String table,
            MaintenanceMode mode
        ) {
            long started = System.nanoTime();

            List<TupleVersion> rows = table(table);
            long horizon = oldestActiveXid();

            int scanned = rows.size();
            int removed = 0;
            int retained = 0;
            int frozen = 0;

            List<TupleVersion> survivors = new ArrayList<>(
                rows.size()
            );

            for (TupleVersion row : rows) {
                if (aborted(row.xmin)) {
                    removed++;
                    continue;
                }

                boolean reclaimable = false;

                if (row.xmax != null) {
                    Transaction deleting = transactions.get(row.xmax);

                    reclaimable = (
                        deleting != null &&
                        deleting.status() ==
                            TransactionStatus.COMMITTED &&
                        row.xmax < horizon
                    );
                }

                if (reclaimable) {
                    removed++;
                    continue;
                }

                if (
                    mode == MaintenanceMode.FREEZE ||
                    mode == MaintenanceMode.VACUUM ||
                    mode == MaintenanceMode.VACUUM_ANALYZE
                ) {
                    if (
                        committed(row.xmin) &&
                        xidSequence.get() - row.xmin >= FREEZE_AGE &&
                        !row.frozen
                    ) {
                        row.frozen = true;
                        frozen++;
                    }
                }

                if (row.xmax != null) {
                    retained++;
                }

                survivors.add(row);
            }

            rows.clear();
            rows.addAll(survivors);

            long live = rows.stream()
                .filter(row -> row.xmax == null)
                .count();

            long dead = rows.stream()
                .filter(row -> row.xmax != null)
                .count();

            long frozenCount = rows.stream()
                .filter(row -> row.frozen)
                .count();

            stats(table).updateVacuum(
                live,
                dead,
                frozenCount
            );

            long elapsed = (
                System.nanoTime() - started
            ) / 1_000_000;

            return new VacuumReport(
                table,
                scanned,
                removed,
                retained,
                frozen,
                elapsed
            );
        }

        AnalysisReport analyze(String table) {
            List<TupleVersion> rows = table(table);

            List<TupleVersion> live = rows.stream()
                .filter(row ->
                    row.xmax == null &&
                    committed(row.xmin)
                )
                .collect(Collectors.toList());

            Map<String, Long> frequencies = new HashMap<>();

            double total = 0.0;

            for (TupleVersion row : live) {
                String value = Double.toString(row.value);

                frequencies.merge(value, 1L, Long::sum);
                total += row.value;
            }

            long dead = rows.stream()
                .filter(row -> row.xmax != null)
                .count();

            double average = live.isEmpty()
                ? 0.0
                : total / live.size();

            stats(table).updateAnalysis(
                live.size(),
                dead,
                frequencies
            );

            return new AnalysisReport(
                table,
                live.size(),
                dead,
                frequencies.size(),
                average,
                Instant.now()
            );
        }

        VacuumReport vacuumAnalyze(String table) {
            VacuumReport report = vacuum(
                table,
                MaintenanceMode.VACUUM_ANALYZE
            );

            analyze(table);
            return report;
        }

        TableStatistics statistics(String table) {
            return stats(table);
        }
    }

    static final class AutovacuumPolicy {
        private final double vacuumThreshold;
        private final double vacuumScaleFactor;
        private final double analyzeThreshold;
        private final double analyzeScaleFactor;

        AutovacuumPolicy(
            double vacuumThreshold,
            double vacuumScaleFactor,
            double analyzeThreshold,
            double analyzeScaleFactor
        ) {
            if (
                vacuumThreshold < 0 ||
                analyzeThreshold < 0 ||
                vacuumScaleFactor < 0 ||
                vacuumScaleFactor > 1 ||
                analyzeScaleFactor < 0 ||
                analyzeScaleFactor > 1
            ) {
                throw new IllegalArgumentException(
                    "Invalid maintenance policy"
                );
            }

            this.vacuumThreshold = vacuumThreshold;
            this.vacuumScaleFactor = vacuumScaleFactor;
            this.analyzeThreshold = analyzeThreshold;
            this.analyzeScaleFactor = analyzeScaleFactor;
        }

        MaintenanceDecision evaluate(
            long live,
            long dead,
            long modifications
        ) {
            if (live < 0 || dead < 0 || modifications < 0) {
                throw new IllegalArgumentException(
                    "Tuple counts cannot be negative"
                );
            }

            double vacuumLimit =
                vacuumThreshold + vacuumScaleFactor * live;

            double analyzeLimit =
                analyzeThreshold + analyzeScaleFactor * live;

            return new MaintenanceDecision(
                dead > vacuumLimit,
                modifications > analyzeLimit,
                vacuumLimit,
                analyzeLimit
            );
        }
    }

    static final class MaintenanceService {
        private final MVCCStore store;
        private final AutovacuumPolicy policy;
        private final Set<String> runningTables = new HashSet<>();

        MaintenanceService(
            MVCCStore store,
            AutovacuumPolicy policy
        ) {
            this.store = Objects.requireNonNull(store);
            this.policy = Objects.requireNonNull(policy);
        }

        synchronized Object execute(
            String table,
            MaintenanceMode mode
        ) {
            if (!runningTables.add(table)) {
                throw new MaintenanceException(
                    "Maintenance already running: " + table
                );
            }

            try {
                return switch (mode) {
                    case VACUUM ->
                        store.vacuum(table, mode);
                    case FREEZE ->
                        store.vacuum(table, mode);
                    case ANALYZE ->
                        store.analyze(table);
                    case VACUUM_ANALYZE ->
                        store.vacuumAnalyze(table);
                };
            } finally {
                runningTables.remove(table);
            }
        }

        MaintenanceDecision evaluate(
            String table,
            long modifications
        ) {
            TableStatistics stats = store.statistics(table);

            return policy.evaluate(
                stats.liveTuples,
                stats.deadTuples,
                modifications
            );
        }
    }

    public static void main(String[] args) {
        try {
            System.out.println(
                "=== Enterprise MVCC Maintenance System ==="
            );

            MVCCStore store = new MVCCStore();
            store.createTable("customer_orders");

            Transaction initial = store.begin();

            for (int i = 1; i <= 30; i++) {
                store.insert(
                    initial,
                    "customer_orders",
                    "ORDER-" + i,
                    i * 500.0
                );
            }

            store.commit(initial);

            // An old transaction can retain tuple versions.
            Transaction reader = store.begin();

            Transaction writer = store.begin();

            for (int i = 1; i <= 15; i++) {
                store.update(
                    writer,
                    "customer_orders",
                    "ORDER-" + i,
                    i * 650.0
                );
            }

            store.commit(writer);

            TupleSnapshot old = store.read(
                reader,
                "customer_orders",
                "ORDER-1"
            ).orElseThrow();

            System.out.println(
                "\nOld snapshot value: " + old.value()
            );

            AutovacuumPolicy policy = new AutovacuumPolicy(
                5,
                0.20,
                5,
                0.10
            );

            MaintenanceService service = new MaintenanceService(
                store,
                policy
            );

            System.out.println("\nFirst VACUUM ANALYZE:");

            System.out.println(
                service.execute(
                    "customer_orders",
                    MaintenanceMode.VACUUM_ANALYZE
                )
            );

            store.commit(reader);

            System.out.println("\nSecond VACUUM ANALYZE:");

            System.out.println(
                service.execute(
                    "customer_orders",
                    MaintenanceMode.VACUUM_ANALYZE
                )
            );

            Transaction aborted = store.begin();

            store.insert(
                aborted,
                "customer_orders",
                "ORDER-ABORTED",
                99999.0
            );

            store.rollback(aborted);

            System.out.println("\nVACUUM FREEZE:");

            System.out.println(
                service.execute(
                    "customer_orders",
                    MaintenanceMode.FREEZE
                )
            );

            AnalysisReport analysis = store.analyze(
                "customer_orders"
            );

            System.out.println("\nAnalysis report:");
            System.out.println(analysis);

            MaintenanceDecision decision = service.evaluate(
                "customer_orders",
                200
            );

            System.out.println("\nMaintenance decision:");
            System.out.println(decision);

            try {
                store.commit(aborted);
            } catch (TransactionException exception) {
                System.out.println(
                    "\nExpected transaction error: " +
                    exception.getMessage()
                );
            }

            System.out.println(
                "\nMaintenance processing completed."
            );

        } catch (RuntimeException exception) {
            System.err.println(
                "Maintenance failure: " + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
