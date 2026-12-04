#include <algorithm>
#include <cctype>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>

using namespace std;

/*
 * INFORMATION_SCHEMA: C++17 Metadata and Portability Engine
 *
 * Models relational database metadata using standard C++17.
 *
 * Features:
 * - Database capability profiles
 * - Schema and table discovery
 * - Column metadata
 * - Constraint metadata
 * - Portable metadata filters
 * - Schema validation
 * - Metadata comparison
 * - Merge-free catalog snapshots
 * - Query parameter modeling
 * - Error handling and deterministic reporting
 */

enum class DatabaseProduct {
    PostgreSQL,
    MySQL,
    SQLServer,
    Oracle,
    SQLite
};

enum class ObjectType {
    BaseTable,
    View,
    MaterializedView
};

enum class ConstraintType {
    PrimaryKey,
    ForeignKey,
    Unique,
    Check
};

struct Capabilities {
    bool informationSchema;
    bool schemas;
    bool views;
    bool routines;
    bool sequences;
};

struct Schema {
    string name;
    string owner;
};

struct Table {
    string schema;
    string name;
    ObjectType type;
};

struct Column {
    string schema;
    string table;
    string name;
    int ordinalPosition;
    string dataType;
    bool nullable;
    int maximumLength = -1;
};

struct Constraint {
    string schema;
    string table;
    string name;
    ConstraintType type;
    vector<string> columns;
};

struct Query {
    string sql;
    vector<string> parameters;
};

string toString(ObjectType type) {
    switch (type) {
        case ObjectType::BaseTable:
            return "BASE TABLE";
        case ObjectType::View:
            return "VIEW";
        case ObjectType::MaterializedView:
            return "MATERIALIZED VIEW";
    }

    throw runtime_error("Unknown object type.");
}

string toString(ConstraintType type) {
    switch (type) {
        case ConstraintType::PrimaryKey:
            return "PRIMARY KEY";
        case ConstraintType::ForeignKey:
            return "FOREIGN KEY";
        case ConstraintType::Unique:
            return "UNIQUE";
        case ConstraintType::Check:
            return "CHECK";
    }

    throw runtime_error("Unknown constraint type.");
}

string toString(DatabaseProduct product) {
    switch (product) {
        case DatabaseProduct::PostgreSQL:
            return "PostgreSQL";
        case DatabaseProduct::MySQL:
            return "MySQL";
        case DatabaseProduct::SQLServer:
            return "SQL Server";
        case DatabaseProduct::Oracle:
            return "Oracle";
        case DatabaseProduct::SQLite:
            return "SQLite";
    }

    throw runtime_error("Unknown database product.");
}

Capabilities getCapabilities(DatabaseProduct product) {
    switch (product) {
        case DatabaseProduct::PostgreSQL:
        case DatabaseProduct::MySQL:
        case DatabaseProduct::SQLServer:
            return {true, true, true, true, true};

        case DatabaseProduct::Oracle:
            return {false, true, true, true, true};

        case DatabaseProduct::SQLite:
            return {false, false, true, false, false};
    }

    throw runtime_error("Unsupported database.");
}

bool validIdentifier(const string& value) {
    if (value.empty() || value.size() > 63) {
        return false;
    }

    auto first = static_cast<unsigned char>(value.front());

    if (!(isalpha(first) || first == '_')) {
        return false;
    }

    for (unsigned char ch : value) {
        if (!(isalnum(ch) || ch == '_')) {
            return false;
        }
    }

    return true;
}

class MetadataError : public runtime_error {
public:
    explicit MetadataError(const string& message)
        : runtime_error(message) {}
};

class MetadataCatalog {
private:
    vector<Schema> schemas;
    vector<Table> tables;
    vector<Column> columns;
    vector<Constraint> constraints;

public:
    void addSchema(const Schema& schema) {
        if (!validIdentifier(schema.name)) {
            throw MetadataError("Invalid schema identifier.");
        }

        for (const auto& existing : schemas) {
            if (existing.name == schema.name) {
                throw MetadataError("Duplicate schema.");
            }
        }

        schemas.push_back(schema);
    }

