#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <exception>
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
#include <variant>
#include <vector>

/*
 * Advanced SQL Programming
 *
 * C++17 dynamic SQL policy engine.
 *
 * Implements:
 * - Authorized SQL identifiers
 * - Parameterized query construction
 * - SELECT, UPDATE and DELETE planning
 * - Execution policies
 * - Transaction simulation
 * - Exception handling
 * - Execution auditing
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic advanced_sql.cpp -o advanced_sql
 */

namespace advanced_sql {

class SQLValidationError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class SQLPolicyError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class SQLExecutionError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};


enum class Operation {
    Select,
    Insert,
    Update,
    Delete
};


enum class ExecutionStatus {
    Planned,
    Running,
    Committed,
    RolledBack,
    Failed
};


using SQLValue = std::variant<
    std::nullptr_t,
    std::int64_t,
    double,
    bool,
    std::string
>;


std::string operationName(Operation operation) {
    switch (operation) {
        case Operation::Select: return "SELECT";
        case Operation::Insert: return "INSERT";
        case Operation::Update: return "UPDATE";
        case Operation::Delete: return "DELETE";
    }

    throw SQLValidationError("Unknown operation.");
}


std::string valueToString(const SQLValue& value) {
    return std::visit(
        [](const auto& item) -> std::string {
            using T = std::decay_t<decltype(item)>;

            if constexpr (std::is_same_v<T, std::nullptr_t>) {
                return "NULL";
            } else if constexpr (std::is_same_v<T, bool>) {
                return item ? "TRUE" : "FALSE";
            } else {
                std::ostringstream stream;
                stream << item;
                return stream.str();
            }
        },
        value
    );
}


class IdentifierRegistry {
private:
    std::unordered_map<std::string, std::set<std::string>> tables;

    static bool validIdentifier(const std::string& identifier) {
        if (identifier.empty()) {
            return false;
        }

        auto validStart = [](unsigned char c) {
            return (c >= 'A' && c <= 'Z') ||
                   (c >= 'a' && c <= 'z') ||
                   c == '_';
        };

        auto validCharacter = [&](unsigned char c) {
            return validStart(c) ||
                   (c >= '0' && c <= '9');
        };

        if (!validStart(
                static_cast<unsigned char>(identifier.front())
            )) {
            return false;
        }

        return std::all_of(
            identifier.begin(),
            identifier.end(),
            [&](unsigned char c) {
                return validCharacter(c);
            }
        );
    }

public:
    void registerTable(
        const std::string& table,
        const std::set<std::string>& columns
    ) {
        if (!validIdentifier(table) || columns.empty()) {
            throw SQLValidationError(
                "Invalid table registration."
            );
        }

        for (const auto& column : columns) {
            if (!validIdentifier(column)) {
                throw SQLValidationError(
                    "Invalid column registration."
                );
            }
        }

        if (!tables.emplace(table, columns).second) {
            throw SQLValidationError(
                "Table is already registered."
            );
        }
    }

    std::string authorizeTable(
        const std::string& table
    ) const {
        if (tables.find(table) == tables.end()) {
            throw SQLPolicyError(
                "Unauthorized table: " + table
            );
        }

        return "\"" + table + "\"";
    }

    std::string authorizeColumn(
        const std::string& table,
        const std::string& column
    ) const {
        auto iterator = tables.find(table);

        if (iterator == tables.end() ||
            iterator->second.find(column) == iterator->second.end()) {
            throw SQLPolicyError(
                "Unauthorized column: " + table + "." + column
            );
        }

        return "\"" + column + "\"";
    }
};


struct Filter {
    std::string column;
    std::string operatorName;
    SQLValue value;
};


struct QueryPlan {
    std::string name;
    Operation operation;
    std::string sql;
    std::vector<SQLValue> parameters;
    ExecutionStatus status = ExecutionStatus::Planned;
};


