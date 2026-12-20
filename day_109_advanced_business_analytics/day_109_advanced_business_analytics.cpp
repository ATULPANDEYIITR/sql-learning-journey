/*
 * Advanced Business Analytics
 * Day 109 of the SQL learning journey.
 * C++17 standalone demonstration of the day's reporting and validation ideas.
 * Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_advanced_business_analytics.cpp -o day_demo
 * Run: ./day_demo
 */
#include <algorithm>
#include <cmath>
#include <iomanip>
#include <functional>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>
using namespace std;

struct Order {
    int id, customerId;
    string date, region, channel, product;
    int quantity;
    double unitPrice, unitCost;
    double revenue() const { return quantity * unitPrice; }
    double profit() const { return quantity * (unitPrice - unitCost); }
};

const int DAY = 109;
const string TOPIC = "Advanced Business Analytics";
const string MODE = "business";
const string SQL_EXAMPLE = "WITH customer_metrics AS (SELECT customer_id, COUNT(*) AS order_count, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, MAX(order_date) AS last_order_date, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, order_count, ROUND(revenue, 2) AS lifetime_revenue, ROUND(gross_profit, 2) AS gross_profit, ROUND(100.0 * gross_profit / NULLIF(revenue, 0), 2) AS gross_margin_pct, last_order_date, recency_days, CASE WHEN order_count > 1 THEN 'Repeat' ELSE 'One-time' END AS purchase_segment, CASE WHEN recency_days > 14 THEN 'At risk' ELSE 'Recently active' END AS activity_status FROM customer_metrics ORDER BY lifetime_revenue DESC;";

vector<Order> orders = {
    {1, 101, "2026-01-01", "North", "Online", "Laptop", 1, 1200.0, 800.0},
    {2, 102, "2026-01-01", "South", "Store", "Mouse", 2, 25.0, 10.0},
    {3, 103, "2026-01-02", "East", "Online", "Keyboard", 1, 75.0, 40.0},
    {4, 101, "2026-01-03", "North", "Online", "Monitor", 1, 300.0, 180.0},
    {5, 104, "2026-01-04", "West", "Partner", "Laptop", 1, 1100.0, 760.0},
    {6, 102, "2026-01-05", "South", "Store", "Keyboard", 2, 70.0, 35.0},
    {7, 105, "2026-01-06", "East", "Online", "Mouse", 3, 24.0, 9.0},
    {8, 103, "2026-01-07", "East", "Online", "Monitor", 1, 320.0, 190.0},
    {9, 106, "2026-01-08", "West", "Partner", "Laptop", 1, 1150.0, 790.0},
    {10, 101, "2026-01-09", "North", "Online", "Mouse", 4, 22.0, 8.0},
    {11, 104, "2026-01-10", "West", "Partner", "Monitor", 1, 310.0, 185.0},
    {12, 105, "2026-01-12", "East", "Online", "Laptop", 1, 1250.0, 820.0},
    {13, 106, "2026-01-13", "West", "Partner", "Keyboard", 1, 80.0, 42.0},
    {14, 102, "2026-01-15", "South", "Store", "Monitor", 1, 290.0, 175.0}
};

double round2(double value) { return round(value * 100.0) / 100.0; }

void validate(const vector<Order>& data) {
    set<int> ids;
    for (const auto& order : data) {
        if (order.id <= 0 || !ids.insert(order.id).second)
            throw runtime_error("Order IDs must be positive and unique.");
        if (order.customerId <= 0 || order.quantity <= 0)
            throw runtime_error("Customer ID and quantity must be positive.");
        if (order.unitPrice < 0 || order.unitCost < 0 ||
            !isfinite(order.unitPrice) || !isfinite(order.unitCost))
            throw runtime_error("Prices and costs must be finite and non-negative.");
        if (order.date.size() != 10 || order.date[4] != '-' || order.date[7] != '-')
            throw runtime_error("Dates must use YYYY-MM-DD.");
    }
}

void header(const string& text) {
    cout << "\n" << string(82, '=') << "\n" << text << "\n" << string(82, '=') << "\n";
}

map<string, vector<Order>> group(const vector<Order>& data, function<string(const Order&)> key) {
    map<string, vector<Order>> result;
    for (const auto& item : data) result[key(item)].push_back(item);
    return result;
}

void timeSeries() {
    map<string, double> daily;
    for (const auto& item : orders) daily[item.date] += item.revenue();
    vector<pair<string, double>> values(daily.begin(), daily.end());
    header("TIME SERIES: DAILY REVENUE AND THREE-OBSERVATION MOVING AVERAGE");
    cout << left << setw(15) << "Date" << setw(15) << "Revenue" << "Rolling average\n";
    for (size_t i = 0; i < values.size(); ++i) {
        double sum = 0;
        size_t start = (i > 1 ? i - 2 : 0);
        for (size_t j = start; j <= i; ++j) sum += values[j].second;
        cout << left << setw(15) << values[i].first << setw(15) << fixed << setprecision(2)
             << round2(values[i].second) << round2(sum / (i - start + 1)) << "\n";
    }
}