    void addTable(const Table& table) {
        if (
            !validIdentifier(table.schema) ||
            !validIdentifier(table.name)
        ) {
            throw MetadataError("Invalid table identifier.");
        }

        bool schemaExists = any_of(
            schemas.begin(),
            schemas.end(),
            [&](const Schema& schema) {
                return schema.name == table.schema;
            }
        );

        if (!schemaExists) {
            throw MetadataError("Table schema does not exist.");
        }

        bool duplicate = any_of(
            tables.begin(),
            tables.end(),
            [&](const Table& current) {
                return current.schema == table.schema &&
                       current.name == table.name;
            }
        );

        if (duplicate) {
            throw MetadataError("Duplicate table.");
        }

        tables.push_back(table);
    }

    void addColumn(const Column& column) {
        if (
            !validIdentifier(column.name) ||
            column.ordinalPosition < 1
        ) {
            throw MetadataError("Invalid column metadata.");
        }

        bool tableExists = any_of(
            tables.begin(),
            tables.end(),
            [&](const Table& table) {
                return table.schema == column.schema &&
                       table.name == column.table;
            }
        );

        if (!tableExists) {
            throw MetadataError("Referenced table does not exist.");
        }

        bool duplicate = any_of(
            columns.begin(),
            columns.end(),
            [&](const Column& current) {
                return current.schema == column.schema &&
                       current.table == column.table &&
                       current.name == column.name;
            }
        );

        if (duplicate) {
            throw MetadataError("Duplicate column.");
        }

        columns.push_back(column);
    }

    void addConstraint(const Constraint& constraint) {
        bool tableExists = any_of(
            tables.begin(),
            tables.end(),
            [&](const Table& table) {
                return table.schema == constraint.schema &&
                       table.name == constraint.table;
            }
        );

        if (!tableExists || constraint.columns.empty()) {
            throw MetadataError("Invalid constraint.");
        }

        for (const auto& name : constraint.columns) {
            bool columnExists = any_of(
                columns.begin(),
                columns.end(),
                [&](const Column& column) {
                    return column.schema == constraint.schema &&
                           column.table == constraint.table &&
                           column.name == name;
                }
            );

            if (!columnExists) {
                throw MetadataError(
                    "Constraint references unknown column."
                );
            }
        }

        constraints.push_back(constraint);
    }

    const vector<Schema>& getSchemas() const {
        return schemas;
    }

    vector<Table> getTables(
        const string& schema = "",
        const string& type = ""
    ) const {
        vector<Table> result;

        for (const auto& table : tables) {
            if (!schema.empty() && table.schema != schema) {
                continue;
            }

            if (
                !type.empty() &&
                toString(table.type) != type
            ) {
                continue;
            }

            result.push_back(table);
        }

        sort(
            result.begin(),
            result.end(),
            [](const Table& a, const Table& b) {
                return tie(a.schema, a.name) <
                       tie(b.schema, b.name);
            }
        );

        return result;
    }

    vector<Column> getColumns(
        const string& schema,
        const string& table
    ) const {
        bool exists = any_of(
            tables.begin(),
            tables.end(),
            [&](const Table& item) {
                return item.schema == schema &&
                       item.name == table;
            }
        );

        if (!exists) {
            throw MetadataError("Table does not exist.");
        }

        vector<Column> result;

        for (const auto& column : columns) {
            if (
                column.schema == schema &&
                column.table == table
            ) {
                result.push_back(column);
            }
        }

        sort(
            result.begin(),
            result.end(),
            [](const Column& a, const Column& b) {
                return a.ordinalPosition < b.ordinalPosition;
            }
        );

        return result;
    }

    vector<Column> findByDataType(
        const string& dataType
    ) const {
        vector<Column> result;

        for (const auto& column : columns) {
            if (column.dataType == dataType) {
                result.push_back(column);
            }
        }

        return result;
    }

    vector<Constraint> getConstraints(
        const string& schema
    ) const {
        vector<Constraint> result;

        for (const auto& constraint : constraints) {
            if (constraint.schema == schema) {
                result.push_back(constraint);
            }
        }

        return result;
    }

    map<string, int> tableStatistics() const {
        map<string, int> result;

        for (const auto& table : tables) {
            result[toString(table.type)]++;
        }

        return result;
    }
};

class PortableQueryBuilder {
public:
    static Query tablesQuery(const string& schema) {
        return {
            "SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_TYPE "
            "FROM INFORMATION_SCHEMA.TABLES "
            "WHERE TABLE_SCHEMA = ? "
            "ORDER BY TABLE_NAME",
            {schema}
        };
    }

