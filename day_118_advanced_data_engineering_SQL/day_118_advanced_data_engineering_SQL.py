#!/usr/bin/env python3
"""Day 118: Advanced Data Engineering SQL. Repeatable SQLite practice implementation."""
import sqlite3,sys
DAY=118
QUERY="WITH ranked AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY order_id ORDER BY source_updated_at DESC,ingest_id DESC) AS version_no FROM staging_orders) SELECT order_id,customer_id,order_date,region,product,quantity,unit_price,unit_cost FROM ranked WHERE version_no=1 ORDER BY order_id;"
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
    if bad: raise ValueError("Data-quality checks failed")

def deduplicate_batch(batch):
    latest={}
    for row in batch:
        key=row["order_id"]
        if key not in latest or row["source_updated_at"]>latest[key]["source_updated_at"]:
            latest[key]=row
    return list(latest.values())

def incremental_upsert(connection, batch):
    """Idempotent merge keyed by order_id; rerunning a batch does not duplicate rows."""
    selected=deduplicate_batch(batch)
    with connection:
        connection.executemany(
            "INSERT INTO orders VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(order_id) DO UPDATE SET customer_id=excluded.customer_id,order_date=excluded.order_date,region=excluded.region,channel=excluded.channel,product=excluded.product,quantity=excluded.quantity,unit_price=excluded.unit_price,unit_cost=excluded.unit_cost",
            [(r["order_id"],r["customer_id"],r["order_date"],r["region"],r["channel"],r["product"],r["quantity"],r["unit_price"],r["unit_cost"]) for r in selected],
        )

def main():
    db=connect()
    try:
        seed(db)
        print("DAY 118: Advanced Data Engineering SQL")
        print("ETL demo: unique source keys =",len({row[0] for row in ORDERS}),"; reprocessing should not duplicate order_id.")
        return 0
    except (sqlite3.Error,ValueError) as exc:
        print("Execution failed:",exc,file=sys.stderr);return 1
    finally: db.close()
if __name__=="__main__": raise SystemExit(main())
