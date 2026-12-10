#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <variant>
#include <vector>

/*
 * JSON and JSONB repository engine.
 *
 * A dependency-free JSON domain model demonstrating:
 * - JSON value types
 * - Nested objects and arrays
 * - JSONB-like containment
 * - Path extraction
 * - Object merging
 * - Schema validation
 * - Repository indexing
 * - Approval-style document state transitions
 * - Version-controlled updates
 */

class Json {
public:
    using Array = std::vector<Json>;
    using Object = std::map<std::string, Json>;

    using Value = std::variant<
        std::nullptr_t,
        bool,
        double,
        std::string,
        Array,
        Object
    >;

private:
    Value value_;

public:
    Json() : value_(nullptr) {}
    Json(std::nullptr_t) : value_(nullptr) {}
    Json(bool value) : value_(value) {}
    Json(int value) : value_(static_cast<double>(value)) {}
    Json(double value) : value_(value) {
        if (!std::isfinite(value)) {
            throw std::invalid_argument(
                "JSON numbers must be finite"
            );
        }
    }
    Json(const char* value) : value_(std::string(value)) {}
    Json(std::string value) : value_(std::move(value)) {}
    Json(Array value) : value_(std::move(value)) {}
    Json(Object value) : value_(std::move(value)) {}

    bool isNull() const {
        return std::holds_alternative<std::nullptr_t>(value_);
    }

    bool isBool() const {
        return std::holds_alternative<bool>(value_);
    }

    bool isNumber() const {
        return std::holds_alternative<double>(value_);
    }

    bool isString() const {
        return std::holds_alternative<std::string>(value_);
    }

    bool isArray() const {
        return std::holds_alternative<Array>(value_);
    }

    bool isObject() const {
        return std::holds_alternative<Object>(value_);
    }

    const Value& value() const {
        return value_;
    }

    const Object& asObject() const {
        if (!isObject()) {
            throw std::runtime_error("Expected JSON object");
        }
        return std::get<Object>(value_);
    }

    Object& asObject() {
        if (!isObject()) {
            throw std::runtime_error("Expected JSON object");
        }
        return std::get<Object>(value_);
    }

    const Array& asArray() const {
        if (!isArray()) {
            throw std::runtime_error("Expected JSON array");
        }
        return std::get<Array>(value_);
    }

    const std::string& asString() const {
        if (!isString()) {
            throw std::runtime_error("Expected JSON string");
        }
        return std::get<std::string>(value_);
    }

    double asNumber() const {
        if (!isNumber()) {
            throw std::runtime_error("Expected JSON number");
        }
        return std::get<double>(value_);
    }

    const Json* find(const std::string& key) const {
        if (!isObject()) {
            return nullptr;
        }

        const auto& object = asObject();
        auto it = object.find(key);

        return it == object.end() ? nullptr : &it->second;
    }

    Json& operator[](const std::string& key) {
        if (isNull()) {
            value_ = Object{};
        }

        return asObject()[key];
    }

    std::string typeName() const {
        if (isNull()) return "null";
        if (isBool()) return "boolean";
        if (isNumber()) return "number";
        if (isString()) return "string";
        if (isArray()) return "array";
        return "object";
    }

    std::string serialize() const {
        if (isNull()) return "null";

        if (isBool()) {
            return std::get<bool>(value_) ? "true" : "false";
        }

        if (isNumber()) {
            std::ostringstream output;
            output << std::setprecision(15)
                   << std::get<double>(value_);
            return output.str();
        }

        if (isString()) {
            return "\"" + escape(asString()) + "\"";
        }

        if (isArray()) {
            std::string output = "[";
            bool first = true;

            for (const auto& item : asArray()) {
                if (!first) output += ",";
                first = false;
                output += item.serialize();
            }

            return output + "]";
        }

        std::string output = "{";
        bool first = true;

        for (const auto& [key, item] : asObject()) {
            if (!first) output += ",";
            first = false;

            output += "\"" + escape(key) + "\":";
            output += item.serialize();
        }

        return output + "}";
    }

    static std::string escape(const std::string& input) {
        std::string output;

        for (unsigned char character : input) {
            switch (character) {
                case '"': output += "\\\""; break;
                case '\\': output += "\\\\"; break;
                case '\n': output += "\\n"; break;
                case '\r': output += "\\r"; break;
                case '\t': output += "\\t"; break;
                default:
                    if (character < 32) {
                        const char hex[] = "0123456789abcdef";
                        output += "\\u00";
                        output += hex[character >> 4];
                        output += hex[character & 15];
                    } else {
                        output += static_cast<char>(character);
                    }
            }
        }

        return output;
    }
};

class JsonOperations {
public:
    static const Json* extract(
        const Json& document,
        const std::vector<std::string>& path
    ) {
        const Json* current = &document;

        for (const auto& key : path) {
            current = current->find(key);

            if (current == nullptr) {
                return nullptr;
            }
        }

        return current;
    }

