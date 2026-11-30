#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

enum class AccessMethod {
    SequentialScan,
    IndexScan,
    IndexOnlyScan,
    BitmapScan
};

enum class JoinMethod {
    None,
    NestedLoop,
    HashJoin,
    MergeJoin
};

enum class Severity {
    Info,
    Warning,
    High,
    Critical
};

enum class CheckState {
    Passed,
    Failed,
    Pending
};

struct PlanNode {
    string nodeName;
    AccessMethod accessMethod;
    JoinMethod joinMethod;
    double estimatedRows;
    double actualRows;
    double estimatedCost;
    double actualTimeMs;
    long long sharedBufferHits;
    long long sharedBufferReads;
    bool diskSpill;
    vector<PlanNode> children;
};

struct Query {
    int id;
    string name;
    string sql;
    double executionTimeMs;
    long long rowsReturned;
    PlanNode plan;
};

struct Finding {
    Severity severity;
    string category;
    string description;
    string recommendation;
};

struct BranchPolicy {
    bool protectedBranch = true;
    bool requireIndexForLargeTables = true;
    bool requireFreshStatistics = true;
    double maximumExecutionTimeMs = 1000.0;
    double maximumEstimationRatio = 10.0;
};

struct EvaluationResult {
    bool acceptable;
    vector<Finding> findings;
};

string toString(Severity severity) {
    switch (severity) {
        case Severity::Info: return "INFO";
        case Severity::Warning: return "WARNING";
        case Severity::High: return "HIGH";
        case Severity::Critical: return "CRITICAL";
    }

    return "UNKNOWN";
}

string toString(AccessMethod method) {
    switch (method) {
        case AccessMethod::SequentialScan: return "Sequential Scan";
        case AccessMethod::IndexScan: return "Index Scan";
        case AccessMethod::IndexOnlyScan: return "Index Only Scan";
        case AccessMethod::BitmapScan: return "Bitmap Scan";
    }

    return "Unknown";
}

class QueryPlanAnalyzer {
private:
    BranchPolicy policy;
    vector<Finding> findings;

    void add(
        Severity severity,
        const string& category,
        const string& description,
        const string& recommendation
    ) {
        findings.push_back({
            severity,
            category,
            description,
            recommendation
        });
    }

    void analyzeNode(const PlanNode& node) {
        if (
            !isfinite(node.estimatedRows) ||
            !isfinite(node.actualRows) ||
            !isfinite(node.estimatedCost) ||
            !isfinite(node.actualTimeMs) ||
            node.estimatedRows < 0 ||
            node.actualRows < 0 ||
            node.estimatedCost < 0 ||
            node.actualTimeMs < 0 ||
            node.sharedBufferHits < 0 ||
            node.sharedBufferReads < 0
        ) {
            throw invalid_argument("Invalid plan measurements.");
        }

        if (
            policy.requireIndexForLargeTables &&
            node.accessMethod == AccessMethod::SequentialScan &&
            node.actualRows > 10000
        ) {
            add(
                Severity::High,
                "SEQUENTIAL SCAN",
                "A large table is accessed sequentially.",
                "Evaluate selective indexes and predicate selectivity."
            );
        }

        if (
            node.estimatedRows > 0 &&
            node.actualRows >
                node.estimatedRows * policy.maximumEstimationRatio
        ) {
            add(
                Severity::Critical,
                "CARDINALITY ESTIMATION",
                "Actual rows greatly exceed estimated rows.",
                "Refresh statistics and investigate data distribution."
            );
        }

        if (
            node.estimatedRows > 0 &&
            node.actualRows * policy.maximumEstimationRatio <
                node.estimatedRows
        ) {
            add(
                Severity::Warning,
                "OVERESTIMATION",
                "Planner estimates substantially more rows than observed.",
                "Inspect statistics and predicate selectivity."
            );
        }

        if (
            node.joinMethod == JoinMethod::NestedLoop &&
            node.actualRows > 100000
        ) {
            add(
                Severity::High,
                "NESTED LOOP",
                "A nested-loop join processes a large number of rows.",
                "Inspect inner-side indexes and alternative join strategies."
            );
        }

        if (node.diskSpill) {
            add(
                Severity::High,
                "DISK SPILL",
                "An execution operation spills intermediate data to disk.",
                "Inspect sort/hash volume and available query memory."
            );
        }

        if (
            node.sharedBufferReads >
            node.sharedBufferHits * 2 &&
            node.sharedBufferReads > 1000
        ) {
            add(
                Severity::High,
                "BUFFER READS",
                "Physical buffer reads are high relative to cache hits.",
                "Investigate working-set size, cache behavior and I/O."
            );
        }

        for (const auto& child : node.children) {
            analyzeNode(child);
        }
    }

public:
    explicit QueryPlanAnalyzer(BranchPolicy configuration)
        : policy(configuration) {}