class ParameterBinder {
private:
    std::vector<SQLValue> values;

public:
    std::string add(const SQLValue& value) {
        if (std::holds_alternative<double>(value)) {
            const double number = std::get<double>(value);

            if (!std::isfinite(number)) {
                throw SQLValidationError(
                    "Non-finite numeric parameter."
                );
            }
        }

        values.push_back(value);

        return "$" + std::to_string(values.size());
    }

    const std::vector<SQLValue>& getValues() const {
        return values;
    }
};


class DynamicQueryBuilder {
private:
    const IdentifierRegistry& registry;

    std::string buildWhere(
        const std::string& table,
        const std::vector<Filter>& filters,
        ParameterBinder& binder
    ) const {
        std::vector<std::string> conditions;

        for (const auto& filter : filters) {
            const std::string column =
                registry.authorizeColumn(table, filter.column);

            const std::string& op = filter.operatorName;

            if (op != "=" && op != "<>" &&
                op != ">" && op != ">=" &&
                op != "<" && op != "<=" &&
                op != "LIKE") {
                throw SQLPolicyError(
                    "Unsupported comparison operator."
                );
            }

            if (std::holds_alternative<std::nullptr_t>(filter.value)) {
                if (op == "=") {
                    conditions.push_back(column + " IS NULL");
                } else if (op == "<>") {
                    conditions.push_back(column + " IS NOT NULL");
                } else {
                    throw SQLValidationError(
                        "Invalid NULL comparison."
                    );
                }
            } else {
                conditions.push_back(
                    column + " " + op + " " +
                    binder.add(filter.value)
                );
            }
        }

        std::ostringstream result;

        for (std::size_t i = 0; i < conditions.size(); ++i) {
            if (i > 0) {
                result << " AND ";
            }

            result << conditions[i];
        }

        return result.str();
    }

public:
    explicit DynamicQueryBuilder(
        const IdentifierRegistry& registry
    ) : registry(registry) {}

    QueryPlan select(
        const std::string& name,
        const std::string& table,
        const std::vector<std::string>& columns,
        const std::vector<Filter>& filters,
        const std::optional<std::string>& orderBy,
        bool descending,
        int limit
    ) const {
        if (name.empty() || columns.empty()) {
            throw SQLValidationError(
                "Query name and selected columns are required."
            );
        }

        if (limit < 1 || limit > 1000) {
            throw SQLValidationError(
                "Limit must be between 1 and 1000."
            );
        }

        const std::string quotedTable =
            registry.authorizeTable(table);

        std::set<std::string> uniqueColumns;
        std::vector<std::string> quotedColumns;

        for (const auto& column : columns) {
            if (!uniqueColumns.insert(column).second) {
                continue;
            }

            quotedColumns.push_back(
                registry.authorizeColumn(table, column)
            );
        }

        ParameterBinder binder;

        std::ostringstream sql;
        sql << "SELECT ";

        for (std::size_t i = 0; i < quotedColumns.size(); ++i) {
            if (i > 0) {
                sql << ", ";
            }

            sql << quotedColumns[i];
        }

        sql << " FROM " << quotedTable;

        const std::string where = buildWhere(
            table,
            filters,
            binder
        );

        if (!where.empty()) {
            sql << " WHERE " << where;
        }

        if (orderBy.has_value()) {
            sql << " ORDER BY "
                << registry.authorizeColumn(table, *orderBy)
                << (descending ? " DESC" : " ASC");
        }

        sql << " LIMIT " << binder.add(
            static_cast<std::int64_t>(limit)
        );

        return {
            name,
            Operation::Select,
            sql.str(),
            binder.getValues(),
            ExecutionStatus::Planned
        };
    }

