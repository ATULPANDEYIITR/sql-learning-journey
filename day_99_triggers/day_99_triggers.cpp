#include <algorithm>
#include <chrono>
#include <cmath>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

enum class Operation {
    Insert,
    Update,
    Delete
};

enum class Timing {
    Before,
    After,
    InsteadOf
};

string operationName(Operation operation) {
    switch (operation) {
        case Operation::Insert: return "INSERT";
        case Operation::Update: return "UPDATE";
        case Operation::Delete: return "DELETE";
    }

    throw logic_error("Unknown operation");
}

string timingName(Timing timing) {
    switch (timing) {
        case Timing::Before: return "BEFORE";
        case Timing::After: return "AFTER";
        case Timing::InsteadOf: return "INSTEAD OF";
    }

    throw logic_error("Unknown timing");
}

struct Product {
    int id;
    string name;
    double price;
    int quantity;
};

struct AuditRecord {
    int id;
    string operation;
    optional<Product> oldRecord;
    optional<Product> newRecord;
};

struct TriggerEvent {
    string name;
    string operation;
    string timing;
};

struct Context {
    Operation operation;
    optional<Product> oldRecord;
    optional<Product> newRecord;
    bool redirected = false;
};

using ProductMap = unordered_map<int, Product>;

class TriggerException : public runtime_error {
public:
    explicit TriggerException(const string& message)
        : runtime_error(message) {}
};

class Trigger {
public:
    string name;
    Operation operation;
    Timing timing;
    int priority;

    function<void(Context&)> execute;
    function<bool(const Context&)> condition;

    Trigger(
        string triggerName,
        Operation event,
        Timing triggerTiming,
        int triggerPriority,
        function<void(Context&)> action,
        function<bool(const Context&)> predicate
    )
        : name(move(triggerName)),
          operation(event),
          timing(triggerTiming),
          priority(triggerPriority),
          execute(move(action)),
          condition(move(predicate)) {}
};

class TriggerRegistry {
private:
    vector<Trigger> triggers;
    set<string> names;

public:
    void registerTrigger(Trigger trigger) {
        if (names.count(trigger.name)) {
            throw TriggerException("Duplicate trigger: " + trigger.name);
        }

        if (!trigger.execute || !trigger.condition) {
            throw TriggerException("Invalid trigger callback");
        }

        names.insert(trigger.name);
        triggers.push_back(move(trigger));

        stable_sort(
            triggers.begin(),
            triggers.end(),
            [](const Trigger& a, const Trigger& b) {
                return a.priority < b.priority;
            }
        );
    }

    vector<reference_wrapper<const Trigger>> find(
        Operation operation,
        Timing timing
    ) const {
        vector<reference_wrapper<const Trigger>> result;

        for (const auto& trigger : triggers) {
            if (
                trigger.operation == operation &&
                trigger.timing == timing
            ) {
                result.push_back(cref(trigger));
            }
        }

        return result;
    }
};

class RepositoryDatabase {
private:
    ProductMap products;
    vector<AuditRecord> audit;
    vector<TriggerEvent> events;

    TriggerRegistry registry;

    int nextAuditId = 1;

    void validate(const Product& product) const {
        if (product.id <= 0) {
            throw TriggerException("Product ID must be positive");
        }

        if (product.name.empty() || product.name.size() > 120) {
            throw TriggerException("Invalid product name");
        }

        if (
            !isfinite(product.price) ||
            product.price <= 0
        ) {
            throw TriggerException("Invalid product price");
        }

        if (product.quantity < 0) {
            throw TriggerException("Negative quantity");
        }
    }

    void executeTriggers(Context& context, Timing timing) {
        auto triggers = registry.find(context.operation, timing);

        for (const Trigger& trigger : triggers) {
            if (!trigger.condition(context)) {
                continue;
            }

            trigger.execute(context);

            events.push_back({
                trigger.name,
                operationName(context.operation),
                timingName(timing)
            });
        }
    }