    static Query columnsQuery(
        const string& schema,
        const string& table
    ) {
        if (
            !validIdentifier(schema) ||
            !validIdentifier(table)
        ) {
            throw MetadataError("Invalid query identifier.");
        }

        return {
            "SELECT COLUMN_NAME, ORDINAL_POSITION, "
            "DATA_TYPE, IS_NULLABLE "
            "FROM INFORMATION_SCHEMA.COLUMNS "
            "WHERE TABLE_SCHEMA = ? "
            "AND TABLE_NAME = ? "
            "ORDER BY ORDINAL_POSITION",
            {schema, table}
        };
    }

    static Query constraintsQuery(const string& schema) {
        return {
            "SELECT TABLE_NAME, CONSTRAINT_NAME, "
            "CONSTRAINT_TYPE "
            "FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS "
            "WHERE TABLE_SCHEMA = ? "
            "ORDER BY TABLE_NAME",
            {schema}
        };
    }
};

struct SchemaDifference {
    vector<string> added;
    vector<string> removed;
    vector<string> changed;
};

class SchemaComparator {
public:
    static SchemaDifference compare(
        const vector<Column>& oldColumns,
        const vector<Column>& newColumns
    ) {
        map<string, Column> oldMap;
        map<string, Column> newMap;

        for (const auto& column : oldColumns) {
            oldMap[column.name] = column;
        }

        for (const auto& column : newColumns) {
            newMap[column.name] = column;
        }

        SchemaDifference difference;

        for (const auto& [name, column] : newMap) {
            auto it = oldMap.find(name);

            if (it == oldMap.end()) {
                difference.added.push_back(name);
                continue;
            }

            const auto& previous = it->second;

            if (
                previous.dataType != column.dataType ||
                previous.nullable != column.nullable ||
                previous.maximumLength != column.maximumLength
            ) {
                difference.changed.push_back(name);
            }
        }

        for (const auto& [name, column] : oldMap) {
            (void)column;

            if (newMap.find(name) == newMap.end()) {
                difference.removed.push_back(name);
            }
        }

        return difference;
    }
};

MetadataCatalog createSampleCatalog() {
    MetadataCatalog catalog;

    catalog.addSchema({"sales", "sales_owner"});
    catalog.addSchema({"audit", "audit_owner"});

    catalog.addTable({
        "sales", "customers", ObjectType::BaseTable
    });

    catalog.addTable({
        "sales", "orders", ObjectType::BaseTable
    });

    catalog.addTable({
        "sales", "active_customers", ObjectType::View
    });

    catalog.addTable({
        "audit", "events", ObjectType::BaseTable
    });

    catalog.addColumn({
        "sales", "customers", "customer_id",
        1, "integer", false
    });

    catalog.addColumn({
        "sales", "customers", "email",
        2, "character varying", false, 255
    });

    catalog.addColumn({
        "sales", "customers", "full_name",
        3, "character varying", true, 150
    });

    catalog.addColumn({
        "sales", "orders", "order_id",
        1, "integer", false
    });

    catalog.addColumn({
        "sales", "orders", "customer_id",
        2, "integer", false
    });

    catalog.addColumn({
        "sales", "orders", "total_amount",
        3, "numeric", false
    });

    catalog.addColumn({
        "sales", "active_customers", "customer_id",
        1, "integer", true
    });

    catalog.addColumn({
        "audit", "events", "event_id",
        1, "bigint", false
    });

    catalog.addConstraint({
        "sales", "customers", "customers_pkey",
        ConstraintType::PrimaryKey,
        {"customer_id"}
    });

    catalog.addConstraint({
        "sales", "customers", "customers_email_key",
        ConstraintType::Unique,
        {"email"}
    });

    catalog.addConstraint({
        "sales", "orders", "orders_pkey",
        ConstraintType::PrimaryKey,
        {"order_id"}
    });

    catalog.addConstraint({
        "sales", "orders", "orders_customer_fk",
        ConstraintType::ForeignKey,
        {"customer_id"}
    });

    return catalog;
}

