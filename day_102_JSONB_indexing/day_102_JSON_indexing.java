import java.time.Instant;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/**
 * JSONB Indexing and Semi-Structured Data
 *
 * Enterprise-oriented document indexing model.
 *
 * Features:
 * - Immutable JSON domain values
 * - Document lifecycle management
 * - Inverted index
 * - GIN-style candidate retrieval
 * - JSON containment evaluation
 * - Key-existence indexing
 * - Version-controlled document updates
 * - Policy-driven query execution
 * - Index consistency verification
 * - Aggregation and reporting
 *
 * Java 17, no third-party dependencies.
 */
public class Main {

    enum QueryType {
        CONTAINMENT,
        KEY_EXISTS,
        FULL_SCAN
    }

    enum IndexStrategy {
        INVERTED,
        SEQUENTIAL
    }

    static class DocumentException extends RuntimeException {
        DocumentException(String message) {
            super(message);
        }
    }

    static class IndexException extends RuntimeException {
        IndexException(String message) {
            super(message);
        }
    }

    static final class JSON {
        private JSON() {}

        static Object freeze(Object value) {
            if (value == null ||
                value instanceof String ||
                value instanceof Boolean) {
                return value;
            }

            if (value instanceof Number number) {
                double numeric = number.doubleValue();

                if (!Double.isFinite(numeric)) {
                    throw new DocumentException(
                        "Non-finite numbers are invalid."
                    );
                }

                return number;
            }

            if (value instanceof Map<?, ?> map) {
                Map<String, Object> copy = new LinkedHashMap<>();

                for (Map.Entry<?, ?> entry : map.entrySet()) {
                    if (!(entry.getKey() instanceof String key)) {
                        throw new DocumentException(
                            "JSON keys must be strings."
                        );
                    }

                    copy.put(key, freeze(entry.getValue()));
                }

                return Collections.unmodifiableMap(copy);
            }

            if (value instanceof Collection<?> collection) {
                List<Object> copy = new ArrayList<>();

                for (Object item : collection) {
                    copy.add(freeze(item));
                }

                return Collections.unmodifiableList(copy);
            }

            throw new DocumentException(
                "Unsupported JSON type: " +
                value.getClass().getName()
            );
        }

        @SuppressWarnings("unchecked")
        static Map<String, Object> object(Object value) {
            if (!(value instanceof Map<?, ?>)) {
                throw new DocumentException(
                    "Document root must be an object."
                );
            }

            return (Map<String, Object>) value;
        }

        static boolean equal(Object left, Object right) {
            if (left instanceof Number a &&
                right instanceof Number b) {
                return Double.compare(
                    a.doubleValue(),
                    b.doubleValue()
                ) == 0;
            }

            return Objects.equals(left, right);
        }

        static boolean contains(Object document, Object query) {
            if (query instanceof Map<?, ?> queryMap) {
                if (!(document instanceof Map<?, ?> documentMap)) {
                    return false;
                }

                return queryMap.entrySet().stream().allMatch(entry ->
                    documentMap.containsKey(entry.getKey()) &&
                    contains(
                        documentMap.get(entry.getKey()),
                        entry.getValue()
                    )
                );
            }

            if (query instanceof List<?> queryList) {
                if (!(document instanceof List<?> documentList)) {
                    return false;
                }

                return queryList.stream().allMatch(required ->
                    documentList.stream().anyMatch(actual ->
                        contains(actual, required)
                    )
                );
            }

            return equal(document, query);
        }

        static void flatten(
            Object value,
            Set<String> tokens
        ) {
            if (value instanceof Map<?, ?> map) {
                map.forEach((key, child) -> {
                    tokens.add("K:" + key);
                    flatten(child, tokens);
                });
            } else if (value instanceof List<?> list) {
                list.forEach(child -> flatten(child, tokens));
            } else {
                tokens.add("V:" + scalar(value));
            }
        }

        static String scalar(Object value) {
            if (value == null) return "null";

            if (value instanceof String text) {
                return "S:" + text;
            }

            if (value instanceof Number number) {
                return "N:" + number;
            }

            if (value instanceof Boolean bool) {
                return "B:" + bool;
            }

            return String.valueOf(value);
        }
    }

    record Document(
        long id,
        long version,
        Map<String, Object> data,
        Instant createdAt,
        Instant updatedAt
    ) {
        Document {
            if (id <= 0 || version <= 0) {
                throw new DocumentException(
                    "Invalid document identity or version."
                );
            }

            data = JSON.object(JSON.freeze(data));
            Objects.requireNonNull(createdAt);
            Objects.requireNonNull(updatedAt);
        }
    }

    record SearchReport(
        List<Document> matches,
        int candidateCount,
        int verifiedCount,
        double elapsedMilliseconds,
        IndexStrategy strategy
    ) {
        SearchReport {
            matches = List.copyOf(matches);
        }
    }