    void configureTriggers() {
        registry.registerTrigger(Trigger(
            "validate_insert",
            Operation::Insert,
            Timing::Before,
            10,
            [this](Context& context) {
                validate(*context.newRecord);

                Product& product = *context.newRecord;

                while (
                    !product.name.empty() &&
                    product.name.front() == ' '
                ) {
                    product.name.erase(product.name.begin());
                }

                while (
                    !product.name.empty() &&
                    product.name.back() == ' '
                ) {
                    product.name.pop_back();
                }

                validate(product);
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "validate_update",
            Operation::Update,
            Timing::Before,
            10,
            [this](Context& context) {
                validate(*context.newRecord);
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "audit_insert",
            Operation::Insert,
            Timing::After,
            100,
            [this](Context& context) {
                audit.push_back({
                    nextAuditId++,
                    "INSERT",
                    nullopt,
                    context.newRecord
                });
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "audit_update",
            Operation::Update,
            Timing::After,
            100,
            [this](Context& context) {
                audit.push_back({
                    nextAuditId++,
                    "UPDATE",
                    context.oldRecord,
                    context.newRecord
                });
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "audit_delete",
            Operation::Delete,
            Timing::After,
            100,
            [this](Context& context) {
                audit.push_back({
                    nextAuditId++,
                    "DELETE",
                    context.oldRecord,
                    nullopt
                });
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "view_insert",
            Operation::Insert,
            Timing::InsteadOf,
            10,
            [this](Context& context) {
                Product product = *context.newRecord;
                validate(product);

                if (products.count(product.id)) {
                    throw TriggerException("Duplicate product ID");
                }

                products.emplace(product.id, product);

                context.newRecord = product;
                context.redirected = true;
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "view_update",
            Operation::Update,
            Timing::InsteadOf,
            10,
            [this](Context& context) {
                int id = context.oldRecord->id;

                auto iterator = products.find(id);

                if (iterator == products.end()) {
                    throw TriggerException("Product not found");
                }

                Product updated = *context.newRecord;
                validate(updated);

                iterator->second = updated;
                context.newRecord = updated;
                context.redirected = true;
            },
            [](const Context&) { return true; }
        ));

        registry.registerTrigger(Trigger(
            "view_delete",
            Operation::Delete,
            Timing::InsteadOf,
            10,
            [this](Context& context) {
                int id = context.oldRecord->id;

                if (products.erase(id) == 0) {
                    throw TriggerException("Product not found");
                }

                context.redirected = true;
            },
            [](const Context&) { return true; }
        ));
    }

    struct Snapshot {
        ProductMap products;
        vector<AuditRecord> audit;
        vector<TriggerEvent> events;
        int nextAuditId;
    };

    Snapshot snapshot() const {
        return {
            products,
            audit,
            events,
            nextAuditId
        };
    }

    void restore(const Snapshot& state) {
        products = state.products;
        audit = state.audit;
        events = state.events;
        nextAuditId = state.nextAuditId;
    }

    void executeTableOperation(Context& context) {
        executeTriggers(context, Timing::Before);

        switch (context.operation) {
            case Operation::Insert: {
                const Product& product = *context.newRecord;

                if (products.count(product.id)) {
                    throw TriggerException("Duplicate product ID");
                }

                products.emplace(product.id, product);
                break;
            }

            case Operation::Update: {
                int id = context.oldRecord->id;

                auto iterator = products.find(id);

                if (iterator == products.end()) {
                    throw TriggerException("Product not found");
                }

                iterator->second = *context.newRecord;
                break;
            }

            case Operation::Delete: {
                int id = context.oldRecord->id;

                if (products.erase(id) == 0) {
                    throw TriggerException("Product not found");
                }

                break;
            }
        }

        if (context.operation != Operation::Delete) {
            context.newRecord = products.at(
                context.newRecord->id
            );
        }

        executeTriggers(context, Timing::After);
    }

    void executeViewOperation(Context& context) {
        executeTriggers(context, Timing::InsteadOf);

        if (!context.redirected) {
            throw TriggerException(
                "INSTEAD OF trigger did not execute operation"
            );
        }

        executeTriggers(context, Timing::After);
    }

    void transact(Context context, bool throughView) {
        Snapshot state = snapshot();

        try {
            if (throughView) {
                executeViewOperation(context);
            } else {
                executeTableOperation(context);
            }
        } catch (...) {
            restore(state);
            throw;
        }
    }

public:
    RepositoryDatabase() {
        configureTriggers();
    }

    void insert(Product product) {
        transact({
            Operation::Insert,
            nullopt,
            product
        }, false);
    }

    void update(int id, double price, int quantity) {
        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw TriggerException("Product not found");
        }

        Product oldRecord = iterator->second;
        Product updated = oldRecord;

        updated.price = price;
        updated.quantity = quantity;

        transact({
            Operation::Update,
            oldRecord,
            updated
        }, false);
    }

    void insertThroughView(Product product) {
        transact({
            Operation::Insert,
            nullopt,
            product
        }, true);
    }

    void updateThroughView(int id, double price, int quantity) {
        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw TriggerException("Product not found");
        }

        Product oldRecord = iterator->second;
        Product updated = oldRecord;

        updated.price = price;
        updated.quantity = quantity;

        transact({
            Operation::Update,
            oldRecord,
            updated
        }, true);
    }

    void deleteThroughView(int id) {
        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw TriggerException("Product not found");
        }

        transact({
            Operation::Delete,
            iterator->second,
            nullopt
        }, true);
    }

    void displayProducts() const {
        cout << "\nPRODUCT INVENTORY\n";

        vector<int> ids;

        for (const auto& entry : products) {
            ids.push_back(entry.first);
        }

        sort(ids.begin(), ids.end());

        for (int id : ids) {
            const Product& product = products.at(id);

            cout
                << product.id << " | "
                << product.name << " | "
                << fixed << setprecision(2)
                << product.price << " | "
                << product.quantity << '\n';
        }
    }

    void displayAudit() const {
        cout << "\nAUDIT RECORDS\n";

        for (const auto& record : audit) {
            cout
                << record.id << " | "
                << record.operation << " | ";

            if (record.oldRecord) {
                cout << "OLD price="
                     << record.oldRecord->price << " ";
            }

            if (record.newRecord) {
                cout << "NEW price="
                     << record.newRecord->price;
            }

            cout << '\n';
        }
    }

    void displayEvents() const {
        cout << "\nTRIGGER EVENTS\n";

        for (const auto& event : events) {
            cout
                << event.name << " | "
                << event.operation << " | "
                << event.timing << '\n';
        }
    }

    size_t auditCount() const {
        return audit.size();
    }

    size_t productCount() const {
        return products.size();
    }

    void runTests() {
        insert({1, "Enterprise Server", 125000, 10});

        update(1, 130000, 8);

        insertThroughView({
            2, "Network Router", 35000, 15
        });

        updateThroughView(2, 39000, 12);

        deleteThroughView(2);

        if (productCount() != 1) {
            throw logic_error("Unexpected product count");
        }

        if (auditCount() != 5) {
            throw logic_error("Unexpected audit count");
        }

        size_t previousAudit = auditCount();
        size_t previousProducts = productCount();

        try {
            insert({3, "Invalid Product", -500, 10});

            throw logic_error("Invalid product was accepted");

        } catch (const TriggerException&) {
            cout << "Invalid price correctly rejected\n";
        }

        if (auditCount() != previousAudit) {
            throw logic_error("Failed transaction changed audit");
        }

        try {
            update(1, 130000, -10);

            throw logic_error("Negative stock was accepted");

        } catch (const TriggerException&) {
            cout << "Negative stock correctly rejected\n";
        }

        try {
            insert({1, "Duplicate Product", 500, 2});

            throw logic_error("Duplicate ID was accepted");

        } catch (const TriggerException&) {
            cout << "Duplicate ID correctly rejected\n";
        }

        if (productCount() != previousProducts) {
            throw logic_error("Failed transaction changed products");
        }

        try {
            update(999, 100, 5);

            throw logic_error("Missing product was accepted");

        } catch (const TriggerException&) {
            cout << "Missing product correctly rejected\n";
        }
    }
};

int main() {
    try {
        auto start = chrono::steady_clock::now();

        RepositoryDatabase database;

        database.runTests();

        database.displayProducts();
        database.displayAudit();
        database.displayEvents();

        auto end = chrono::steady_clock::now();

        auto elapsed =
            chrono::duration_cast<chrono::microseconds>(
                end - start
            ).count();

        cout << "\nExecution time: "
             << elapsed << " microseconds\n";

        cout << "\nAll governance tests passed.\n";

    } catch (const exception& error) {
        cerr << "Application error: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}
