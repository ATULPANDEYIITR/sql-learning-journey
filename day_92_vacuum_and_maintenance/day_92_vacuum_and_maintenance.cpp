#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * PostgreSQL VACUUM and Maintenance Engine
 *
 * C++17 implementation of:
 * - MVCC transaction management
 * - Tuple version chains
 * - Dead tuple identification
 * - Visibility horizons
 * - Standard VACUUM
 * - VACUUM FREEZE
 * - ANALYZE statistics
 * - Autovacuum threshold evaluation
 *
 * Build:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic vacuum.cpp -o vacuum
 */

enum class TransactionStatus {
    Active,
    Committed,
    Aborted
};

enum class MaintenanceMode {
    Vacuum,
    Analyze,
    VacuumAnalyze,
    Freeze
};

struct Transaction {
    std::uint64_t xid;
    TransactionStatus status = TransactionStatus::Active;
};

struct TupleVersion {
    std::uint64_t id;
    std::string key;
    double value;
    std::uint64_t xmin;
    std::optional<std::uint64_t> xmax;
    bool frozen = false;
};

struct TableStatistics {
    std::size_t liveTuples = 0;
    std::size_t deadTuples = 0;
    std::size_t modifications = 0;
    std::size_t frozenTuples = 0;
    double average = 0.0;
    std::size_t distinctValues = 0;
};

struct VacuumReport {
    std::string table;
    std::size_t scanned = 0;
    std::size_t removed = 0;
    std::size_t retainedDead = 0;
    std::size_t frozen = 0;
};

struct PolicyDecision {
    bool vacuumDue = false;
    bool analyzeDue = false;
    double vacuumThreshold = 0.0;
    double analyzeThreshold = 0.0;
};

class MaintenanceException : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class TransactionException : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class MVCCDatabase {
private:
    std::uint64_t nextXid_ = 1;
    std::uint64_t nextTupleId_ = 1;

    std::unordered_map<std::uint64_t, Transaction> transactions_;

    std::unordered_map<
        std::string,
        std::vector<TupleVersion>
    > tables_;

    std::unordered_map<std::string, TableStatistics> statistics_;

    static constexpr std::uint64_t FREEZE_AGE = 50;

    void validateActive(const Transaction& tx) const {
        auto it = transactions_.find(tx.xid);

        if (
            it == transactions_.end() ||
            it->second.status != TransactionStatus::Active
        ) {
            throw TransactionException(
                "Transaction is not active"
            );
        }
    }

    bool committed(std::uint64_t xid) const {
        auto it = transactions_.find(xid);

        return it != transactions_.end() &&
            it->second.status == TransactionStatus::Committed;
    }

    bool aborted(std::uint64_t xid) const {
        auto it = transactions_.find(xid);

        return it != transactions_.end() &&
            it->second.status == TransactionStatus::Aborted;
    }

    bool visible(
        const TupleVersion& tuple,
        const Transaction& reader
    ) const {
        if (aborted(tuple.xmin)) {
            return false;
        }

        if (
            tuple.xmin != reader.xid &&
            !committed(tuple.xmin)
        ) {
            return false;
        }

        if (!tuple.xmax.has_value()) {
            return true;
        }

        if (tuple.xmax.value() == reader.xid) {
            return false;
        }

        auto deletion = transactions_.find(tuple.xmax.value());

        // An uncommitted or aborted deletion does not hide the
        // original version from another transaction.
        if (
            deletion == transactions_.end() ||
            deletion->second.status != TransactionStatus::Committed
        ) {
            return true;
        }

        return false;
    }

    std::vector<TupleVersion>& getTable(
        const std::string& name
    ) {
        auto it = tables_.find(name);

        if (it == tables_.end()) {
            throw MaintenanceException("Unknown table: " + name);
        }

        return it->second;
    }

public:
    Transaction begin() {
        Transaction tx{nextXid_++, TransactionStatus::Active};
        transactions_.emplace(tx.xid, tx);

        std::cout << "BEGIN xid=" << tx.xid << '\n';
        return tx;
    }

