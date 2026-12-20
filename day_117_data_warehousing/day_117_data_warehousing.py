#!/usr/bin/env python3
"""Day 117: Data Warehousing. Self-contained SQL laboratory and safety examples."""
import sqlite3,sys
DAY=117
QUERY="SELECT region, product, COUNT(*) AS order_count, SUM(quantity) AS units_sold, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY region,product ORDER BY region,revenue DESC;"
PARAMS=()
SCHEMA="CREATE TABLE IF NOT EXISTS customers(customer_id INTEGER PRIMARY KEY,customer_name TEXT NOT NULL,signup_date TEXT NOT NULL);\nCREATE TABLE IF NOT EXISTS orders(order_id INTEGER PRIMARY KEY,customer_id INTEGER NOT NULL REFERENCES customers(customer_id),order_date TEXT NOT NULL,region TEXT NOT NULL,channel TEXT NOT NULL,product TEXT NOT NULL,quantity INTEGER NOT NULL CHECK(quantity>0),unit_price REAL NOT NULL CHECK(unit_price>=0),unit_cost REAL NOT NULL CHECK(unit_cost>=0));\nCREATE INDEX IF NOT EXISTS idx_orders_customer_date ON orders(customer_id,order_date);\nCREATE INDEX IF NOT EXISTS idx_orders_region_date ON orders(region,order_date);"
CUSTOMERS=[(101,"Asha","2025-11-12"),(102,"Ravi","2025-12-01"),(103,"Mira","2025-12-15"),(104,"Kabir","2025-12-20"),(105,"Nila","2025-12-28"),(106,"Dev","2025-12-30")]
ORDERS=[
    (1, 101, "2026-01-01", "North", "Online", "Laptop", 1, 1200, 800),
    (2, 102, "2026-01-01", "South", "Store", "Mouse", 2, 25, 10),
    (3, 103, "2026-01-02", "East", "Online", "Keyboard", 1, 75, 40),
    (4, 101, "2026-01-03", "North", "Online", "Monitor", 1, 300, 180),
    (5, 104, "2026-01-04", "West", "Partner", "Laptop", 1, 1100, 760),
    (6, 102, "2026-01-05", "South", "Store", "Keyboard", 2, 70, 35),
    (7, 105, "2026-01-06", "East", "Online", "Mouse", 3, 24, 9),
    (8, 103, "2026-01-07", "East", "Online", "Monitor", 1, 320, 190),
    (9, 106, "2026-01-08", "West", "Partner", "Laptop", 1, 1150, 790),
    (10, 101, "2026-01-09", "North", "Online", "Mouse", 4, 22, 8),
    (11, 104, "2026-01-10", "West", "Partner", "Monitor", 1, 310, 185),
    (12, 105, "2026-01-12", "East", "Online", "Laptop", 1, 1250, 820),
    (13, 106, "2026-01-13", "West", "Partner", "Keyboard", 1, 80, 42),
    (14, 102, "2026-01-15", "South", "Store", "Monitor", 1, 290, 175)
]
def connect():
    db=sqlite3.connect(":memory:");db.row_factory=sqlite3.Row;db.execute("PRAGMA foreign_keys=ON");db.executescript(SCHEMA);return db
def seed(db):
    with db:
        db.executemany("INSERT INTO customers VALUES(?,?,?)",CUSTOMERS)
        db.executemany("INSERT INTO orders VALUES(?,?,?,?,?,?,?,?,?)",ORDERS)
def validate(db):
    bad=db.execute("SELECT COUNT(*) FROM orders o LEFT JOIN customers c USING(customer_id) WHERE c.customer_id IS NULL OR quantity<=0 OR unit_price<0 OR unit_cost<0").fetchone()[0]
    if bad: raise ValueError(f"Invalid rows: {bad}")

def load_star_schema(connection):
    connection.executescript("""
    CREATE TABLE dim_region(region_key INTEGER PRIMARY KEY,region_name TEXT UNIQUE NOT NULL);
    CREATE TABLE dim_product(product_key INTEGER PRIMARY KEY,product_name TEXT UNIQUE NOT NULL);
    CREATE TABLE fact_sales(order_id INTEGER PRIMARY KEY,region_key INTEGER NOT NULL REFERENCES dim_region,product_key INTEGER NOT NULL REFERENCES dim_product,quantity INTEGER NOT NULL,sales_amount REAL NOT NULL,gross_profit REAL NOT NULL);
    INSERT OR IGNORE INTO dim_region(region_name) SELECT DISTINCT region FROM orders;
    INSERT OR IGNORE INTO dim_product(product_name) SELECT DISTINCT product FROM orders;
    INSERT OR IGNORE INTO fact_sales SELECT o.order_id,r.region_key,p.product_key,o.quantity,o.quantity*o.unit_price,o.quantity*(o.unit_price-o.unit_cost) FROM orders o JOIN dim_region r ON r.region_name=o.region JOIN dim_product p ON p.product_name=o.product;
    """)

def main():
    db=connect()
    try:
        seed(db);validate(db)
        print("DAY 117: Data Warehousing")
        load_star_schema(db); print("Star schema loaded; fact grain = one row per order line.")
        return 0
    except (sqlite3.Error,ValueError,PermissionError) as exc:
        print("Execution failed:",exc,file=sys.stderr);return 1
    finally: db.close()
if __name__=="__main__": raise SystemExit(main())
