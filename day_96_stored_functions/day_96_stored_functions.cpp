#include <algorithm>
#include <cassert>
#include <cmath>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <stdexcept>
#include <string>
#include <variant>
#include <vector>
#include <limits>
#include <sstream>

/*
 * Stored Functions: Type-Safe Function Execution Engine
 *
 * C++17 implementation of a database-inspired stored-function catalog.
 *
 * Features:
 * - Function parameters and return types
 * - Scalar function execution
 * - Function registration
 * - Type-safe argument validation
 * - Function composition
 * - Execution metadata
 * - Error handling
 * - Financial calculation examples
 */

enum class DataType {
    INTEGER,
    NUMERIC,
    TEXT,
    BOOLEAN
};

enum class ParameterMode {
    IN,
    OUT,
    INOUT
};

using Value = std::variant<long long, double, std::string, bool>;

class FunctionException : public std::runtime_error {
public:
    explicit FunctionException(const std::string& message)
        : std::runtime_error(message) {}
};

struct Parameter {
    std::string name;
    DataType type;
    ParameterMode mode = ParameterMode::IN;
};

struct FunctionMetadata {
    std::string name;
    std::vector<Parameter> parameters;
    DataType returnType;
    std::string description;
};

struct ExecutionResult {
    Value value;
    std::string functionName;
    bool successful;
};

std::string typeName(DataType type) {
    switch (type) {
        case DataType::INTEGER: return "INTEGER";
        case DataType::NUMERIC: return "NUMERIC";
        case DataType::TEXT: return "TEXT";
        case DataType::BOOLEAN: return "BOOLEAN";
    }

    throw FunctionException("Unknown data type.");
}

bool matchesType(const Value& value, DataType type) {
    switch (type) {
        case DataType::INTEGER:
            return std::holds_alternative<long long>(value);

        case DataType::NUMERIC:
            return std::holds_alternative<double>(value) ||
                   std::holds_alternative<long long>(value);

        case DataType::TEXT:
            return std::holds_alternative<std::string>(value);

        case DataType::BOOLEAN:
            return std::holds_alternative<bool>(value);
    }

    return false;
}

double numericValue(const Value& value) {
    if (std::holds_alternative<double>(value)) {
        return std::get<double>(value);
    }

    if (std::holds_alternative<long long>(value)) {
        return static_cast<double>(
            std::get<long long>(value)
        );
    }

    throw FunctionException("Value is not numeric.");
}

std::string valueToString(const Value& value) {
    if (std::holds_alternative<long long>(value)) {
        return std::to_string(std::get<long long>(value));
    }

    if (std::holds_alternative<double>(value)) {
        std::ostringstream output;
        output << std::fixed << std::setprecision(2)
               << std::get<double>(value);
        return output.str();
    }

    if (std::holds_alternative<std::string>(value)) {
        return std::get<std::string>(value);
    }

    return std::get<bool>(value) ? "TRUE" : "FALSE";
}

class StoredFunction {
public:
    using Implementation = std::function<Value(
        const std::vector<Value>&
    )>;

private:
    FunctionMetadata metadata;
    Implementation implementation;

public:
    StoredFunction(
        FunctionMetadata definition,
        Implementation function
    )
        : metadata(std::move(definition)),
          implementation(std::move(function)) {

        if (metadata.name.empty() || !implementation) {
            throw FunctionException("Invalid function definition.");
        }

        std::map<std::string, bool> names;

        for (const auto& parameter : metadata.parameters) {
            if (parameter.name.empty()) {
                throw FunctionException("Empty parameter name.");
            }

            if (parameter.mode != ParameterMode::IN) {
                throw FunctionException(
                    "This execution engine accepts IN parameters only."
                );
            }

            if (!names.emplace(parameter.name, true).second) {
                throw FunctionException("Duplicate parameter name.");
            }
        }
    }

    const FunctionMetadata& getMetadata() const {
        return metadata;
    }

    Value execute(const std::vector<Value>& arguments) const {
        if (arguments.size() != metadata.parameters.size()) {
            throw FunctionException(
                "Incorrect number of function arguments."
            );
        }

        for (std::size_t i = 0; i < arguments.size(); ++i) {
            if (!matchesType(
                arguments[i],
                metadata.parameters[i].type
            )) {
                throw FunctionException(
                    "Invalid type for parameter: " +
                    metadata.parameters[i].name
                );
            }

            if (std::holds_alternative<double>(arguments[i]) &&
                !std::isfinite(std::get<double>(arguments[i]))) {
                throw FunctionException(
                    "Non-finite numeric argument."
                );
            }
        }

        Value result = implementation(arguments);

        if (!matchesType(result, metadata.returnType)) {
            throw FunctionException(
                "Function returned an invalid data type."
            );
        }

        if (std::holds_alternative<double>(result) &&
            !std::isfinite(std::get<double>(result))) {
            throw FunctionException(
                "Function returned a non-finite numeric value."
            );
        }

        return result;
    }
};

class FunctionCatalog {
private:
    std::map<std::string, StoredFunction> functions;

public:
    void registerFunction(StoredFunction function) {
        const std::string name = function.getMetadata().name;

        if (functions.find(name) != functions.end()) {
            throw FunctionException(
                "Function already exists: " + name
            );
        }

        functions.emplace(name, std::move(function));
    }

    const StoredFunction& get(
        const std::string& name
    ) const {
        auto iterator = functions.find(name);

        if (iterator == functions.end()) {
            throw FunctionException(
                "Function not found: " + name
            );
        }

        return iterator->second;
    }

