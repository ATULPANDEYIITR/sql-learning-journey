#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <variant>
#include <vector>

/*
 * JSONB Indexing and Semi-Structured Data
 *
 * C++17 implementation of an inverted document index.
 *
 * Features:
 * - Recursive JSON value model
 * - Object and array containment
 * - GIN-style inverted postings
 * - Key-existence lookup
 * - Candidate intersection
 * - Exact candidate verification
 * - Versioned document updates
 * - Transaction-like index replacement
 * - Index consistency validation
 *
 * No external dependencies.
 */

class JSONValue {
public:
    using Object = std::map<std::string, JSONValue>;
    using Array = std::vector<JSONValue>;
    using Storage = std::variant<
        std::nullptr_t,
        bool,
        double,
        std::string,
        Object,
        Array
    >;

private:
    Storage value_;

public:
    JSONValue() : value_(nullptr) {}
    JSONValue(std::nullptr_t) : value_(nullptr) {}
    JSONValue(bool value) : value_(value) {}
    JSONValue(double value) : value_(value) {
        if (!std::isfinite(value)) {
            throw std::invalid_argument("Non-finite JSON number.");
        }
    }
    JSONValue(int value) : JSONValue(static_cast<double>(value)) {}
    JSONValue(std::string value) : value_(std::move(value)) {}
    JSONValue(const char* value) : value_(std::string(value)) {}
    JSONValue(Object value) : value_(std::move(value)) {}
    JSONValue(Array value) : value_(std::move(value)) {}

    const Storage& storage() const {
        return value_;
    }

    bool isObject() const {
        return std::holds_alternative<Object>(value_);
    }

    bool isArray() const {
        return std::holds_alternative<Array>(value_);
    }

    const Object& asObject() const {
        return std::get<Object>(value_);
    }

    const Array& asArray() const {
        return std::get<Array>(value_);
    }
};

using Object = JSONValue::Object;
using Array = JSONValue::Array;

std::string encode(const JSONValue& value) {
    const auto& storage = value.storage();

    if (std::holds_alternative<std::nullptr_t>(storage)) {
        return "null";
    }

    if (std::holds_alternative<bool>(storage)) {
        return std::get<bool>(storage) ? "true" : "false";
    }

    if (std::holds_alternative<double>(storage)) {
        std::ostringstream out;
        out << std::setprecision(15)
            << std::get<double>(storage);
        return out.str();
    }

    if (std::holds_alternative<std::string>(storage)) {
        return "s:" + std::get<std::string>(storage);
    }

    if (value.isArray()) {
        std::string result = "A[";

        for (const auto& item : value.asArray()) {
            result += encode(item) + ";";
        }

        return result + "]";
    }

    std::string result = "O{";

    for (const auto& [key, item] : value.asObject()) {
        result += key + ":" + encode(item) + ";";
    }

    return result + "}";
}

bool equalJSON(
    const JSONValue& left,
    const JSONValue& right
) {
    if (left.storage().index() != right.storage().index()) {
        return false;
    }

    return encode(left) == encode(right);
}

bool containsJSON(
    const JSONValue& document,
    const JSONValue& query
) {
    if (query.isObject()) {
        if (!document.isObject()) {
            return false;
        }

        for (const auto& [key, expected] : query.asObject()) {
            auto found = document.asObject().find(key);

            if (found == document.asObject().end()) {
                return false;
            }

            if (!containsJSON(found->second, expected)) {
                return false;
            }
        }

        return true;
    }

    if (query.isArray()) {
        if (!document.isArray()) {
            return false;
        }

        for (const auto& expected : query.asArray()) {
            bool found = false;

            for (const auto& actual : document.asArray()) {
                if (containsJSON(actual, expected)) {
                    found = true;
                    break;
                }
            }

            if (!found) {
                return false;
            }
        }

        return true;
    }

    return equalJSON(document, query);
}

void flatten(
    const JSONValue& value,
    std::set<std::string>& tokens
) {
    if (value.isObject()) {
        for (const auto& [key, child] : value.asObject()) {
            tokens.insert("K:" + key);
            flatten(child, tokens);
        }
    } else if (value.isArray()) {
        for (const auto& child : value.asArray()) {
            flatten(child, tokens);
        }
    } else {
        tokens.insert("V:" + encode(value));
    }
}

struct Document {
    std::uint64_t id;
    std::uint64_t version;
    JSONValue data;
};

struct QueryResult {
    std::vector<std::uint64_t> matches;
    std::size_t candidates = 0;
    std::size_t verified = 0;
    double elapsedMilliseconds = 0.0;
};