    static bool contains(
        const Json& container,
        const Json& candidate
    ) {
        if (candidate.isObject()) {
            if (!container.isObject()) return false;

            for (const auto& [key, expected] : candidate.asObject()) {
                const Json* actual = container.find(key);

                if (actual == nullptr ||
                    !contains(*actual, expected)) {
                    return false;
                }
            }

            return true;
        }

        if (candidate.isArray()) {
            if (!container.isArray()) return false;

            for (const auto& expected : candidate.asArray()) {
                bool matched = false;

                for (const auto& actual : container.asArray()) {
                    if (contains(actual, expected)) {
                        matched = true;
                        break;
                    }
                }

                if (!matched) return false;
            }

            return true;
        }

        return container.serialize() == candidate.serialize();
    }

    static Json merge(
        const Json& original,
        const Json& updates
    ) {
        if (!original.isObject() || !updates.isObject()) {
            throw std::invalid_argument(
                "JSON object merge requires two objects"
            );
        }

        Json result(original);

        for (const auto& [key, value] : updates.asObject()) {
            result[key] = value;
        }

        return result;
    }

    static std::vector<double> extractNumbers(
        const Json& document,
        const std::string& key
    ) {
        std::vector<double> results;

        std::function<void(const Json&)> visit =
            [&](const Json& node) {
                if (node.isObject()) {
                    const Json* value = node.find(key);

                    if (value != nullptr && value->isNumber()) {
                        results.push_back(value->asNumber());
                    }

                    for (const auto& [name, child] : node.asObject()) {
                        (void)name;
                        visit(child);
                    }
                } else if (node.isArray()) {
                    for (const auto& child : node.asArray()) {
                        visit(child);
                    }
                }
            };

        visit(document);
        return results;
    }
};

enum class DocumentStatus {
    ACTIVE,
    ARCHIVED,
    PENDING
};

std::string statusName(DocumentStatus status) {
    switch (status) {
        case DocumentStatus::ACTIVE: return "active";
        case DocumentStatus::ARCHIVED: return "archived";
        case DocumentStatus::PENDING: return "pending";
    }

    throw std::logic_error("Unknown status");
}

struct Document {
    int id;
    std::string category;
    Json payload;
    DocumentStatus status = DocumentStatus::ACTIVE;
    int version = 1;
};

class DocumentValidator {
public:
    static void validate(const Document& document) {
        if (document.id <= 0) {
            throw std::invalid_argument("Invalid document ID");
        }

        if (document.category.empty()) {
            throw std::invalid_argument("Category cannot be empty");
        }

        if (!document.payload.isObject()) {
            throw std::invalid_argument(
                "Document payload must be an object"
            );
        }

        if (document.version <= 0) {
            throw std::invalid_argument("Version must be positive");
        }

        const Json* name = document.payload.find("name");

        if (document.category == "employee") {
            if (name == nullptr || !name->isString()) {
                throw std::invalid_argument(
                    "Employee requires a string name"
                );
            }
        }
    }
};

class Repository {
private:
    std::map<int, Document> documents_;

    // Secondary index avoids scanning all documents for categories.
    std::map<std::string, std::set<int>> categoryIndex_;

public:
    void insert(const Document& document) {
        DocumentValidator::validate(document);

        if (documents_.count(document.id)) {
            throw std::runtime_error("Duplicate document ID");
        }

        documents_.emplace(document.id, document);
        categoryIndex_[document.category].insert(document.id);
    }

    std::optional<Document> get(int id) const {
        auto it = documents_.find(id);

        if (it == documents_.end()) {
            return std::nullopt;
        }

        return it->second;
    }

    std::vector<Document> byCategory(
        const std::string& category
    ) const {
        std::vector<Document> results;

        auto index = categoryIndex_.find(category);

        if (index == categoryIndex_.end()) {
            return results;
        }

        for (int id : index->second) {
            results.push_back(documents_.at(id));
        }

        return results;
    }

    std::vector<Document> containing(
        const Json& candidate
    ) const {
        std::vector<Document> results;

        for (const auto& [id, document] : documents_) {
            (void)id;

            if (JsonOperations::contains(
                    document.payload,
                    candidate
                )) {
                results.push_back(document);
            }
        }

        return results;
    }

    Document update(
        int id,
        const Json& updates,
        int expectedVersion
    ) {
        auto it = documents_.find(id);

        if (it == documents_.end()) {
            throw std::runtime_error("Document not found");
        }

        Document& current = it->second;

        if (current.status == DocumentStatus::ARCHIVED) {
            throw std::runtime_error(
                "Archived documents cannot be updated"
            );
        }

        if (current.version != expectedVersion) {
            throw std::runtime_error(
                "Optimistic concurrency conflict"
            );
        }

        Json newPayload = JsonOperations::merge(
            current.payload,
            updates
        );

        Document candidate = current;
        candidate.payload = newPayload;
        candidate.version++;

        DocumentValidator::validate(candidate);

        current = candidate;

        return current;
    }

