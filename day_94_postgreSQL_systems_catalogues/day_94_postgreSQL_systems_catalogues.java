import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * PostgreSQL System Catalog Enterprise Governance Explorer.
 *
 * Java 17 standalone domain model.
 *
 * Demonstrates:
 * - PostgreSQL relation and attribute metadata
 * - Catalog object classification
 * - Index and constraint validation
 * - Catalog consistency auditing
 * - Metadata reporting
 * - Immutable domain records
 *
 * Compile:
 * javac CatalogExplorer.java
 *
 * Run:
 * java CatalogExplorer
 */
public class CatalogExplorer {

    enum RelationType {
        TABLE,
        PARTITIONED_TABLE,
        VIEW,
        MATERIALIZED_VIEW,
        INDEX,
        SEQUENCE,
        FOREIGN_TABLE
    }

    enum ConstraintType {
        PRIMARY_KEY,
        FOREIGN_KEY,
        UNIQUE,
        CHECK,
        EXCLUSION
    }

    enum IndexAccessMethod {
        BTREE,
        HASH,
        GIST,
        GIN,
        BRIN
    }

    enum Severity {
        INFO,
        WARNING,
        ERROR
    }

    record ColumnMetadata(
        String name,
        String dataType,
        int position,
        boolean nullable,
        Optional<String> defaultExpression,
        boolean dropped
    ) {
        ColumnMetadata {
            Objects.requireNonNull(name);
            Objects.requireNonNull(dataType);
            Objects.requireNonNull(defaultExpression);

            if (name.isBlank() || dataType.isBlank() || position <= 0) {
                throw new IllegalArgumentException(
                    "Invalid column metadata."
                );
            }
        }
    }

    record IndexMetadata(
        String name,
        List<String> columns,
        IndexAccessMethod accessMethod,
        boolean unique,
        boolean primary,
        boolean valid,
        boolean ready,
        boolean partial
    ) {
        IndexMetadata {
            Objects.requireNonNull(name);
            Objects.requireNonNull(columns);
            Objects.requireNonNull(accessMethod);

            columns = List.copyOf(columns);

            if (name.isBlank() || columns.isEmpty()) {
                throw new IllegalArgumentException(
                    "Invalid index metadata."
                );
            }

            if (primary && !unique) {
                throw new IllegalArgumentException(
                    "Primary index must be unique."
                );
            }
        }
    }

    record ConstraintMetadata(
        String name,
        ConstraintType type,
        String definition,
        boolean validated
    ) {
        ConstraintMetadata {
            Objects.requireNonNull(name);
            Objects.requireNonNull(type);
            Objects.requireNonNull(definition);

            if (name.isBlank() || definition.isBlank()) {
                throw new IllegalArgumentException(
                    "Invalid constraint metadata."
                );
            }
        }
    }

    record RelationMetadata(
        String schema,
        String name,
        RelationType type,
        String owner,
        double estimatedRows,
        long sizeBytes,
        List<ColumnMetadata> columns,
        List<IndexMetadata> indexes,
        List<ConstraintMetadata> constraints
    ) {
        RelationMetadata {
            Objects.requireNonNull(schema);
            Objects.requireNonNull(name);
            Objects.requireNonNull(type);
            Objects.requireNonNull(owner);

            columns = List.copyOf(columns);
            indexes = List.copyOf(indexes);
            constraints = List.copyOf(constraints);

            if (schema.isBlank() || name.isBlank() || owner.isBlank()) {
                throw new IllegalArgumentException(
                    "Schema, relation, and owner are required."
                );
            }

            if (estimatedRows < -1 || sizeBytes < 0) {
                throw new IllegalArgumentException(
                    "Invalid relation statistics."
                );
            }

            validateMetadata();
        }

        private void validateMetadata() {
            Set<String> columnNames = new HashSet<>();
            Set<Integer> positions = new HashSet<>();

            for (ColumnMetadata column : columns) {
                if (column.dropped()) continue;

                if (!columnNames.add(column.name()) ||
                    !positions.add(column.position())) {
                    throw new IllegalArgumentException(
                        "Duplicate column name or position."
                    );
                }
            }

            Set<String> indexNames = new HashSet<>();

            for (IndexMetadata index : indexes) {
                if (!indexNames.add(index.name())) {
                    throw new IllegalArgumentException(
                        "Duplicate index name."
                    );
                }

                for (String column : index.columns()) {
                    if (!columnNames.contains(column)) {
                        throw new IllegalArgumentException(
                            "Index references unknown column: " + column
                        );
                    }
                }
            }
        }
    }