    void commit(Transaction& tx) {
        validateActive(tx);

        tx.status = TransactionStatus::Committed;
        transactions_.at(tx.xid).status =
            TransactionStatus::Committed;
    }

    void rollback(Transaction& tx) {
        validateActive(tx);

        tx.status = TransactionStatus::Aborted;
        transactions_.at(tx.xid).status =
            TransactionStatus::Aborted;
    }

    void createTable(const std::string& name) {
        if (name.empty()) {
            throw MaintenanceException("Table name is required");
        }

        if (tables_.count(name)) {
            throw MaintenanceException("Table already exists");
        }

        tables_.emplace(name, std::vector<TupleVersion>{});
        statistics_.emplace(name, TableStatistics{});
    }

    void insert(
        const Transaction& tx,
        const std::string& table,
        const std::string& key,
        double value
    ) {
        validateActive(tx);

        if (key.empty()) {
            throw MaintenanceException("Empty keys are prohibited");
        }

        auto& rows = getTable(table);

        for (const auto& row : rows) {
            if (
                row.key == key &&
                !row.xmax.has_value() &&
                committed(row.xmin)
            ) {
                throw MaintenanceException("Duplicate key: " + key);
            }
        }

        rows.push_back(TupleVersion{
            nextTupleId_++,
            key,
            value,
            tx.xid,
            std::nullopt,
            false
        });

        statistics_.at(table).modifications++;
    }

    const TupleVersion* read(
        const Transaction& tx,
        const std::string& table,
        const std::string& key
    ) const {
        validateActive(tx);

        auto it = tables_.find(table);

        if (it == tables_.end()) {
            throw MaintenanceException("Unknown table");
        }

        const auto& rows = it->second;

        for (auto row = rows.rbegin(); row != rows.rend(); ++row) {
            if (row->key == key && visible(*row, tx)) {
                return &(*row);
            }
        }

        return nullptr;
    }

    void update(
        const Transaction& tx,
        const std::string& table,
        const std::string& key,
        double newValue
    ) {
        validateActive(tx);

        const TupleVersion* current = read(tx, table, key);

        if (!current) {
            throw MaintenanceException("Record does not exist");
        }

        const std::uint64_t oldId = current->id;

        auto& rows = getTable(table);

        auto old = std::find_if(
            rows.begin(),
            rows.end(),
            [oldId](const TupleVersion& row) {
                return row.id == oldId;
            }
        );

        if (old == rows.end()) {
            throw MaintenanceException("Tuple version disappeared");
        }

        old->xmax = tx.xid;

        insert(tx, table, key, newValue);
    }

    void erase(
        const Transaction& tx,
        const std::string& table,
        const std::string& key
    ) {
        validateActive(tx);

        const TupleVersion* current = read(tx, table, key);

        if (!current) {
            throw MaintenanceException("Record does not exist");
        }

        const std::uint64_t oldId = current->id;

        auto& rows = getTable(table);

        auto old = std::find_if(
            rows.begin(),
            rows.end(),
            [oldId](const TupleVersion& row) {
                return row.id == oldId;
            }
        );

        if (old == rows.end()) {
            throw MaintenanceException("Tuple version disappeared");
        }

        old->xmax = tx.xid;
        statistics_.at(table).modifications++;
    }

    std::uint64_t oldestActiveXid() const {
        std::uint64_t oldest = nextXid_;

        for (const auto& [xid, tx] : transactions_) {
            if (tx.status == TransactionStatus::Active) {
                oldest = std::min(oldest, xid);
            }
        }

        return oldest;
    }

