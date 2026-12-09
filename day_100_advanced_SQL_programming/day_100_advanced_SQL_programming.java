import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/*
 * Advanced SQL Programming
 *
 * Enterprise-oriented Java 17 implementation.
 *
 * Features:
 * - Dynamic SQL query construction
 * - Identifier authorization
 * - Parameter binding
 * - Reusable query definitions
 * - Policy evaluation
 * - Exception classification
 * - Transaction lifecycle management
 * - Execution auditing
 *
 * Compile:
 * javac AdvancedSQL.java
 *
 * Run:
 * java AdvancedSQL
 */

public class AdvancedSQL {

    enum Operation {
        SELECT,
        INSERT,
        UPDATE,
        DELETE
    }

    enum ExecutionState {
        CREATED,
        VALIDATED,
        RUNNING,
        SUCCEEDED,
        FAILED,
        ROLLED_BACK
    }

    enum ErrorCategory {
        VALIDATION,
        SECURITY,
        EXECUTION,
        TRANSACTION,
        CONFIGURATION
    }

    static class SQLException extends RuntimeException {

        private final ErrorCategory category;

        SQLException(
                ErrorCategory category,
                String message
        ) {
            super(message);
            this.category = category;
        }

        SQLException(
                ErrorCategory category,
                String message,
                Throwable cause
        ) {
            super(message, cause);
            this.category = category;
        }

        ErrorCategory category() {
            return category;
        }
    }


