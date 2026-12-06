#include <algorithm>
#include <cmath>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

/*
 * PL/pgSQL Concepts:
 * Variables, IF, LOOP, exceptions, and control flow.
 *
 * C++ engineering perspective:
 * A repository-independent inventory transaction engine using
 * explicit state management and rollback.
 */

enum class OrderStatus {
    Pending,
    Processing,
    Completed,
    Rejected
};

string statusName(OrderStatus status) {
    switch (status) {
        case OrderStatus::Pending: return "PENDING";
        case OrderStatus::Processing: return "PROCESSING";
        case OrderStatus::Completed: return "COMPLETED";
        case OrderStatus::Rejected: return "REJECTED";
    }

    throw logic_error("Unknown order status.");
}

struct Product {
    int id;
    string name;
    int stock;
    double price;
};

struct OrderItem {
    int productId;
    int quantity;
};

struct Order {
    int id;
    string customer;
    vector<OrderItem> items;
    OrderStatus status = OrderStatus::Pending;
    double total = 0.0;
};

struct AuditEntry {
    int orderId;
    string event;
    string details;
};

class DomainException : public runtime_error {
public:
    explicit DomainException(const string& message)
        : runtime_error(message) {}
};

class InsufficientStockException : public DomainException {
public:
    explicit InsufficientStockException(const string& message)
        : DomainException(message) {}
};

class Warehouse {
private:
    map<int, Product> products;
    map<int, Order> orders;
    vector<AuditEntry> audit;

    void log(int orderId, const string& event,
             const string& details) {
        audit.push_back({orderId, event, details});
    }

public:
    void addProduct(const Product& product) {
        if (product.id <= 0 || product.name.empty() ||
            product.stock < 0 || !isfinite(product.price) ||
            product.price < 0) {
            throw DomainException("Invalid product information.");
        }

        if (products.count(product.id)) {
            throw DomainException("Duplicate product ID.");
        }

        products.emplace(product.id, product);
    }

    void addOrder(const Order& order) {
        if (order.id <= 0 || order.customer.empty() ||
            order.items.empty()) {
            throw DomainException("Invalid order information.");
        }

        if (orders.count(order.id)) {
            throw DomainException("Duplicate order ID.");
        }

        for (const auto& item : order.items) {
            if (item.quantity <= 0) {
                throw DomainException("Quantity must be positive.");
            }

            if (!products.count(item.productId)) {
                throw DomainException("Unknown product ID.");
            }
        }

        orders.emplace(order.id, order);
    }

    bool processOrder(int orderId) {
        auto orderIterator = orders.find(orderId);

        if (orderIterator == orders.end()) {
            throw DomainException("Order not found.");
        }

        Order& order = orderIterator->second;

        if (order.status != OrderStatus::Pending) {
            throw DomainException("Order is not pending.");
        }

        // Capture inventory before the transaction.
        map<int, int> stockSnapshot;

        for (const auto& entry : products) {
            stockSnapshot[entry.first] = entry.second.stock;
        }

        order.status = OrderStatus::Processing;

        try {
            // Phase 1: validate every requested quantity.
            for (const auto& item : order.items) {
                const Product& product = products.at(item.productId);

                if (product.stock < item.quantity) {
                    throw InsufficientStockException(
                        product.name + ": insufficient inventory."
                    );
                }
            }

            // Phase 2: execute inventory changes.
            double total = 0.0;

            for (const auto& item : order.items) {
                Product& product = products.at(item.productId);

                product.stock -= item.quantity;
                total += product.price * item.quantity;
            }

            order.total = round(total * 100.0) / 100.0;
            order.status = OrderStatus::Completed;

            log(
                orderId,
                "COMPLETED",
                "Order successfully processed."
            );

            return true;

        } catch (const InsufficientStockException& error) {
            // Rollback all inventory updates.
            for (const auto& snapshot : stockSnapshot) {
                products.at(snapshot.first).stock = snapshot.second;
            }

            order.total = 0.0;
            order.status = OrderStatus::Rejected;

            log(orderId, "REJECTED", error.what());

            return false;

        } catch (...) {
            for (const auto& snapshot : stockSnapshot) {
                products.at(snapshot.first).stock = snapshot.second;
            }

            order.total = 0.0;
            order.status = OrderStatus::Pending;

            throw;
        }
    }