    VacuumReport vacuum(
        const std::string& table,
        MaintenanceMode mode = MaintenanceMode::Vacuum
    ) {
        auto& rows = getTable(table);

        const std::uint64_t horizon = oldestActiveXid();

        VacuumReport report;
        report.table = table;
        report.scanned = rows.size();

        std::vector<TupleVersion> survivors;
        survivors.reserve(rows.size());

        for (auto& row : rows) {
            if (aborted(row.xmin)) {
                report.removed++;
                continue;
            }

            bool reclaimable = false;

            if (row.xmax.has_value()) {
                const auto deletion = transactions_.find(
                    row.xmax.value()
                );

                reclaimable = (
                    deletion != transactions_.end() &&
                    deletion->second.status ==
                        TransactionStatus::Committed &&
                    row.xmax.value() < horizon
                );
            }

            if (reclaimable) {
                report.removed++;
                continue;
            }

            if (
                mode == MaintenanceMode::Freeze ||
                mode == MaintenanceMode::Vacuum ||
                mode == MaintenanceMode::VacuumAnalyze
            ) {
                if (
                    committed(row.xmin) &&
                    nextXid_ - row.xmin >= FREEZE_AGE &&
                    !row.frozen
                ) {
                    row.frozen = true;
                    report.frozen++;
                }
            }

            if (row.xmax.has_value()) {
                report.retainedDead++;
            }

            survivors.push_back(std::move(row));
        }

        rows.swap(survivors);

        auto& stats = statistics_.at(table);

        stats.liveTuples = std::count_if(
            rows.begin(),
            rows.end(),
            [](const TupleVersion& row) {
                return !row.xmax.has_value();
            }
        );

        stats.deadTuples = std::count_if(
            rows.begin(),
            rows.end(),
            [](const TupleVersion& row) {
                return row.xmax.has_value();
            }
        );

        stats.frozenTuples = std::count_if(
            rows.begin(),
            rows.end(),
            [](const TupleVersion& row) {
                return row.frozen;
            }
        );

        std::cout
            << "\nVACUUM " << table
            << " scanned=" << report.scanned
            << " removed=" << report.removed
            << " retained=" << report.retainedDead
            << " frozen=" << report.frozen
            << '\n';

        return report;
    }

    TableStatistics analyze(const std::string& table) {
        const auto& rows = getTable(table);

        TableStatistics result;

        std::set<double> distinct;
        double total = 0.0;

        for (const auto& row : rows) {
            if (
                row.xmax.has_value() ||
                !committed(row.xmin)
            ) {
                continue;
            }

            result.liveTuples++;
            total += row.value;
            distinct.insert(row.value);
        }

        result.deadTuples = std::count_if(
            rows.begin(),
            rows.end(),
            [](const TupleVersion& row) {
                return row.xmax.has_value();
            }
        );

        result.average = result.liveTuples
            ? total / result.liveTuples
            : 0.0;

        result.distinctValues = distinct.size();

        result.modifications = 0;

        result.frozenTuples = std::count_if(
            rows.begin(),
            rows.end(),
            [](const TupleVersion& row) {
                return row.frozen;
            }
        );

        statistics_[table] = result;

        std::cout
            << "\nANALYZE " << table
            << " live=" << result.liveTuples
            << " dead=" << result.deadTuples
            << " average=" << result.average
            << " distinct=" << result.distinctValues
            << '\n';

        return result;
    }

    TableStatistics getStatistics(
        const std::string& table
    ) const {
        auto it = statistics_.find(table);

        if (it == statistics_.end()) {
            throw MaintenanceException("Unknown table statistics");
        }

        return it->second;
    }

    VacuumReport vacuumAnalyze(const std::string& table) {
        VacuumReport report = vacuum(
            table,
            MaintenanceMode::VacuumAnalyze
        );

        analyze(table);
        return report;
    }
};