class JSONIndex {
private:
    using Posting = std::unordered_set<std::uint64_t>;

    std::unordered_map<std::string, Posting> postings_;
    std::unordered_map<std::string, Posting> keyPostings_;
    std::unordered_map<std::uint64_t, std::set<std::string>> tokens_;

    static void removePosting(
        std::unordered_map<std::string, Posting>& index,
        const std::string& token,
        std::uint64_t id
    ) {
        auto it = index.find(token);

        if (it == index.end()) {
            return;
        }

        it->second.erase(id);

        if (it->second.empty()) {
            index.erase(it);
        }
    }

public:
    void add(const Document& document) {
        if (tokens_.count(document.id)) {
            throw std::logic_error("Document already indexed.");
        }

        std::set<std::string> documentTokens;
        flatten(document.data, documentTokens);

        tokens_.emplace(document.id, documentTokens);

        for (const auto& token : documentTokens) {
            postings_[token].insert(document.id);
        }

        if (document.data.isObject()) {
            for (const auto& [key, value] :
                 document.data.asObject()) {
                keyPostings_[key].insert(document.id);
            }
        }
    }

    void remove(const Document& document) {
        auto it = tokens_.find(document.id);

        if (it == tokens_.end()) {
            throw std::logic_error("Document missing from index.");
        }

        for (const auto& token : it->second) {
            removePosting(postings_, token, document.id);
        }

        if (document.data.isObject()) {
            for (const auto& [key, value] :
                 document.data.asObject()) {
                removePosting(keyPostings_, key, document.id);
            }
        }

        tokens_.erase(it);
    }

    std::set<std::uint64_t> candidates(
        const JSONValue& query
    ) const {
        std::set<std::string> queryTokenSet;
        flatten(query, queryTokenSet);

        if (queryTokenSet.empty()) {
            std::set<std::uint64_t> result;

            for (const auto& [id, tokens] : tokens_) {
                result.insert(id);
            }

            return result;
        }

        std::vector<const Posting*> lists;

        for (const auto& token : queryTokenSet) {
            auto it = postings_.find(token);

            if (it == postings_.end()) {
                return {};
            }

            lists.push_back(&it->second);
        }

        std::sort(
            lists.begin(),
            lists.end(),
            [](const Posting* a, const Posting* b) {
                return a->size() < b->size();
            }
        );

        std::set<std::uint64_t> result(
            lists.front()->begin(),
            lists.front()->end()
        );

        for (std::size_t i = 1; i < lists.size(); ++i) {
            for (auto it = result.begin(); it != result.end();) {
                if (!lists[i]->count(*it)) {
                    it = result.erase(it);
                } else {
                    ++it;
                }
            }

            if (result.empty()) {
                break;
            }
        }

        return result;
    }

    std::set<std::uint64_t> keyExists(
        const std::string& key
    ) const {
        auto it = keyPostings_.find(key);

        if (it == keyPostings_.end()) {
            return {};
        }

        return std::set<std::uint64_t>(
            it->second.begin(),
            it->second.end()
        );
    }

    bool containsDocument(std::uint64_t id) const {
        return tokens_.count(id) != 0;
    }

    std::size_t size() const {
        return tokens_.size();
    }
};

class Repository {
private:
    std::map<std::uint64_t, Document> documents_;
    JSONIndex index_;
    std::uint64_t nextId_ = 1;

public:
    const Document& insert(JSONValue data) {
        Document document{
            nextId_,
            1,
            std::move(data)
        };

        index_.add(document);

        auto result = documents_.emplace(
            document.id,
            std::move(document)
        );

        if (!result.second) {
            index_.remove(result.first->second);
            throw std::logic_error("Duplicate document ID.");
        }

        ++nextId_;
        return result.first->second;
    }

    const Document& update(
        std::uint64_t id,
        JSONValue newData
    ) {
        auto it = documents_.find(id);

        if (it == documents_.end()) {
            throw std::out_of_range("Document not found.");
        }

        Document updated{
            id,
            it->second.version + 1,
            std::move(newData)
        };

        Document old = it->second;

        index_.remove(old);

        try {
            index_.add(updated);
        } catch (...) {
            index_.add(old);
            throw;
        }

        it->second = std::move(updated);
        return it->second;
    }

    void erase(std::uint64_t id) {
        auto it = documents_.find(id);

        if (it == documents_.end()) {
            throw std::out_of_range("Document not found.");
        }

        index_.remove(it->second);
        documents_.erase(it);
    }

