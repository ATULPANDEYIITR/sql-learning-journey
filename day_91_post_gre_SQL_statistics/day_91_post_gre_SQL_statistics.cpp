#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <optional>
#include <random>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * PostgreSQL Statistics: Repository-independent Planner Model
 *
 * Implements a relational query estimation engine featuring:
 * - ANALYZE-like statistics collection
 * - Null fractions
 * - Distinct-value counts
 * - Most Common Values
 * - Histogram-based range estimation
 * - Extended column statistics
 * - Cardinality estimation
 * - Join cardinality estimation
 * - Statistics freshness
 * - Merge-free query planning and diagnostics
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic postgresql_statistics.cpp -o statistics
 *
 * Run:
 * ./statistics
 */

// ---------------------------------------------------------
// 1. Domain types
// ---------------------------------------------------------

enum class StatisticsState {
    NotAnalyzed,
    Current,
    Stale
};

enum class Operator {
    Equal,
    NotEqual,
    Greater,
    GreaterEqual,
    Less,
    LessEqual,
    IsNull
};

using Value = std::optional<double>;

struct Row {
    int id;
    std::string region;
    std::string category;
    double amount;
    Value optionalScore;
};

struct Predicate {
    std::string column;
    Operator operation;
    Value value;
};

struct ColumnStatistics {
    double nullFraction = 0.0;
    std::size_t distinctCount = 0;
    double averageWidth = 0.0;
    double correlation = 0.0;
    std::map<double, double> mostCommonValues;
    std::vector<double> histogram;
};

struct TableStatistics {
    std::size_t rowCount = 0;
    std::size_t pageCount = 0;
    std::size_t analyzedVersion = 0;
    std::unordered_map<std::string, ColumnStatistics> columns;
};

struct Estimate {
    double estimatedRows = 0.0;
    std::size_t actualRows = 0;
    double selectivity = 0.0;
    double cost = 0.0;
};

// ---------------------------------------------------------
// 2. Exceptions
// ---------------------------------------------------------

class StatisticsException : public std::runtime_error {
public:
    explicit StatisticsException(const std::string& message)
        : std::runtime_error(message) {}
};

// ---------------------------------------------------------
// 3. Relational table
// ---------------------------------------------------------

class Table {
private:
    std::string name_;
    std::vector<Row> rows_;
    std::size_t version_ = 0;
    std::optional<TableStatistics> statistics_;

public:
    explicit Table(std::string name)
        : name_(std::move(name)) {
        if (name_.empty()) {
            throw StatisticsException("Table name cannot be empty.");
        }
    }

    void insert(const Row& row) {
        if (row.id <= 0) {
            throw StatisticsException("Row ID must be positive.");
        }

        rows_.push_back(row);
        ++version_;
    }

    const std::vector<Row>& rows() const {
        return rows_;
    }

    const std::string& name() const {
        return name_;
    }

    std::size_t size() const {
        return rows_.size();
    }

    std::size_t version() const {
        return version_;
    }

    StatisticsState state() const {
        if (!statistics_) {
            return StatisticsState::NotAnalyzed;
        }

        return statistics_->analyzedVersion == version_
            ? StatisticsState::Current
            : StatisticsState::Stale;
    }

    const TableStatistics& statistics() const {
        if (!statistics_) {
            throw StatisticsException("Table has not been analyzed.");
        }

        if (state() != StatisticsState::Current) {
            throw StatisticsException("Table statistics are stale.");
        }

        return *statistics_;
    }

    void setStatistics(TableStatistics statistics) {
        statistics_ = std::move(statistics);
    }
};

// ---------------------------------------------------------
// 4. Column value extraction
// ---------------------------------------------------------

class ColumnAccessor {
public:
    static Value get(const Row& row, const std::string& column) {
        if (column == "amount") {
            return row.amount;
        }

        if (column == "optional_score") {
            return row.optionalScore;
        }

        throw StatisticsException(
            "Numeric column not found: " + column
        );
    }

    static std::string getText(
        const Row& row,
        const std::string& column
    ) {
        if (column == "region") {
            return row.region;
        }

        if (column == "category") {
            return row.category;
        }

        throw StatisticsException(
            "Text column not found: " + column
        );
    }
};

// ---------------------------------------------------------
// 5. Statistics collector
// ---------------------------------------------------------

class StatisticsCollector {
private:
    std::size_t target_;