class AutovacuumPolicy {
private:
    double vacuumThreshold_;
    double vacuumScaleFactor_;
    double analyzeThreshold_;
    double analyzeScaleFactor_;

public:
    AutovacuumPolicy(
        double vacuumThreshold = 50.0,
        double vacuumScaleFactor = 0.20,
        double analyzeThreshold = 50.0,
        double analyzeScaleFactor = 0.10
    )
        : vacuumThreshold_(vacuumThreshold),
          vacuumScaleFactor_(vacuumScaleFactor),
          analyzeThreshold_(analyzeThreshold),
          analyzeScaleFactor_(analyzeScaleFactor) {

        if (
            vacuumThreshold < 0 ||
            analyzeThreshold < 0 ||
            vacuumScaleFactor < 0 ||
            vacuumScaleFactor > 1 ||
            analyzeScaleFactor < 0 ||
            analyzeScaleFactor > 1
        ) {
            throw std::invalid_argument(
                "Invalid autovacuum configuration"
            );
        }
    }

    PolicyDecision evaluate(
        std::size_t live,
        std::size_t dead,
        std::size_t modifications
    ) const {
        PolicyDecision decision;

        decision.vacuumThreshold =
            vacuumThreshold_ +
            vacuumScaleFactor_ * live;

        decision.analyzeThreshold =
            analyzeThreshold_ +
            analyzeScaleFactor_ * live;

        decision.vacuumDue =
            dead > decision.vacuumThreshold;

        decision.analyzeDue =
            modifications > decision.analyzeThreshold;

        return decision;
    }
};

void printDecision(const PolicyDecision& decision) {
    std::cout
        << "\nAutovacuum policy:\n"
        << "Vacuum threshold: "
        << decision.vacuumThreshold << '\n'
        << "Analyze threshold: "
        << decision.analyzeThreshold << '\n'
        << "VACUUM due: "
        << std::boolalpha << decision.vacuumDue << '\n'
        << "ANALYZE due: "
        << decision.analyzeDue << '\n';
}

int main() {
    try {
        std::cout
            << "=== MVCC and VACUUM Maintenance Engine ===\n";

        MVCCDatabase db;
        db.createTable("transactions");

        Transaction initial = db.begin();

        for (int i = 1; i <= 30; ++i) {
            db.insert(
                initial,
                "transactions",
                "TX-" + std::to_string(i),
                i * 100.0
            );
        }

        db.commit(initial);

        // A long-running reader retains an old visibility horizon.
        Transaction reader = db.begin();

        Transaction writer = db.begin();

        for (int i = 1; i <= 15; ++i) {
            db.update(
                writer,
                "transactions",
                "TX-" + std::to_string(i),
                i * 150.0
            );
        }

        db.commit(writer);

        const TupleVersion* old = db.read(
            reader,
            "transactions",
            "TX-1"
        );

        if (old) {
            std::cout
                << "\nOld snapshot value: "
                << old->value << '\n';
        }

        std::cout << "\nFirst maintenance cycle:\n";

        db.vacuumAnalyze("transactions");

        db.commit(reader);

        std::cout << "\nSecond maintenance cycle:\n";

        db.vacuumAnalyze("transactions");

        // Aborted insertions are reclaimed by VACUUM.
        Transaction aborted = db.begin();

        db.insert(
            aborted,
            "transactions",
            "TX-ABORTED",
            99999.0
        );

        db.rollback(aborted);

        db.vacuum(
            "transactions",
            MaintenanceMode::Freeze
        );

        TableStatistics stats = db.getStatistics(
            "transactions"
        );

        std::cout << "\nCurrent table statistics:\n"
                  << "Live tuples: " << stats.liveTuples << '\n'
                  << "Dead tuples: " << stats.deadTuples << '\n'
                  << "Frozen tuples: " << stats.frozenTuples << '\n'
                  << "Average value: " << stats.average << '\n'
                  << "Distinct values: " << stats.distinctValues
                  << '\n';

        AutovacuumPolicy policy(
            5.0,
            0.20,
            5.0,
            0.10
        );

        PolicyDecision decision = policy.evaluate(
            1000,
            250,
            200
        );

        printDecision(decision);

        try {
            db.commit(aborted);
        } catch (const TransactionException& error) {
            std::cout
                << "\nExpected transaction failure: "
                << error.what() << '\n';
        }

        std::cout << "\nMaintenance simulation completed.\n";

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
