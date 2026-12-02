#include <algorithm>
#include <cassert>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * PostgreSQL MVCC: C++17 concurrency and visibility engine.
 *
 * Implements:
 * - Transaction identifiers
 * - Snapshot construction
 * - Tuple version chains
 * - xmin and xmax semantics
 * - Visibility evaluation
 * - Repeatable Read snapshots
 * - Read Committed snapshots
 * - Commit and rollback
 * - Optimistic write conflict detection
 * - Vacuum horizon
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic mvcc.cpp -o mvcc
 */

enum class Isolation {
    ReadCommitted,
    RepeatableRead
};

enum class TxStatus {
    Active,
    Committed,
    Aborted
};

struct Snapshot {
    std::uint64_t xmin{};
    std::uint64_t xmax{};
    std::uint64_t owner{};
    std::set<std::uint64_t> active;

    bool sees(std::uint64_t xid) const {
        if (xid == owner) return true;
        if (xid < xmin || xid >= xmax) return false;
        return active.find(xid) == active.end();
    }
};

struct Tuple {
    std::string key;
    std::string value;
    std::uint64_t xmin{};
    std::uint64_t xmax{};
    std::uint64_t version{};

    bool deleted() const {
        return xmax != 0;
    }
};

struct Transaction {
    std::uint64_t xid{};
    Isolation isolation{};
    Snapshot snapshot;
    TxStatus status{TxStatus::Active};

    std::map<std::string, std::uint64_t> originalVersions;
    std::set<std::string> writeKeys;
};

class MVCCError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class MVCCDatabase {
private:
    std::uint64_t nextXid = 1;
    std::uint64_t nextVersion = 1;

    std::unordered_map<std::uint64_t, TxStatus> statuses;
    std::map<std::string, std::vector<Tuple>> storage;
    std::map<std::uint64_t, Transaction*> active;

    bool committed(std::uint64_t xid) const {
        if (xid == 0) return true;

        auto it = statuses.find(xid);

        return it != statuses.end() &&
               it->second == TxStatus::Committed;
    }

    Snapshot createSnapshot(std::uint64_t owner) const {
        Snapshot snapshot;
        snapshot.owner = owner;
        snapshot.xmax = nextXid;

        if (active.empty()) {
            snapshot.xmin = nextXid;
        } else {
            snapshot.xmin = active.begin()->first;
        }

        for (const auto& entry : active) {
            snapshot.active.insert(entry.first);
        }

        return snapshot;
    }

    void validate(const Transaction& tx) const {
        if (tx.status != TxStatus::Active) {
            throw MVCCError("Transaction is not active.");
        }
    }

    Snapshot statementSnapshot(const Transaction& tx) const {
        if (tx.isolation == Isolation::ReadCommitted) {
            return createSnapshot(tx.xid);
        }

        return tx.snapshot;
    }

    Tuple* visible(
        const std::string& key,
        const Snapshot& snapshot
    ) {
        auto it = storage.find(key);

        if (it == storage.end()) return nullptr;

        auto& chain = it->second;

        for (auto rit = chain.rbegin(); rit != chain.rend(); ++rit) {
            Tuple& tuple = *rit;

            const bool inserted =
                tuple.xmin == snapshot.owner ||
                (committed(tuple.xmin) && snapshot.sees(tuple.xmin));

            if (!inserted) continue;

            if (tuple.xmax == 0) return &tuple;

            const bool deleted =
                tuple.xmax == snapshot.owner ||
                (committed(tuple.xmax) && snapshot.sees(tuple.xmax));

            if (!deleted) return &tuple;
        }

        return nullptr;
    }

    const Tuple* visible(
        const std::string& key,
        const Snapshot& snapshot
    ) const {
        auto it = storage.find(key);

        if (it == storage.end()) return nullptr;

        const auto& chain = it->second;

        for (auto rit = chain.rbegin(); rit != chain.rend(); ++rit) {
            const Tuple& tuple = *rit;

            const bool inserted =
                tuple.xmin == snapshot.owner ||
                (committed(tuple.xmin) && snapshot.sees(tuple.xmin));

            if (!inserted) continue;

            if (tuple.xmax == 0) return &tuple;

            const bool deleted =
                tuple.xmax == snapshot.owner ||
                (committed(tuple.xmax) && snapshot.sees(tuple.xmax));

            if (!deleted) return &tuple;
        }

        return nullptr;
    }

