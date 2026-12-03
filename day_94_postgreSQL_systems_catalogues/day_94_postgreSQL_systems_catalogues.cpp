#include <algorithm>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * PostgreSQL System Catalog Governance Engine
 *
 * C++17 standalone catalog metadata analysis.
 *
 * Models relation metadata, columns, indexes, constraints,
 * catalog consistency checks, and index-health reporting.
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic catalog_explorer.cpp -o catalog_explorer
 *
 * Run:
 * ./catalog_explorer
 */

enum class RelationKind {
    Table,
    PartitionedTable,
    View,
    MaterializedView,
    Index,
    Sequence,
    ForeignTable
};

enum class ConstraintKind {
    PrimaryKey,
    ForeignKey,
    Unique,
    Check,
    Exclusion
};

enum class IndexMethod {
    BTree,
    Hash,
    GiST,
    GIN,
    BRIN
};

std::string toString(RelationKind kind) {
    switch (kind) {
        case RelationKind::Table: return "TABLE";
        case RelationKind::PartitionedTable: return "PARTITIONED TABLE";
        case RelationKind::View: return "VIEW";
        case RelationKind::MaterializedView: return "MATERIALIZED VIEW";
        case RelationKind::Index: return "INDEX";
        case RelationKind::Sequence: return "SEQUENCE";
        case RelationKind::ForeignTable: return "FOREIGN TABLE";
    }
    throw std::logic_error("Unknown relation kind.");
}

std::string toString(IndexMethod method) {
    switch (method) {
        case IndexMethod::BTree: return "btree";
        case IndexMethod::Hash: return "hash";
        case IndexMethod::GiST: return "gist";
        case IndexMethod::GIN: return "gin";
        case IndexMethod::BRIN: return "brin";
    }
    throw std::logic_error("Unknown index method.");
}

struct Column {
    std::string name;
    std::string dataType;
    int position;
    bool nullable;
    bool hasDefault;
    bool dropped = false;
};

struct Index {
    std::string name;
    std::vector<std::string> columns;
    IndexMethod method;
    bool unique;
    bool primary;
    bool valid;
    bool ready;
    bool partial = false;
};

struct Constraint {
    std::string name;
    ConstraintKind kind;
    std::string definition;
    bool validated = true;
};

struct Relation {
    std::string schema;
    std::string name;
    RelationKind kind;
    std::string owner;
    double estimatedRows;
    std::uint64_t sizeBytes;
    std::vector<Column> columns;
    std::vector<Index> indexes;
    std::vector<Constraint> constraints;
};

struct Finding {
    std::string severity;
    std::string relation;
    std::string message;
};

class CatalogSnapshot {
private:
    std::vector<Relation> relations;

    static bool validIdentifier(const std::string& value) {
        if (value.empty() || value.size() > 63) return false;

        return std::all_of(
            value.begin(), value.end(),
            [](unsigned char c) {
                return (c >= 'a' && c <= 'z') ||
                       (c >= 'A' && c <= 'Z') ||
                       (c >= '0' && c <= '9') ||
                       c == '_';
            }
        );
    }

    static void validateRelation(const Relation& relation) {
        if (!validIdentifier(relation.schema) ||
            !validIdentifier(relation.name)) {
            throw std::invalid_argument("Invalid PostgreSQL identifier.");
        }

        if (relation.owner.empty()) {
            throw std::invalid_argument("Relation owner is required.");
        }

        if (relation.estimatedRows < -1) {
            throw std::invalid_argument("Invalid estimated row count.");
        }

        std::set<std::string> columnNames;
        std::set<int> positions;

        for (const auto& column : relation.columns) {
            if (column.dropped) continue;

            if (!validIdentifier(column.name) ||
                column.dataType.empty() ||
                column.position <= 0) {
                throw std::invalid_argument("Invalid column metadata.");
            }

            if (!columnNames.insert(column.name).second ||
                !positions.insert(column.position).second) {
                throw std::invalid_argument(
                    "Duplicate column name or position."
                );
            }
        }

        std::set<std::string> indexNames;

        for (const auto& index : relation.indexes) {
            if (!validIdentifier(index.name) ||
                !indexNames.insert(index.name).second) {
                throw std::invalid_argument("Invalid or duplicate index.");
            }

            if (index.columns.empty()) {
                throw std::invalid_argument("Index must have columns.");
            }

            for (const auto& name : index.columns) {
                if (!columnNames.count(name)) {
                    throw std::invalid_argument(
                        "Index references a missing column: " + name
                    );
                }
            }

            if (index.primary && !index.unique) {
                throw std::invalid_argument(
                    "A primary index must be unique."
                );
            }
        }
    }

public:
    void addRelation(Relation relation) {
        validateRelation(relation);

        const auto duplicate = std::find_if(
            relations.begin(), relations.end(),
            [&](const Relation& existing) {
                return existing.schema == relation.schema &&
                       existing.name == relation.name;
            }
        );

        if (duplicate != relations.end()) {
            throw std::invalid_argument("Duplicate catalog relation.");
        }

        relations.push_back(std::move(relation));
    }

