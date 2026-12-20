import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.*;

/**
 * Advanced Business Analytics
 * Day 109 of the 120-day SQL learning journey.
 * Standalone Java 17 demonstration with validation and topic-focused reporting.
 *
 * Compile: javac Day109Demo.java
 * Run:     java Day109Demo
 */
public class Day109Demo {
    private static final int DAY = 109;
    private static final String TOPIC = "Advanced Business Analytics";
    private static final String MODE = "business";
    private static final String SQL_EXAMPLE = "WITH customer_metrics AS (SELECT customer_id, COUNT(*) AS order_count, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, MAX(order_date) AS last_order_date, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, order_count, ROUND(revenue, 2) AS lifetime_revenue, ROUND(gross_profit, 2) AS gross_profit, ROUND(100.0 * gross_profit / NULLIF(revenue, 0), 2) AS gross_margin_pct, last_order_date, recency_days, CASE WHEN order_count > 1 THEN 'Repeat' ELSE 'One-time' END AS purchase_segment, CASE WHEN recency_days > 14 THEN 'At risk' ELSE 'Recently active' END AS activity_status FROM customer_metrics ORDER BY lifetime_revenue DESC;";

    record Order(int id, int customerId, LocalDate date, String region,
                 String channel, String product, int quantity,
                 double unitPrice, double unitCost) {
        double revenue() { return quantity * unitPrice; }
        double profit() { return quantity * (unitPrice - unitCost); }
    }

    private static final List<Order> ORDERS = List.of(
        new Order(1, 101, LocalDate.parse("2026-01-01"), "North", "Online", "Laptop", 1, 1200.0, 800.0),
        new Order(2, 102, LocalDate.parse("2026-01-01"), "South", "Store", "Mouse", 2, 25.0, 10.0),
        new Order(3, 103, LocalDate.parse("2026-01-02"), "East", "Online", "Keyboard", 1, 75.0, 40.0),
        new Order(4, 101, LocalDate.parse("2026-01-03"), "North", "Online", "Monitor", 1, 300.0, 180.0),
        new Order(5, 104, LocalDate.parse("2026-01-04"), "West", "Partner", "Laptop", 1, 1100.0, 760.0),
        new Order(6, 102, LocalDate.parse("2026-01-05"), "South", "Store", "Keyboard", 2, 70.0, 35.0),
        new Order(7, 105, LocalDate.parse("2026-01-06"), "East", "Online", "Mouse", 3, 24.0, 9.0),
        new Order(8, 103, LocalDate.parse("2026-01-07"), "East", "Online", "Monitor", 1, 320.0, 190.0),
        new Order(9, 106, LocalDate.parse("2026-01-08"), "West", "Partner", "Laptop", 1, 1150.0, 790.0),
        new Order(10, 101, LocalDate.parse("2026-01-09"), "North", "Online", "Mouse", 4, 22.0, 8.0),
        new Order(11, 104, LocalDate.parse("2026-01-10"), "West", "Partner", "Monitor", 1, 310.0, 185.0),
        new Order(12, 105, LocalDate.parse("2026-01-12"), "East", "Online", "Laptop", 1, 1250.0, 820.0),
        new Order(13, 106, LocalDate.parse("2026-01-13"), "West", "Partner", "Keyboard", 1, 80.0, 42.0),
        new Order(14, 102, LocalDate.parse("2026-01-15"), "South", "Store", "Monitor", 1, 290.0, 175.0)
    );

    private static double round2(double value) {
        return Math.round(value * 100.0) / 100.0;
    }

    private static void validate(List<Order> orders) {
        Set<Integer> ids = new HashSet<>();
        for (Order order : orders) {
            if (order.id() <= 0 || !ids.add(order.id()))
                throw new IllegalArgumentException("Order IDs must be positive and unique.");
            if (order.customerId() <= 0 || order.quantity() <= 0)
                throw new IllegalArgumentException("Customer ID and quantity must be positive.");
            if (!Double.isFinite(order.unitPrice()) || !Double.isFinite(order.unitCost())
                || order.unitPrice() < 0 || order.unitCost() < 0)
                throw new IllegalArgumentException("Prices and costs must be finite and non-negative.");
            Objects.requireNonNull(order.date(), "Order date is required.");
        }
    }