    void append(
        Transaction& tx,
        const std::string& key,
        const std::string& value
    ) {
        storage[key].push_back({
            key,
            value,
            tx.xid,
            0,
            nextVersion++
        });
    }

public:
    Transaction begin(Isolation isolation) {
        Transaction tx;
        tx.xid = nextXid++;
        tx.isolation = isolation;

        statuses[tx.xid] = TxStatus::Active;
        active[tx.xid] = &tx;

        tx.snapshot = createSnapshot(tx.xid);

        std::cout << "BEGIN xid=" << tx.xid << '\n';

        return tx;
    }

    void insert(
        Transaction& tx,
        const std::string& key,
        const std::string& value
    ) {
        validate(tx);

        if (key.empty()) {
            throw MVCCError("Key cannot be empty.");
        }

        if (visible(key, statementSnapshot(tx))) {
            throw MVCCError("Duplicate key.");
        }

        append(tx, key, value);
        tx.writeKeys.insert(key);
        tx.originalVersions[key] = 0;

        std::cout << "INSERT xid=" << tx.xid
                  << " key=" << key << '\n';
    }

    std::string read(
        Transaction& tx,
        const std::string& key
    ) {
        validate(tx);

        const Snapshot snapshot = statementSnapshot(tx);
        const Tuple* tuple = visible(key, snapshot);

        if (!tuple) {
            std::cout << "READ xid=" << tx.xid
                      << " key=" << key << " NOT FOUND\n";
            return "";
        }

        std::cout << "READ xid=" << tx.xid
                  << " version=" << tuple->version
                  << " xmin=" << tuple->xmin << '\n';

        return tuple->value;
    }

    void update(
        Transaction& tx,
        const std::string& key,
        const std::string& newValue
    ) {
        validate(tx);

        Snapshot snapshot = statementSnapshot(tx);
        Tuple* old = visible(key, snapshot);

        if (!old) {
            throw MVCCError("Tuple does not exist.");
        }

        if (old->xmax != 0) {
            throw MVCCError("Tuple has already been modified.");
        }

        if (old->xmin != tx.xid && !committed(old->xmin)) {
            throw MVCCError("Cannot update an uncommitted tuple.");
        }

        if (tx.originalVersions.find(key) == tx.originalVersions.end()) {
            tx.originalVersions[key] = old->version;
        }

        old->xmax = tx.xid;
        append(tx, key, newValue);

        tx.writeKeys.insert(key);

        std::cout << "UPDATE xid=" << tx.xid
                  << " key=" << key << '\n';
    }

    void erase(Transaction& tx, const std::string& key) {
        validate(tx);

        Tuple* old = visible(key, statementSnapshot(tx));

        if (!old) {
            throw MVCCError("Cannot delete missing tuple.");
        }

        if (old->xmax != 0) {
            throw MVCCError("Tuple already has an updater.");
        }

        if (tx.originalVersions.find(key) == tx.originalVersions.end()) {
            tx.originalVersions[key] = old->version;
        }

        old->xmax = tx.xid;
        tx.writeKeys.insert(key);

        std::cout << "DELETE xid=" << tx.xid
                  << " key=" << key << '\n';
    }

    void commit(Transaction& tx) {
        validate(tx);

        for (const auto& key : tx.writeKeys) {
            const auto original = tx.originalVersions.at(key);

            if (original == 0) continue;

            auto it = storage.find(key);

            if (it == storage.end()) {
                abort(tx);
                throw MVCCError("Write conflict: tuple disappeared.");
            }

            auto version = std::find_if(
                it->second.begin(),
                it->second.end(),
                [original](const Tuple& tuple) {
                    return tuple.version == original;
                }
            );

            if (
                version == it->second.end() ||
                version->xmax != tx.xid
            ) {
                abort(tx);
                throw MVCCError("Write conflict detected.");
            }
        }

        tx.status = TxStatus::Committed;
        statuses[tx.xid] = TxStatus::Committed;
        active.erase(tx.xid);

        std::cout << "COMMIT xid=" << tx.xid << '\n';
    }

