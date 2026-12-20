#!/usr/bin/env python3
"""Day 115: SQL Injection. Self-contained SQL laboratory and safety examples."""
import sqlite3,sys
DAY=115
QUERY="SELECT order_id,customer_id,order_date,product,quantity*unit_price AS revenue FROM orders WHERE customer_id=? ORDER BY order_date;"
PARAMS=(101,)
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

def safe_lookup(connection,customer_id):
    if isinstance(customer_id,bool) or not isinstance(customer_id,int) or customer_id<=0: raise ValueError("customer_id must be a positive integer")
    return connection.execute("SELECT order_id,order_date,product FROM orders WHERE customer_id=? ORDER BY order_date",(customer_id,)).fetchall()

def main():
    db=connect()
    try:
        seed(db);validate(db)
        print("DAY 115: SQL Injection")
        rows=safe_lookup(db,101); print("Bound customer lookup:",[tuple(r) for r in rows])
        return 0
    except (sqlite3.Error,ValueError,PermissionError) as exc:
        print("Execution failed:",exc,file=sys.stderr);return 1
    finally: db.close()
if __name__=="__main__": raise SystemExit(main())
