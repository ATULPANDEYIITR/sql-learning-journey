#include <algorithm>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Stored Procedure Execution Engine.
 *
 * C++17 implementation of procedural database operations.
 *
 * Engineering focus:
 * - Explicit transaction snapshots.
 * - Strong exception safety.
 * - Procedure registry.
 * - Typed execution results.
 * - Inventory consistency.
 * - State transition validation.
 * - Role-based procedure execution.
 * - Merge-free, deterministic workflow processing.
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic main.cpp -o procedures
 */

enum class OrderStatus {
    Pending,
    Reserved,
    Shipped,
    Cancelled
};

enum class MovementType {
    Reserve,
    Ship,
    Release
};

enum class Role {
    Admin,
    OrderManager,
    InventoryManager,
    ShippingManager,
    Viewer
};

struct Product {
    int id;
    std::string name;
    int stock;
    double price;
};

struct OrderItem {
    int productId;
    int quantity;
    double unitPrice;
};

struct Order {
    int id;
    std::string customer;
    OrderStatus status;
    double total;
    std::vector<OrderItem> items;
};

struct InventoryMovement {
    int orderId;
    int productId;
    MovementType type;
    int quantity;
};

struct AuditRecord {
    std::string procedure;
    int orderId;
    std::string outcome;
    std::string details;
};

struct ProcedureResult {
    bool success;
    std::string message;
    int orderId;
};

class ProcedureException : public std::runtime_error {
public:
    explicit ProcedureException(const std::string& message)
        : std::runtime_error(message) {}
};

class ValidationException : public ProcedureException {
public:
    explicit ValidationException(const std::string& message)
        : ProcedureException(message) {}
};

class InventoryException : public ProcedureException {
public:
    explicit InventoryException(const std::string& message)
        : ProcedureException(message) {}
};

class StateException : public ProcedureException {
public:
    explicit StateException(const std::string& message)
        : ProcedureException(message) {}
};

class AuthorizationException : public ProcedureException {
public:
    explicit AuthorizationException(const std::string& message)
        : ProcedureException(message) {}
};

std::string statusName(OrderStatus status) {
    switch (status) {
        case OrderStatus::Pending: return "PENDING";
        case OrderStatus::Reserved: return "RESERVED";
        case OrderStatus::Shipped: return "SHIPPED";
        case OrderStatus::Cancelled: return "CANCELLED";
    }

    throw ValidationException("Unknown order status.");
}

std::string movementName(MovementType type) {
    switch (type) {
        case MovementType::Reserve: return "RESERVE";
        case MovementType::Ship: return "SHIP";
        case MovementType::Release: return "RELEASE";
    }

    throw ValidationException("Unknown movement type.");
}

class ProcedureEngine {
private:
    std::map<int, Product> products;
    std::map<int, Order> orders;
    std::vector<InventoryMovement> movements;
    std::vector<AuditRecord> audit;

    int nextOrderId = 1;

    struct Snapshot {
        std::map<int, Product> products;
        std::map<int, Order> orders;
        std::vector<InventoryMovement> movements;
        std::vector<AuditRecord> audit;
        int nextOrderId;
    };

    Snapshot snapshot() const {
        return {
            products,
            orders,
            movements,
            audit,
            nextOrderId
        };
    }

    void restore(const Snapshot& state) {
        products = state.products;
        orders = state.orders;
        movements = state.movements;
        audit = state.audit;
        nextOrderId = state.nextOrderId;
    }

    template <typename Function>
    auto executeTransaction(
        const std::string& procedure,
        int orderId,
        Function operation
    ) -> decltype(operation()) {
        Snapshot before = snapshot();

        try {
            auto result = operation();

            audit.push_back({
                procedure,
                orderId,
                "SUCCESS",
                "Procedure completed."
            });

            return result;

        } catch (...) {
            restore(before);

            audit.push_back({
                procedure,
                orderId,
                "FAILURE",
                "Transaction rolled back."
            });

            throw;
        }
    }

    void authorize(const std::string& procedure, Role role) const {
        if (role == Role::Admin) {
            return;
        }

        const bool valid =
            (procedure == "createOrder" &&
                role == Role::OrderManager) ||
            (procedure == "reserveInventory" &&
                role == Role::InventoryManager) ||
            (procedure == "shipOrder" &&
                role == Role::ShippingManager) ||
            (procedure == "cancelOrder" &&
                role == Role::OrderManager);

        if (!valid) {
            throw AuthorizationException(
                "Role is not permitted to execute " + procedure
            );
        }
    }

    Order& getOrder(int orderId) {
        auto it = orders.find(orderId);

        if (it == orders.end()) {
            throw ValidationException("Order does not exist.");
        }

        return it->second;
    }