    QueryPlan update(
        const std::string& name,
        const std::string& table,
        const std::map<std::string, SQLValue>& changes,
        const std::vector<Filter>& filters
    ) const {
        if (changes.empty() || filters.empty()) {
            throw SQLPolicyError(
                "UPDATE requires values and restrictive conditions."
            );
        }

        ParameterBinder binder;
        std::ostringstream sql;

        sql << "UPDATE " << registry.authorizeTable(table)
            << " SET ";

        bool first = true;

        for (const auto& [columnName, value] : changes) {
            if (!first) {
                sql << ", ";
            }

            first = false;

            sql << registry.authorizeColumn(table, columnName)
                << " = " << binder.add(value);
        }

        const std::string where = buildWhere(
            table,
            filters,
            binder
        );

        sql << " WHERE " << where;

        return {
            name,
            Operation::Update,
            sql.str(),
            binder.getValues(),
            ExecutionStatus::Planned
        };
    }

    QueryPlan remove(
        const std::string& name,
        const std::string& table,
        const std::vector<Filter>& filters
    ) const {
        if (filters.empty()) {
            throw SQLPolicyError(
                "Unrestricted DELETE is prohibited."
            );
        }

        ParameterBinder binder;

        std::ostringstream sql;

        sql << "DELETE FROM "
            << registry.authorizeTable(table);

        sql << " WHERE "
            << buildWhere(table, filters, binder);

        return {
            name,
            Operation::Delete,
            sql.str(),
            binder.getValues(),
            ExecutionStatus::Planned
        };
    }
};


struct AuditEntry {
    std::string queryName;
    Operation operation;
    ExecutionStatus status;
    std::size_t parameterCount;
    std::string message;
};


class ExecutionAudit {
private:
    std::vector<AuditEntry> entries;

public:
    void record(AuditEntry entry) {
        entries.push_back(std::move(entry));
    }

    void print() const {
        std::cout << "\nEXECUTION AUDIT\n";

        for (const auto& entry : entries) {
            std::cout
                << entry.queryName << " | "
                << operationName(entry.operation) << " | "
                << static_cast<int>(entry.status) << " | "
                << entry.parameterCount << " parameters | "
                << entry.message << '\n';
        }
    }

    std::size_t failureCount() const {
        return static_cast<std::size_t>(
            std::count_if(
                entries.begin(),
                entries.end(),
                [](const AuditEntry& entry) {
                    return entry.status == ExecutionStatus::Failed;
                }
            )
        );
    }
};


class TransactionManager {
private:
    bool active = false;
    std::vector<std::string> operations;

public:
    void begin() {
        if (active) {
            throw SQLExecutionError(
                "A transaction is already active."
            );
        }

        active = true;
        operations.clear();

        std::cout << "BEGIN TRANSACTION\n";
    }

    void addOperation(const std::string& operation) {
        if (!active) {
            throw SQLExecutionError(
                "No active transaction."
            );
        }

        operations.push_back(operation);
    }

    void commit() {
        if (!active) {
            throw SQLExecutionError(
                "Cannot commit without an active transaction."
            );
        }

        active = false;

        std::cout
            << "COMMIT: "
            << operations.size()
            << " operations\n";

        operations.clear();
    }

    void rollback() {
        if (!active) {
            throw SQLExecutionError(
                "Cannot rollback without an active transaction."
            );
        }

        active = false;
        operations.clear();

        std::cout << "ROLLBACK\n";
    }

    bool isActive() const {
        return active;
    }
};


class GovernanceEngine {
private:
    ExecutionAudit& audit;

public:
    explicit GovernanceEngine(ExecutionAudit& audit)
        : audit(audit) {}

    void evaluate(QueryPlan& plan) {
        try {
            if (plan.status != ExecutionStatus::Planned) {
                throw SQLExecutionError(
                    "Query plan is not executable."
                );
            }

            if (plan.sql.empty()) {
                throw SQLValidationError(
                    "Empty SQL statement."
                );
            }

            plan.status = ExecutionStatus::Running;

            std::cout << "\nQUERY: " << plan.name << '\n';
            std::cout << plan.sql << '\n';

            std::cout << "BOUND PARAMETERS: ";

            for (const auto& parameter : plan.parameters) {
                std::cout << valueToString(parameter) << " ";
            }

            std::cout << '\n';

            /*
             * This component evaluates query plans.
             * Actual database execution requires a database driver.
             */
            plan.status = ExecutionStatus::Committed;

            audit.record({
                plan.name,
                plan.operation,
                plan.status,
                plan.parameters.size(),
                "Query plan validated."
            });

        } catch (const std::exception& error) {
            plan.status = ExecutionStatus::Failed;

            audit.record({
                plan.name,
                plan.operation,
                plan.status,
                plan.parameters.size(),
                error.what()
            });

            throw;
        }
    }
};