    record AuditFinding(
        Severity severity,
        String relation,
        String message
    ) {}

    interface MetadataRepository {
        void register(RelationMetadata relation);

        Optional<RelationMetadata> find(
            String schema,
            String relation
        );

        List<RelationMetadata> findBySchema(String schema);
    }

    static class DuplicateRelationException extends RuntimeException {
        DuplicateRelationException(String message) {
            super(message);
        }
    }

    static class InMemoryMetadataRepository
        implements MetadataRepository {

        private final Map<String, RelationMetadata> relations =
            new java.util.LinkedHashMap<>();

        private static String key(String schema, String name) {
            return schema + "." + name;
        }

        @Override
        public synchronized void register(RelationMetadata relation) {
            Objects.requireNonNull(relation);

            String key = key(relation.schema(), relation.name());

            if (relations.containsKey(key)) {
                throw new DuplicateRelationException(
                    "Relation already registered: " + key
                );
            }

            relations.put(key, relation);
        }

        @Override
        public synchronized Optional<RelationMetadata> find(
            String schema,
            String relation
        ) {
            return Optional.ofNullable(
                relations.get(key(schema, relation))
            );
        }

        @Override
        public synchronized List<RelationMetadata> findBySchema(
            String schema
        ) {
            return relations.values()
                .stream()
                .filter(r -> r.schema().equals(schema))
                .sorted(Comparator.comparing(RelationMetadata::name))
                .toList();
        }
    }

    static class CatalogAuditService {
        private final MetadataRepository repository;

        CatalogAuditService(MetadataRepository repository) {
            this.repository = Objects.requireNonNull(repository);
        }

        public List<AuditFinding> audit(String schema) {
            List<AuditFinding> findings = new ArrayList<>();

            for (RelationMetadata relation :
                 repository.findBySchema(schema)) {

                if (relation.estimatedRows() < 0) {
                    findings.add(new AuditFinding(
                        Severity.INFO,
                        relation.name(),
                        "Planner row estimate is unavailable."
                    ));
                }

                if (relation.type() == RelationType.TABLE &&
                    relation.sizeBytes() == 0) {
                    findings.add(new AuditFinding(
                        Severity.INFO,
                        relation.name(),
                        "Relation currently reports zero storage bytes."
                    ));
                }

                boolean hasPrimaryKey = relation.constraints()
                    .stream()
                    .anyMatch(c -> c.type() == ConstraintType.PRIMARY_KEY);

                if ((relation.type() == RelationType.TABLE ||
                     relation.type() == RelationType.PARTITIONED_TABLE)
                    && !hasPrimaryKey) {
                    findings.add(new AuditFinding(
                        Severity.WARNING,
                        relation.name(),
                        "No declared primary-key constraint."
                    ));
                }

                for (IndexMetadata index : relation.indexes()) {
                    if (!index.valid() || !index.ready()) {
                        findings.add(new AuditFinding(
                            Severity.ERROR,
                            relation.name(),
                            "Index " + index.name() +
                            " is invalid or not ready."
                        ));
                    }
                }

                for (ConstraintMetadata constraint :
                     relation.constraints()) {
                    if (!constraint.validated()) {
                        findings.add(new AuditFinding(
                            Severity.WARNING,
                            relation.name(),
                            "Constraint " + constraint.name() +
                            " is not validated."
                        ));
                    }
                }
            }

            return List.copyOf(findings);
        }
    }

