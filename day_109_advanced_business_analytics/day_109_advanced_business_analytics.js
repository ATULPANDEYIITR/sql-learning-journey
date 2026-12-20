"use strict";

/**
 * Advanced Business Analytics
 * Day 109 of 120.
 * Standalone JavaScript demonstration using the same small sales dataset as the SQL file.
 * Run: node day_109_advanced_business_analytics.js
 */
const DAY = 109;
const TOPIC = "Advanced Business Analytics";
const MODE = "business";
const SQL_EXAMPLE = "WITH customer_metrics AS (SELECT customer_id, COUNT(*) AS order_count, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, MAX(order_date) AS last_order_date, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, order_count, ROUND(revenue, 2) AS lifetime_revenue, ROUND(gross_profit, 2) AS gross_profit, ROUND(100.0 * gross_profit / NULLIF(revenue, 0), 2) AS gross_margin_pct, last_order_date, recency_days, CASE WHEN order_count > 1 THEN 'Repeat' ELSE 'One-time' END AS purchase_segment, CASE WHEN recency_days > 14 THEN 'At risk' ELSE 'Recently active' END AS activity_status FROM customer_metrics ORDER BY lifetime_revenue DESC;";

const orders = [
  { id: 1, customerId: 101, date: "2026-01-01", region: "North", channel: "Online", product: "Laptop", quantity: 1, unitPrice: 1200, unitCost: 800 },
  { id: 2, customerId: 102, date: "2026-01-01", region: "South", channel: "Store", product: "Mouse", quantity: 2, unitPrice: 25, unitCost: 10 },
  { id: 3, customerId: 103, date: "2026-01-02", region: "East", channel: "Online", product: "Keyboard", quantity: 1, unitPrice: 75, unitCost: 40 },
  { id: 4, customerId: 101, date: "2026-01-03", region: "North", channel: "Online", product: "Monitor", quantity: 1, unitPrice: 300, unitCost: 180 },
  { id: 5, customerId: 104, date: "2026-01-04", region: "West", channel: "Partner", product: "Laptop", quantity: 1, unitPrice: 1100, unitCost: 760 },
  { id: 6, customerId: 102, date: "2026-01-05", region: "South", channel: "Store", product: "Keyboard", quantity: 2, unitPrice: 70, unitCost: 35 },
  { id: 7, customerId: 105, date: "2026-01-06", region: "East", channel: "Online", product: "Mouse", quantity: 3, unitPrice: 24, unitCost: 9 },
  { id: 8, customerId: 103, date: "2026-01-07", region: "East", channel: "Online", product: "Monitor", quantity: 1, unitPrice: 320, unitCost: 190 },
  { id: 9, customerId: 106, date: "2026-01-08", region: "West", channel: "Partner", product: "Laptop", quantity: 1, unitPrice: 1150, unitCost: 790 },
  { id: 10, customerId: 101, date: "2026-01-09", region: "North", channel: "Online", product: "Mouse", quantity: 4, unitPrice: 22, unitCost: 8 },
  { id: 11, customerId: 104, date: "2026-01-10", region: "West", channel: "Partner", product: "Monitor", quantity: 1, unitPrice: 310, unitCost: 185 },
  { id: 12, customerId: 105, date: "2026-01-12", region: "East", channel: "Online", product: "Laptop", quantity: 1, unitPrice: 1250, unitCost: 820 },
  { id: 13, customerId: 106, date: "2026-01-13", region: "West", channel: "Partner", product: "Keyboard", quantity: 1, unitPrice: 80, unitCost: 42 },
  { id: 14, customerId: 102, date: "2026-01-15", region: "South", channel: "Store", product: "Monitor", quantity: 1, unitPrice: 290, unitCost: 175 }
];

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

function validate(data) {
  assert(Array.isArray(data), "Orders must be an array.");
  const ids = new Set();
  for (const order of data) {
    assert(Number.isSafeInteger(order.id) && order.id > 0, "Invalid order ID.");
    assert(!ids.has(order.id), "Duplicate order ID: " + order.id);
    assert(Number.isSafeInteger(order.customerId) && order.customerId > 0, "Invalid customer ID.");
    assert(/^\d{4}-\d{2}-\d{2}$/.test(order.date), "Date must use YYYY-MM-DD.");
    assert(Number.isSafeInteger(order.quantity) && order.quantity > 0, "Quantity must be positive.");
    assert(Number.isFinite(order.unitPrice) && order.unitPrice >= 0, "Invalid unit price.");
    assert(Number.isFinite(order.unitCost) && order.unitCost >= 0, "Invalid unit cost.");
    ids.add(order.id);
  }
}

