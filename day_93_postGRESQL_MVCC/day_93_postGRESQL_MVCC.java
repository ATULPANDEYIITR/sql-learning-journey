import java.util.*;
import java.util.concurrent.atomic.AtomicLong;

/*
 * PostgreSQL MVCC: Enterprise transaction and visibility model.
 *
 * Java 17
 * No external dependencies.
 *
 * Features:
 * - Immutable transaction snapshots
 * - XID allocation
 * - Tuple version chains
 * - xmin and xmax visibility
 * - Read Committed
 * - Repeatable Read
 * - Transaction state transitions
 * - Optimistic conflict detection
 * - Commit and rollback
 * - Vacuum and cleanup horizon
 * - Event-oriented transaction reporting
 */

public class MVCCEnterprise {

    enum IsolationLevel {
        READ_COMMITTED,
        REPEATABLE_READ
    }

    enum TransactionState {
        ACTIVE,
        COMMITTED,
        ABORTED
    }

    static class MVCCException extends RuntimeException {
        MVCCException(String message) {
            super(message);
        }
    }

    static final class Snapshot {
        private final long owner;
        private final long xmin;
        private final long xmax;
        private final Set<Long> activeXids;

        Snapshot(
            long owner,
            long xmin,
            long xmax,
            Set<Long> activeXids
        ) {
            this.owner = owner;
            this.xmin = xmin;
            this.xmax = xmax;
            this.activeXids = Set.copyOf(activeXids);
        }

        boolean sees(long xid) {
            if (xid == owner) return true;

            if (xid < xmin || xid >= xmax) {
                return false;
            }

            return !activeXids.contains(xid);
        }

        long owner() {
            return owner;
        }
    }

    static final class TupleVersion {
        private final String key;
        private final Map<String, Object> values;
        private final long xmin;
        private final long versionId;
        private Long xmax;

        TupleVersion(
            String key,
            Map<String, Object> values,
            long xmin,
            long versionId
        ) {
            this.key = key;
            this.values = Map.copyOf(values);
            this.xmin = xmin;
            this.versionId = versionId;
        }

        String key() {
            return key;
        }

        long xmin() {
            return xmin;
        }

        Long xmax() {
            return xmax;
        }

        long versionId() {
            return versionId;
        }

        Map<String, Object> values() {
            return values;
        }
    }

    static final class Transaction {
        private final long xid;
        private final IsolationLevel isolation;
        private final Snapshot snapshot;

        private TransactionState state = TransactionState.ACTIVE;

        private final Set<String> writeKeys = new HashSet<>();
        private final Map<String, Long> originalVersions = new HashMap<>();

        Transaction(
            long xid,
            IsolationLevel isolation,
            Snapshot snapshot
        ) {
            this.xid = xid;
            this.isolation = isolation;
            this.snapshot = snapshot;
        }

        long xid() {
            return xid;
        }

        TransactionState state() {
            return state;
        }

        void ensureActive() {
            if (state != TransactionState.ACTIVE) {
                throw new MVCCException(
                    "Transaction " + xid + " is " + state
                );
            }
        }
    }

    interface TransactionListener {
        void onEvent(String event, long xid);
    }

    static final class MVCCDatabase {
        private final AtomicLong nextXid = new AtomicLong(1);
        private final AtomicLong nextVersion = new AtomicLong(1);

        private final Map<Long, TransactionState> transactionStates =
            new HashMap<>();

        private final Map<Long, Transaction> activeTransactions =
            new LinkedHashMap<>();

        private final Map<String, List<TupleVersion>> table =
            new HashMap<>();

        private final List<TransactionListener> listeners =
            new ArrayList<>();

        void addListener(TransactionListener listener) {
            listeners.add(Objects.requireNonNull(listener));
        }

        private void emit(String event, long xid) {
            for (TransactionListener listener : listeners) {
                listener.onEvent(event, xid);
            }
        }

        private Snapshot createSnapshot(long owner) {
            Set<Long> active = new HashSet<>(
                activeTransactions.keySet()
            );

            long xmax = nextXid.get();

            long xmin = active.stream()
                .mapToLong(Long::longValue)
                .min()
                .orElse(xmax);

            return new Snapshot(owner, xmin, xmax, active);
        }

        Transaction begin(IsolationLevel isolation) {
            Objects.requireNonNull(isolation);

            long xid = nextXid.getAndIncrement();

            transactionStates.put(xid, TransactionState.ACTIVE);

            Transaction tx = new Transaction(
                xid,
                isolation,
                createSnapshot(xid)
            );

            activeTransactions.put(xid, tx);

            emit("BEGIN", xid);

            return tx;
        }