    static double calculateCorrelation(
        const std::vector<double>& values
    ) {
        if (values.size() < 2) {
            return 0.0;
        }

        const double meanX =
            (values.size() - 1) / 2.0;

        const double meanY =
            std::accumulate(
                values.begin(),
                values.end(),
                0.0
            ) / values.size();

        double numerator = 0.0;
        double denominatorX = 0.0;
        double denominatorY = 0.0;

        for (std::size_t i = 0; i < values.size(); ++i) {
            const double dx = static_cast<double>(i) - meanX;
            const double dy = values[i] - meanY;

            numerator += dx * dy;
            denominatorX += dx * dx;
            denominatorY += dy * dy;
        }

        const double denominator =
            std::sqrt(denominatorX * denominatorY);

        return denominator == 0.0
            ? 0.0
            : numerator / denominator;
    }

    ColumnStatistics analyzeValues(
        const std::vector<Value>& values
    ) const {
        ColumnStatistics result;

        if (values.empty()) {
            return result;
        }

        std::vector<double> nonNull;

        for (const auto& value : values) {
            if (value.has_value()) {
                nonNull.push_back(*value);
            }
        }

        result.nullFraction =
            static_cast<double>(values.size() - nonNull.size()) /
            values.size();

        std::map<double, std::size_t> frequencies;

        for (double value : nonNull) {
            ++frequencies[value];
        }

        result.distinctCount = frequencies.size();

        std::vector<std::pair<double, std::size_t>> sorted(
            frequencies.begin(),
            frequencies.end()
        );

        std::sort(
            sorted.begin(),
            sorted.end(),
            [](const auto& a, const auto& b) {
                return a.second > b.second;
            }
        );

        for (std::size_t i = 0;
             i < std::min(target_, sorted.size());
             ++i) {

            result.mostCommonValues[sorted[i].first] =
                static_cast<double>(sorted[i].second) /
                std::max<std::size_t>(nonNull.size(), 1);
        }

        std::sort(nonNull.begin(), nonNull.end());

        const std::size_t bucketCount =
            std::min(target_, nonNull.size());

        for (std::size_t i = 0; i < bucketCount; ++i) {
            const std::size_t position =
                bucketCount == 1
                ? 0
                : i * (nonNull.size() - 1) /
                    (bucketCount - 1);

            result.histogram.push_back(nonNull[position]);
        }

        result.averageWidth = sizeof(double);

        result.correlation = calculateCorrelation(nonNull);

        return result;
    }

public:
    explicit StatisticsCollector(std::size_t target = 100)
        : target_(target) {

        if (target_ < 2) {
            throw StatisticsException(
                "Statistics target must be at least 2."
            );
        }
    }

    void analyze(Table& table) const {
        TableStatistics statistics;

        statistics.rowCount = table.size();
        statistics.pageCount =
            (table.size() + 99) / 100;

        statistics.analyzedVersion = table.version();

        std::vector<Value> amountValues;
        std::vector<Value> optionalValues;

        std::map<std::string, std::size_t> regionCounts;
        std::map<std::string, std::size_t> categoryCounts;

        for (const auto& row : table.rows()) {
            amountValues.push_back(row.amount);
            optionalValues.push_back(row.optionalScore);

            ++regionCounts[row.region];
            ++categoryCounts[row.category];
        }

        statistics.columns["amount"] =
            analyzeValues(amountValues);

        statistics.columns["optional_score"] =
            analyzeValues(optionalValues);

        table.setStatistics(std::move(statistics));
    }
};

// ---------------------------------------------------------
// 6. Predicate engine
// ---------------------------------------------------------

class PredicateEvaluator {
public:
    static bool evaluate(
        const Row& row,
        const Predicate& predicate
    ) {
        const Value actual =
            ColumnAccessor::get(row, predicate.column);

        if (predicate.operation == Operator::IsNull) {
            return !actual.has_value();
        }

        if (!actual.has_value() || !predicate.value.has_value()) {
            return false;
        }

        const double a = *actual;
        const double b = *predicate.value;

        switch (predicate.operation) {
            case Operator::Equal:
                return a == b;

            case Operator::NotEqual:
                return a != b;

            case Operator::Greater:
                return a > b;

            case Operator::GreaterEqual:
                return a >= b;

            case Operator::Less:
                return a < b;

            case Operator::LessEqual:
                return a <= b;

            case Operator::IsNull:
                return !actual.has_value();
        }

        return false;
    }
};

// ---------------------------------------------------------
// 7. Cardinality estimation
// ---------------------------------------------------------