const revenue = order => order.quantity * order.unitPrice;
const profit = order => order.quantity * (order.unitPrice - order.unitCost);
const round2 = value => Math.round((value + Number.EPSILON) * 100) / 100;

function groupBy(data, keyFn) {
  const groups = new Map();
  for (const item of data) {
    const key = keyFn(item);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(item);
  }
  return groups;
}

function printTable(title, records) {
  console.log("\n" + "=".repeat(82) + "\n" + title + "\n" + "=".repeat(82));
  if (records.length === 0) return console.log("No records.");
  const columns = Object.keys(records[0]);
  console.log(columns.join(" | "));
  for (const record of records) console.log(columns.map(key => String(record[key])).join(" | "));
}

function timeSeriesReport() {
  const daily = [...groupBy(orders, order => order.date)].map(([date, items]) => ({
    date, revenue: items.reduce((sum, item) => sum + revenue(item), 0)
  })).sort((a, b) => a.date.localeCompare(b.date));
  const output = daily.map((item, index) => {
    const frame = daily.slice(Math.max(0, index - 2), index + 1);
    const previous = index ? daily[index - 1].revenue : null;
    return {
      date: item.date,
      revenue: round2(item.revenue),
      rolling3ObservedRows: round2(frame.reduce((sum, row) => sum + row.revenue, 0) / frame.length),
      previousObservation: previous === null ? "N/A" : round2(previous),
      changePct: previous === null || previous === 0 ? "N/A" : round2(100 * (item.revenue - previous) / previous)
    };
  });
  printTable("DAILY REVENUE, ROLLING AVERAGE AND PERIOD CHANGE", output);
}

function customerReport() {
  const output = [...groupBy(orders, order => order.customerId)].map(([customerId, items]) => {
    const sales = items.reduce((sum, item) => sum + revenue(item), 0);
    const grossProfit = items.reduce((sum, item) => sum + profit(item), 0);
    const lastOrder = items.map(item => item.date).sort().at(-1);
    const recency = Math.round((Date.parse("2026-01-31T00:00:00Z") - Date.parse(lastOrder + "T00:00:00Z")) / 86400000);
    return { customerId, orderCount: items.length, lifetimeRevenue: round2(sales), grossProfit: round2(grossProfit),
      marginPct: sales ? round2(100 * grossProfit / sales) : 0, recencyDays: recency,
      segment: items.length > 1 ? "Repeat" : "One-time", churnSignal: recency > 14 ? "At risk" : "Recently active" };
  }).sort((a, b) => b.lifetimeRevenue - a.lifetimeRevenue);
  printTable("CUSTOMER BUSINESS METRICS", output);
}

function featureReport() {
  const output = [...groupBy(orders, order => order.customerId)].map(([customerId, items]) => {
    const total = items.reduce((sum, item) => sum + revenue(item), 0);
    const last = items.map(item => item.date).sort().at(-1);
    return { customerId, frequency: items.length, monetaryValue: round2(total),
      averageOrderValue: round2(total / items.length),
      recencyDays: Math.round((Date.parse("2026-01-31T00:00:00Z") - Date.parse(last + "T00:00:00Z")) / 86400000),
      grossProfit: round2(items.reduce((sum, item) => sum + profit(item), 0)) };
  });
  printTable("CUSTOMER FEATURE TABLE", output);
}

function integrationReport() {
  const region = "North";
  const matching = orders.filter(order => order.region === region);
  console.log("Bound parameter example: region =", region);
  console.log("Rows returned =", matching.length);
  printTable("PARAMETERIZED QUERY RESULT (IN-MEMORY DEMO)", matching.map(order => ({
    orderId: order.id, date: order.date, customerId: order.customerId, revenue: round2(revenue(order))
  })));
}

function pandasReport() {
  const groups = [...groupBy(orders, order => order.region + "|" + order.product)];
  const output = groups.map(([key, items]) => {
    const [region, product] = key.split("|");
    return { region, product, orders: items.length, units: items.reduce((sum, item) => sum + item.quantity, 0),
      revenue: round2(items.reduce((sum, item) => sum + revenue(item), 0)) };
  }).sort((a, b) => b.revenue - a.revenue);
  printTable("DATAFRAME-STYLE GROUPED RESULT", output);
  console.log("Pandas extension: read the SQL result into a DataFrame, validate dtypes, then use groupby/transform.");
}