void customerMetrics() {
    struct Metric { int count = 0; double sales = 0, grossProfit = 0; string lastDate; };
    map<int, Metric> metrics;
    for (const auto& item : orders) {
        auto& m = metrics[item.customerId];
        ++m.count; m.sales += item.revenue(); m.grossProfit += item.profit();
        if (item.date > m.lastDate) m.lastDate = item.date;
    }
    header("BUSINESS ANALYTICS: CUSTOMER VALUE AND PROFITABILITY");
    for (const auto& [id, m] : metrics) {
        cout << "Customer " << id << ": orders=" << m.count
             << ", revenue=" << round2(m.sales)
             << ", gross_profit=" << round2(m.grossProfit)
             << ", margin_pct=" << (m.sales ? round2(100 * m.grossProfit / m.sales) : 0)
             << ", last_order=" << m.lastDate << "\n";
    }
}

void featureTable() {
    struct Feature { int frequency = 0; double monetary = 0, profit = 0; };
    map<int, Feature> features;
    for (const auto& item : orders) {
        auto& f = features[item.customerId];
        ++f.frequency; f.monetary += item.revenue(); f.profit += item.profit();
    }
    header("DATA SCIENCE: CUSTOMER FEATURE MATRIX");
    for (const auto& [id, f] : features)
        cout << id << " | frequency=" << f.frequency << " | monetary=" << round2(f.monetary)
             << " | average_order_value=" << round2(f.monetary / f.frequency)
             << " | gross_profit=" << round2(f.profit) << "\n";
}

void integration() {
    header("SQL + APPLICATION INTEGRATION");
    cout << "Use a driver parameter, not string concatenation.\n";
    cout << "Query: SELECT order_id, order_date, quantity * unit_price AS revenue "
            "FROM orders WHERE region = $1 ORDER BY order_date;\n";
    cout << "Bound parameter: North\n";
    int matches = count_if(orders.begin(), orders.end(), [](const Order& o) { return o.region == "North"; });
    cout << "Demo rows returned: " << matches << "\n";
}

void apiAndSecurity() {
    header("API INPUT VALIDATION AND LEAST-PRIVILEGE CHECK");
    const string role = "report_reader", permission = "sales:read";
    const map<string, set<string>> grants = {
        {"report_reader", {"sales:read"}},
        {"etl_writer", {"sales:read", "sales:write"}}
    };
    auto it = grants.find(role);
    if (it == grants.end() || !it->second.count(permission))
        throw runtime_error("Permission denied.");
    cout << "Role " << role << " is allowed to " << permission << ".\n";
    cout << "Validate page size, offset and filter values before executing bound SQL.\n";
}

void backupManifest() {
    double total = 0;
    set<int> customers;
    for (const auto& item : orders) { total += item.revenue(); customers.insert(item.customerId); }
    header("BACKUP CONTROL TOTALS");
    cout << "rows=" << orders.size() << ", customers=" << customers.size()
         << ", revenue_control_total=" << round2(total) << "\n";
    cout << "A backup is proven only after a restore test and control-total comparison.\n";
}

void warehouse() {
    map<pair<string, string>, tuple<int, int, double, double>> facts;
    for (const auto& item : orders) {
        auto& f = facts[{item.region, item.product}];
        ++get<0>(f); get<1>(f) += item.quantity; get<2>(f) += item.revenue(); get<3>(f) += item.profit();
    }
    header("WAREHOUSE: REGION AND PRODUCT AGGREGATES");
    for (const auto& [key, f] : facts)
        cout << key.first << " | " << key.second << " | fact_rows=" << get<0>(f)
             << " | units=" << get<1>(f) << " | revenue=" << round2(get<2>(f))
             << " | profit=" << round2(get<3>(f)) << "\n";
}

void etl() {
    map<int, Order> deduplicated;
    for (const auto& item : orders) deduplicated[item.id] = item;
    deduplicated[orders.front().id] = orders.front();
    header("ETL: IDEMPOTENT DEDUPLICATION");
    cout << "Staged records=" << orders.size() + 1
         << ", unique business keys=" << deduplicated.size() << "\n";
    cout << "Use a stable business key and an upsert inside a transaction.\n";
}

void advanced() {
    map<string, double> totals;
    for (const auto& item : orders) totals[item.product] += item.revenue();
    vector<pair<string, double>> ranked(totals.begin(), totals.end());
    sort(ranked.begin(), ranked.end(), [](const auto& a, const auto& b) { return a.second > b.second; });
    header("EXTREME SQL: PRODUCT RANKING");
    int rank = 0;
    for (const auto& [product, value] : ranked)
        cout << ++rank << " | " << product << " | " << round2(value) << "\n";
}

void capstone() {
    timeSeries(); customerMetrics(); warehouse(); backupManifest();
    header("CAPSTONE CONTROL CHECKS");
    cout << "Unique IDs, positive quantities and non-negative prices/costs: PASS\n";
    cout << "Operational checklist: privileges, backup restore test, query-plan evidence, metric definitions.\n";
}

int main() {
    try {
        validate(orders);
        cout << "Day " << DAY << " | " << TOPIC << "\n";
        cout << "PostgreSQL example:\n" << SQL_EXAMPLE << "\n";
        if (MODE == "time-series") timeSeries();
        else if (MODE == "business") customerMetrics();
        else if (MODE == "data-science") featureTable();
        else if (MODE == "integration" || MODE == "pandas") integration();
        else if (MODE == "api" || MODE == "security" || MODE == "injection") apiAndSecurity();
        else if (MODE == "backup") backupManifest();
        else if (MODE == "warehouse") warehouse();
        else if (MODE == "etl") etl();
        else if (MODE == "advanced") advanced();
        else if (MODE == "capstone") capstone();
        else throw runtime_error("Unknown report mode.");
    } catch (const exception& error) {
        cerr << "Execution failed: " << error.what() << "\n";
        return 1;
    }
    return 0;
}