    void printInventory() const {
        cout << "\nINVENTORY REPORT\n";

        for (const auto& entry : products) {
            const Product& product = entry.second;

            cout << product.id << " | "
                 << product.name << " | "
                 << product.stock << " | "
                 << fixed << setprecision(2)
                 << product.price << '\n';
        }
    }

    void printOrders() const {
        cout << "\nORDER REPORT\n";

        for (const auto& entry : orders) {
            const Order& order = entry.second;

            cout << order.id << " | "
                 << order.customer << " | "
                 << statusName(order.status) << " | "
                 << fixed << setprecision(2)
                 << order.total << '\n';
        }
    }

    void printAudit() const {
        cout << "\nAUDIT REPORT\n";

        for (const auto& entry : audit) {
            cout << entry.orderId << " | "
                 << entry.event << " | "
                 << entry.details << '\n';
        }
    }

    int stock(int productId) const {
        return products.at(productId).stock;
    }

    const Order& getOrder(int orderId) const {
        return orders.at(orderId);
    }
};

void demonstrateControlFlow() {
    cout << "\nCONTROL FLOW DEMONSTRATION\n";

    int counter = 1;
    int total = 0;

    // LOOP and EXIT behavior.
    while (true) {
        if (counter > 5) {
            break;
        }

        if (counter % 2 == 0) {
            cout << counter << " EVEN\n";
        } else {
            cout << counter << " ODD\n";
        }

        total += counter;
        ++counter;
    }

    cout << "Total: " << total << '\n';

    try {
        int divisor = 0;

        if (divisor == 0) {
            throw domain_error("Division by zero.");
        }

        cout << 10 / divisor << '\n';

    } catch (const exception& error) {
        cout << "EXCEPTION: " << error.what() << '\n';
    }
}

int main() {
    try {
        Warehouse warehouse;

        warehouse.addProduct({101, "Laptop", 10, 55000.00});
        warehouse.addProduct({102, "Keyboard", 20, 1500.00});
        warehouse.addProduct({103, "Mouse", 30, 700.00});

        warehouse.addOrder({
            1001, "Customer A",
            {{101, 2}, {102, 3}}
        });

        warehouse.addOrder({
            1002, "Customer B",
            {{101, 50}, {103, 2}}
        });

        warehouse.addOrder({
            1003, "Customer C",
            {{102, 2}, {103, 4}}
        });

        cout << "WAREHOUSE PROCESSING\n";

        for (int id : {1001, 1002, 1003}) {
            bool success = warehouse.processOrder(id);

            const Order& order = warehouse.getOrder(id);

            cout << "Order " << id << ": "
                 << statusName(order.status)
                 << ", success=" << boolalpha << success
                 << ", total=" << fixed << setprecision(2)
                 << order.total << '\n';
        }

        // Verify successful transactions and rollback behavior.
        if (warehouse.getOrder(1001).status != OrderStatus::Completed ||
            warehouse.getOrder(1002).status != OrderStatus::Rejected ||
            warehouse.getOrder(1003).status != OrderStatus::Completed) {
            throw logic_error("Order state validation failed.");
        }

        if (warehouse.stock(101) != 8 ||
            warehouse.stock(102) != 15 ||
            warehouse.stock(103) != 26) {
            throw logic_error("Inventory consistency failure.");
        }

        warehouse.printInventory();
        warehouse.printOrders();
        warehouse.printAudit();

        demonstrateControlFlow();

        cout << "\nALL VALIDATIONS PASSED.\n";

    } catch (const exception& error) {
        cerr << "APPLICATION ERROR: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}