    private static void header(String title) {
        System.out.println("\n" + "=".repeat(82));
        System.out.println(title);
        System.out.println("=".repeat(82));
    }

    private static Map<String, List<Order>> groupBy(
        List<Order> data, java.util.function.Function<Order, String> classifier
    ) {
        Map<String, List<Order>> groups = new TreeMap<>();
        for (Order order : data)
            groups.computeIfAbsent(classifier.apply(order), ignored -> new ArrayList<>()).add(order);
        return groups;
    }

    private static void timeSeries() {
        Map<LocalDate, Double> daily = new TreeMap<>();
        for (Order order : ORDERS) daily.merge(order.date(), order.revenue(), Double::sum);
        List<Map.Entry<LocalDate, Double>> values = new ArrayList<>(daily.entrySet());
        header("TIME SERIES: DAILY REVENUE AND ROLLING AVERAGE");
        for (int i = 0; i < values.size(); i++) {
            int start = Math.max(0, i - 2);
            double sum = 0;
            for (int j = start; j <= i; j++) sum += values.get(j).getValue();
            System.out.printf("%s | revenue=%.2f | rolling_3_rows=%.2f%n",
                values.get(i).getKey(), round2(values.get(i).getValue()), round2(sum / (i - start + 1)));
        }
    }

    private static void customerMetrics() {
        Map<Integer, List<Order>> customers = new TreeMap<>();
        for (Order order : ORDERS)
            customers.computeIfAbsent(order.customerId(), ignored -> new ArrayList<>()).add(order);
        header("BUSINESS ANALYTICS: CUSTOMER VALUE AND PROFITABILITY");
        for (var entry : customers.entrySet()) {
            List<Order> items = entry.getValue();
            double sales = items.stream().mapToDouble(Order::revenue).sum();
            double profit = items.stream().mapToDouble(Order::profit).sum();
            LocalDate last = items.stream().map(Order::date).max(LocalDate::compareTo).orElseThrow();
            long recency = ChronoUnit.DAYS.between(last, LocalDate.parse("2026-01-31"));
            System.out.printf("customer=%d | orders=%d | revenue=%.2f | profit=%.2f | margin_pct=%.2f | recency=%d%n",
                entry.getKey(), items.size(), round2(sales), round2(profit),
                sales == 0 ? 0 : round2(100 * profit / sales), recency);
        }
    }

    private static void features() {
        Map<Integer, List<Order>> customers = new TreeMap<>();
        for (Order order : ORDERS)
            customers.computeIfAbsent(order.customerId(), ignored -> new ArrayList<>()).add(order);
        header("DATA SCIENCE: CUSTOMER FEATURE MATRIX");
        for (var entry : customers.entrySet()) {
            List<Order> items = entry.getValue();
            double monetary = items.stream().mapToDouble(Order::revenue).sum();
            LocalDate last = items.stream().map(Order::date).max(LocalDate::compareTo).orElseThrow();
            long recency = ChronoUnit.DAYS.between(last, LocalDate.parse("2026-01-31"));
            System.out.printf("%d | frequency=%d | monetary=%.2f | AOV=%.2f | recency=%d%n",
                entry.getKey(), items.size(), round2(monetary), round2(monetary / items.size()), recency);
        }
    }

    private static void integration() {
        header("SQL + APPLICATION INTEGRATION");
        String sql = "SELECT order_id, order_date, quantity * unit_price AS revenue FROM orders WHERE region = ? ORDER BY order_date";
        String region = "North";
        long count = ORDERS.stream().filter(o -> o.region().equals(region)).count();
        System.out.println("Prepared SQL: " + sql);
        System.out.println("Bound parameter: " + region);
        System.out.println("Demo matching rows: " + count);
    }