class QueryPlanner {
private:
    static const ColumnStatistics& getColumn(
        const Table& table,
        const std::string& name
    ) {
        const auto& statistics = table.statistics();

        auto iterator = statistics.columns.find(name);

        if (iterator == statistics.columns.end()) {
            throw StatisticsException(
                "Statistics unavailable for column: " + name
            );
        }

        return iterator->second;
    }

public:
    double selectivity(
        const Table& table,
        const Predicate& predicate
    ) const {
        const auto& column =
            getColumn(table, predicate.column);

        if (predicate.operation == Operator::IsNull) {
            return column.nullFraction;
        }

        if (predicate.operation == Operator::Equal) {
            if (!predicate.value.has_value()) {
                return 0.0;
            }

            const double value = *predicate.value;

            auto mcv = column.mostCommonValues.find(value);

            if (mcv != column.mostCommonValues.end()) {
                return (1.0 - column.nullFraction) *
                    mcv->second;
            }

            if (column.distinctCount == 0) {
                return 0.0;
            }

            return (1.0 - column.nullFraction) /
                column.distinctCount;
        }

        if (predicate.operation == Operator::NotEqual) {
            return std::max(
                0.0,
                1.0 - column.nullFraction -
                selectivity(
                    table,
                    Predicate{
                        predicate.column,
                        Operator::Equal,
                        predicate.value
                    }
                )
            );
        }

        if (!predicate.value.has_value()) {
            throw StatisticsException(
                "Range comparison requires a value."
            );
        }

        if (column.histogram.empty()) {
            return 0.333333;
        }

        const double value = *predicate.value;

        const auto position = std::lower_bound(
            column.histogram.begin(),
            column.histogram.end(),
            value
        );

        const double fraction =
            static_cast<double>(
                position - column.histogram.begin()
            ) / column.histogram.size();

        if (predicate.operation == Operator::Less ||
            predicate.operation == Operator::LessEqual) {

            return fraction * (1.0 - column.nullFraction);
        }

        return (1.0 - fraction) *
            (1.0 - column.nullFraction);
    }

    Estimate estimate(
        const Table& table,
        const std::vector<Predicate>& predicates
    ) const {
        const auto& statistics = table.statistics();

        double combinedSelectivity = 1.0;

        // Multiplication assumes predicate independence.
        for (const auto& predicate : predicates) {
            combinedSelectivity *=
                selectivity(table, predicate);
        }

        combinedSelectivity = std::clamp(
            combinedSelectivity,
            0.0,
            1.0
        );

        Estimate result;

        result.selectivity = combinedSelectivity;

        result.estimatedRows =
            statistics.rowCount * combinedSelectivity;

        result.actualRows = static_cast<std::size_t>(
            std::count_if(
                table.rows().begin(),
                table.rows().end(),
                [&](const Row& row) {
                    return std::all_of(
                        predicates.begin(),
                        predicates.end(),
                        [&](const Predicate& predicate) {
                            return PredicateEvaluator::evaluate(
                                row,
                                predicate
                            );
                        }
                    );
                }
            )
        );

        result.cost =
            statistics.pageCount +
            result.estimatedRows * 0.01;

        return result;
    }

    static double qError(const Estimate& estimate) {
        const double estimated =
            std::max(estimate.estimatedRows, 1.0);

        const double actual =
            std::max(
                static_cast<double>(estimate.actualRows),
                1.0
            );

        return std::max(
            estimated / actual,
            actual / estimated
        );
    }
};

// ---------------------------------------------------------
// 8. Extended statistics
// ---------------------------------------------------------

struct ExtendedStatistics {
    std::size_t jointDistinctCount = 0;
    std::unordered_map<std::string, double> dependencies;
};

ExtendedStatistics analyzeDependencies(const Table& table) {
    std::map<std::string, std::set<std::string>> mapping;
    std::set<std::pair<std::string, std::string>> combinations;

    for (const auto& row : table.rows()) {
        mapping[row.region].insert(row.category);

        combinations.insert({
            row.region,
            row.category
        });
    }

    std::size_t deterministic = 0;

    for (const auto& [key, values] : mapping) {
        if (values.size() == 1) {
            ++deterministic;
        }
    }

    ExtendedStatistics result;

    result.jointDistinctCount = combinations.size();

    result.dependencies["region->category"] =
        mapping.empty()
        ? 0.0
        : static_cast<double>(deterministic) /
            mapping.size();

    return result;
}

// ---------------------------------------------------------
// 9. Join estimation
// ---------------------------------------------------------

double estimateJoin(
    const Table& left,
    const Table& right,
    const std::string& leftColumn,
    const std::string& rightColumn
) {
    const auto& leftStats = left.statistics();
    const auto& rightStats = right.statistics();

    const auto leftIterator =
        leftStats.columns.find(leftColumn);

    const auto rightIterator =
        rightStats.columns.find(rightColumn);

    if (leftIterator == leftStats.columns.end() ||
        rightIterator == rightStats.columns.end()) {
        throw StatisticsException(
            "Join column statistics are unavailable."
        );
    }

    const std::size_t denominator = std::max(
        {
            leftIterator->second.distinctCount,
            rightIterator->second.distinctCount,
            std::size_t(1)
        }
    );

    return (
        static_cast<double>(leftStats.rowCount) *
        rightStats.rowCount
    ) / denominator;
}

