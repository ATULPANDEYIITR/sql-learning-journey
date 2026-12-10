import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * JSON and JSONB enterprise document management.
 *
 * Java 17 implementation covering:
 * - Immutable JSON domain values
 * - Nested structures
 * - JSON extraction
 * - JSONB containment
 * - JSON object merging
 * - JSONPath-inspired predicates
 * - Schema enforcement
 * - Repository services
 * - Optimistic concurrency
 * - Audit events
 * - Document lifecycle management
 */

public class Main {

    enum DocumentStatus {
        ACTIVE,
        PENDING,
        ARCHIVED
    }

    enum EventType {
        INSERTED,
        UPDATED,
        ARCHIVED
    }

    static class DocumentException extends RuntimeException {
        DocumentException(String message) {
            super(message);
        }
    }

    static class ValidationException extends DocumentException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class VersionConflictException extends DocumentException {
        VersionConflictException(String message) {
            super(message);
        }
    }

    sealed interface JsonValue permits
            JsonNull,
            JsonBoolean,
            JsonNumber,
            JsonString,
            JsonArray,
            JsonObject {
    }

    record JsonNull() implements JsonValue {
    }

    record JsonBoolean(boolean value) implements JsonValue {
    }

    record JsonNumber(double value) implements JsonValue {
        JsonNumber {
            if (!Double.isFinite(value)) {
                throw new ValidationException(
                    "JSON number must be finite"
                );
            }
        }
    }

    record JsonString(String value) implements JsonValue {
        JsonString {
            Objects.requireNonNull(value);
        }
    }

    record JsonArray(List<JsonValue> values) implements JsonValue {
        JsonArray {
            values = List.copyOf(values);
            validateDepth(values, 0);
        }
    }

    record JsonObject(Map<String, JsonValue> values)
            implements JsonValue {
        JsonObject {
            Objects.requireNonNull(values);

            Map<String, JsonValue> copy = new TreeMap<>();

            values.forEach((key, value) -> {
                if (key == null || key.isBlank()) {
                    throw new ValidationException(
                        "JSON keys cannot be empty"
                    );
                }

                if (key.equals("__proto__") ||
                    key.equals("constructor") ||
                    key.equals("prototype")) {
                    throw new ValidationException(
                        "Unsafe JSON key"
                    );
                }

                copy.put(
                    key,
                    Objects.requireNonNull(value)
                );
            });

            values = Collections.unmodifiableMap(copy);
            validateDepth(values, 0);
        }

        Optional<JsonValue> get(String key) {
            return Optional.ofNullable(values.get(key));
        }
    }

    static void validateDepth(Object value, int depth) {
        if (depth > 64) {
            throw new ValidationException(
                "Maximum JSON nesting depth exceeded"
            );
        }

        if (value instanceof JsonObject object) {
            object.values().values().forEach(
                child -> validateDepth(child, depth + 1)
            );
        } else if (value instanceof JsonArray array) {
            array.values().forEach(
                child -> validateDepth(child, depth + 1)
            );
        } else if (value instanceof Map<?, ?> map) {
            map.values().forEach(
                child -> validateDepth(child, depth + 1)
            );
        } else if (value instanceof List<?> list) {
            list.forEach(
                child -> validateDepth(child, depth + 1)
            );
        }
    }

    static JsonValue fromJava(Object value) {
        if (value == null) {
            return new JsonNull();
        }

        if (value instanceof Boolean booleanValue) {
            return new JsonBoolean(booleanValue);
        }

        if (value instanceof Number number) {
            return new JsonNumber(number.doubleValue());
        }

        if (value instanceof String string) {
            return new JsonString(string);
        }

        if (value instanceof List<?> list) {
            return new JsonArray(
                list.stream()
                    .map(Main::fromJava)
                    .collect(Collectors.toList())
            );
        }

        if (value instanceof Map<?, ?> map) {
            Map<String, JsonValue> result = new HashMap<>();

            map.forEach((key, item) -> {
                if (!(key instanceof String stringKey)) {
                    throw new ValidationException(
                        "JSON object keys must be strings"
                    );
                }

                result.put(stringKey, fromJava(item));
            });

            return new JsonObject(result);
        }

        throw new ValidationException(
            "Unsupported Java type: " + value.getClass().getName()
        );
    }