    private static void apiSecurity() {
        header("API VALIDATION AND LEAST-PRIVILEGE CHECK");
        Map<String, Set<String>> grants = Map.of(
            "report_reader", Set.of("sales:read"),
            "etl_writer", Set.of("sales:read", "sales:write")
        );
        String role = "report_reader";
        if (!grants.getOrDefault(role, Set.of()).contains("sales:read"))
            throw new SecurityException("Permission denied.");
        System.out.println("Role " + role + " may read sales.");
        System.out.println("Bound SQL values and capped pagination are required at the API boundary.");
    }

    private static void backupManifest() {
        double revenue = ORDERS.stream().mapToDouble(Order::revenue).sum();
        long customers = ORDERS.stream().map(Order::customerId).distinct().count();
        header("BACKUP VALIDATION MANIFEST");
        System.out.println("orders=" + ORDERS.size() + " | customers=" + customers
            + " | revenue_control_total=" + round2(revenue));
        System.out.println("Validate a real restore in an isolated PostgreSQL database.");
    }

    private static void warehouse() {
        Map<String, List<Order>> facts = groupBy(ORDERS, o -> o.region() + "|" + o.product());
        header("WAREHOUSE: REGION AND PRODUCT AGGREGATES");
        for (var entry : facts.entrySet()) {
            double sales = entry.getValue().stream().mapToDouble(Order::revenue).sum();
            double profit = entry.getValue().stream().mapToDouble(Order::profit).sum();
            System.out.println(entry.getKey() + " | rows=" + entry.getValue().size()
                + " | revenue=" + round2(sales) + " | gross_profit=" + round2(profit));
        }
    }

    private static void etl() {
        Map<Integer, Order> latestByKey = new LinkedHashMap<>();
        for (Order order : ORDERS) latestByKey.put(order.id(), order);
        latestByKey.put(ORDERS.get(0).id(), ORDERS.get(0));
        header("ETL: IDEMPOTENT DEDUPLICATION");
        System.out.println("Staged rows=" + (ORDERS.size() + 1) + " | unique business keys=" + latestByKey.size());
        System.out.println("Use a stable key, deterministic source ordering and transactional upsert.");
    }

    private static void advanced() {
        Map<String, Double> totals = new HashMap<>();
        for (Order order : ORDERS) totals.merge(order.product(), order.revenue(), Double::sum);
        List<Map.Entry<String, Double>> ranking = new ArrayList<>(totals.entrySet());
        ranking.sort(Map.Entry.<String, Double>comparingByValue().reversed());
        header("EXTREME SQL: PRODUCT REVENUE RANKING");
        for (int i = 0; i < ranking.size(); i++)
            System.out.printf("rank=%d | product=%s | revenue=%.2f%n",
                i + 1, ranking.get(i).getKey(), round2(ranking.get(i).getValue()));
    }

    private static void capstone() {
        timeSeries();
        customerMetrics();
        warehouse();
        backupManifest();
        header("CAPSTONE QUALITY AND OPERATIONS");
        System.out.println("Unique IDs, positive quantities and non-negative prices/costs: PASS");
        System.out.println("Document KPI definitions, privileges, query plans and restore evidence.");
    }

    public static void main(String[] args) {
        try {
            validate(ORDERS);
            System.out.println("Day " + DAY + " | " + TOPIC);
            System.out.println("PostgreSQL query for this topic:\n" + SQL_EXAMPLE);
            switch (MODE) {
                case "time-series" -> timeSeries();
                case "business" -> customerMetrics();
                case "data-science" -> features();
                case "integration", "pandas" -> integration();
                case "api", "security", "injection" -> apiSecurity();
                case "backup" -> backupManifest();
                case "warehouse" -> warehouse();
                case "etl" -> etl();
                case "advanced" -> advanced();
                case "capstone" -> capstone();
                default -> throw new IllegalArgumentException("Unknown report mode.");
            }
        } catch (RuntimeException error) {
            System.err.println("Execution failed: " + error.getMessage());
            System.exit(1);
        }
    }
}