// ---------------------------------------------------------
// 10. Sample workload
// ---------------------------------------------------------

void populate(Table& customers, Table& orders) {
    const std::vector<std::string> regions = {
        "North", "South", "East", "West"
    };

    const std::vector<std::string> categories = {
        "Corporate", "Retail"
    };

    std::mt19937 generator(42);

    std::uniform_int_distribution<int> customerDistribution(
        1, 1000
    );

    std::uniform_real_distribution<double> amountDistribution(
        100.0, 50000.0
    );

    for (int id = 1; id <= 1000; ++id) {
        const int regionIndex = (id - 1) % 4;

        const std::string region = regions[regionIndex];

        const std::string category =
            region == "North" || region == "West"
            ? categories[0]
            : categories[1];

        customers.insert(Row{
            id,
            region,
            category,
            static_cast<double>((id % 4 + 1) * 10000),
            id % 10 == 0 ? std::nullopt : std::optional<double>(id % 100)
        });
    }

    for (int id = 1; id <= 5000; ++id) {
        orders.insert(Row{
            id,
            regions[(id - 1) % 4],
            categories[(id - 1) % 2],
            amountDistribution(generator),
            std::nullopt
        });
    }

    // Orders are independently stored in this demonstration.
    // Customer foreign-key validation belongs to the relational layer.
    (void)customerDistribution;
}

// ---------------------------------------------------------
// 11. Reporting
// ---------------------------------------------------------

void printEstimate(
    const std::string& label,
    const Estimate& estimate
) {
    std::cout << "\n" << label << "\n";

    std::cout << "Estimated rows: "
              << std::fixed << std::setprecision(2)
              << estimate.estimatedRows << "\n";

    std::cout << "Actual rows: "
              << estimate.actualRows << "\n";

    std::cout << "Selectivity: "
              << estimate.selectivity << "\n";

    std::cout << "Q-error: "
              << QueryPlanner::qError(estimate) << "\n";

    std::cout << "Estimated cost: "
              << estimate.cost << "\n";
}

// ---------------------------------------------------------
// 12. Main
// ---------------------------------------------------------

int main() {
    try {
        std::cout
            << "POSTGRESQL STATISTICS AND CARDINALITY ENGINE\n"
            << "================================================\n";

        Table customers("customers");
        Table orders("orders");

        populate(customers, orders);

        StatisticsCollector collector(20);
        QueryPlanner planner;

        // Analysis is mandatory before statistics-based estimation.
        try {
            planner.estimate(
                customers,
                {}
            );
        } catch (const StatisticsException& error) {
            std::cout << "\nExpected failure: "
                      << error.what() << "\n";
        }

        collector.analyze(customers);
        collector.analyze(orders);

        std::cout << "\nANALYZE completed.\n";

        const Estimate amountEstimate = planner.estimate(
            orders,
            {
                Predicate{
                    "amount",
                    Operator::Greater,
                    25000.0
                }
            }
        );

        printEstimate(
            "ORDER AMOUNT ESTIMATION",
            amountEstimate
        );

        const Estimate combinedEstimate = planner.estimate(
            customers,
            {
                Predicate{
                    "optional_score",
                    Operator::Greater,
                    50.0
                }
            }
        );

        printEstimate(
            "OPTIONAL SCORE ESTIMATION",
            combinedEstimate
        );

        const ExtendedStatistics extended =
            analyzeDependencies(customers);

        std::cout << "\nEXTENDED STATISTICS\n";

        std::cout << "Joint distinct combinations: "
                  << extended.jointDistinctCount << "\n";

        std::cout << "Dependency strength: "
                  << extended.dependencies.at(
                      "region->category"
                  ) << "\n";

        const double joinEstimate = estimateJoin(
            customers,
            orders,
            "amount",
            "amount"
        );

        std::cout << "\nIllustrative numeric join estimate: "
                  << joinEstimate << "\n";

        // Modify the data after ANALYZE.
        customers.insert(Row{
            1001,
            "North",
            "Corporate",
            50000.0,
            90.0
        });

        if (customers.state() == StatisticsState::Stale) {
            std::cout << "\nStatistics invalidated by insertion.\n";
        }

        try {
            planner.estimate(
                customers,
                {}
            );
        } catch (const StatisticsException& error) {
            std::cout << "Expected stale-statistics failure: "
                      << error.what() << "\n";
        }

        collector.analyze(customers);

        std::cout << "Statistics refreshed successfully.\n";

        if (customers.state() != StatisticsState::Current) {
            throw StatisticsException(
                "Statistics refresh validation failed."
            );
        }

        std::cout << "\nAll checks passed.\n";

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: "
                  << error.what() << "\n";

        return 1;
    }

    return 0;
}
