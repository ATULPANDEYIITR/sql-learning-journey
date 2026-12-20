/* Day 120: Capstone SQL Project. PostgreSQL 14+ learning script. */
BEGIN;
CREATE TABLE IF NOT EXISTS customers(customer_id BIGINT PRIMARY KEY,customer_name TEXT NOT NULL,signup_date DATE NOT NULL);
CREATE TABLE IF NOT EXISTS orders(order_id BIGINT PRIMARY KEY,customer_id BIGINT NOT NULL REFERENCES customers,order_date DATE NOT NULL,region TEXT NOT NULL,channel TEXT NOT NULL,product TEXT NOT NULL,quantity INTEGER NOT NULL CHECK(quantity>0),unit_price NUMERIC(12,2) NOT NULL CHECK(unit_price>=0),unit_cost NUMERIC(12,2) NOT NULL CHECK(unit_cost>=0));
INSERT INTO customers VALUES(101,'Asha','2025-11-12'),(102,'Ravi','2025-12-01'),(103,'Mira','2025-12-15'),(104,'Kabir','2025-12-20'),(105,'Nila','2025-12-28'),(106,'Dev','2025-12-30') ON CONFLICT DO NOTHING;
INSERT INTO orders VALUES
(1,101,DATE '2026-01-01','North','Online','Laptop',1,1200,800),
(2,102,DATE '2026-01-01','South','Store','Mouse',2,25,10),
(3,103,DATE '2026-01-02','East','Online','Keyboard',1,75,40),
(4,101,DATE '2026-01-03','North','Online','Monitor',1,300,180),
(5,104,DATE '2026-01-04','West','Partner','Laptop',1,1100,760),
(6,102,DATE '2026-01-05','South','Store','Keyboard',2,70,35),
(7,105,DATE '2026-01-06','East','Online','Mouse',3,24,9),
(8,103,DATE '2026-01-07','East','Online','Monitor',1,320,190),
(9,106,DATE '2026-01-08','West','Partner','Laptop',1,1150,790),
(10,101,DATE '2026-01-09','North','Online','Mouse',4,22,8),
(11,104,DATE '2026-01-10','West','Partner','Monitor',1,310,185),
(12,105,DATE '2026-01-12','East','Online','Laptop',1,1250,820),
(13,106,DATE '2026-01-13','West','Partner','Keyboard',1,80,42),
(14,102,DATE '2026-01-15','South','Store','Monitor',1,290,175)
ON CONFLICT DO NOTHING;

-- Main topic query
WITH daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY order_date), customer AS (SELECT customer_id,COUNT(*) AS order_count,SUM(quantity*unit_price) AS lifetime_revenue FROM orders GROUP BY customer_id), region AS (SELECT region,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY region), product AS (SELECT product,SUM(quantity) AS units_sold,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY product) SELECT 'daily' AS report_type,order_date::TEXT AS dimension,ROUND(revenue,2) AS metric_one,ROUND(gross_profit,2) AS metric_two FROM daily UNION ALL SELECT 'customer',customer_id::TEXT,order_count,ROUND(lifetime_revenue,2) FROM customer UNION ALL SELECT 'region',region,ROUND(revenue,2),ROUND(gross_profit,2) FROM region UNION ALL SELECT 'product',product,units_sold,ROUND(revenue,2) FROM product ORDER BY report_type,dimension;

CREATE OR REPLACE VIEW v_capstone_sales_kpis AS
SELECT region,product,COUNT(*) AS order_count,SUM(quantity) AS units_sold,
 SUM(quantity*unit_price) AS revenue,
 SUM(quantity*(unit_price-unit_cost)) AS gross_profit,
 ROUND(100*SUM(quantity*(unit_price-unit_cost))/NULLIF(SUM(quantity*unit_price),0),2) AS margin_pct
FROM orders GROUP BY region,product;
SELECT * FROM v_capstone_sales_kpis ORDER BY revenue DESC;

COMMIT;
