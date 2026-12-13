#include <algorithm>
#include <cmath>
#include <cctype>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Full-Text Search Engine
 *
 * Standard: C++17
 *
 * Features:
 * - Case-insensitive tokenization
 * - Inverted indexing
 * - AND-based multi-term search
 * - Term-frequency ranking
 * - Deterministic result ordering
 * - Input validation
 *
 * Input:
 * N
 * Document 1
 * Document 2
 * ...
 * Document N
 * Search query
 */

using namespace std;

constexpr size_t MAX_DOCUMENTS = 100000;
constexpr size_t MAX_TEXT_LENGTH = 1000000;
constexpr size_t MAX_QUERY_LENGTH = 10000;

struct SearchDocument {
    int id;
    string content;
    unordered_map<string, int> frequency;
    size_t totalTerms = 0;
};

struct SearchResult {
    int documentId;
    double score;
    string content;
};

string toLowerCase(const string& text) {
    string result = text;

    for (char& character : result) {
        unsigned char value =
            static_cast<unsigned char>(character);

        character = static_cast<char>(tolower(value));
    }

    return result;
}

vector<string> tokenize(const string& text) {
    vector<string> tokens;
    string normalized = toLowerCase(text);
    string current;

    for (unsigned char character : normalized) {
        if (isalnum(character)) {
            current.push_back(static_cast<char>(character));
        } else if (!current.empty()) {
            tokens.push_back(current);
            current.clear();
        }
    }

    if (!current.empty()) {
        tokens.push_back(current);
    }

    return tokens;
}

string jsonEscape(const string& text) {
    ostringstream output;

    for (unsigned char character : text) {
        switch (character) {
            case '"':
                output << "\\\"";
                break;
            case '\\':
                output << "\\\\";
                break;
            case '\b':
                output << "\\b";
                break;
            case '\f':
                output << "\\f";
                break;
            case '\n':
                output << "\\n";
                break;
            case '\r':
                output << "\\r";
                break;
            case '\t':
                output << "\\t";
                break;
            default:
                if (character < 0x20) {
                    output << "\\u"
                           << hex
                           << setw(4)
                           << setfill('0')
                           << static_cast<int>(character)
                           << dec;
                } else {
                    output << static_cast<char>(character);
                }
        }
    }

    return output.str();
}

class FullTextSearchEngine {
private:
    vector<SearchDocument> documents;

    unordered_map<string, vector<int>> invertedIndex;

public:
    void addDocument(int id, const string& content) {
        if (content.size() > MAX_TEXT_LENGTH) {
            throw invalid_argument(
                "Document exceeds maximum length."
            );
        }

        SearchDocument document;
        document.id = id;
        document.content = content;

        vector<string> tokens = tokenize(content);

        for (const string& token : tokens) {
            ++document.frequency[token];
        }

        document.totalTerms = tokens.size();

        for (const auto& entry : document.frequency) {
            invertedIndex[entry.first].push_back(id);
        }

        documents.push_back(std::move(document));
    }

    vector<SearchResult> search(const string& query) const {
        if (query.size() > MAX_QUERY_LENGTH) {
            throw invalid_argument(
                "Query exceeds maximum length."
            );
        }

        vector<string> tokens = tokenize(query);

        set<string> uniqueTerms(
            tokens.begin(),
            tokens.end()
        );

        if (uniqueTerms.empty()) {
            return {};
        }

        vector<const vector<int>*> postingLists;

        for (const string& term : uniqueTerms) {
            auto iterator = invertedIndex.find(term);

            if (iterator == invertedIndex.end()) {
                return {};
            }

            postingLists.push_back(&iterator->second);
        }

        sort(
            postingLists.begin(),
            postingLists.end(),
            [](const auto* first, const auto* second) {
                return first->size() < second->size();
            }
        );

        vector<SearchResult> results;

        for (int id : *postingLists.front()) {
            bool matches = true;

            for (size_t i = 1; i < postingLists.size(); ++i) {
                if (!binary_search(
                    postingLists[i]->begin(),
                    postingLists[i]->end(),
                    id
                )) {
                    matches = false;
                    break;
                }
            }

            if (!matches) {
                continue;
            }

            const SearchDocument& document = documents[id];

            if (document.totalTerms == 0) {
                continue;
            }

            int frequencySum = 0;

            for (const string& term : uniqueTerms) {
                auto iterator = document.frequency.find(term);

                if (iterator != document.frequency.end()) {
                    frequencySum += iterator->second;
                }
            }

            double score =
                static_cast<double>(frequencySum) /
                sqrt(static_cast<double>(document.totalTerms));

            results.push_back({
                id,
                score,
                document.content
            });
        }

        sort(
            results.begin(),
            results.end(),
            [](const SearchResult& a, const SearchResult& b) {
                if (a.score != b.score) {
                    return a.score > b.score;
                }

                return a.documentId < b.documentId;
            }
        );

        return results;
    }
};

int main() {
    ios::sync_with_stdio(false);
    cin.tie(nullptr);

    try {
        string countLine;

        if (!getline(cin, countLine)) {
            throw invalid_argument("Missing document count.");
        }

        size_t documentCount = 0;

        {
            istringstream parser(countLine);

            if (!(parser >> documentCount)) {
                throw invalid_argument("Invalid document count.");
            }

            parser >> ws;

            if (!parser.eof()) {
                throw invalid_argument("Invalid document count.");
            }
        }

        if (documentCount > MAX_DOCUMENTS) {
            throw invalid_argument("Document count exceeds limit.");
        }

        FullTextSearchEngine engine;

        for (size_t i = 0; i < documentCount; ++i) {
            string content;

            if (!getline(cin, content)) {
                throw invalid_argument("Insufficient document input.");
            }

            engine.addDocument(
                static_cast<int>(i),
                content
            );
        }

        string query;

        if (!getline(cin, query)) {
            throw invalid_argument("Missing search query.");
        }

        vector<SearchResult> results = engine.search(query);

        cout << "[\n";

        for (size_t i = 0; i < results.size(); ++i) {
            const auto& result = results[i];

            cout << "  {\n"
                 << "    \"document_id\": "
                 << result.documentId << ",\n"
                 << "    \"score\": "
                 << fixed << setprecision(6)
                 << result.score << ",\n"
                 << "    \"content\": \""
                 << jsonEscape(result.content)
                 << "\"\n"
                 << "  }";

            if (i + 1 < results.size()) {
                cout << ",";
            }

            cout << "\n";
        }

        cout << "]\n";

        return 0;

    } catch (const exception& error) {
        cerr << "{\"error\":\""
             << jsonEscape(error.what())
             << "\"}\n";

        return 1;
    }
}
