/* Day 114: SQL Security. PostgreSQL 14+ */
BEGIN;
CREATE TABLE IF NOT EXISTS customers(customer_id BIGINT PRIMARY KEY,customer_name TEXT NOT NULL,signup_date DATE NOT NULL);
CREATE TABLE IF NOT EXISTS orders(order_id BIGINT PRIMARY KEY,customer_id BIGINT NOT NULL REFERENCES customers,order_date DATE NOT NULL,region TEXT NOT NULL,channel TEXT NOT NULL,product TEXT NOT NULL,quantity INTEGER NOT NULL CHECK(quantity>0),unit_price NUMERIC(12,2) NOT NULL CHECK(unit_price>=0),unit_cost NUMERIC(12,2) NOT NULL CHECK(unit_cost>=0));
CREATE INDEX IF NOT EXISTS idx_orders_customer_date ON orders(customer_id,order_date);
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

-- Data quality control
SELECT COUNT(*) AS invalid_values FROM orders WHERE quantity<=0 OR unit_price<0 OR unit_cost<0;
-- Main topic query
SELECT rolname, rolcanlogin, rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname IN ('sql_analyst','sql_app_reader') ORDER BY rolname;

DO $$ BEGIN CREATE ROLE sql_analyst NOLOGIN; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE sql_app_reader LOGIN; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
GRANT CONNECT ON DATABASE learning_db TO sql_app_reader;
GRANT USAGE ON SCHEMA public TO sql_analyst,sql_app_reader;
GRANT SELECT ON customers,orders TO sql_analyst,sql_app_reader;
REVOKE INSERT,UPDATE,DELETE ON customers,orders FROM sql_app_reader;
GRANT sql_analyst TO sql_app_reader;
-- Review membership, ownership and default privileges before production use.

COMMIT;