    const Product& getProduct(int productId) const {
        auto it = products.find(productId);

        if (it == products.end()) {
            throw ValidationException("Product does not exist.");
        }

        return it->second;
    }

    void addMovement(
        int orderId,
        int productId,
        MovementType type,
        int quantity
    ) {
        movements.push_back({
            orderId,
            productId,
            type,
            quantity
        });
    }

public:
    void addProduct(const Product& product) {
        if (
            product.id <= 0 ||
            product.name.empty() ||
            product.stock < 0 ||
            product.price < 0 ||
            !std::isfinite(product.price)
        ) {
            throw ValidationException("Invalid product.");
        }

        if (products.count(product.id)) {
            throw ValidationException("Duplicate product identifier.");
        }

        products.emplace(product.id, product);
    }

    ProcedureResult createOrder(
        const std::string& customer,
        const std::vector<std::pair<int, int>>& requestedItems,
        Role role
    ) {
        authorize("createOrder", role);

        if (customer.empty() || requestedItems.empty()) {
            throw ValidationException(
                "Customer and order items are required."
            );
        }

        return executeTransaction(
            "createOrder",
            0,
            [&]() -> ProcedureResult {
                std::map<int, int> quantities;

                for (const auto& item : requestedItems) {
                    if (item.first <= 0 || item.second <= 0) {
                        throw ValidationException(
                            "Invalid product identifier or quantity."
                        );
                    }

                    quantities[item.first] += item.second;
                }

                Order order{
                    nextOrderId++,
                    customer,
                    OrderStatus::Pending,
                    0.0,
                    {}
                };

                for (const auto& [productId, quantity] : quantities) {
                    const Product& product = getProduct(productId);

                    const double lineTotal =
                        product.price * quantity;

                    if (!std::isfinite(lineTotal)) {
                        throw ValidationException(
                            "Order amount overflow."
                        );
                    }

                    order.total += lineTotal;

                    order.items.push_back({
                        productId,
                        quantity,
                        product.price
                    });
                }

                order.total =
                    std::round(order.total * 100.0) / 100.0;

                const int id = order.id;

                orders.emplace(id, order);

                return {
                    true,
                    "Order created.",
                    id
                };
            }
        );
    }

    ProcedureResult reserveInventory(int orderId, Role role) {
        authorize("reserveInventory", role);

        return executeTransaction(
            "reserveInventory",
            orderId,
            [&]() -> ProcedureResult {
                Order& order = getOrder(orderId);

                if (order.status != OrderStatus::Pending) {
                    throw StateException(
                        "Only pending orders can be reserved."
                    );
                }

                if (order.items.empty()) {
                    throw ValidationException("Order has no items.");
                }

                // Validate every product before changing stock.
                for (const OrderItem& item : order.items) {
                    const Product& product = getProduct(item.productId);

                    if (product.stock < item.quantity) {
                        throw InventoryException(
                            "Insufficient stock for " + product.name
                        );
                    }
                }

                // All checks succeeded; apply inventory changes.
                for (const OrderItem& item : order.items) {
                    Product& product = products.at(item.productId);

                    product.stock -= item.quantity;

                    addMovement(
                        orderId,
                        item.productId,
                        MovementType::Reserve,
                        item.quantity
                    );
                }

                order.status = OrderStatus::Reserved;

                return {
                    true,
                    "Inventory reserved.",
                    orderId
                };
            }
        );
    }

    ProcedureResult shipOrder(int orderId, Role role) {
        authorize("shipOrder", role);

        return executeTransaction(
            "shipOrder",
            orderId,
            [&]() -> ProcedureResult {
                Order& order = getOrder(orderId);

                if (order.status != OrderStatus::Reserved) {
                    throw StateException(
                        "Only reserved orders can be shipped."
                    );
                }

                for (const OrderItem& item : order.items) {
                    addMovement(
                        orderId,
                        item.productId,
                        MovementType::Ship,
                        item.quantity
                    );
                }

                order.status = OrderStatus::Shipped;

                return {
                    true,
                    "Order shipped.",
                    orderId
                };
            }
        );
    }

    ProcedureResult cancelOrder(int orderId, Role role) {
        authorize("cancelOrder", role);

        return executeTransaction(
            "cancelOrder",
            orderId,
            [&]() -> ProcedureResult {
                Order& order = getOrder(orderId);

                if (
                    order.status != OrderStatus::Pending &&
                    order.status != OrderStatus::Reserved
                ) {
                    throw StateException(
                        "Order cannot be cancelled in current state."
                    );
                }

                if (order.status == OrderStatus::Reserved) {
                    for (const OrderItem& item : order.items) {
                        Product& product = products.at(item.productId);

                        if (
                            product.stock >
                            std::numeric_limits<int>::max() - item.quantity
                        ) {
                            throw ValidationException(
                                "Inventory release overflow."
                            );
                        }

                        product.stock += item.quantity;

                        addMovement(
                            orderId,
                            item.productId,
                            MovementType::Release,
                            item.quantity
                        );
                    }
                }

                order.status = OrderStatus::Cancelled;

                return {
                    true,
                    "Order cancelled.",
                    orderId
                };
            }
        );
    }

