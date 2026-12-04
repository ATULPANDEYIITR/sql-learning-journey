import java.util.*;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * INFORMATION_SCHEMA: Enterprise Metadata Governance
 *
 * Java 17, standard library only.
 *
 * Demonstrates:
 * - Database metadata abstraction
 * - Explicit domain records and enums
 * - Metadata provider interfaces
 * - Capability negotiation
 * - Immutable catalog snapshots
 * - Schema and column discovery
 * - Constraint inspection
 * - Schema compatibility validation
 * - Schema drift detection
 * - Enterprise metadata reporting
 * - Exception-based failure handling
 */

public class InformationSchemaManager {

    enum DatabaseProduct {
        POSTGRESQL,
        MYSQL,
        SQL_SERVER,
        ORACLE,
        SQLITE
    }

    enum ObjectType {
        TABLE,
        VIEW,
        MATERIALIZED_VIEW
    }

    enum ConstraintType {
        PRIMARY_KEY,
        FOREIGN_KEY,
        UNIQUE,
        CHECK
    }

    record Capabilities(
        boolean informationSchema,
        boolean schemas,
        boolean views,
        boolean routines,
        boolean sequences
    ) {}

    record Schema(
        String schemaName,
        String owner
    ) {}

    record Table(
        String schemaName,
        String tableName,
        ObjectType objectType
    ) {}