        private Snapshot statementSnapshot(Transaction tx) {
            tx.ensureActive();

            if (tx.isolation == IsolationLevel.READ_COMMITTED) {
                return createSnapshot(tx.xid);
            }

            return tx.snapshot;
        }

        private boolean committed(long xid) {
            return transactionStates.get(xid)
                == TransactionState.COMMITTED;
        }

        private TupleVersion visible(
            String key,
            Snapshot snapshot
        ) {
            List<TupleVersion> versions = table.get(key);

            if (versions == null) return null;

            for (int i = versions.size() - 1; i >= 0; i--) {
                TupleVersion version = versions.get(i);

                boolean inserted =
                    version.xmin == snapshot.owner()
                    || (
                        committed(version.xmin)
                        && snapshot.sees(version.xmin)
                    );

                if (!inserted) continue;

                if (version.xmax == null) return version;

                boolean deleted =
                    version.xmax == snapshot.owner()
                    || (
                        committed(version.xmax)
                        && snapshot.sees(version.xmax)
                    );

                if (!deleted) return version;
            }

            return null;
        }

        private void append(
            Transaction tx,
            String key,
            Map<String, Object> values
        ) {
            TupleVersion version = new TupleVersion(
                key,
                values,
                tx.xid,
                nextVersion.getAndIncrement()
            );

            table.computeIfAbsent(
                key,
                ignored -> new ArrayList<>()
            ).add(version);
        }

        Map<String, Object> read(
            Transaction tx,
            String key
        ) {
            TupleVersion version = visible(
                key,
                statementSnapshot(tx)
            );

            if (version == null) return null;

            return version.values();
        }

        void insert(
            Transaction tx,
            String key,
            Map<String, Object> values
        ) {
            tx.ensureActive();

            if (key == null || key.isBlank()) {
                throw new IllegalArgumentException(
                    "Key cannot be empty."
                );
            }

            if (values == null || values.isEmpty()) {
                throw new IllegalArgumentException(
                    "Record must contain values."
                );
            }

            if (visible(key, statementSnapshot(tx)) != null) {
                throw new MVCCException("Duplicate key: " + key);
            }

            append(tx, key, values);
            tx.writeKeys.add(key);
            tx.originalVersions.put(key, 0L);

            emit("INSERT", tx.xid);
        }

        void update(
            Transaction tx,
            String key,
            Map<String, Object> changes
        ) {
            tx.ensureActive();

            if (changes == null || changes.isEmpty()) {
                throw new IllegalArgumentException(
                    "Update changes cannot be empty."
                );
            }

            TupleVersion old = visible(
                key,
                statementSnapshot(tx)
            );

            if (old == null) {
                throw new MVCCException("Missing tuple: " + key);
            }

            if (old.xmax != null) {
                throw new MVCCException(
                    "Tuple has already been modified."
                );
            }

            if (
                old.xmin != tx.xid
                && !committed(old.xmin)
            ) {
                throw new MVCCException(
                    "Cannot update an uncommitted version."
                );
            }

            tx.originalVersions.putIfAbsent(
                key,
                old.versionId
            );

            Map<String, Object> merged = new HashMap<>(
                old.values
            );

            merged.putAll(changes);

            old.xmax = tx.xid;

            append(tx, key, merged);
            tx.writeKeys.add(key);

            emit("UPDATE", tx.xid);
        }

        void delete(Transaction tx, String key) {
            tx.ensureActive();

            TupleVersion old = visible(
                key,
                statementSnapshot(tx)
            );

            if (old == null) {
                throw new MVCCException("Missing tuple.");
            }

            if (old.xmax != null) {
                throw new MVCCException(
                    "Tuple already modified."
                );
            }

            tx.originalVersions.putIfAbsent(
                key,
                old.versionId
            );

            old.xmax = tx.xid;
            tx.writeKeys.add(key);

            emit("DELETE", tx.xid);
        }

        void commit(Transaction tx) {
            tx.ensureActive();

            for (String key : tx.writeKeys) {
                long expected = tx.originalVersions.get(key);

                if (expected == 0) continue;

                TupleVersion original = table.getOrDefault(
                    key,
                    List.of()
                ).stream()
                    .filter(v -> v.versionId == expected)
                    .findFirst()
                    .orElse(null);

                if (
                    original == null
                    || !Objects.equals(original.xmax, tx.xid)
                ) {
                    abort(tx);

                    throw new MVCCException(
                        "Concurrent write conflict: " + key
                    );
                }
            }

            finish(tx, TransactionState.COMMITTED);
        }

