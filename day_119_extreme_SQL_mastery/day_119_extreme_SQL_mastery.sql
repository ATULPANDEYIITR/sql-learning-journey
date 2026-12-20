/* Day 119: Extreme SQL Mastery. PostgreSQL 14+ learning script. */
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
WITH RECURSIVE calendar(day) AS (SELECT MIN(order_date) FROM orders UNION ALL SELECT day+1 FROM calendar WHERE day < (SELECT MAX(order_date) FROM orders)), daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY order_date), filled AS (SELECT c.day,COALESCE(d.revenue,0) AS revenue FROM calendar c LEFT JOIN daily d ON d.order_date=c.day), analytics AS (SELECT day,revenue,AVG(revenue) OVER(ORDER BY day ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_three_days,LAG(revenue) OVER(ORDER BY day) AS previous_day,SUM(revenue) OVER(ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue FROM filled) SELECT day,revenue,ROUND(rolling_three_days,2) AS rolling_three_days,previous_day,ROUND(running_revenue,2) AS running_revenue,ROUND(100.0*(revenue-previous_day)/NULLIF(previous_day,0),2) AS change_pct FROM analytics ORDER BY day;

CREATE INDEX IF NOT EXISTS idx_orders_date_product ON orders(order_date,product);
ANALYZE orders;
EXPLAIN
WITH RECURSIVE calendar(day) AS (SELECT MIN(order_date) FROM orders UNION ALL SELECT day+1 FROM calendar WHERE day < (SELECT MAX(order_date) FROM orders)), daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY order_date), filled AS (SELECT c.day,COALESCE(d.revenue,0) AS revenue FROM calendar c LEFT JOIN daily d ON d.order_date=c.day), analytics AS (SELECT day,revenue,AVG(revenue) OVER(ORDER BY day ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_three_days,LAG(revenue) OVER(ORDER BY day) AS previous_day,SUM(revenue) OVER(ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue FROM filled) SELECT day,revenue,ROUND(rolling_three_days,2) AS rolling_three_days,previous_day,ROUND(running_revenue,2) AS running_revenue,ROUND(100.0*(revenue-previous_day)/NULLIF(previous_day,0),2) AS change_pct FROM analytics ORDER BY day;
-- In a controlled environment use EXPLAIN (ANALYZE, BUFFERS) to measure actual execution.

COMMIT;