    Document archive(int id, int expectedVersion) {
        auto it = documents_.find(id);

        if (it == documents_.end()) {
            throw std::runtime_error("Document not found");
        }

        Document& document = it->second;

        if (document.version != expectedVersion) {
            throw std::runtime_error("Version conflict");
        }

        document.status = DocumentStatus::ARCHIVED;
        document.version++;

        return document;
    }

    std::map<std::string, int> aggregateCategories() const {
        std::map<std::string, int> result;

        for (const auto& [category, ids] : categoryIndex_) {
            result[category] = static_cast<int>(ids.size());
        }

        return result;
    }
};

Json makeEmployee(
    const std::string& name,
    const std::string& department,
    int salary,
    std::vector<std::string> skills,
    std::string city
) {
    Json::Array skillArray;

    for (const auto& skill : skills) {
        skillArray.emplace_back(skill);
    }

    return Json::Object{
        {"name", name},
        {"department", department},
        {"salary", salary},
        {"skills", Json(std::move(skillArray))},
        {"address", Json::Object{
            {"city", city},
            {"country", "India"}
        }},
        {"projects", Json::Array{
            Json::Object{
                {"name", "Data Platform"},
                {"hours", 120}
            },
            Json::Object{
                {"name", "Security Engine"},
                {"hours", 85}
            }
        }}
    };
}

int main() {
    try {
        Repository repository;

        repository.insert({
            301,
            "employee",
            makeEmployee(
                "Aarav Sharma",
                "Engineering",
                95000,
                {"Python", "PostgreSQL", "Docker"},
                "Lucknow"
            )
        });

        repository.insert({
            302,
            "employee",
            makeEmployee(
                "Mira Verma",
                "Security",
                110000,
                {"Python", "Cybersecurity"},
                "Delhi"
            )
        });

        repository.insert({
            303,
            "system",
            Json::Object{
                {"service", "payment-api"},
                {"environment", "production"},
                {"monitoring", Json::Object{
                    {"enabled", true},
                    {"cpu", 72.5}
                }}
            }
        });

        std::cout << "=== JSON AND JSONB ENGINE ===\n";

        std::cout << "\n1. Serialized JSON document\n";

        auto employee = repository.get(301);

        if (!employee) {
            throw std::runtime_error("Employee not found");
        }

        std::cout << employee->payload.serialize() << "\n";

        std::cout << "\n2. Nested JSON extraction\n";

        const Json* city = JsonOperations::extract(
            employee->payload,
            {"address", "city"}
        );

        if (city) {
            std::cout << "City: " << city->asString() << "\n";
        }

        std::cout << "\n3. JSONB containment\n";

        Json condition = Json::Object{
            {"department", "Engineering"}
        };

        auto matches = repository.containing(condition);

        std::cout << "Matching documents: "
                  << matches.size() << "\n";

        std::cout << "\n4. Array containment\n";

        Json skillCondition = Json::Object{
            {"skills", Json::Array{"Python"}}
        };

        std::cout << "Python skill match: "
                  << repository.containing(skillCondition).size()
                  << "\n";

        std::cout << "\n5. JSONB object merge\n";

        Json merged = JsonOperations::merge(
            employee->payload,
            Json::Object{
                {"verified", true},
                {"department", "Research"}
            }
        );

        std::cout << merged.serialize() << "\n";

        std::cout << "\n6. Nested numeric extraction\n";

        auto hours = JsonOperations::extractNumbers(
            employee->payload,
            "hours"
        );

        double total = 0;

        for (double value : hours) {
            total += value;
        }

        std::cout << "Total project hours: "
                  << total << "\n";

        std::cout << "\n7. Category indexing\n";

        for (const auto& [category, count] :
             repository.aggregateCategories()) {
            std::cout << category << ": " << count << "\n";
        }

        std::cout << "\n8. Optimistic update\n";

        Document updated = repository.update(
            301,
            Json::Object{
                {"verified", true},
                {"last_reviewed", "2026-12-10"}
            },
            1
        );

        std::cout << "Version: " << updated.version << "\n";

        std::cout << "\n9. Stale version rejection\n";

        try {
            repository.update(
                301,
                Json::Object{{"verified", false}},
                1
            );
        } catch (const std::exception& error) {
            std::cout << "Expected error: "
                      << error.what() << "\n";
        }

        std::cout << "\n10. Invalid document rejection\n";

        try {
            repository.insert({
                304,
                "employee",
                Json::Object{{"salary", 50000}}
            });
        } catch (const std::exception& error) {
            std::cout << "Expected validation error: "
                      << error.what() << "\n";
        }

        std::cout << "\n11. Archive transition\n";

        Document archived = repository.archive(302, 1);

        std::cout << "Status: "
                  << statusName(archived.status) << "\n";

        std::cout << "\n12. Archived update rejection\n";

        try {
            repository.update(
                302,
                Json::Object{{"salary", 120000}},
                2
            );
        } catch (const std::exception& error) {
            std::cout << "Expected policy error: "
                      << error.what() << "\n";
        }

        std::cout << "\nAll operations completed.\n";

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: "
                  << error.what() << "\n";
        return 1;
    }

    return 0;
}