    void abort(Transaction& tx) {
        validate(tx);

        tx.status = TxStatus::Aborted;
        statuses[tx.xid] = TxStatus::Aborted;
        active.erase(tx.xid);

        std::cout << "ABORT xid=" << tx.xid << '\n';
    }

    std::size_t vacuum() {
        const std::uint64_t horizon = active.empty()
            ? nextXid
            : active.begin()->first;

        std::size_t removed = 0;

        for (auto it = storage.begin(); it != storage.end();) {
            auto& chain = it->second;

            auto newEnd = std::remove_if(
                chain.begin(),
                chain.end(),
                [&](const Tuple& tuple) {
                    const auto xminStatus = statuses.find(tuple.xmin);

                    const bool abortedInsert =
                        xminStatus != statuses.end() &&
                        xminStatus->second == TxStatus::Aborted;

                    auto xmaxStatus = statuses.find(tuple.xmax);

                    const bool committedDelete =
                        tuple.xmax != 0 &&
                        tuple.xmax < horizon &&
                        xmaxStatus != statuses.end() &&
                        xmaxStatus->second == TxStatus::Committed;

                    return abortedInsert || committedDelete;
                }
            );

            removed += static_cast<std::size_t>(
                std::distance(newEnd, chain.end())
            );

            chain.erase(newEnd, chain.end());

            if (chain.empty()) {
                it = storage.erase(it);
            } else {
                ++it;
            }
        }

        std::cout << "VACUUM horizon=" << horizon
                  << " removed=" << removed << '\n';

        return removed;
    }

    void inspect(const std::string& key) const {
        std::cout << "\nTuple chain: " << key << '\n';

        auto it = storage.find(key);

        if (it == storage.end()) {
            std::cout << "No physical versions.\n";
            return;
        }

        for (const auto& tuple : it->second) {
            std::cout
                << "version=" << tuple.version
                << " value=" << tuple.value
                << " xmin=" << tuple.xmin
                << " xmax=" << tuple.xmax
                << '\n';
        }
    }
};

int main() {
    try {
        MVCCDatabase db;

        // Initial committed version.
        Transaction seed = db.begin(Isolation::ReadCommitted);
        db.insert(seed, "account-1", "5000");
        db.commit(seed);

        // Reader captures an old snapshot.
        Transaction reader = db.begin(Isolation::RepeatableRead);

        assert(db.read(reader, "account-1") == "5000");

        // Concurrent writer creates another version.
        Transaction writer = db.begin(Isolation::ReadCommitted);
        db.update(writer, "account-1", "7000");
        db.commit(writer);

        // Old snapshot retains its original view.
        assert(db.read(reader, "account-1") == "5000");
        db.commit(reader);

        // New transaction observes the latest committed tuple.
        Transaction current = db.begin(Isolation::ReadCommitted);
        assert(db.read(current, "account-1") == "7000");
        db.commit(current);

        // Read Committed obtains a fresh snapshot.
        Transaction rc = db.begin(Isolation::ReadCommitted);
        assert(db.read(rc, "account-1") == "7000");

        Transaction secondWriter = db.begin(Isolation::ReadCommitted);
        db.update(secondWriter, "account-1", "9000");
        db.commit(secondWriter);

        assert(db.read(rc, "account-1") == "9000");
        db.commit(rc);

        // Aborted insertion remains physically present until vacuum.
        Transaction failed = db.begin(Isolation::ReadCommitted);
        db.insert(failed, "temporary", "100");
        db.abort(failed);

        Transaction verifier = db.begin(Isolation::ReadCommitted);
        assert(db.read(verifier, "temporary").empty());
        db.commit(verifier);

        // Delete creates an xmax marker.
        Transaction deletion = db.begin(Isolation::ReadCommitted);
        db.erase(deletion, "account-1");
        db.commit(deletion);

        Transaction check = db.begin(Isolation::ReadCommitted);
        assert(db.read(check, "account-1").empty());
        db.commit(check);

        db.inspect("account-1");
        db.inspect("temporary");

        db.vacuum();

        db.inspect("account-1");
        db.inspect("temporary");

        std::cout << "\nAll C++17 MVCC tests passed.\n";
    }
    catch (const std::exception& error) {
        std::cerr << "MVCC ERROR: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