    record ColumnDefinition(
            String name,
            boolean searchable,
            boolean sortable,
            boolean writable
    ) {
        ColumnDefinition {
            if (name == null ||
                    !Pattern.matches(
                            "[A-Za-z_][A-Za-z0-9_]*",
                            name
                    )) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Invalid column identifier."
                );
            }
        }
    }


    record TableDefinition(
            String name,
            Map<String, ColumnDefinition> columns
    ) {
        TableDefinition {
            if (name == null ||
                    !Pattern.matches(
                            "[A-Za-z_][A-Za-z0-9_]*",
                            name
                    )) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Invalid table identifier."
                );
            }

            if (columns == null || columns.isEmpty()) {
                throw new SQLException(
                        ErrorCategory.CONFIGURATION,
                        "Table must contain column definitions."
                );
            }

            columns = Map.copyOf(columns);
        }

        ColumnDefinition requireColumn(String name) {
            ColumnDefinition column = columns.get(name);

            if (column == null) {
                throw new SQLException(
                        ErrorCategory.SECURITY,
                        "Unauthorized column: " + name
                );
            }

            return column;
        }
    }


    record Filter(
            String column,
            String operator,
            Object value
    ) {
        Filter {
            Objects.requireNonNull(column);
            Objects.requireNonNull(operator);
        }
    }


    record QueryPlan(
            UUID id,
            String name,
            Operation operation,
            String sql,
            List<Object> parameters,
            Instant createdAt
    ) {
        QueryPlan {
            Objects.requireNonNull(id);
            Objects.requireNonNull(name);
            Objects.requireNonNull(operation);
            Objects.requireNonNull(sql);
            Objects.requireNonNull(createdAt);

            parameters = Collections.unmodifiableList(
                    new ArrayList<>(parameters)
            );
        }
    }


    record QueryResult(
            List<Map<String, Object>> rows,
            int rowCount,
            long executionTimeNanos
    ) {
        QueryResult {
            rows = List.copyOf(rows);

            if (rowCount < 0) {
                throw new IllegalArgumentException(
                        "Row count cannot be negative."
                );
            }
        }
    }


    static class QueryCatalog {

        private final Map<String, TableDefinition> definitions =
                new HashMap<>();

        void register(TableDefinition definition) {
            if (definitions.putIfAbsent(
                    definition.name(),
                    definition
            ) != null) {
                throw new SQLException(
                        ErrorCategory.CONFIGURATION,
                        "Duplicate table registration."
                );
            }
        }

        TableDefinition requireTable(String table) {
            TableDefinition definition = definitions.get(table);

            if (definition == null) {
                throw new SQLException(
                        ErrorCategory.SECURITY,
                        "Unauthorized table: " + table
                );
            }

            return definition;
        }

        String quoteTable(String table) {
            requireTable(table);
            return "\"" + table + "\"";
        }

        String quoteColumn(
                TableDefinition table,
                String column,
                Operation operation
        ) {
            ColumnDefinition definition =
                    table.requireColumn(column);

            if (operation == Operation.SELECT &&
                    !definition.searchable()) {
                throw new SQLException(
                        ErrorCategory.SECURITY,
                        "Column cannot be selected: " + column
                );
            }

            if (operation == Operation.UPDATE &&
                    !definition.writable()) {
                throw new SQLException(
                        ErrorCategory.SECURITY,
                        "Column cannot be modified: " + column
                );
            }

            return "\"" + column + "\"";
        }
    }


    static class ParameterBinder {

        private final List<Object> parameters =
                new ArrayList<>();

        String bind(Object value) {
            if (value != null &&
                    !(value instanceof String) &&
                    !(value instanceof Integer) &&
                    !(value instanceof Long) &&
                    !(value instanceof Double) &&
                    !(value instanceof Boolean) &&
                    !(value instanceof java.math.BigDecimal) &&
                    !(value instanceof java.time.LocalDate)) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Unsupported SQL parameter type."
                );
            }

            if (value instanceof Double number &&
                    !Double.isFinite(number)) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Non-finite numeric value."
                );
            }

            parameters.add(value);
            return "$" + parameters.size();
        }

        List<Object> parameters() {
            return List.copyOf(parameters);
        }
    }


    static class QueryFactory {

        private final QueryCatalog catalog;

        QueryFactory(QueryCatalog catalog) {
            this.catalog = catalog;
        }

        QueryPlan select(
                String name,
                String tableName,
                List<String> selectedColumns,
                List<Filter> filters,
                String orderBy,
                boolean descending,
                int limit
        ) {
            if (name == null || name.isBlank()) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Query name is required."
                );
            }

            if (selectedColumns == null ||
                    selectedColumns.isEmpty()) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Selected columns are required."
                );
            }

            if (limit < 1 || limit > 1000) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Invalid query limit."
                );
            }

            TableDefinition table =
                    catalog.requireTable(tableName);

            ParameterBinder binder = new ParameterBinder();

            List<String> columns = selectedColumns.stream()
                    .distinct()
                    .map(column -> catalog.quoteColumn(
                            table,
                            column,
                            Operation.SELECT
                    ))
                    .toList();

            StringBuilder sql = new StringBuilder();

            sql.append("SELECT ")
                    .append(String.join(", ", columns))
                    .append(" FROM ")
                    .append(catalog.quoteTable(tableName));

            List<String> conditions = new ArrayList<>();

            if (filters != null) {
                for (Filter filter : filters) {
                    String column = catalog.quoteColumn(
                            table,
                            filter.column(),
                            Operation.SELECT
                    );

                    String operator = filter.operator();

                    if (!Set.of(
                            "=",
                            "<>",
                            ">",
                            ">=",
                            "<",
                            "<=",
                            "LIKE"
                    ).contains(operator)) {
                        throw new SQLException(
                                ErrorCategory.SECURITY,
                                "Unsupported SQL operator."
                        );
                    }

                    if (filter.value() == null) {
                        if (operator.equals("=")) {
                            conditions.add(column + " IS NULL");
                        } else if (operator.equals("<>")) {
                            conditions.add(column + " IS NOT NULL");
                        } else {
                            throw new SQLException(
                                    ErrorCategory.VALIDATION,
                                    "Invalid NULL comparison."
                            );
                        }
                    } else {
                        conditions.add(
                                column + " " + operator + " " +
                                binder.bind(filter.value())
                        );
                    }
                }
            }

            if (!conditions.isEmpty()) {
                sql.append(" WHERE ")
                        .append(String.join(" AND ", conditions));
            }

            if (orderBy != null) {
                ColumnDefinition column =
                        table.requireColumn(orderBy);

                if (!column.sortable()) {
                    throw new SQLException(
                            ErrorCategory.SECURITY,
                            "Sorting is not authorized."
                    );
                }

                sql.append(" ORDER BY ")
                        .append("\"")
                        .append(orderBy)
                        .append("\"")
                        .append(descending ? " DESC" : " ASC");
            }

            sql.append(" LIMIT ").append(
                    binder.bind(limit)
            );

            return new QueryPlan(
                    UUID.randomUUID(),
                    name,
                    Operation.SELECT,
                    sql.toString(),
                    binder.parameters(),
                    Instant.now()
            );
        }


        QueryPlan update(
                String name,
                String tableName,
                Map<String, Object> changes,
                List<Filter> filters
        ) {
            if (changes == null || changes.isEmpty()) {
                throw new SQLException(
                        ErrorCategory.VALIDATION,
                        "Update changes cannot be empty."
                );
            }

            if (filters == null || filters.isEmpty()) {
                throw new SQLException(
                        ErrorCategory.SECURITY,
                        "Unrestricted UPDATE is prohibited."
                );
            }

            TableDefinition table =
                    catalog.requireTable(tableName);

            ParameterBinder binder = new ParameterBinder();

            List<String> assignments = new ArrayList<>();

            changes.forEach((column, value) -> {
                String authorized = catalog.quoteColumn(
                        table,
                        column,
                        Operation.UPDATE
                );

                assignments.add(
                        authorized + " = " + binder.bind(value)
                );
            });

            List<String> conditions = filters.stream()
                    .map(filter -> {
                        String column = catalog.quoteColumn(
                                table,
                                filter.column(),
                                Operation.SELECT
                        );

                        if (!filter.operator().equals("=")) {
                            throw new SQLException(
                                    ErrorCategory.SECURITY,
                                    "Only equality filters are allowed."
                            );
                        }

                        if (filter.value() == null) {
                            return column + " IS NULL";
                        }

                        return column + " = " +
                                binder.bind(filter.value());
                    })
                    .toList();

            String sql =
                    "UPDATE " + catalog.quoteTable(tableName) +
                    " SET " + String.join(", ", assignments) +
                    " WHERE " + String.join(" AND ", conditions);

            return new QueryPlan(
                    UUID.randomUUID(),
                    name,
                    Operation.UPDATE,
                    sql,
                    binder.parameters(),
                    Instant.now()
            );
        }
    }


    interface DatabaseAdapter {

        QueryResult execute(QueryPlan plan);

        void begin();

        void commit();

        void rollback();
    }


    static class DemonstrationAdapter implements DatabaseAdapter {

        private boolean transactionActive = false;

        @Override
        public QueryResult execute(QueryPlan plan) {
            if (plan.sql().isBlank()) {
                throw new SQLException(
                        ErrorCategory.EXECUTION,
                        "Empty SQL statement."
                );
            }

            long start = System.nanoTime();

            System.out.println("\nEXECUTING: " + plan.name());
            System.out.println(plan.sql());
            System.out.println(
                    "PARAMETERS: " + plan.parameters()
            );

            long elapsed = System.nanoTime() - start;

            return new QueryResult(
                    List.of(Map.of(
                            "queryId", plan.id().toString(),
                            "executed", true
                    )),
                    1,
                    elapsed
            );
        }

        @Override
        public void begin() {
            if (transactionActive) {
                throw new SQLException(
                        ErrorCategory.TRANSACTION,
                        "Transaction already active."
                );
            }

            transactionActive = true;
            System.out.println("BEGIN");
        }

        @Override
        public void commit() {
            if (!transactionActive) {
                throw new SQLException(
                        ErrorCategory.TRANSACTION,
                        "No active transaction."
                );
            }

            transactionActive = false;
            System.out.println("COMMIT");
        }

        @Override
        public void rollback() {
            if (!transactionActive) {
                throw new SQLException(
                        ErrorCategory.TRANSACTION,
                        "No active transaction."
                );
            }

            transactionActive = false;
            System.out.println("ROLLBACK");
        }
    }


    record AuditEvent(
            UUID queryId,
            String queryName,
            Operation operation,
            ExecutionState state,
            ErrorCategory errorCategory,
            Instant timestamp
    ) {}


    static class AuditService {

        private final ConcurrentLinkedQueue<AuditEvent> events =
                new ConcurrentLinkedQueue<>();

        void record(
                QueryPlan plan,
                ExecutionState state,
                ErrorCategory category
        ) {
            events.add(new AuditEvent(
                    plan.id(),
                    plan.name(),
                    plan.operation(),
                    state,
                    category,
                    Instant.now()
            ));
        }

        List<AuditEvent> getEvents() {
            return List.copyOf(events);
        }

        long countFailures() {
            return events.stream()
                    .filter(event ->
                            event.state() == ExecutionState.FAILED
                    )
                    .count();
        }
    }


    static class ExecutionService {

        private final DatabaseAdapter adapter;
        private final AuditService audit;

        ExecutionService(
                DatabaseAdapter adapter,
                AuditService audit
        ) {
            this.adapter = adapter;
            this.audit = audit;
        }

        QueryResult execute(QueryPlan plan) {
            ExecutionState state = ExecutionState.CREATED;

            try {
                if (plan.sql().isBlank()) {
                    throw new SQLException(
                            ErrorCategory.VALIDATION,
                            "Empty query."
                    );
                }

                state = ExecutionState.VALIDATED;
                state = ExecutionState.RUNNING;

                QueryResult result = adapter.execute(plan);

                state = ExecutionState.SUCCEEDED;

                audit.record(
                        plan,
                        state,
                        null
                );

                return result;

            } catch (SQLException error) {
                state = ExecutionState.FAILED;

                audit.record(
                        plan,
                        state,
                        error.category()
                );

                throw error;

            } catch (RuntimeException error) {
                state = ExecutionState.FAILED;

                audit.record(
                        plan,
                        state,
                        ErrorCategory.EXECUTION
                );

                throw new SQLException(
                        ErrorCategory.EXECUTION,
                        "Database execution failed.",
                        error
                );
            }
        }
    }


    static class TransactionService {

        private final DatabaseAdapter adapter;

        TransactionService(DatabaseAdapter adapter) {
            this.adapter = adapter;
        }

        void executeAtomically(Runnable operation) {
            adapter.begin();

            try {
                operation.run();
                adapter.commit();

            } catch (RuntimeException error) {
                try {
                    adapter.rollback();
                } catch (RuntimeException rollbackError) {
                    error.addSuppressed(rollbackError);
                }

                throw new SQLException(
                        ErrorCategory.TRANSACTION,
                        "Transaction rolled back.",
                        error
                );
            }
        }
    }


    static QueryCatalog createCatalog() {
        QueryCatalog catalog = new QueryCatalog();

        Map<String, ColumnDefinition> employeeColumns =
                new HashMap<>();

        employeeColumns.put(
                "id",
                new ColumnDefinition("id", true, true, false)
        );

        employeeColumns.put(
                "name",
                new ColumnDefinition("name", true, true, true)
        );

        employeeColumns.put(
                "email",
                new ColumnDefinition("email", true, false, true)
        );

        employeeColumns.put(
                "salary",
                new ColumnDefinition("salary", true, true, true)
        );

        employeeColumns.put(
                "department_id",
                new ColumnDefinition(
                        "department_id",
                        true,
                        true,
                        true
                )
        );

        employeeColumns.put(
                "active",
                new ColumnDefinition("active", true, false, true)
        );

        catalog.register(new TableDefinition(
                "employees",
                employeeColumns
        ));

        Map<String, ColumnDefinition> departmentColumns =
                new HashMap<>();

        departmentColumns.put(
                "id",
                new ColumnDefinition("id", true, true, false)
        );

        departmentColumns.put(
                "name",
                new ColumnDefinition("name", true, true, true)
        );

        catalog.register(new TableDefinition(
                "departments",
                departmentColumns
        ));

        return catalog;
    }


    public static void main(String[] args) {

        QueryCatalog catalog = createCatalog();

        QueryFactory factory = new QueryFactory(catalog);

        DatabaseAdapter adapter =
                new DemonstrationAdapter();

        AuditService audit = new AuditService();

        ExecutionService execution =
                new ExecutionService(adapter, audit);

        System.out.println("ADVANCED SQL ENTERPRISE ENGINE");

        try {
            QueryPlan report = factory.select(
                    "department_salary_report",
                    "employees",
                    List.of(
                            "id",
                            "name",
                            "salary"
                    ),
                    List.of(
                            new Filter(
                                    "department_id",
                                    "=",
                                    1
                            ),
                            new Filter(
                                    "active",
                                    "=",
                                    true
                            )
                    ),
                    "salary",
                    true,
                    100
            );

            QueryResult reportResult =
                    execution.execute(report);

            System.out.println(
                    "Report rows: " + reportResult.rowCount()
            );

            QueryPlan update = factory.update(
                    "employee_salary_update",
                    "employees",
                    Map.of("salary", 98000.0),
                    List.of(
                            new Filter("id", "=", 101),
                            new Filter("active", "=", true)
                    )
            );

            execution.execute(update);

            System.out.println("\nPOLICY VALIDATION");

            try {
                factory.select(
                        "unauthorized_query",
                        "employees",
                        List.of("salary"),
                        List.of(),
                        "salary; DROP TABLE employees",
                        false,
                        10
                );

            } catch (SQLException error) {
                System.out.println(
                        error.category() + ": " + error.getMessage()
                );
            }

            System.out.println("\nTRANSACTION MANAGEMENT");

            TransactionService transactions =
                    new TransactionService(adapter);

            transactions.executeAtomically(() ->
                    System.out.println(
                            "Employee and audit records processed."
                    )
            );

            try {
                transactions.executeAtomically(() -> {
                    throw new IllegalStateException(
                            "Simulated business failure."
                    );
                });

            } catch (SQLException error) {
                System.out.println(error.getMessage());
            }

        } catch (SQLException error) {
            System.err.println(
                    error.category() + ": " + error.getMessage()
            );
        }

        System.out.println("\nAUDIT REPORT");

        audit.getEvents().forEach(System.out::println);

        System.out.println(
                "Failed executions: " + audit.countFailures()
        );
    }
}