void registerDomainTables(IdentifierRegistry& registry) {
    registry.registerTable(
        "employees",
        {
            "id",
            "name",
            "email",
            "salary",
            "department_id",
            "active"
        }
    );

    registry.registerTable(
        "departments",
        {
            "id",
            "name"
        }
    );

    registry.registerTable(
        "execution_audit",
        {
            "id",
            "query_name",
            "status"
        }
    );
}


void demonstrateTransactions() {
    TransactionManager transaction;

    transaction.begin();

    try {
        transaction.addOperation("INSERT department");
        transaction.addOperation("INSERT employee");
        transaction.commit();

    } catch (const std::exception&) {
        if (transaction.isActive()) {
            transaction.rollback();
        }
    }

    transaction.begin();

    try {
        transaction.addOperation("UPDATE employee");

        throw SQLExecutionError(
            "Simulated transaction failure."
        );

    } catch (const std::exception& error) {
        std::cout << "Transaction error: "
                  << error.what() << '\n';

        if (transaction.isActive()) {
            transaction.rollback();
        }
    }
}


void demonstrateFailureHandling(
    const DynamicQueryBuilder& builder
) {
    std::cout << "\nSECURITY VALIDATION\n";

    try {
        builder.select(
            "unsafe_query",
            "employees",
            {"id"},
            {},
            std::string("id; DROP TABLE employees"),
            false,
            10
        );

    } catch (const SQLPolicyError& error) {
        std::cout << "Blocked: " << error.what() << '\n';
    }

    try {
        builder.select(
            "invalid_limit",
            "employees",
            {"id"},
            {},
            std::nullopt,
            false,
            10000
        );

    } catch (const SQLValidationError& error) {
        std::cout << "Validation failure: "
                  << error.what() << '\n';
    }

    try {
        builder.remove(
            "unrestricted_delete",
            "employees",
            {}
        );

    } catch (const SQLPolicyError& error) {
        std::cout << "Delete blocked: "
                  << error.what() << '\n';
    }
}


} // namespace advanced_sql


int main() {
    using namespace advanced_sql;

    try {
        IdentifierRegistry registry;
        registerDomainTables(registry);

        DynamicQueryBuilder builder(registry);

        ExecutionAudit audit;
        GovernanceEngine engine(audit);

        std::cout
            << "ADVANCED SQL PROGRAMMING ENGINE\n";

        QueryPlan departmentQuery = builder.select(
            "department_employee_report",
            "employees",
            {
                "id",
                "name",
                "salary",
                "department_id"
            },
            {
                {"department_id", "=", std::int64_t(1)},
                {"active", "=", true}
            },
            std::string("salary"),
            true,
            50
        );

        engine.evaluate(departmentQuery);

        QueryPlan salaryUpdate = builder.update(
            "employee_salary_update",
            "employees",
            {
                {"salary", 95000.0}
            },
            {
                {"id", "=", std::int64_t(101)},
                {"active", "=", true}
            }
        );

        engine.evaluate(salaryUpdate);

        QueryPlan employeeDeletion = builder.remove(
            "inactive_employee_delete",
            "employees",
            {
                {"active", "=", false}
            }
        );

        engine.evaluate(employeeDeletion);

        demonstrateFailureHandling(builder);
        demonstrateTransactions();

        audit.print();

        std::cout
            << "\nFailed query plans: "
            << audit.failureCount()
            << '\n';

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "FATAL ERROR: "
            << error.what()
            << '\n';

        return 1;
    }
}