    static String serialize(JsonValue value) {
        if (value instanceof JsonNull) {
            return "null";
        }

        if (value instanceof JsonBoolean booleanValue) {
            return Boolean.toString(booleanValue.value());
        }

        if (value instanceof JsonNumber number) {
            return Double.toString(number.value());
        }

        if (value instanceof JsonString string) {
            return "\"" + escape(string.value()) + "\"";
        }

        if (value instanceof JsonArray array) {
            return array.values().stream()
                .map(Main::serialize)
                .collect(Collectors.joining(",", "[", "]"));
        }

        if (value instanceof JsonObject object) {
            return object.values().entrySet().stream()
                .map(entry ->
                    "\"" + escape(entry.getKey()) + "\":" +
                    serialize(entry.getValue())
                )
                .collect(Collectors.joining(",", "{", "}"));
        }

        throw new IllegalStateException("Unknown JSON value");
    }

    static String escape(String value) {
        StringBuilder result = new StringBuilder();

        for (char character : value.toCharArray()) {
            switch (character) {
                case '"' -> result.append("\\\"");
                case '\\' -> result.append("\\\\");
                case '\n' -> result.append("\\n");
                case '\r' -> result.append("\\r");
                case '\t' -> result.append("\\t");
                default -> {
                    if (character < 32) {
                        result.append(
                            String.format("\\u%04x", (int) character)
                        );
                    } else {
                        result.append(character);
                    }
                }
            }
        }

        return result.toString();
    }

    static Optional<JsonValue> extract(
            JsonValue document,
            List<String> path) {

        JsonValue current = document;

        for (String key : path) {
            if (!(current instanceof JsonObject object)) {
                return Optional.empty();
            }

            Optional<JsonValue> next = object.get(key);

            if (next.isEmpty()) {
                return Optional.empty();
            }

            current = next.get();
        }

        return Optional.of(current);
    }

    static boolean contains(
            JsonValue container,
            JsonValue candidate) {

        if (candidate instanceof JsonObject expected) {
            if (!(container instanceof JsonObject actual)) {
                return false;
            }

            return expected.values().entrySet().stream()
                .allMatch(entry ->
                    actual.get(entry.getKey())
                        .map(value -> contains(value, entry.getValue()))
                        .orElse(false)
                );
        }

        if (candidate instanceof JsonArray expected) {
            if (!(container instanceof JsonArray actual)) {
                return false;
            }

            return expected.values().stream()
                .allMatch(item ->
                    actual.values().stream()
                        .anyMatch(value -> contains(value, item))
                );
        }

        return Objects.equals(container, candidate);
    }

    static JsonObject merge(
            JsonObject original,
            JsonObject updates) {

        Map<String, JsonValue> result =
            new HashMap<>(original.values());

        result.putAll(updates.values());

        return new JsonObject(result);
    }

    record JSONSchema(
        Set<String> requiredFields,
        Map<String, Class<? extends JsonValue>> types
    ) {
        JSONSchema {
            requiredFields = Set.copyOf(requiredFields);
            types = Map.copyOf(types);
        }

        void validate(JsonObject document) {
            for (String required : requiredFields) {
                if (!document.values().containsKey(required)) {
                    throw new ValidationException(
                        "Missing required field: " + required
                    );
                }
            }

            types.forEach((field, expectedType) -> {
                JsonValue value = document.values().get(field);

                if (value != null &&
                    !expectedType.isInstance(value)) {
                    throw new ValidationException(
                        "Invalid type for field: " + field
                    );
                }
            });
        }
    }

    record Document(
        long id,
        String category,
        JsonObject payload,
        DocumentStatus status,
        long version,
        Instant updatedAt
    ) {
        Document {
            if (id <= 0 || version <= 0) {
                throw new ValidationException(
                    "Invalid document identity or version"
                );
            }

            if (category == null || category.isBlank()) {
                throw new ValidationException(
                    "Category is required"
                );
            }

            Objects.requireNonNull(payload);
            Objects.requireNonNull(status);
            Objects.requireNonNull(updatedAt);
        }
    }

    record AuditEvent(
        long documentId,
        EventType eventType,
        long version,
        Instant timestamp
    ) {
    }

    static class DocumentRepository {
        private final ConcurrentHashMap<Long, Document> documents =
            new ConcurrentHashMap<>();

        private final Map<String, Set<Long>> categoryIndex =
            new HashMap<>();

        private final JSONSchema schema;

        DocumentRepository(JSONSchema schema) {
            this.schema = schema;
        }