    QueryResult search(const JSONValue& query) const {
        const auto start = std::chrono::steady_clock::now();

        const auto candidateIds = index_.candidates(query);

        QueryResult result;
        result.candidates = candidateIds.size();

        for (auto id : candidateIds) {
            auto it = documents_.find(id);

            if (it == documents_.end()) {
                throw std::logic_error(
                    "Index references missing document."
                );
            }

            ++result.verified;

            if (containsJSON(it->second.data, query)) {
                result.matches.push_back(id);
            }
        }

        const auto end = std::chrono::steady_clock::now();

        result.elapsedMilliseconds =
            std::chrono::duration<double, std::milli>(
                end - start
            ).count();

        return result;
    }

    std::vector<std::uint64_t> findKey(
        const std::string& key
    ) const {
        const auto ids = index_.keyExists(key);
        return {ids.begin(), ids.end()};
    }

    void validateIndex() const {
        if (documents_.size() != index_.size()) {
            throw std::logic_error("Index cardinality mismatch.");
        }

        for (const auto& [id, document] : documents_) {
            if (!index_.containsDocument(id)) {
                throw std::logic_error(
                    "Document missing from index."
                );
            }
        }
    }

    std::size_t size() const {
        return documents_.size();
    }
};

JSONValue createProduct(
    std::string brand,
    int ram,
    std::string storage,
    std::vector<std::string> tags
) {
    Array tagValues;

    for (const auto& tag : tags) {
        tagValues.emplace_back(tag);
    }

    Object specifications{
        {"ram", JSONValue(ram)},
        {"storage", JSONValue(storage)}
    };

    Object product{
        {"type", JSONValue("laptop")},
        {"brand", JSONValue(std::move(brand))},
        {"specifications", JSONValue(std::move(specifications))},
        {"tags", JSONValue(std::move(tagValues))},
        {"active", JSONValue(true)}
    };

    return JSONValue(std::move(product));
}

int main() {
    try {
        Repository repository;

        repository.insert(
            createProduct(
                "Lenovo",
                16,
                "512GB",
                {"business", "portable"}
            )
        );

        repository.insert(
            createProduct(
                "Dell",
                32,
                "1TB",
                {"business", "workstation"}
            )
        );

        repository.insert(
            createProduct(
                "HP",
                16,
                "1TB",
                {"business", "premium"}
            )
        );

        repository.insert(
            JSONValue(Object{
                {"type", JSONValue("phone")},
                {"brand", JSONValue("Samsung")},
                {"active", JSONValue(true)}
            })
        );

        std::cout << "JSONB INVERTED INDEX\n";
        std::cout << "====================\n";

        JSONValue query(Object{
            {"type", JSONValue("laptop")},
            {"specifications", JSONValue(Object{
                {"ram", JSONValue(16)}
            })}
        });

        const auto result = repository.search(query);

        std::cout << "Total documents: "
                  << repository.size() << "\n";

        std::cout << "Candidates: "
                  << result.candidates << "\n";

        std::cout << "Verified: "
                  << result.verified << "\n";

        std::cout << "Matches: "
                  << result.matches.size() << "\n";

        std::cout << "Execution time: "
                  << result.elapsedMilliseconds
                  << " ms\n";

        std::cout << "\nKey existence lookup:\n";

        for (auto id : repository.findKey("specifications")) {
            std::cout << "Document ID: " << id << "\n";
        }

        std::cout << "\nUpdating document 1:\n";

        repository.update(
            1,
            createProduct(
                "Lenovo",
                32,
                "1TB",
                {"business", "updated"}
            )
        );

        JSONValue updatedQuery(Object{
            {"brand", JSONValue("Lenovo")},
            {"specifications", JSONValue(Object{
                {"ram", JSONValue(32)}
            })}
        });

        const auto updatedResult =
            repository.search(updatedQuery);

        std::cout << "Updated matches: "
                  << updatedResult.matches.size() << "\n";

        std::cout << "\nConsistency validation:\n";

        repository.validateIndex();

        std::cout << "Index consistency verified.\n";

        std::cout << "\nEdge cases:\n";

        JSONValue impossibleQuery(Object{
            {"type", JSONValue("unknown")}
        });

        const auto emptyResult =
            repository.search(impossibleQuery);

        std::cout << "Unknown value candidates: "
                  << emptyResult.candidates << "\n";

        try {
            repository.update(
                999,
                JSONValue(Object{{"value", JSONValue(1)}})
            );
        } catch (const std::out_of_range& error) {
            std::cout << "Rejected update: "
                      << error.what() << "\n";
        }

        repository.erase(4);
        repository.validateIndex();

        std::cout << "Remaining documents: "
                  << repository.size() << "\n";

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: "
                  << error.what() << "\n";
        return 1;
    }

    return 0;
}