    EvaluationResult evaluate(const Query& query) {
        findings.clear();

        if (query.id <= 0 || query.name.empty() || query.sql.empty()) {
            throw invalid_argument("Invalid query definition.");
        }

        if (
            !isfinite(query.executionTimeMs) ||
            query.executionTimeMs < 0 ||
            query.rowsReturned < 0
        ) {
            throw invalid_argument("Invalid query execution metrics.");
        }

        if (
            query.executionTimeMs >
            policy.maximumExecutionTimeMs
        ) {
            add(
                Severity::Critical,
                "LATENCY",
                "Query exceeds the configured execution-time limit.",
                "Inspect plan shape, I/O, locks and expensive operators."
            );
        }

        analyzeNode(query.plan);

        if (findings.empty()) {
            add(
                Severity::Info,
                "PLAN REVIEW",
                "No configured performance issue was detected.",
                "Continue monitoring production workload measurements."
            );
        }

        bool acceptable = true;

        for (const auto& finding : findings) {
            if (
                finding.severity == Severity::Critical ||
                (
                    policy.protectedBranch &&
                    finding.severity == Severity::High
                )
            ) {
                acceptable = false;
            }
        }

        return {acceptable, findings};
    }
};

class StatisticsCatalog {
private:
    struct TableStatistics {
        long long estimatedRows;
        long long actualRows;
        double lastAnalyzedHours;
        bool analyzed;
    };

    unordered_map<string, TableStatistics> tables;

public:
    void registerTable(
        const string& name,
        long long estimatedRows,
        long long actualRows,
        double hoursSinceAnalysis
    ) {
        if (
            name.empty() ||
            estimatedRows < 0 ||
            actualRows < 0 ||
            hoursSinceAnalysis < 0
        ) {
            throw invalid_argument("Invalid table statistics.");
        }

        tables[name] = {
            estimatedRows,
            actualRows,
            hoursSinceAnalysis,
            true
        };
    }

    bool requiresAnalysis(
        const string& name,
        double maximumAgeHours
    ) const {
        if (maximumAgeHours < 0) {
            throw invalid_argument("Invalid statistics age.");
        }

        auto it = tables.find(name);

        if (it == tables.end()) {
            throw out_of_range("Unknown table: " + name);
        }

        const auto& stats = it->second;

        if (!stats.analyzed) {
            return true;
        }

        double changeRatio =
            stats.estimatedRows == 0
                ? (stats.actualRows > 0 ? 1.0 : 0.0)
                : abs(
                    static_cast<double>(
                        stats.actualRows - stats.estimatedRows
                    )
                ) / stats.estimatedRows;

        return stats.lastAnalyzedHours > maximumAgeHours ||
               changeRatio > 0.20;
    }
};

class QueryWorkload {
private:
    map<string, vector<double>> measurements;

public:
    void addMeasurement(
        const string& fingerprint,
        double durationMs
    ) {
        if (
            fingerprint.empty() ||
            !isfinite(durationMs) ||
            durationMs < 0
        ) {
            throw invalid_argument("Invalid workload measurement.");
        }

        measurements[fingerprint].push_back(durationMs);
    }

    double average(const string& fingerprint) const {
        auto it = measurements.find(fingerprint);

        if (it == measurements.end() || it->second.empty()) {
            throw out_of_range("Workload fingerprint not found.");
        }

        const auto& values = it->second;

        return accumulate(
            values.begin(),
            values.end(),
            0.0
        ) / values.size();
    }

    double percentile(
        const string& fingerprint,
        double percentileValue
    ) const {
        if (percentileValue < 0 || percentileValue > 100) {
            throw invalid_argument("Invalid percentile.");
        }

        auto it = measurements.find(fingerprint);

        if (it == measurements.end() || it->second.empty()) {
            throw out_of_range("Workload fingerprint not found.");
        }

        auto values = it->second;

        sort(values.begin(), values.end());

        size_t index = static_cast<size_t>(
            ceil(percentileValue / 100.0 * values.size())
        );

        index = max<size_t>(1, index) - 1;

        return values[index];
    }