    std::vector<Relation> findSchema(
        const std::string& schema
    ) const {
        std::vector<Relation> result;

        for (const auto& relation : relations) {
            if (relation.schema == schema) {
                result.push_back(relation);
            }
        }

        return result;
    }

    std::optional<Relation> findRelation(
        const std::string& schema,
        const std::string& name
    ) const {
        const auto found = std::find_if(
            relations.begin(), relations.end(),
            [&](const Relation& relation) {
                return relation.schema == schema &&
                       relation.name == name;
            }
        );

        if (found == relations.end()) return std::nullopt;
        return *found;
    }

    std::vector<Relation> largestRelations(
        const std::string& schema,
        std::size_t limit
    ) const {
        if (limit == 0 || limit > 100) {
            throw std::invalid_argument("Limit must be 1 to 100.");
        }

        auto result = findSchema(schema);

        result.erase(
            std::remove_if(
                result.begin(), result.end(),
                [](const Relation& relation) {
                    return relation.kind != RelationKind::Table &&
                           relation.kind != RelationKind::PartitionedTable;
                }
            ),
            result.end()
        );

        std::sort(
            result.begin(), result.end(),
            [](const Relation& a, const Relation& b) {
                return a.sizeBytes > b.sizeBytes;
            }
        );

        if (result.size() > limit) result.resize(limit);
        return result;
    }

    std::vector<Finding> audit(const std::string& schema) const {
        std::vector<Finding> findings;

        for (const auto& relation : relations) {
            if (relation.schema != schema) continue;

            std::set<std::string> columnNames;

            for (const auto& column : relation.columns) {
                if (column.dropped) continue;

                columnNames.insert(column.name);
            }

            if (relation.estimatedRows < 0) {
                findings.push_back({
                    "INFO", relation.name,
                    "Planner row estimate is unavailable."
                });
            }

            if (relation.sizeBytes == 0 &&
                relation.kind == RelationKind::Table) {
                findings.push_back({
                    "INFO", relation.name,
                    "Relation currently reports zero storage bytes."
                });
            }

            for (const auto& index : relation.indexes) {
                if (!index.valid || !index.ready) {
                    findings.push_back({
                        "ERROR", relation.name,
                        "Index " + index.name +
                        " is invalid or not ready."
                    });
                }

                if (index.primary && !index.unique) {
                    findings.push_back({
                        "ERROR", relation.name,
                        "Primary index is not unique."
                    });
                }
            }

            for (const auto& constraint : relation.constraints) {
                if (!constraint.validated) {
                    findings.push_back({
                        "WARNING", relation.name,
                        "Constraint " + constraint.name +
                        " has not been validated."
                    });
                }
            }

            const bool hasPrimaryKey = std::any_of(
                relation.constraints.begin(),
                relation.constraints.end(),
                [](const Constraint& constraint) {
                    return constraint.kind == ConstraintKind::PrimaryKey;
                }
            );

            if ((relation.kind == RelationKind::Table ||
                 relation.kind == RelationKind::PartitionedTable) &&
                !hasPrimaryKey) {
                findings.push_back({
                    "WARNING", relation.name,
                    "Table has no declared primary-key constraint."
                });
            }
        }

        return findings;
    }

    std::size_t relationCount() const {
        return relations.size();
    }
};

class CatalogReport {
public:
    static void display(const std::vector<Relation>& relations) {
        for (const auto& relation : relations) {
            std::cout << "\n" << relation.schema << "."
                      << relation.name << "\n";

            std::cout << "Type: " << toString(relation.kind)
                      << "\nOwner: " << relation.owner
                      << "\nEstimated rows: ";

            if (relation.estimatedRows < 0) {
                std::cout << "unknown";
            } else {
                std::cout << relation.estimatedRows;
            }

            std::cout << "\nSize: " << relation.sizeBytes << " bytes\n";

            std::cout << "Columns:\n";

            auto columns = relation.columns;
            std::sort(
                columns.begin(), columns.end(),
                [](const Column& a, const Column& b) {
                    return a.position < b.position;
                }
            );

            for (const auto& column : columns) {
                if (column.dropped) continue;

                std::cout << "  " << column.position << ". "
                          << column.name << " "
                          << column.dataType
                          << (column.nullable ? " NULL" : " NOT NULL")
                          << (column.hasDefault ? " DEFAULT" : "")
                          << "\n";
            }

            std::cout << "Indexes:\n";

            for (const auto& index : relation.indexes) {
                std::cout << "  " << index.name
                          << " USING " << toString(index.method)
                          << (index.unique ? " UNIQUE" : "")
                          << (index.primary ? " PRIMARY" : "")
                          << " valid=" << std::boolalpha << index.valid
                          << "\n";
            }

            std::cout << "Constraints:\n";

            for (const auto& constraint : relation.constraints) {
                std::cout << "  " << constraint.name
                          << ": " << constraint.definition
                          << " validated=" << constraint.validated
                          << "\n";
            }
        }
    }