    record Column(
        String schemaName,
        String tableName,
        String columnName,
        int ordinalPosition,
        String dataType,
        boolean nullable,
        Integer maximumLength
    ) {
        Column {
            Objects.requireNonNull(schemaName);
            Objects.requireNonNull(tableName);
            Objects.requireNonNull(columnName);
            Objects.requireNonNull(dataType);

            if (
                ordinalPosition < 1 ||
                columnName.isBlank() ||
                dataType.isBlank()
            ) {
                throw new IllegalArgumentException(
                    "Invalid column metadata."
                );
            }

            if (
                maximumLength != null &&
                maximumLength < 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid column length."
                );
            }
        }
    }

    record Constraint(
        String schemaName,
        String tableName,
        String constraintName,
        ConstraintType constraintType,
        List<String> columns
    ) {
        Constraint {
            Objects.requireNonNull(schemaName);
            Objects.requireNonNull(tableName);
            Objects.requireNonNull(constraintName);
            Objects.requireNonNull(constraintType);

            columns = List.copyOf(columns);

            if (columns.isEmpty()) {
                throw new IllegalArgumentException(
                    "Constraint must reference at least one column."
                );
            }
        }
    }

    record MetadataSnapshot(
        List<Schema> schemas,
        List<Table> tables,
        List<Column> columns,
        List<Constraint> constraints
    ) {
        MetadataSnapshot {
            schemas = List.copyOf(schemas);
            tables = List.copyOf(tables);
            columns = List.copyOf(columns);
            constraints = List.copyOf(constraints);
        }
    }

    record SchemaDifference(
        List<String> added,
        List<String> removed,
        List<String> changed
    ) {}

    static class MetadataException extends RuntimeException {
        MetadataException(String message) {
            super(message);
        }
    }

    static class UnsupportedMetadataException
            extends MetadataException {
        UnsupportedMetadataException(String message) {
            super(message);
        }
    }

    interface MetadataProvider {
        DatabaseProduct product();

        Capabilities capabilities();

        MetadataSnapshot snapshot();
    }

    static class InMemoryMetadataProvider
            implements MetadataProvider {

        private final DatabaseProduct product;
        private final Capabilities capabilities;
        private final MetadataSnapshot snapshot;

        InMemoryMetadataProvider(
            DatabaseProduct product,
            Capabilities capabilities,
            MetadataSnapshot snapshot
        ) {
            this.product = Objects.requireNonNull(product);
            this.capabilities =
                Objects.requireNonNull(capabilities);
            this.snapshot = Objects.requireNonNull(snapshot);

            validateSnapshot(snapshot);
        }

        @Override
        public DatabaseProduct product() {
            return product;
        }

        @Override
        public Capabilities capabilities() {
            return capabilities;
        }

        @Override
        public MetadataSnapshot snapshot() {
            return snapshot;
        }

        private void validateSnapshot(
            MetadataSnapshot metadata
        ) {
            Set<String> schemas = metadata.schemas()
                .stream()
                .map(Schema::schemaName)
                .collect(Collectors.toSet());

            if (schemas.size() != metadata.schemas().size()) {
                throw new MetadataException(
                    "Duplicate schemas detected."
                );
            }

            Set<String> tables = new HashSet<>();

            for (Table table : metadata.tables()) {
                String key = table.schemaName()
                    + "." + table.tableName();

                if (!schemas.contains(table.schemaName())) {
                    throw new MetadataException(
                        "Table references unknown schema: " + key
                    );
                }

                if (!tables.add(key)) {
                    throw new MetadataException(
                        "Duplicate table: " + key
                    );
                }
            }

            Set<String> columns = new HashSet<>();

            for (Column column : metadata.columns()) {
                String tableKey = column.schemaName()
                    + "." + column.tableName();

                if (!tables.contains(tableKey)) {
                    throw new MetadataException(
                        "Column references unknown table."
                    );
                }

                String columnKey = tableKey
                    + "." + column.columnName();

                if (!columns.add(columnKey)) {
                    throw new MetadataException(
                        "Duplicate column: " + columnKey
                    );
                }
            }

            for (Constraint constraint :
                 metadata.constraints()) {

                String tableKey = constraint.schemaName()
                    + "." + constraint.tableName();

                if (!tables.contains(tableKey)) {
                    throw new MetadataException(
                        "Constraint references unknown table."
                    );
                }

                for (String column : constraint.columns()) {
                    if (!columns.contains(
                        tableKey + "." + column
                    )) {
                        throw new MetadataException(
                            "Constraint references unknown column."
                        );
                    }
                }
            }
        }
    }

    static class MetadataService {

        private final MetadataProvider provider;

        MetadataService(MetadataProvider provider) {
            this.provider = Objects.requireNonNull(provider);
        }

        List<Schema> listSchemas() {
            requireFeature(
                provider.capabilities().schemas(),
                "Schema discovery"
            );

            return provider.snapshot().schemas()
                .stream()
                .sorted(
                    Comparator.comparing(Schema::schemaName)
                )
                .toList();
        }

        List<Table> listTables(String schema) {
            return provider.snapshot().tables()
                .stream()
                .filter(
                    table -> schema == null ||
                        table.schemaName().equals(schema)
                )
                .sorted(
                    Comparator.comparing(Table::schemaName)
                        .thenComparing(Table::tableName)
                )
                .toList();
        }

        List<Column> describeTable(
            String schema,
            String tableName
        ) {
            boolean exists = provider.snapshot().tables()
                .stream()
                .anyMatch(
                    table ->
                        table.schemaName().equals(schema) &&
                        table.tableName().equals(tableName)
                );

            if (!exists) {
                throw new MetadataException(
                    "Table not found: " + schema + "." + tableName
                );
            }

            return provider.snapshot().columns()
                .stream()
                .filter(
                    column ->
                        column.schemaName().equals(schema) &&
                        column.tableName().equals(tableName)
                )
                .sorted(
                    Comparator.comparingInt(
                        Column::ordinalPosition
                    )
                )
                .toList();
        }

        List<Column> findColumns(
            Predicate<Column> condition
        ) {
            return provider.snapshot().columns()
                .stream()
                .filter(condition)
                .toList();
        }

        List<Constraint> listConstraints(String schema) {
            return provider.snapshot().constraints()
                .stream()
                .filter(
                    constraint ->
                        constraint.schemaName().equals(schema)
                )
                .toList();
        }

        Map<ObjectType, Long> objectStatistics(
            String schema
        ) {
            return listTables(schema)
                .stream()
                .collect(
                    Collectors.groupingBy(
                        Table::objectType,
                        () -> new EnumMap<>(ObjectType.class),
                        Collectors.counting()
                    )
                );
        }

        Map<String, Object> buildReport(String schema) {
            List<Table> tables = listTables(schema);

            List<Map<String, Object>> objects =
                tables.stream()
                    .map(table -> {
                        List<Column> columns = describeTable(
                            table.schemaName(),
                            table.tableName()
                        );

                        long constraintCount =
                            listConstraints(schema)
                                .stream()
                                .filter(
                                    item -> item.tableName()
                                        .equals(table.tableName())
                                )
                                .count();

                        Map<String, Object> object =
                            new LinkedHashMap<>();

                        object.put(
                            "tableName",
                            table.tableName()
                        );

                        object.put(
                            "objectType",
                            table.objectType()
                        );

                        object.put(
                            "columnCount",
                            columns.size()
                        );

                        object.put(
                            "constraintCount",
                            constraintCount
                        );

                        object.put("columns", columns);

                        return object;
                    })
                    .toList();

            Map<String, Object> report =
                new LinkedHashMap<>();

            report.put("schema", schema);
            report.put("tableCount", tables.size());
            report.put("objects", objects);

            return report;
        }

        private void requireFeature(
            boolean supported,
            String feature
        ) {
            if (!supported) {
                throw new UnsupportedMetadataException(
                    feature + " is unsupported by "
                    + provider.product()
                );
            }
        }
    }

    static class SchemaComparator {

        static SchemaDifference compare(
            List<Column> previous,
            List<Column> current
        ) {
            Map<String, Column> oldMap =
                previous.stream().collect(
                    Collectors.toMap(
                        Column::columnName,
                        column -> column
                    )
                );

            Map<String, Column> newMap =
                current.stream().collect(
                    Collectors.toMap(
                        Column::columnName,
                        column -> column
                    )
                );

            List<String> added = new ArrayList<>();
            List<String> removed = new ArrayList<>();
            List<String> changed = new ArrayList<>();

            for (String name : newMap.keySet()) {
                if (!oldMap.containsKey(name)) {
                    added.add(name);
                    continue;
                }

                Column oldColumn = oldMap.get(name);
                Column newColumn = newMap.get(name);

                if (
                    !oldColumn.dataType().equals(
                        newColumn.dataType()
                    ) ||
                    oldColumn.nullable() !=
                        newColumn.nullable() ||
                    !Objects.equals(
                        oldColumn.maximumLength(),
                        newColumn.maximumLength()
                    )
                ) {
                    changed.add(name);
                }
            }

            for (String name : oldMap.keySet()) {
                if (!newMap.containsKey(name)) {
                    removed.add(name);
                }
            }

            Collections.sort(added);
            Collections.sort(removed);
            Collections.sort(changed);

            return new SchemaDifference(
                List.copyOf(added),
                List.copyOf(removed),
                List.copyOf(changed)
            );
        }
    }

    static String buildPortableTableQuery() {
        return """
            SELECT TABLE_SCHEMA,
                   TABLE_NAME,
                   TABLE_TYPE
            FROM INFORMATION_SCHEMA.TABLES
            WHERE TABLE_SCHEMA = ?
            ORDER BY TABLE_NAME
            """;
    }

    static String buildPortableColumnQuery() {
        return """
            SELECT COLUMN_NAME,
                   ORDINAL_POSITION,
                   DATA_TYPE,
                   IS_NULLABLE
            FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = ?
              AND TABLE_NAME = ?
            ORDER BY ORDINAL_POSITION
            """;
    }

    static MetadataSnapshot createSampleSnapshot() {
        List<Schema> schemas = List.of(
            new Schema("sales", "sales_owner"),
            new Schema("audit", "audit_owner")
        );

        List<Table> tables = List.of(
            new Table(
                "sales", "customers", ObjectType.TABLE
            ),
            new Table(
                "sales", "orders", ObjectType.TABLE
            ),
            new Table(
                "sales", "active_customers", ObjectType.VIEW
            ),
            new Table(
                "audit", "events", ObjectType.TABLE
            )
        );

        List<Column> columns = List.of(
            new Column(
                "sales", "customers", "customer_id",
                1, "integer", false, null
            ),
            new Column(
                "sales", "customers", "email",
                2, "character varying", false, 255
            ),
            new Column(
                "sales", "customers", "full_name",
                3, "character varying", true, 150
            ),
            new Column(
                "sales", "orders", "order_id",
                1, "integer", false, null
            ),
            new Column(
                "sales", "orders", "customer_id",
                2, "integer", false, null
            ),
            new Column(
                "sales", "orders", "total_amount",
                3, "numeric", false, null
            ),
            new Column(
                "sales", "active_customers", "customer_id",
                1, "integer", true, null
            ),
            new Column(
                "audit", "events", "event_id",
                1, "bigint", false, null
            )
        );

        List<Constraint> constraints = List.of(
            new Constraint(
                "sales", "customers", "customers_pkey",
                ConstraintType.PRIMARY_KEY,
                List.of("customer_id")
            ),
            new Constraint(
                "sales", "customers", "customers_email_key",
                ConstraintType.UNIQUE,
                List.of("email")
            ),
            new Constraint(
                "sales", "orders", "orders_pkey",
                ConstraintType.PRIMARY_KEY,
                List.of("order_id")
            ),
            new Constraint(
                "sales", "orders", "orders_customer_fk",
                ConstraintType.FOREIGN_KEY,
                List.of("customer_id")
            )
        );

        return new MetadataSnapshot(
            schemas, tables, columns, constraints
        );
    }

    static void runTests(MetadataService service) {
        if (service.listSchemas().size() != 2) {
            throw new AssertionError("Schema count failed.");
        }

        if (service.listTables("sales").size() != 3) {
            throw new AssertionError("Table count failed.");
        }

        if (
            service.describeTable(
                "sales", "orders"
            ).size() != 3
        ) {
            throw new AssertionError("Column count failed.");
        }

        if (
            service.findColumns(
                column -> column.dataType().equals("integer")
            ).size() != 4
        ) {
            throw new AssertionError("Type filter failed.");
        }

        try {
            service.describeTable("sales", "missing");

            throw new AssertionError(
                "Missing table should fail."
            );
        } catch (MetadataException expected) {
            // Expected failure.
        }

        System.out.println(
            "All Java 17 assertions passed."
        );
    }

    public static void main(String[] args) {
        try {
            MetadataProvider provider =
                new InMemoryMetadataProvider(
                    DatabaseProduct.POSTGRESQL,
                    new Capabilities(
                        true, true, true, true, true
                    ),
                    createSampleSnapshot()
                );

            MetadataService service =
                new MetadataService(provider);

            System.out.println(
                "INFORMATION_SCHEMA ENTERPRISE METADATA"
            );

            System.out.println(
                "========================================"
            );

            System.out.println("\n1. Database Product");
            System.out.println(provider.product());

            System.out.println("\n2. Schemas");

            service.listSchemas().forEach(
                System.out::println
            );

            System.out.println("\n3. Tables and Views");

            service.listTables("sales").forEach(
                System.out::println
            );

            System.out.println("\n4. Orders Columns");

            service.describeTable(
                "sales", "orders"
            ).forEach(System.out::println);

            System.out.println("\n5. Constraints");

            service.listConstraints("sales").forEach(
                System.out::println
            );

            System.out.println("\n6. Object Statistics");

            System.out.println(
                service.objectStatistics("sales")
            );

            System.out.println("\n7. Schema Report");

            service.buildReport("sales").forEach(
                (key, value) ->
                    System.out.println(key + ": " + value)
            );

            System.out.println("\n8. Portable Table Query");

            System.out.println(buildPortableTableQuery());

            System.out.println("\n9. Portable Column Query");

            System.out.println(buildPortableColumnQuery());

            System.out.println("\n10. Schema Drift");

            List<Column> oldColumns =
                service.describeTable(
                    "sales", "customers"
                );

            List<Column> newColumns =
                new ArrayList<>(oldColumns);

            newColumns.add(
                new Column(
                    "sales", "customers", "phone",
                    4, "character varying", true, 20
                )
            );

            System.out.println(
                SchemaComparator.compare(
                    oldColumns, newColumns
                )
            );

            System.out.println("\n11. Validation");

            runTests(service);

        } catch (Exception exception) {
            System.err.println(
                "Metadata failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