    size_t queryCount() const {
        size_t count = 0;

        for (const auto& [fingerprint, values] : measurements) {
            count += values.size();
        }

        return count;
    }
};

class QueryTuningEngine {
private:
    QueryPlanAnalyzer analyzer;
    StatisticsCatalog statistics;
    QueryWorkload workload;

public:
    explicit QueryTuningEngine(BranchPolicy policy)
        : analyzer(policy) {}

    void registerTable(
        const string& name,
        long long estimatedRows,
        long long actualRows,
        double ageHours
    ) {
        statistics.registerTable(
            name,
            estimatedRows,
            actualRows,
            ageHours
        );
    }

    void recordQuery(
        const string& fingerprint,
        double durationMs
    ) {
        workload.addMeasurement(fingerprint, durationMs);
    }

    void inspect(const Query& query) {
        cout << "\n====================================\n";
        cout << "QUERY: " << query.name << '\n';
        cout << "====================================\n";

        cout << "Execution time: "
             << query.executionTimeMs << " ms\n";

        cout << "Returned rows: "
             << query.rowsReturned << '\n';

        cout << "Root access method: "
             << toString(query.plan.accessMethod) << '\n';

        auto result = analyzer.evaluate(query);

        cout << "Performance evaluation: "
             << (result.acceptable ? "ACCEPTABLE" : "BLOCKED")
             << '\n';

        for (const auto& finding : result.findings) {
            cout << "\n[" << toString(finding.severity) << "] "
                 << finding.category << '\n';

            cout << finding.description << '\n';
            cout << "Action: " << finding.recommendation << '\n';
        }
    }

    void inspectStatistics(const string& table) const {
        cout << "\nSTATISTICS: " << table << '\n';

        if (statistics.requiresAnalysis(table, 24.0)) {
            cout << "ANALYZE recommended.\n";
        } else {
            cout << "Statistics are within configured thresholds.\n";
        }
    }

    void workloadReport(const string& fingerprint) const {
        cout << "\nWORKLOAD REPORT: " << fingerprint << '\n';

        cout << "Average: "
             << workload.average(fingerprint) << " ms\n";

        cout << "P95: "
             << workload.percentile(fingerprint, 95) << " ms\n";

        cout << "Total recorded executions: "
             << workload.queryCount() << '\n';
    }
};

int main() {
    try {
        cout << fixed << setprecision(3);

        BranchPolicy policy;
        policy.protectedBranch = true;
        policy.requireIndexForLargeTables = true;
        policy.maximumExecutionTimeMs = 1000;
        policy.maximumEstimationRatio = 10;

        QueryTuningEngine engine(policy);

        engine.registerTable(
            "orders",
            1000,
            250000,
            48
        );

        engine.registerTable(
            "customers",
            50000,
            52000,
            2
        );

        PlanNode ordersScan{
            "orders",
            AccessMethod::SequentialScan,
            JoinMethod::None,
            1000,
            250000,
            15000,
            1200,
            2000,
            15000,
            false,
            {}
        };

        PlanNode nestedLoop{
            "customer_order_join",
            AccessMethod::IndexScan,
            JoinMethod::NestedLoop,
            500,
            150000,
            5000,
            800,
            12000,
            9000,
            false,
            {
                ordersScan
            }
        };

        PlanNode root{
            "regional_revenue",
            AccessMethod::SequentialScan,
            JoinMethod::HashJoin,
            500,
            150000,
            18000,
            1450,
            10000,
            18000,
            true,
            {
                nestedLoop
            }
        };

        Query query{
            1,
            "Regional Revenue Aggregation",
            "SELECT region, SUM(total_amount) FROM orders JOIN customers ...",
            1450,
            150000,
            root
        };

        engine.inspect(query);

        engine.inspectStatistics("orders");
        engine.inspectStatistics("customers");

        engine.recordQuery("regional_revenue", 1450);
        engine.recordQuery("regional_revenue", 1200);
        engine.recordQuery("regional_revenue", 980);
        engine.recordQuery("regional_revenue", 1600);
        engine.recordQuery("regional_revenue", 1100);

        engine.workloadReport("regional_revenue");

        cout << "\nADVANCED QUERY TUNING ENGINE COMPLETED\n";

        return 0;

    } catch (const exception& error) {
        cerr << "Execution failure: "
             << error.what() << '\n';

        return 1;
    }
}