        synchronized Document insert(
                long id,
                String category,
                JsonObject payload) {

            schema.validate(payload);

            if (documents.containsKey(id)) {
                throw new DocumentException(
                    "Duplicate document ID"
                );
            }

            Document document = new Document(
                id,
                category,
                payload,
                DocumentStatus.ACTIVE,
                1,
                Instant.now()
            );

            documents.put(id, document);

            categoryIndex.computeIfAbsent(
                category,
                key -> new HashSet<>()
            ).add(id);

            return document;
        }

        Optional<Document> get(long id) {
            return Optional.ofNullable(documents.get(id));
        }

        List<Document> findByCategory(String category) {
            synchronized (this) {
                return categoryIndex.getOrDefault(
                    category,
                    Set.of()
                ).stream()
                    .map(documents::get)
                    .filter(Objects::nonNull)
                    .toList();
            }
        }

        List<Document> findContaining(JsonValue condition) {
            return documents.values().stream()
                .filter(document ->
                    contains(document.payload(), condition)
                )
                .toList();
        }

        Document update(
                long id,
                JsonObject updates,
                long expectedVersion) {

            final Document[] result = new Document[1];

            documents.compute(id, (key, current) -> {
                if (current == null) {
                    throw new DocumentException(
                        "Document not found"
                    );
                }

                if (current.status() == DocumentStatus.ARCHIVED) {
                    throw new DocumentException(
                        "Archived document cannot be modified"
                    );
                }

                if (current.version() != expectedVersion) {
                    throw new VersionConflictException(
                        "Optimistic locking conflict"
                    );
                }

                JsonObject updatedPayload = merge(
                    current.payload(),
                    updates
                );

                schema.validate(updatedPayload);

                Document updated = new Document(
                    id,
                    current.category(),
                    updatedPayload,
                    current.status(),
                    current.version() + 1,
                    Instant.now()
                );

                result[0] = updated;
                return updated;
            });

            return result[0];
        }

        Document archive(long id, long expectedVersion) {
            final Document[] result = new Document[1];

            documents.compute(id, (key, current) -> {
                if (current == null) {
                    throw new DocumentException(
                        "Document not found"
                    );
                }

                if (current.version() != expectedVersion) {
                    throw new VersionConflictException(
                        "Archive version conflict"
                    );
                }

                Document archived = new Document(
                    id,
                    current.category(),
                    current.payload(),
                    DocumentStatus.ARCHIVED,
                    current.version() + 1,
                    Instant.now()
                );

                result[0] = archived;
                return archived;
            });

            return result[0];
        }

        Map<String, Long> categoryCounts() {
            return documents.values().stream()
                .collect(Collectors.groupingBy(
                    Document::category,
                    TreeMap::new,
                    Collectors.counting()
                ));
        }
    }

    static class DocumentService {
        private final DocumentRepository repository;
        private final List<AuditEvent> auditLog =
            Collections.synchronizedList(new ArrayList<>());

        DocumentService(DocumentRepository repository) {
            this.repository = repository;
        }

        Document create(
                long id,
                String category,
                JsonObject payload) {

            Document document = repository.insert(
                id,
                category,
                payload
            );

            auditLog.add(new AuditEvent(
                id,
                EventType.INSERTED,
                document.version(),
                Instant.now()
            ));

            return document;
        }

        Document update(
                long id,
                JsonObject updates,
                long expectedVersion) {

            Document document = repository.update(
                id,
                updates,
                expectedVersion
            );

            auditLog.add(new AuditEvent(
                id,
                EventType.UPDATED,
                document.version(),
                Instant.now()
            ));

            return document;
        }

        Document archive(long id, long expectedVersion) {
            Document document = repository.archive(
                id,
                expectedVersion
            );

            auditLog.add(new AuditEvent(
                id,
                EventType.ARCHIVED,
                document.version(),
                Instant.now()
            ));

            return document;
        }

        List<AuditEvent> auditLog() {
            synchronized (auditLog) {
                return List.copyOf(auditLog);
            }
        }
    }