    static class CatalogReportingService {
        private final MetadataRepository repository;

        CatalogReportingService(MetadataRepository repository) {
            this.repository = repository;
        }

        public List<RelationMetadata> largestRelations(
            String schema,
            int limit
        ) {
            if (limit < 1 || limit > 100) {
                throw new IllegalArgumentException(
                    "Limit must be between 1 and 100."
                );
            }

            return repository.findBySchema(schema)
                .stream()
                .filter(r ->
                    r.type() == RelationType.TABLE ||
                    r.type() == RelationType.PARTITIONED_TABLE
                )
                .sorted(
                    Comparator.comparingLong(
                        RelationMetadata::sizeBytes
                    ).reversed()
                )
                .limit(limit)
                .toList();
        }

        public void printReport(String schema) {
            List<RelationMetadata> relations =
                repository.findBySchema(schema);

            System.out.println("Schema: " + schema);
            System.out.println("Relation count: " + relations.size());

            for (RelationMetadata relation : relations) {
                System.out.println("\n" + relation.name());
                System.out.println("Type: " + relation.type());
                System.out.println("Owner: " + relation.owner());
                System.out.println(
                    "Estimated rows: " + relation.estimatedRows()
                );
                System.out.println(
                    "Storage: " + relation.sizeBytes() + " bytes"
                );

                System.out.println("Columns:");

                relation.columns().stream()
                    .filter(c -> !c.dropped())
                    .sorted(Comparator.comparingInt(
                        ColumnMetadata::position
                    ))
                    .forEach(c -> System.out.printf(
                        "  %d. %s %s %s%n",
                        c.position(),
                        c.name(),
                        c.dataType(),
                        c.nullable() ? "NULL" : "NOT NULL"
                    ));

                System.out.println("Indexes:");

                relation.indexes().forEach(i -> System.out.println(
                    "  " + i.name() +
                    " USING " + i.accessMethod() +
                    " unique=" + i.unique() +
                    " valid=" + i.valid() +
                    " ready=" + i.ready()
                ));

                System.out.println("Constraints:");

                relation.constraints().forEach(c -> System.out.println(
                    "  " + c.name() + ": " + c.definition() +
                    " validated=" + c.validated()
                ));
            }
        }
    }

    private static RelationMetadata customers() {
        return new RelationMetadata(
            "business",
            "customers",
            RelationType.TABLE,
            "app_owner",
            15000,
            2097152,
            List.of(
                new ColumnMetadata(
                    "customer_id", "bigint", 1, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "email", "character varying(255)", 2, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "full_name", "text", 3, true,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "created_at", "timestamp with time zone", 4, false,
                    Optional.of("CURRENT_TIMESTAMP"), false
                )
            ),
            List.of(
                new IndexMetadata(
                    "customers_pkey",
                    List.of("customer_id"),
                    IndexAccessMethod.BTREE,
                    true, true, true, true, false
                ),
                new IndexMetadata(
                    "customers_email_idx",
                    List.of("email"),
                    IndexAccessMethod.BTREE,
                    true, false, true, true, false
                )
            ),
            List.of(
                new ConstraintMetadata(
                    "customers_pk",
                    ConstraintType.PRIMARY_KEY,
                    "PRIMARY KEY (customer_id)",
                    true
                ),
                new ConstraintMetadata(
                    "customers_email_unique",
                    ConstraintType.UNIQUE,
                    "UNIQUE (email)",
                    true
                )
            )
        );
    }

