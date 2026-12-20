/*
  Advanced Business Analytics
  Day 109 of the 120-day SQL learning journey.
  Database: PostgreSQL 14+
  Demo dataset: sales orders and customers.
  Run: psql -v ON_ERROR_STOP=1 -d learning_db -f day_109_advanced_business_analytics.sql

  This file is repeatable for the demonstration data. Review role and backup
  commands against your own environment before using them in production.
*/
BEGIN;

CREATE TABLE IF NOT EXISTS customers (
    customer_id BIGINT PRIMARY KEY CHECK (customer_id > 0),
    customer_name VARCHAR(100) NOT NULL,
    signup_date DATE NOT NULL
);

CREATE TABLE IF NOT EXISTS orders (
    order_id BIGINT PRIMARY KEY CHECK (order_id > 0),
    customer_id BIGINT NOT NULL REFERENCES customers(customer_id),
    order_date DATE NOT NULL,
    region VARCHAR(30) NOT NULL,
    channel VARCHAR(30) NOT NULL,
    product VARCHAR(60) NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    unit_cost NUMERIC(12,2) NOT NULL CHECK (unit_cost >= 0)
);

CREATE INDEX IF NOT EXISTS idx_orders_date ON orders(order_date);
CREATE INDEX IF NOT EXISTS idx_orders_customer_date ON orders(customer_id, order_date);
CREATE INDEX IF NOT EXISTS idx_orders_region_date ON orders(region, order_date);

INSERT INTO customers(customer_id, customer_name, signup_date) VALUES
    (101, 'Asha', DATE '2025-11-12'),
    (102, 'Ravi', DATE '2025-12-01'),
    (103, 'Mira', DATE '2025-12-15'),
    (104, 'Kabir', DATE '2025-12-20'),
    (105, 'Nila', DATE '2025-12-28'),
    (106, 'Dev', DATE '2025-12-30')
ON CONFLICT (customer_id) DO NOTHING;

INSERT INTO orders(order_id, customer_id, order_date, region, channel, product, quantity, unit_price, unit_cost) VALUES
    (1, 101, DATE '2026-01-01', 'North', 'Online', 'Laptop', 1, 1200.00, 800.00),
    (2, 102, DATE '2026-01-01', 'South', 'Store', 'Mouse', 2, 25.00, 10.00),
    (3, 103, DATE '2026-01-02', 'East', 'Online', 'Keyboard', 1, 75.00, 40.00),
    (4, 101, DATE '2026-01-03', 'North', 'Online', 'Monitor', 1, 300.00, 180.00),
    (5, 104, DATE '2026-01-04', 'West', 'Partner', 'Laptop', 1, 1100.00, 760.00),
    (6, 102, DATE '2026-01-05', 'South', 'Store', 'Keyboard', 2, 70.00, 35.00),
    (7, 105, DATE '2026-01-06', 'East', 'Online', 'Mouse', 3, 24.00, 9.00),
    (8, 103, DATE '2026-01-07', 'East', 'Online', 'Monitor', 1, 320.00, 190.00),
    (9, 106, DATE '2026-01-08', 'West', 'Partner', 'Laptop', 1, 1150.00, 790.00),
    (10, 101, DATE '2026-01-09', 'North', 'Online', 'Mouse', 4, 22.00, 8.00),
    (11, 104, DATE '2026-01-10', 'West', 'Partner', 'Monitor', 1, 310.00, 185.00),
    (12, 105, DATE '2026-01-12', 'East', 'Online', 'Laptop', 1, 1250.00, 820.00),
    (13, 106, DATE '2026-01-13', 'West', 'Partner', 'Keyboard', 1, 80.00, 42.00),
    (14, 102, DATE '2026-01-15', 'South', 'Store', 'Monitor', 1, 290.00, 175.00)
ON CONFLICT (order_id) DO NOTHING;

-- DATA QUALITY: these checks must return zero.
SELECT COUNT(*) AS orphan_orders
FROM orders o LEFT JOIN customers c USING (customer_id)
WHERE c.customer_id IS NULL;

SELECT COUNT(*) AS invalid_order_values
FROM orders
WHERE quantity <= 0 OR unit_price < 0 OR unit_cost < 0;

-- TOPIC QUERY
WITH customer_metrics AS (SELECT customer_id, COUNT(*) AS order_count, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, MAX(order_date) AS last_order_date, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, order_count, ROUND(revenue, 2) AS lifetime_revenue, ROUND(gross_profit, 2) AS gross_profit, ROUND(100.0 * gross_profit / NULLIF(revenue, 0), 2) AS gross_margin_pct, last_order_date, recency_days, CASE WHEN order_count > 1 THEN 'Repeat' ELSE 'One-time' END AS purchase_segment, CASE WHEN recency_days > 14 THEN 'At risk' ELSE 'Recently active' END AS activity_status FROM customer_metrics ORDER BY lifetime_revenue DESC;


COMMIT;