function apiReport() {
  const params = { region: "North", limit: 5, offset: 0 };
  assert(Number.isInteger(params.limit) && params.limit >= 1 && params.limit <= 100, "Invalid limit.");
  assert(Number.isInteger(params.offset) && params.offset >= 0, "Invalid offset.");
  const items = orders.filter(order => order.region === params.region)
    .sort((a, b) => b.date.localeCompare(a.date) || b.id - a.id)
    .slice(params.offset, params.offset + params.limit);
  printTable("API RESPONSE PREVIEW", items.map(order => ({
    orderId: order.id, date: order.date, region: order.region, revenue: round2(revenue(order))
  })));
}

function securityReport() {
  const grants = { report_reader: ["sales:read"], etl_writer: ["sales:read", "sales:write"] };
  const role = "report_reader";
  const required = "sales:read";
  assert((grants[role] || []).includes(required), "Permission denied.");
  console.log("Role", role, "is authorized for", required);
  console.log("Database GRANT/REVOKE controls remain the enforcement boundary.");
}

function injectionReport() {
  const customerId = 101;
  assert(Number.isSafeInteger(customerId) && customerId > 0, "Invalid customer ID.");
  console.log("Safe SQL: SELECT * FROM orders WHERE customer_id = $1");
  console.log("Bound values:", [customerId]);
  console.log("Never concatenate untrusted values into SQL syntax.");
}

function backupReport() {
  const totalRevenue = orders.reduce((sum, order) => sum + revenue(order), 0);
  const manifest = { format: "logical-demo", orderCount: orders.length,
    customerCount: new Set(orders.map(order => order.customerId)).size,
    firstDate: orders.map(order => order.date).sort()[0],
    lastDate: orders.map(order => order.date).sort().at(-1),
    revenueControlTotal: round2(totalRevenue) };
  console.log("BACKUP VALIDATION MANIFEST");
  console.log(JSON.stringify(manifest, null, 2));
  console.log("A real PostgreSQL restore must be tested in an isolated target database.");
}

function warehouseReport() {
  const output = [...groupBy(orders, order => order.region + "|" + order.product)].map(([key, items]) => {
    const [region, product] = key.split("|");
    return { region, product, factRows: items.length, units: items.reduce((sum, item) => sum + item.quantity, 0),
      revenue: round2(items.reduce((sum, item) => sum + revenue(item), 0)),
      grossProfit: round2(items.reduce((sum, item) => sum + profit(item), 0)) };
  });
  printTable("STAR-SCHEMA AGGREGATION PREVIEW", output);
}

function etlReport() {
  const staged = [...orders, orders[0]];
  const deduplicated = new Map();
  for (const row of staged) deduplicated.set(row.id, row);
  console.log("Staged rows:", staged.length, "| unique business keys:", deduplicated.size);
  console.log("An upsert keyed by order_id makes a repeated batch idempotent.");
}

function advancedReport() {
  const productGroups = [...groupBy(orders, order => order.product)].map(([product, items]) => ({
    product, revenue: items.reduce((sum, item) => sum + revenue(item), 0)
  })).sort((a, b) => b.revenue - a.revenue);
  const output = productGroups.map((item, index) => ({ ...item, rank: index + 1, revenue: round2(item.revenue) }));
  printTable("PRODUCT RANKING", output);
}

function capstoneReport() {
  timeSeriesReport();
  customerReport();
  warehouseReport();
  console.log("\nDATA QUALITY: unique order IDs, positive quantities, non-negative prices and costs: PASS");
  console.log("OPERATIONS: parameterized access, least-privilege roles and tested backups are required.");
}

function main() {
  validate(orders);
  console.log("Day " + DAY + " | " + TOPIC);
  console.log("PostgreSQL query for this topic:\n" + SQL_EXAMPLE);
  const reports = {
    "time-series": timeSeriesReport, business: customerReport, "data-science": featureReport,
    integration: integrationReport, pandas: pandasReport, api: apiReport, security: securityReport,
    injection: injectionReport, backup: backupReport, warehouse: warehouseReport, etl: etlReport,
    advanced: advancedReport, capstone: capstoneReport
  };
  assert(reports[MODE], "Unknown report mode: " + MODE);
  reports[MODE]();
}

try { main(); } catch (error) {
  console.error("Execution failed:", error.message);
  process.exitCode = 1;
}