    static JsonObject employee(
            String name,
            String department,
            double salary,
            List<String> skills,
            String city) {

        Map<String, JsonValue> payload = new HashMap<>();

        payload.put("name", new JsonString(name));
        payload.put("department", new JsonString(department));
        payload.put("salary", new JsonNumber(salary));

        payload.put(
            "skills",
            new JsonArray(
                skills.stream()
                    .map(JsonString::new)
                    .map(value -> (JsonValue) value)
                    .toList()
            )
        );

        payload.put(
            "address",
            new JsonObject(Map.of(
                "city", new JsonString(city),
                "country", new JsonString("India")
            ))
        );

        payload.put(
            "projects",
            new JsonArray(List.of(
                new JsonObject(Map.of(
                    "name", new JsonString("Data Platform"),
                    "hours", new JsonNumber(120)
                )),
                new JsonObject(Map.of(
                    "name", new JsonString("Security Engine"),
                    "hours", new JsonNumber(85)
                ))
            ))
        );

        return new JsonObject(payload);
    }

    static String sha256(String content) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");

            byte[] bytes = digest.digest(
                content.getBytes(StandardCharsets.UTF_8)
            );

            StringBuilder result = new StringBuilder();

            for (byte value : bytes) {
                result.append(
                    String.format("%02x", value & 0xff)
                );
            }

            return result.toString();

        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(exception);
        }
    }

    public static void main(String[] args) {
        JSONSchema schema = new JSONSchema(
            Set.of("name", "department", "salary", "skills"),
            Map.of(
                "name", JsonString.class,
                "department", JsonString.class,
                "salary", JsonNumber.class,
                "skills", JsonArray.class
            )
        );

        DocumentRepository repository =
            new DocumentRepository(schema);

        DocumentService service =
            new DocumentService(repository);

        try {
            System.out.println("=== ENTERPRISE JSON ENGINE ===");

            Document first = service.create(
                401,
                "employee",
                employee(
                    "Aarav Sharma",
                    "Engineering",
                    95000,
                    List.of("Python", "PostgreSQL", "Docker"),
                    "Lucknow"
                )
            );

            service.create(
                402,
                "employee",
                employee(
                    "Mira Verma",
                    "Security",
                    110000,
                    List.of("Cybersecurity", "Python"),
                    "Delhi"
                )
            );

            System.out.println("\n1. JSON serialization");
            System.out.println(serialize(first.payload()));

            System.out.println("\n2. Nested extraction");

            System.out.println(
                extract(
                    first.payload(),
                    List.of("address", "city")
                ).map(Main::serialize).orElse("Missing")
            );

            System.out.println("\n3. JSONB containment");

            JsonValue condition = fromJava(
                Map.of("department", "Engineering")
            );

            System.out.println(
                repository.findContaining(condition).size()
            );

            System.out.println("\n4. Nested array query");

            JsonValue skillCondition = fromJava(
                Map.of("skills", List.of("Python"))
            );

            System.out.println(
                repository.findContaining(skillCondition).size()
            );

            System.out.println("\n5. JSONB object merge");

            JsonObject merged = merge(
                first.payload(),
                (JsonObject) fromJava(
                    Map.of(
                        "verified", true,
                        "department", "Research"
                    )
                )
            );

            System.out.println(serialize(merged));

            System.out.println("\n6. Category aggregation");
            System.out.println(repository.categoryCounts());

            System.out.println("\n7. Version-controlled update");

            Document updated = service.update(
                401,
                (JsonObject) fromJava(
                    Map.of("verified", true)
                ),
                1
            );

            System.out.println("Version: " + updated.version());

            System.out.println("\n8. Stale update rejection");

            try {
                service.update(
                    401,
                    (JsonObject) fromJava(
                        Map.of("verified", false)
                    ),
                    1
                );
            } catch (VersionConflictException exception) {
                System.out.println(exception.getMessage());
            }

            System.out.println("\n9. Schema validation");

            try {
                service.create(
                    403,
                    "employee",
                    (JsonObject) fromJava(
                        Map.of("salary", 50000)
                    )
                );
            } catch (ValidationException exception) {
                System.out.println(exception.getMessage());
            }

            System.out.println("\n10. Document archiving");

            Document archived = service.archive(402, 1);

            System.out.println(archived.status());

            System.out.println("\n11. Audit trail");

            service.auditLog().forEach(System.out::println);

            System.out.println("\n12. Content digest");

            System.out.println(
                sha256(serialize(first.payload()))
            );

            System.out.println("\nAll enterprise checks completed.");

        } catch (DocumentException exception) {
            System.err.println(
                "Document processing failed: " + exception.getMessage()
            );
            System.exitCode = 1;
        }
    }
}