    void printOrder(int orderId) const {
        const auto it = orders.find(orderId);

        if (it == orders.end()) {
            throw ValidationException("Order does not exist.");
        }

        const Order& order = it->second;

        std::cout
            << "\nOrder: " << order.id
            << "\nCustomer: " << order.customer
            << "\nStatus: " << statusName(order.status)
            << "\nTotal: " << std::fixed
            << std::setprecision(2) << order.total
            << "\nItems:\n";

        for (const OrderItem& item : order.items) {
            std::cout
                << "  Product " << item.productId
                << ", quantity " << item.quantity
                << ", price " << item.unitPrice
                << '\n';
        }
    }

    void printInventory() const {
        std::cout << "\nInventory:\n";

        for (const auto& [id, product] : products) {
            std::cout
                << id << " | "
                << product.name << " | "
                << product.stock << '\n';
        }
    }

    void printAudit() const {
        std::cout << "\nProcedure Audit:\n";

        for (const AuditRecord& entry : audit) {
            std::cout
                << entry.procedure
                << " | Order " << entry.orderId
                << " | " << entry.outcome
                << " | " << entry.details
                << '\n';
        }
    }

    void printMovements() const {
        std::cout << "\nInventory Movements:\n";

        for (const InventoryMovement& movement : movements) {
            std::cout
                << movement.orderId
                << " | Product " << movement.productId
                << " | " << movementName(movement.type)
                << " | " << movement.quantity
                << '\n';
        }
    }
};

int main() {
    try {
        ProcedureEngine engine;

        engine.addProduct({
            1, "Industrial Sensor", 100, 2500.00
        });

        engine.addProduct({
            2, "Network Controller", 40, 7500.00
        });

        engine.addProduct({
            3, "Security Camera", 25, 4500.00
        });

        engine.addProduct({
            4, "Power Supply", 60, 1200.00
        });

        std::cout << "--- STORED PROCEDURE ENGINE ---\n";

        const ProcedureResult created = engine.createOrder(
            "National Infrastructure Services",
            {
                {1, 3},
                {2, 1},
                {4, 2}
            },
            Role::OrderManager
        );

        std::cout << "\n" << created.message
                  << " Order ID: " << created.orderId << '\n';

        const int orderId = created.orderId;

        std::cout << "\n1. Reserve inventory\n";

        engine.reserveInventory(
            orderId,
            Role::InventoryManager
        );

        engine.printOrder(orderId);

        std::cout << "\n2. Ship order\n";

        engine.shipOrder(
            orderId,
            Role::ShippingManager
        );

        engine.printOrder(orderId);

        std::cout << "\n3. Attempt invalid cancellation\n";

        try {
            engine.cancelOrder(
                orderId,
                Role::OrderManager
            );
        } catch (const StateException& error) {
            std::cout << "Expected error: "
                      << error.what() << '\n';
        }

        std::cout << "\n4. Test insufficient inventory\n";

        const ProcedureResult secondOrder = engine.createOrder(
            "Regional Operations Division",
            {{3, 1000}},
            Role::OrderManager
        );

        try {
            engine.reserveInventory(
                secondOrder.orderId,
                Role::InventoryManager
            );
        } catch (const InventoryException& error) {
            std::cout << "Expected rollback: "
                      << error.what() << '\n';
        }

        std::cout << "\n5. Test authorization\n";

        try {
            engine.shipOrder(
                secondOrder.orderId,
                Role::Viewer
            );
        } catch (const AuthorizationException& error) {
            std::cout << "Expected denial: "
                      << error.what() << '\n';
        }

        std::cout << "\n6. Test cancellation and stock release\n";

        const ProcedureResult thirdOrder = engine.createOrder(
            "Maintenance Department",
            {{4, 5}},
            Role::OrderManager
        );

        engine.reserveInventory(
            thirdOrder.orderId,
            Role::InventoryManager
        );

        engine.cancelOrder(
            thirdOrder.orderId,
            Role::OrderManager
        );

        engine.printInventory();
        engine.printMovements();
        engine.printAudit();

        std::cout << "\nExecution completed successfully.\n";

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: "
                  << error.what() << '\n';

        return 1;
    }

    return 0;
}