    private static RelationMetadata orders() {
        return new RelationMetadata(
            "business",
            "orders",
            RelationType.TABLE,
            "app_owner",
            125000,
            16777216,
            List.of(
                new ColumnMetadata(
                    "order_id", "bigint", 1, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "customer_id", "bigint", 2, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "total_amount", "numeric(12,2)", 3, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "status", "text", 4, false,
                    Optional.of("'pending'::text"), false
                ),
                new ColumnMetadata(
                    "created_at", "timestamp with time zone", 5, false,
                    Optional.of("CURRENT_TIMESTAMP"), false
                )
            ),
            List.of(
                new IndexMetadata(
                    "orders_pkey",
                    List.of("order_id"),
                    IndexAccessMethod.BTREE,
                    true, true, true, true, false
                ),
                new IndexMetadata(
                    "orders_customer_idx",
                    List.of("customer_id"),
                    IndexAccessMethod.BTREE,
                    false, false, true, true, false
                ),
                new IndexMetadata(
                    "orders_status_idx",
                    List.of("status"),
                    IndexAccessMethod.BTREE,
                    false, false, false, false, false
                )
            ),
            List.of(
                new ConstraintMetadata(
                    "orders_pk",
                    ConstraintType.PRIMARY_KEY,
                    "PRIMARY KEY (order_id)",
                    true
                ),
                new ConstraintMetadata(
                    "orders_customer_fk",
                    ConstraintType.FOREIGN_KEY,
                    "FOREIGN KEY (customer_id) REFERENCES business.customers",
                    true
                ),
                new ConstraintMetadata(
                    "orders_amount_check",
                    ConstraintType.CHECK,
                    "CHECK (total_amount >= 0)",
                    true
                )
            )
        );
    }

    private static RelationMetadata monthlySales() {
        return new RelationMetadata(
            "business",
            "monthly_sales",
            RelationType.MATERIALIZED_VIEW,
            "app_owner",
            12,
            8192,
            List.of(
                new ColumnMetadata(
                    "month", "date", 1, false,
                    Optional.empty(), false
                ),
                new ColumnMetadata(
                    "revenue", "numeric", 2, false,
                    Optional.empty(), false
                )
            ),
            List.of(),
            List.of()
        );
    }

    private static void runTests(
        MetadataRepository repository,
        CatalogReportingService reporting
    ) {
        if (repository.findBySchema("business").size() != 3) {
            throw new IllegalStateException("Schema count test failed.");
        }

        if (repository.find("business", "orders").isEmpty()) {
            throw new IllegalStateException("Lookup test failed.");
        }

        if (repository.find("business", "missing").isPresent()) {
            throw new IllegalStateException("Missing lookup test failed.");
        }

        if (!reporting.largestRelations("business", 1)
            .get(0).name().equals("orders")) {
            throw new IllegalStateException("Ranking test failed.");
        }

        try {
            reporting.largestRelations("business", 0);
            throw new IllegalStateException("Invalid limit accepted.");
        } catch (IllegalArgumentException expected) {
            // Expected validation behavior.
        }

        System.out.println("Enterprise catalog tests passed.");
    }

    public static void main(String[] args) {
        try {
            MetadataRepository repository =
                new InMemoryMetadataRepository();

            repository.register(customers());
            repository.register(orders());
            repository.register(monthlySales());

            CatalogReportingService reporting =
                new CatalogReportingService(repository);

            CatalogAuditService auditing =
                new CatalogAuditService(repository);

            runTests(repository, reporting);

            reporting.printReport("business");

            System.out.println("\nCatalog audit:");

            List<AuditFinding> findings = auditing.audit("business");

            if (findings.isEmpty()) {
                System.out.println("No findings.");
            } else {
                findings.forEach(f -> System.out.println(
                    "[" + f.severity() + "] " +
                    f.relation() + ": " + f.message()
                ));
            }

            System.out.println("\nLargest tables:");

            reporting.largestRelations("business", 5)
                .forEach(r -> System.out.println(
                    r.name() + ": " + r.sizeBytes() + " bytes"
                ));

            Map<RelationType, Long> distribution =
                repository.findBySchema("business")
                    .stream()
                    .collect(Collectors.groupingBy(
                        RelationMetadata::type,
                        Collectors.counting()
                    ));

            System.out.println("\nRelation type distribution:");
            distribution.forEach((type, count) ->
                System.out.println(type + ": " + count)
            );

        } catch (Exception error) {
            System.err.println("ERROR: " + error.getMessage());
            System.exit(1);
        }
    }
}