    interface DocumentRepository {
        Document insert(Map<String, Object> data);

        Document update(long id, Map<String, Object> data);

        Document find(long id);

        SearchReport search(
            Map<String, Object> query,
            IndexStrategy strategy
        );
    }

    static final class InvertedIndex {
        private final Map<String, Set<Long>> postings =
            new HashMap<>();

        private final Map<String, Set<Long>> keyPostings =
            new HashMap<>();

        private final Map<Long, Set<String>> documentTokens =
            new HashMap<>();

        void add(Document document) {
            if (documentTokens.containsKey(document.id())) {
                throw new IndexException(
                    "Document already indexed."
                );
            }

            Set<String> tokens = new HashSet<>();

            JSON.flatten(document.data(), tokens);

            documentTokens.put(document.id(), tokens);

            for (String token : tokens) {
                postings.computeIfAbsent(
                    token,
                    ignored -> new HashSet<>()
                ).add(document.id());
            }

            for (String key : document.data().keySet()) {
                keyPostings.computeIfAbsent(
                    key,
                    ignored -> new HashSet<>()
                ).add(document.id());
            }
        }

        void remove(Document document) {
            Set<String> tokens =
                documentTokens.remove(document.id());

            if (tokens == null) {
                throw new IndexException(
                    "Document is missing from the index."
                );
            }

            for (String token : tokens) {
                removeEntry(postings, token, document.id());
            }

            for (String key : document.data().keySet()) {
                removeEntry(keyPostings, key, document.id());
            }
        }

        private void removeEntry(
            Map<String, Set<Long>> index,
            String key,
            long id
        ) {
            Set<Long> values = index.get(key);

            if (values == null) return;

            values.remove(id);

            if (values.isEmpty()) {
                index.remove(key);
            }
        }

        Set<Long> candidates(Map<String, Object> query) {
            Set<String> tokens = new HashSet<>();
            JSON.flatten(query, tokens);

            if (tokens.isEmpty()) {
                return new HashSet<>(documentTokens.keySet());
            }

            List<Set<Long>> lists = tokens.stream()
                .map(token -> postings.getOrDefault(
                    token,
                    Collections.emptySet()
                ))
                .sorted(Comparator.comparingInt(Set::size))
                .toList();

            if (lists.stream().anyMatch(Set::isEmpty)) {
                return Set.of();
            }

            Set<Long> result = new HashSet<>(lists.get(0));

            for (int i = 1; i < lists.size(); i++) {
                result.retainAll(lists.get(i));

                if (result.isEmpty()) break;
            }

            return result;
        }

        Set<Long> keyExists(String key) {
            return new HashSet<>(
                keyPostings.getOrDefault(
                    key,
                    Collections.emptySet()
                )
            );
        }

        void validate(Map<Long, Document> documents) {
            if (documents.size() != documentTokens.size()) {
                throw new IndexException(
                    "Document and index cardinalities differ."
                );
            }

            documents.forEach((id, document) -> {
                Set<String> expected = new HashSet<>();
                JSON.flatten(document.data(), expected);

                if (!expected.equals(documentTokens.get(id))) {
                    throw new IndexException(
                        "Index mismatch for document " + id
                    );
                }
            });
        }
    }