        void rollback(Transaction tx) {
            tx.ensureActive();
            finish(tx, TransactionState.ABORTED);
        }

        private void abort(Transaction tx) {
            finish(tx, TransactionState.ABORTED);
        }

        private void finish(
            Transaction tx,
            TransactionState state
        ) {
            tx.ensureActive();

            tx.state = state;
            transactionStates.put(tx.xid, state);
            activeTransactions.remove(tx.xid);

            emit(state.name(), tx.xid);
        }

        int vacuum() {
            long horizon = activeTransactions.keySet()
                .stream()
                .mapToLong(Long::longValue)
                .min()
                .orElse(nextXid.get());

            int removed = 0;

            Iterator<Map.Entry<String, List<TupleVersion>>> iterator =
                table.entrySet().iterator();

            while (iterator.hasNext()) {
                Map.Entry<String, List<TupleVersion>> entry =
                    iterator.next();

                List<TupleVersion> versions = entry.getValue();

                Iterator<TupleVersion> versionIterator =
                    versions.iterator();

                while (versionIterator.hasNext()) {
                    TupleVersion version = versionIterator.next();

                    boolean abortedInsert =
                        transactionStates.get(version.xmin)
                            == TransactionState.ABORTED;

                    boolean committedDelete =
                        version.xmax != null
                        && version.xmax < horizon
                        && committed(version.xmax);

                    if (abortedInsert || committedDelete) {
                        versionIterator.remove();
                        removed++;
                    }
                }

                if (versions.isEmpty()) {
                    iterator.remove();
                }
            }

            System.out.println(
                "VACUUM horizon=" + horizon
                + ", removed=" + removed
            );

            return removed;
        }

        void inspect(String key) {
            System.out.println("\nPhysical versions: " + key);

            for (
                TupleVersion version :
                table.getOrDefault(key, List.of())
            ) {
                System.out.println(
                    "version=" + version.versionId
                    + ", xmin=" + version.xmin
                    + ", xmax=" + version.xmax
                    + ", values=" + version.values
                );
            }
        }
    }

    public static void main(String[] args) {
        MVCCDatabase database = new MVCCDatabase();

        database.addListener((event, xid) ->
            System.out.println("[EVENT] xid=" + xid + " " + event)
        );

        Transaction seed = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        database.insert(
            seed,
            "account-1",
            Map.of("owner", "Alice", "balance", 5000)
        );

        database.commit(seed);

        // Long-running Repeatable Read transaction.
        Transaction reader = database.begin(
            IsolationLevel.REPEATABLE_READ
        );

        assert database.read(reader, "account-1")
            .get("balance").equals(5000);

        // Concurrent update.
        Transaction writer = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        database.update(
            writer,
            "account-1",
            Map.of("balance", 7000)
        );

        database.commit(writer);

        // Original snapshot remains unchanged.
        assert database.read(reader, "account-1")
            .get("balance").equals(5000);

        database.commit(reader);

        Transaction fresh = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        assert database.read(fresh, "account-1")
            .get("balance").equals(7000);

        database.commit(fresh);

        // Read Committed observes a later commit.
        Transaction rc = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        Transaction writer2 = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        database.update(
            writer2,
            "account-1",
            Map.of("balance", 9000)
        );

        database.commit(writer2);

        assert database.read(rc, "account-1")
            .get("balance").equals(9000);

        database.commit(rc);

        // Rollback prevents an inserted version becoming visible.
        Transaction failed = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        database.insert(
            failed,
            "temporary",
            Map.of("balance", 100)
        );

        database.rollback(failed);

        Transaction verifier = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        assert database.read(verifier, "temporary") == null;

        database.commit(verifier);

        // Deletion uses xmax.
        Transaction deletion = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        database.delete(deletion, "account-1");
        database.commit(deletion);

        Transaction finalReader = database.begin(
            IsolationLevel.READ_COMMITTED
        );

        assert database.read(finalReader, "account-1") == null;

        database.commit(finalReader);

        database.inspect("account-1");
        database.inspect("temporary");

        database.vacuum();

        database.inspect("account-1");
        database.inspect("temporary");

        System.out.println(
            "\nAll Java 17 MVCC assertions passed."
        );
    }
}