    static void displayFindings(const std::vector<Finding>& findings) {
        std::cout << "\nCatalog audit findings\n";

        if (findings.empty()) {
            std::cout << "No findings.\n";
            return;
        }

        for (const auto& finding : findings) {
            std::cout << "[" << finding.severity << "] "
                      << finding.relation << ": "
                      << finding.message << "\n";
        }
    }
};

CatalogSnapshot createSampleSnapshot() {
    CatalogSnapshot snapshot;

    Relation customers{
        "business", "customers",
        RelationKind::Table, "app_owner",
        15000, 2097152,
        {
            {"customer_id", "bigint", 1, false, true},
            {"email", "character varying(255)", 2, false, false},
            {"full_name", "text", 3, true, false},
            {"created_at", "timestamp with time zone", 4, false, true}
        },
        {
            {"customers_pkey", {"customer_id"},
             IndexMethod::BTree, true, true, true, true},
            {"customers_email_idx", {"email"},
             IndexMethod::BTree, true, false, true, true}
        },
        {
            {"customers_pk", ConstraintKind::PrimaryKey,
             "PRIMARY KEY (customer_id)"},
            {"customers_email_unique", ConstraintKind::Unique,
             "UNIQUE (email)"}
        }
    };

    Relation orders{
        "business", "orders",
        RelationKind::Table, "app_owner",
        125000, 16777216,
        {
            {"order_id", "bigint", 1, false, true},
            {"customer_id", "bigint", 2, false, false},
            {"total_amount", "numeric(12,2)", 3, false, false},
            {"status", "text", 4, false, true},
            {"created_at", "timestamp with time zone", 5, false, true}
        },
        {
            {"orders_pkey", {"order_id"},
             IndexMethod::BTree, true, true, true, true},
            {"orders_customer_idx", {"customer_id"},
             IndexMethod::BTree, false, false, true, true},
            {"orders_status_idx", {"status"},
             IndexMethod::BTree, false, false, false, false}
        },
        {
            {"orders_pk", ConstraintKind::PrimaryKey,
             "PRIMARY KEY (order_id)"},
            {"orders_customer_fk", ConstraintKind::ForeignKey,
             "FOREIGN KEY (customer_id) REFERENCES business.customers"},
            {"orders_amount_check", ConstraintKind::Check,
             "CHECK (total_amount >= 0)", true}
        }
    };

    Relation monthlyReport{
        "business", "monthly_sales",
        RelationKind::MaterializedView, "app_owner",
        12, 8192,
        {
            {"month", "date", 1, false, false},
            {"revenue", "numeric", 2, false, false}
        },
        {},
        {}
    };

    snapshot.addRelation(std::move(customers));
    snapshot.addRelation(std::move(orders));
    snapshot.addRelation(std::move(monthlyReport));

    return snapshot;
}

void runTests(const CatalogSnapshot& snapshot) {
    if (snapshot.relationCount() != 3) {
        throw std::runtime_error("Relation count test failed.");
    }

    if (!snapshot.findRelation("business", "orders")) {
        throw std::runtime_error("Relation lookup test failed.");
    }

    if (snapshot.findRelation("business", "missing")) {
        throw std::runtime_error("Missing relation test failed.");
    }

    const auto largest = snapshot.largestRelations("business", 1);

    if (largest.empty() || largest.front().name != "orders") {
        throw std::runtime_error("Size ranking test failed.");
    }

    std::cout << "Catalog engine validation tests passed.\n";
}

int main() {
    try {
        CatalogSnapshot snapshot = createSampleSnapshot();

        runTests(snapshot);

        std::cout << "\nRepository-independent catalog snapshot\n";
        CatalogReport::display(snapshot.findSchema("business"));

        CatalogReport::displayFindings(snapshot.audit("business"));

        std::cout << "\nLargest relations:\n";

        for (const auto& relation :
             snapshot.largestRelations("business", 5)) {
            std::cout << relation.name << ": "
                      << relation.sizeBytes << " bytes\n";
        }

        std::cout << "\nRelations registered: "
                  << snapshot.relationCount() << "\n";

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "ERROR: " << error.what() << "\n";
        return 1;
    }
}