    static final class InMemoryRepository
            implements DocumentRepository {

        private final Map<Long, Document> documents =
            new TreeMap<>();

        private final InvertedIndex index =
            new InvertedIndex();

        private final AtomicLong sequence =
            new AtomicLong(1);

        private final int maxDocuments;

        InMemoryRepository(int maxDocuments) {
            if (maxDocuments <= 0) {
                throw new IllegalArgumentException(
                    "Capacity must be positive."
                );
            }

            this.maxDocuments = maxDocuments;
        }

        @Override
        public synchronized Document insert(
            Map<String, Object> data
        ) {
            if (documents.size() >= maxDocuments) {
                throw new DocumentException(
                    "Document capacity exceeded."
                );
            }

            Map<String, Object> frozen =
                JSON.object(JSON.freeze(data));

            long id = sequence.getAndIncrement();
            Instant now = Instant.now();

            Document document = new Document(
                id,
                1,
                frozen,
                now,
                now
            );

            index.add(document);
            documents.put(id, document);

            return document;
        }

        @Override
        public synchronized Document update(
            long id,
            Map<String, Object> data
        ) {
            Document old = documents.get(id);

            if (old == null) {
                throw new DocumentException(
                    "Document not found: " + id
                );
            }

            Document updated = new Document(
                id,
                old.version() + 1,
                JSON.object(JSON.freeze(data)),
                old.createdAt(),
                Instant.now()
            );

            index.remove(old);

            try {
                index.add(updated);
            } catch (RuntimeException exception) {
                index.add(old);
                throw exception;
            }

            documents.put(id, updated);
            return updated;
        }

        @Override
        public synchronized Document find(long id) {
            Document document = documents.get(id);

            if (document == null) {
                throw new DocumentException(
                    "Document not found."
                );
            }

            return document;
        }

        @Override
        public synchronized SearchReport search(
            Map<String, Object> query,
            IndexStrategy strategy
        ) {
            long start = System.nanoTime();

            Map<String, Object> frozen =
                JSON.object(JSON.freeze(query));

            Set<Long> candidates;

            if (strategy == IndexStrategy.INVERTED) {
                candidates = index.candidates(frozen);
            } else {
                candidates = new HashSet<>(documents.keySet());
            }

            List<Document> matches = new ArrayList<>();
            int verified = 0;

            for (long id : candidates) {
                Document document = documents.get(id);

                if (document == null) continue;

                verified++;

                if (JSON.contains(document.data(), frozen)) {
                    matches.add(document);
                }
            }

            double elapsed =
                (System.nanoTime() - start) / 1_000_000.0;

            return new SearchReport(
                matches,
                candidates.size(),
                verified,
                elapsed,
                strategy
            );
        }

        synchronized List<Document> findByKey(String key) {
            return index.keyExists(key).stream()
                .map(documents::get)
                .filter(Objects::nonNull)
                .filter(doc -> doc.data().containsKey(key))
                .toList();
        }

        synchronized Map<String, Long> aggregateByBrand() {
            return documents.values().stream()
                .map(Document::data)
                .filter(data -> data.containsKey("brand"))
                .collect(Collectors.groupingBy(
                    data -> String.valueOf(data.get("brand")),
                    TreeMap::new,
                    Collectors.counting()
                ));
        }

        synchronized void validateIndex() {
            index.validate(documents);
        }

        synchronized int size() {
            return documents.size();
        }
    }

    static Map<String, Object> product(
        String brand,
        int ram,
        String storage,
        List<String> tags
    ) {
        Map<String, Object> specifications = Map.of(
            "ram", ram,
            "storage", storage
        );

        return Map.of(
            "type", "laptop",
            "brand", brand,
            "specifications", specifications,
            "tags", tags,
            "active", true
        );
    }

    public static void main(String[] args) {
        try {
            InMemoryRepository repository =
                new InMemoryRepository(10000);

            repository.insert(product(
                "Lenovo", 16, "512GB",
                List.of("business", "portable")
            ));

            repository.insert(product(
                "Dell", 32, "1TB",
                List.of("business", "workstation")
            ));

            repository.insert(product(
                "HP", 16, "1TB",
                List.of("business", "premium")
            ));

            repository.insert(Map.of(
                "type", "phone",
                "brand", "Samsung",
                "active", true
            ));

            System.out.println("JSONB INDEXING ENGINE");
            System.out.println("======================");

            Map<String, Object> query = Map.of(
                "type", "laptop",
                "specifications", Map.of("ram", 16)
            );

            SearchReport indexed = repository.search(
                query,
                IndexStrategy.INVERTED
            );

            SearchReport sequential = repository.search(
                query,
                IndexStrategy.SEQUENTIAL
            );

            System.out.println(
                "Indexed matches: " + indexed.matches().size()
            );

            System.out.println(
                "Index candidates: " + indexed.candidateCount()
            );

            System.out.println(
                "Sequential candidates: " +
                sequential.candidateCount()
            );

            System.out.println(
                "Indexed time: " +
                indexed.elapsedMilliseconds() + " ms"
            );

            System.out.println(
                "Sequential time: " +
                sequential.elapsedMilliseconds() + " ms"
            );

            System.out.println("\nKey existence:");

            repository.findByKey("specifications")
                .forEach(document ->
                    System.out.println(document.data().get("brand"))
                );

            System.out.println("\nAggregation:");

            repository.aggregateByBrand()
                .forEach((brand, count) ->
                    System.out.println(brand + ": " + count)
                );

            System.out.println("\nVersioned update:");

            Document updated = repository.update(
                1,
                product(
                    "Lenovo",
                    32,
                    "1TB",
                    List.of("business", "updated")
                )
            );

            System.out.println(
                "Version: " + updated.version()
            );

            System.out.println("\nUpdated search:");

            System.out.println(
                repository.search(
                    Map.of(
                        "brand", "Lenovo",
                        "specifications", Map.of("ram", 32)
                    ),
                    IndexStrategy.INVERTED
                ).matches().size()
            );

            repository.validateIndex();

            System.out.println("\nIndex integrity: verified");

            System.out.println("\nValidation failure:");

            try {
                repository.update(999, Map.of("brand", "Unknown"));
            } catch (DocumentException exception) {
                System.out.println(exception.getMessage());
            }

            System.out.println("\nFinal document count:");
            System.out.println(repository.size());

        } catch (RuntimeException exception) {
            System.err.println(
                "Execution failed: " + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
