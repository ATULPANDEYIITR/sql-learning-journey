import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/*
 * Full-Text Search Engine
 *
 * Java Version: 17
 *
 * Features:
 * - Case-insensitive tokenization
 * - Inverted index
 * - AND-based multi-term search
 * - Term-frequency relevance ranking
 * - Deterministic result ordering
 * - Input validation and error handling
 *
 * Input:
 * First line: document count
 * Next N lines: document contents
 * Final line: search query
 *
 * Execution:
 * javac FullTextSearch.java
 * java FullTextSearch
 */

public class FullTextSearch {

    private static final int MAX_DOCUMENTS = 100000;
    private static final int MAX_TEXT_LENGTH = 1000000;
    private static final int MAX_QUERY_LENGTH = 10000;

    private static final Pattern TOKEN_PATTERN =
            Pattern.compile("[a-z0-9]+");

    private static List<String> tokenize(String text) {
        List<String> tokens = new ArrayList<>();

        Matcher matcher = TOKEN_PATTERN.matcher(
                text.toLowerCase(java.util.Locale.ROOT)
        );

        while (matcher.find()) {
            tokens.add(matcher.group());
        }

        return tokens;
    }

    private static String escapeJson(String text) {
        StringBuilder result = new StringBuilder();

        for (int i = 0; i < text.length(); i++) {
            char character = text.charAt(i);

            switch (character) {
                case '"' -> result.append("\\\"");
                case '\\' -> result.append("\\\\");
                case '\b' -> result.append("\\b");
                case '\f' -> result.append("\\f");
                case '\n' -> result.append("\\n");
                case '\r' -> result.append("\\r");
                case '\t' -> result.append("\\t");

                default -> {
                    if (character < 0x20) {
                        result.append(String.format(
                                "\\u%04x",
                                (int) character
                        ));
                    } else {
                        result.append(character);
                    }
                }
            }
        }

        return result.toString();
    }

    private static class SearchDocument {
        final int id;
        final String content;
        final Map<String, Integer> termFrequency;
        final int totalTerms;

        SearchDocument(int id, String content) {
            this.id = id;
            this.content = content;
            this.termFrequency = new HashMap<>();

            List<String> tokens = tokenize(content);

            for (String token : tokens) {
                termFrequency.merge(token, 1, Integer::sum);
            }

            this.totalTerms = tokens.size();
        }
    }

    private static class SearchResult {
        final int documentId;
        final double score;
        final String content;

        SearchResult(
                int documentId,
                double score,
                String content
        ) {
            this.documentId = documentId;
            this.score = score;
            this.content = content;
        }
    }

    private static class SearchEngine {

        private final List<SearchDocument> documents =
                new ArrayList<>();

        private final Map<String, List<Integer>> invertedIndex =
                new HashMap<>();

        void addDocument(int id, String content) {
            if (content.length() > MAX_TEXT_LENGTH) {
                throw new IllegalArgumentException(
                        "Document exceeds maximum length."
                );
            }

            SearchDocument document =
                    new SearchDocument(id, content);

            documents.add(document);

            for (String term : document.termFrequency.keySet()) {
                invertedIndex
                        .computeIfAbsent(
                                term,
                                key -> new ArrayList<>()
                        )
                        .add(id);
            }
        }

        List<SearchResult> search(String query) {
            if (query.length() > MAX_QUERY_LENGTH) {
                throw new IllegalArgumentException(
                        "Query exceeds maximum length."
                );
            }

            Set<String> queryTerms =
                    new HashSet<>(tokenize(query));

            if (queryTerms.isEmpty()) {
                return List.of();
            }

            List<List<Integer>> postingLists =
                    new ArrayList<>();

            for (String term : queryTerms) {
                List<Integer> postings =
                        invertedIndex.get(term);

                if (postings == null || postings.isEmpty()) {
                    return List.of();
                }

                postingLists.add(postings);
            }

            // Process the shortest posting list first.
            postingLists.sort(
                    Comparator.comparingInt(List::size)
            );

            List<SearchResult> results =
                    new ArrayList<>();

            for (int id : postingLists.get(0)) {
                boolean matches = true;

                for (int i = 1; i < postingLists.size(); i++) {
                    if (!postingLists.get(i).contains(id)) {
                        matches = false;
                        break;
                    }
                }

                if (!matches) {
                    continue;
                }

                SearchDocument document = documents.get(id);

                if (document.totalTerms == 0) {
                    continue;
                }

                int frequencySum = 0;

                for (String term : queryTerms) {
                    frequencySum +=
                            document.termFrequency.getOrDefault(
                                    term,
                                    0
                            );
                }

                double score = frequencySum /
                        Math.sqrt(document.totalTerms);

                results.add(new SearchResult(
                        id,
                        score,
                        document.content
                ));
            }

            results.sort(
                    Comparator
                            .comparingDouble(
                                    (SearchResult result) -> result.score
                            )
                            .reversed()
                            .thenComparingInt(result -> result.documentId)
            );

            return results;
        }
    }

    private static void printResults(List<SearchResult> results) {
        StringBuilder output = new StringBuilder("[\n");

        for (int i = 0; i < results.size(); i++) {
            SearchResult result = results.get(i);

            output.append("  {\n")
                    .append("    \"document_id\": ")
                    .append(result.documentId)
                    .append(",\n")
                    .append("    \"score\": ")
                    .append(String.format(
                            java.util.Locale.ROOT,
                            "%.6f",
                            result.score
                    ))
                    .append(",\n")
                    .append("    \"content\": \"")
                    .append(escapeJson(result.content))
                    .append("\"\n")
                    .append("  }");

            if (i + 1 < results.size()) {
                output.append(",");
            }

            output.append("\n");
        }

        output.append("]");

        System.out.println(output);
    }

    public static void main(String[] args) {
        try (
                BufferedReader reader = new BufferedReader(
                        new InputStreamReader(System.in)
                )
        ) {
            String countLine = reader.readLine();

            if (countLine == null ||
                    !countLine.trim().matches("\\d+")) {
                throw new IllegalArgumentException(
                        "Invalid or missing document count."
                );
            }

            int documentCount;

            try {
                documentCount = Integer.parseInt(countLine.trim());
            } catch (NumberFormatException error) {
                throw new IllegalArgumentException(
                        "Document count is outside the supported range."
                );
            }

            if (documentCount > MAX_DOCUMENTS) {
                throw new IllegalArgumentException(
                        "Document count exceeds maximum."
                );
            }

            SearchEngine engine = new SearchEngine();

            for (int i = 0; i < documentCount; i++) {
                String content = reader.readLine();

                if (content == null) {
                    throw new IllegalArgumentException(
                            "Insufficient document input."
                    );
                }

                engine.addDocument(i, content);
            }

            String query = reader.readLine();

            if (query == null) {
                throw new IllegalArgumentException(
                        "Missing search query."
                );
            }

            printResults(engine.search(query));

        } catch (IllegalArgumentException error) {
            System.err.println(
                    "{\"error\":\"" +
                    escapeJson(error.getMessage()) +
                    "\"}"
            );

            System.exit(1);

        } catch (IOException error) {
            System.err.println(
                    "{\"error\":\"Input/output failure.\"}"
            );

            System.exit(1);
        }
    }
}