    Value execute(
        const std::string& name,
        const std::vector<Value>& arguments
    ) const {
        return get(name).execute(arguments);
    }

    void displayMetadata() const {
        for (const auto& entry : functions) {
            const auto& metadata = entry.second.getMetadata();

            std::cout << "\nFunction: "
                      << metadata.name
                      << "\nParameters: ";

            for (const auto& parameter : metadata.parameters) {
                std::cout << parameter.name
                          << " " << typeName(parameter.type)
                          << " ";

                if (parameter.mode == ParameterMode::IN) {
                    std::cout << "IN";
                }

                std::cout << "; ";
            }

            std::cout << "\nReturn type: "
                      << typeName(metadata.returnType)
                      << "\nDescription: "
                      << metadata.description << "\n";
        }
    }
};

class RepositoryGovernance {
private:
    FunctionCatalog catalog;

public:
    RepositoryGovernance() {
        catalog.registerFunction(StoredFunction(
            {
                "calculate_total",
                {
                    {"unit_price", DataType::NUMERIC},
                    {"quantity", DataType::INTEGER}
                },
                DataType::NUMERIC,
                "Calculate order value."
            },
            [](const std::vector<Value>& args) -> Value {
                const double price = numericValue(args[0]);
                const long long quantity =
                    std::get<long long>(args[1]);

                if (price < 0 || quantity < 0 ||
                    quantity > 1000000) {
                    throw FunctionException(
                        "Invalid order values."
                    );
                }

                return std::round(
                    price * static_cast<double>(quantity) * 100.0
                ) / 100.0;
            }
        ));

        catalog.registerFunction(StoredFunction(
            {
                "calculate_tax",
                {
                    {"amount", DataType::NUMERIC},
                    {"tax_rate", DataType::NUMERIC}
                },
                DataType::NUMERIC,
                "Calculate tax on an amount."
            },
            [](const std::vector<Value>& args) -> Value {
                const double amount = numericValue(args[0]);
                const double rate = numericValue(args[1]);

                if (amount < 0 || rate < 0 || rate > 100) {
                    throw FunctionException(
                        "Invalid tax parameters."
                    );
                }

                return std::round(
                    amount * rate / 100.0 * 100.0
                ) / 100.0;
            }
        ));

        catalog.registerFunction(StoredFunction(
            {
                "classify_transaction",
                {
                    {"amount", DataType::NUMERIC}
                },
                DataType::TEXT,
                "Classify a transaction by financial exposure."
            },
            [](const std::vector<Value>& args) -> Value {
                const double amount = numericValue(args[0]);

                if (amount < 0) {
                    throw FunctionException(
                        "Amount cannot be negative."
                    );
                }

                if (amount >= 100000) {
                    return std::string("HIGH_VALUE");
                }

                if (amount >= 10000) {
                    return std::string("MEDIUM_VALUE");
                }

                return std::string("STANDARD");
            }
        ));

        catalog.registerFunction(StoredFunction(
            {
                "calculate_invoice",
                {
                    {"amount", DataType::NUMERIC},
                    {"tax_rate", DataType::NUMERIC}
                },
                DataType::NUMERIC,
                "Compose the tax function with invoice calculation."
            },
            [this](const std::vector<Value>& args) -> Value {
                const double amount = numericValue(args[0]);

                const double tax = numericValue(
                    catalog.execute("calculate_tax", args)
                );

                return std::round(
                    (amount + tax) * 100.0
                ) / 100.0;
            }
        ));
    }

    Value execute(
        const std::string& functionName,
        const std::vector<Value>& arguments
    ) const {
        return catalog.execute(functionName, arguments);
    }

    void showFunctions() const {
        catalog.displayMetadata();
    }
};

void runTests(const RepositoryGovernance& system) {
    assert(numericValue(system.execute(
        "calculate_total",
        {250.0, 4LL}
    )) == 1000.0);

    assert(numericValue(system.execute(
        "calculate_tax",
        {1000.0, 18.0}
    )) == 180.0);

    assert(valueToString(system.execute(
        "classify_transaction",
        {150000.0}
    )) == "HIGH_VALUE");

    assert(numericValue(system.execute(
        "calculate_invoice",
        {1000.0, 18.0}
    )) == 1180.0);

    bool rejected = false;

    try {
        system.execute(
            "calculate_tax",
            {1000.0, 150.0}
        );
    } catch (const FunctionException&) {
        rejected = true;
    }

    assert(rejected);

    std::cout << "\nAll C++17 tests passed.\n";
}

int main() {
    try {
        RepositoryGovernance system;

        std::cout << "STORED FUNCTION EXECUTION ENGINE\n";
        std::cout << "================================\n";

        std::cout << "\n1. Registered function metadata\n";
        system.showFunctions();

        std::cout << "\n2. Scalar function execution\n";

        Value total = system.execute(
            "calculate_total",
            {250.50, 8LL}
        );

        std::cout << "Order total: "
                  << valueToString(total) << "\n";

        std::cout << "\n3. Composed function execution\n";

        Value invoice = system.execute(
            "calculate_invoice",
            {2000.0, 18.0}
        );

        std::cout << "Invoice total: "
                  << valueToString(invoice) << "\n";

        std::cout << "\n4. Transaction classification\n";

        Value classification = system.execute(
            "classify_transaction",
            {125000.0}
        );

        std::cout << "Classification: "
                  << valueToString(classification) << "\n";

        std::cout << "\n5. Validation tests\n";
        runTests(system);

        std::cout << "\nExecution completed.\n";

    } catch (const std::exception& error) {
        std::cerr << "Application error: "
                  << error.what() << "\n";

        return 1;
    }

    return 0;
}