void runTests(const MetadataCatalog& catalog) {
    if (catalog.getTables("sales").size() != 3) {
        throw runtime_error("Table count test failed.");
    }

    if (catalog.getColumns("sales", "orders").size() != 3) {
        throw runtime_error("Column count test failed.");
    }

    if (catalog.findByDataType("integer").size() != 4) {
        throw runtime_error("Data type test failed.");
    }

    if (catalog.getConstraints("sales").size() != 4) {
        throw runtime_error("Constraint test failed.");
    }

    try {
        catalog.getColumns("sales", "missing");
        throw runtime_error("Missing table test failed.");
    } catch (const MetadataError&) {
        // Expected validation behavior.
    }

    try {
        PortableQueryBuilder::columnsQuery(
            "sales", "orders; DROP TABLE"
        );

        throw runtime_error("Identifier test failed.");
    } catch (const MetadataError&) {
        // Unsafe identifier correctly rejected.
    }

    cout << "All C++17 assertions passed.\n";
}

int main() {
    try {
        MetadataCatalog catalog = createSampleCatalog();

        Capabilities pg = getCapabilities(
            DatabaseProduct::PostgreSQL
        );

        cout << "INFORMATION_SCHEMA METADATA ENGINE\n";
        cout << "===================================\n";

        cout << "\nDatabase: "
             << toString(DatabaseProduct::PostgreSQL)
             << "\n";

        cout << "INFORMATION_SCHEMA available: "
             << boolalpha << pg.informationSchema << "\n";

        cout << "\n1. Schemas\n";

        for (const auto& schema : catalog.getSchemas()) {
            cout << schema.name
                 << " | owner=" << schema.owner << "\n";
        }

        cout << "\n2. Sales Tables and Views\n";

        for (const auto& table : catalog.getTables("sales")) {
            cout << table.schema << "."
                 << table.name << " | "
                 << toString(table.type) << "\n";
        }

        cout << "\n3. Orders Columns\n";

        for (
            const auto& column :
            catalog.getColumns("sales", "orders")
        ) {
            cout << column.ordinalPosition
                 << ". " << column.name
                 << " | " << column.dataType
                 << " | nullable=" << column.nullable
                 << "\n";
        }

        cout << "\n4. Integer Columns\n";

        for (const auto& column :
             catalog.findByDataType("integer")) {
            cout << column.schema << "."
                 << column.table << "."
                 << column.name << "\n";
        }

        cout << "\n5. Constraints\n";

        for (const auto& constraint :
             catalog.getConstraints("sales")) {
            cout << constraint.table << "."
                 << constraint.name << " | "
                 << toString(constraint.type) << "\n";
        }

        cout << "\n6. Table Statistics\n";

        for (const auto& [type, count] :
             catalog.tableStatistics()) {
            cout << type << ": " << count << "\n";
        }

        cout << "\n7. Portable SQL Query\n";

        Query query =
            PortableQueryBuilder::columnsQuery(
                "sales", "orders"
            );

        cout << query.sql << "\n";

        cout << "Parameters: ";

        for (const auto& parameter : query.parameters) {
            cout << parameter << " ";
        }

        cout << "\n";

        cout << "\n8. Schema Comparison\n";

        auto oldColumns = catalog.getColumns(
            "sales", "customers"
        );

        auto newColumns = oldColumns;

        newColumns.push_back({
            "sales", "customers", "phone",
            4, "character varying", true, 20
        });

        SchemaDifference diff =
            SchemaComparator::compare(
                oldColumns, newColumns
            );

        for (const auto& name : diff.added) {
            cout << "ADDED: " << name << "\n";
        }

        for (const auto& name : diff.removed) {
            cout << "REMOVED: " << name << "\n";
        }

        for (const auto& name : diff.changed) {
            cout << "CHANGED: " << name << "\n";
        }

        cout << "\n9. Validation\n";
        runTests(catalog);

        cout << "\n10. Portability Profiles\n";

        for (
            DatabaseProduct product :
            {
                DatabaseProduct::PostgreSQL,
                DatabaseProduct::MySQL,
                DatabaseProduct::SQLServer,
                DatabaseProduct::Oracle,
                DatabaseProduct::SQLite
            }
        ) {
            Capabilities profile = getCapabilities(product);

            cout << toString(product)
                 << " | INFORMATION_SCHEMA="
                 << profile.informationSchema
                 << " | schemas=" << profile.schemas
                 << "\n";
        }

        return 0;

    } catch (const exception& error) {
        cerr << "Metadata engine error: "
             << error.what() << "\n";

        return 1;
    }
}
