#!/usr/bin/env python3
"""
Analytical SQL: Cohort Analysis, Retention, Conversion Rates, and Segmentation.

Uses SQLite to demonstrate analytical queries with a portable Python interface.
"""

from __future__ import annotations

import argparse
import sqlite3
import sys
from datetime import date, datetime, timedelta
from typing import Any


SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    user_id INTEGER PRIMARY KEY,
    signup_date TEXT NOT NULL,
    country TEXT NOT NULL,
    acquisition_channel TEXT NOT NULL,
    device_type TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS events (
    event_id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(user_id),
    event_type TEXT NOT NULL,
    event_date TEXT NOT NULL,
    revenue REAL NOT NULL DEFAULT 0 CHECK (revenue >= 0)
);

CREATE INDEX IF NOT EXISTS idx_events_user_date
ON events(user_id, event_date);

CREATE INDEX IF NOT EXISTS idx_events_type_date
ON events(event_type, event_date);

CREATE INDEX IF NOT EXISTS idx_users_signup
ON users(signup_date);
"""


def connect() -> sqlite3.Connection:
    connection = sqlite3.connect(":memory:")
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    connection.executescript(SCHEMA)
    return connection


def seed_data(connection: sqlite3.Connection) -> None:
    users = [
        (1, "2026-01-01", "India", "Organic", "Mobile"),
        (2, "2026-01-01", "USA", "Paid", "Desktop"),
        (3, "2026-01-02", "India", "Referral", "Mobile"),
        (4, "2026-01-02", "UK", "Organic", "Desktop"),
        (5, "2026-01-03", "USA", "Paid", "Mobile"),
        (6, "2026-01-03", "India", "Organic", "Desktop"),
        (7, "2026-01-04", "UK", "Referral", "Mobile"),
        (8, "2026-01-04", "India", "Paid", "Mobile"),
    ]

    events = [
        (1, "signup", "2026-01-01", 0),
        (1, "active", "2026-01-01", 0),
        (1, "active", "2026-01-02", 0),
        (1, "purchase", "2026-01-03", 120),
        (2, "signup", "2026-01-01", 0),
        (2, "active", "2026-01-01", 0),
        (2, "purchase", "2026-01-02", 200),
        (3, "signup", "2026-01-02", 0),
        (3, "active", "2026-01-02", 0),
        (3, "active", "2026-01-03", 0),
        (3, "purchase", "2026-01-04", 80),
        (4, "signup", "2026-01-02", 0),
        (4, "active", "2026-01-03", 0),
        (5, "signup", "2026-01-03", 0),
        (5, "active", "2026-01-03", 0),
        (5, "purchase", "2026-01-05", 150),
        (6, "signup", "2026-01-03", 0),
        (6, "active", "2026-01-04", 0),
        (7, "signup", "2026-01-04", 0),
        (7, "active", "2026-01-04", 0),
        (8, "signup", "2026-01-04", 0),
        (8, "active", "2026-01-05", 0),
        (8, "purchase", "2026-01-06", 300),
    ]

    with connection:
        connection.executemany(
            """
            INSERT INTO users
            (user_id, signup_date, country, acquisition_channel, device_type)
            VALUES (?, ?, ?, ?, ?)
            """,
            users,
        )
        connection.executemany(
            """
            INSERT INTO events (user_id, event_type, event_date, revenue)
            VALUES (?, ?, ?, ?)
            """,
            events,
        )


def execute_report(
    connection: sqlite3.Connection,
    title: str,
    query: str,
    parameters: tuple[Any, ...] = (),
) -> None:
    print(f"\n{'=' * 75}\n{title}\n{'=' * 75}")

    rows = connection.execute(query, parameters).fetchall()

    if not rows:
        print("No results.")
        return

    headers = rows[0].keys()
    print(" | ".join(headers))
    print("-" * 75)

    for row in rows:
        print(" | ".join(str(row[column]) for column in headers))


def cohort_analysis(connection: sqlite3.Connection) -> None:
    execute_report(
        connection,
        "MONTHLY COHORT ANALYSIS",
        """
        WITH user_cohorts AS (
            SELECT
                user_id,
                substr(signup_date, 1, 7) AS cohort_month
            FROM users
        ),
        monthly_activity AS (
            SELECT DISTINCT
                user_id,
                substr(event_date, 1, 7) AS activity_month
            FROM events
            WHERE event_type = 'active'
        ),
        cohort_activity AS (
            SELECT
                c.cohort_month,
                CAST(
                    (CAST(substr(a.activity_month, 1, 4) AS INTEGER)
                     - CAST(substr(c.cohort_month, 1, 4) AS INTEGER)) * 12
                    +
                    (CAST(substr(a.activity_month, 6, 2) AS INTEGER)
                     - CAST(substr(c.cohort_month, 6, 2) AS INTEGER))
                    AS INTEGER
                ) AS cohort_period,
                COUNT(DISTINCT a.user_id) AS retained_users
            FROM user_cohorts c
            JOIN monthly_activity a ON c.user_id = a.user_id
            WHERE a.activity_month >= c.cohort_month
            GROUP BY c.cohort_month, cohort_period
        ),
        cohort_sizes AS (
            SELECT cohort_month, COUNT(*) AS cohort_size
            FROM user_cohorts
            GROUP BY cohort_month
        )
        SELECT
            a.cohort_month,
            a.cohort_period,
            s.cohort_size,
            a.retained_users,
            ROUND(
                100.0 * a.retained_users / NULLIF(s.cohort_size, 0),
                2
            ) AS retention_percentage
        FROM cohort_activity a
        JOIN cohort_sizes s USING (cohort_month)
        ORDER BY a.cohort_month, a.cohort_period
        """,
    )


def retention_analysis(connection: sqlite3.Connection) -> None:
    execute_report(
        connection,
        "DAY-LEVEL RETENTION ANALYSIS",
        """
        WITH first_activity AS (
            SELECT
                user_id,
                MIN(event_date) AS first_date
            FROM events
            WHERE event_type = 'active'
            GROUP BY user_id
        ),
        activity AS (
            SELECT DISTINCT
                user_id,
                event_date
            FROM events
            WHERE event_type = 'active'
        )
        SELECT
            f.first_date AS cohort_date,
            CAST(
                julianday(a.event_date) - julianday(f.first_date)
                AS INTEGER
            ) AS day_number,
            COUNT(DISTINCT a.user_id) AS active_users,
            ROUND(
                100.0 * COUNT(DISTINCT a.user_id)
                / NULLIF(COUNT(DISTINCT f.user_id), 0),
                2
            ) AS retention_percentage
        FROM first_activity f
        JOIN activity a ON a.user_id = f.user_id
        WHERE a.event_date >= f.first_date
        GROUP BY f.first_date, day_number
        ORDER BY f.first_date, day_number
        """,
    )


def conversion_analysis(connection: sqlite3.Connection) -> None:
    execute_report(
        connection,
        "SIGNUP TO PURCHASE CONVERSION",
        """
        WITH user_funnel AS (
            SELECT
                u.user_id,
                MAX(CASE WHEN e.event_type = 'signup' THEN 1 ELSE 0 END)
                    AS signed_up,
                MAX(CASE WHEN e.event_type = 'active' THEN 1 ELSE 0 END)
                    AS activated,
                MAX(CASE WHEN e.event_type = 'purchase' THEN 1 ELSE 0 END)
                    AS purchased
            FROM users u
            LEFT JOIN events e ON e.user_id = u.user_id
            GROUP BY u.user_id
        )
        SELECT
            COUNT(*) AS total_users,
            SUM(signed_up) AS signups,
            SUM(activated) AS activated_users,
            SUM(purchased) AS purchasing_users,
            ROUND(
                100.0 * SUM(activated) / NULLIF(SUM(signed_up), 0), 2
            ) AS signup_to_activation_percentage,
            ROUND(
                100.0 * SUM(purchased) / NULLIF(SUM(signed_up), 0), 2
            ) AS signup_to_purchase_percentage,
            ROUND(
                100.0 * SUM(purchased) / NULLIF(SUM(activated), 0), 2
            ) AS activation_to_purchase_percentage
        FROM user_funnel
        """,
    )


def segmentation_analysis(connection: sqlite3.Connection) -> None:
    execute_report(
        connection,
        "REVENUE SEGMENTATION BY ACQUISITION CHANNEL",
        """
        WITH user_metrics AS (
            SELECT
                u.user_id,
                u.acquisition_channel,
                u.country,
                u.device_type,
                COUNT(CASE WHEN e.event_type = 'active' THEN 1 END)
                    AS activity_events,
                COUNT(CASE WHEN e.event_type = 'purchase' THEN 1 END)
                    AS purchases,
                COALESCE(SUM(
                    CASE WHEN e.event_type = 'purchase'
                    THEN e.revenue ELSE 0 END
                ), 0) AS total_revenue
            FROM users u
            LEFT JOIN events e ON e.user_id = u.user_id
            GROUP BY
                u.user_id,
                u.acquisition_channel,
                u.country,
                u.device_type
        )
        SELECT
            acquisition_channel,
            COUNT(*) AS users,
            SUM(purchases) AS purchases,
            ROUND(SUM(total_revenue), 2) AS revenue,
            ROUND(AVG(total_revenue), 2) AS revenue_per_user,
            ROUND(AVG(activity_events), 2) AS average_activity_events
        FROM user_metrics
        GROUP BY acquisition_channel
        ORDER BY revenue DESC
        """,
    )

    execute_report(
        connection,
        "USER VALUE SEGMENTATION",
        """
        WITH user_revenue AS (
            SELECT
                u.user_id,
                u.country,
                u.device_type,
                COALESCE(SUM(
                    CASE WHEN e.event_type = 'purchase'
                    THEN e.revenue ELSE 0 END
                ), 0) AS revenue
            FROM users u
            LEFT JOIN events e ON e.user_id = u.user_id
            GROUP BY u.user_id, u.country, u.device_type
        )
        SELECT
            user_id,
            country,
            device_type,
            revenue,
            CASE
                WHEN revenue >= 200 THEN 'High Value'
                WHEN revenue >= 100 THEN 'Medium Value'
                ELSE 'Low Value'
            END AS customer_segment
        FROM user_revenue
        ORDER BY revenue DESC, user_id
        """,
    )


def validate_data(connection: sqlite3.Connection) -> None:
    invalid = connection.execute(
        """
        SELECT COUNT(*)
        FROM events e
        LEFT JOIN users u ON u.user_id = e.user_id
        WHERE u.user_id IS NULL
           OR date(e.event_date) IS NULL
           OR e.revenue < 0
        """
    ).fetchone()[0]

    if invalid:
        raise ValueError(f"Data validation failed: {invalid} invalid events.")

    duplicate_events = connection.execute(
        """
        SELECT COUNT(*)
        FROM (
            SELECT user_id, event_type, event_date
            FROM events
            GROUP BY user_id, event_type, event_date
            HAVING COUNT(*) > 1
        )
        """
    ).fetchone()[0]

    if duplicate_events:
        print(
            f"Warning: {duplicate_events} duplicate user-event-date groups "
            "exist. Retention uses DISTINCT users."
        )


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Analytical SQL cohort and conversion analysis."
    )
    parser.add_argument(
        "--demo",
        action="store_true",
        help="Run the built-in demonstration dataset.",
    )
    args = parser.parse_args()

    if not args.demo:
        parser.print_help()
        return

    connection = connect()

    try:
        seed_data(connection)
        validate_data(connection)

        cohort_analysis(connection)
        retention_analysis(connection)
        conversion_analysis(connection)
        segmentation_analysis(connection)

        print("\nAll analytical reports completed successfully.")

    except (sqlite3.Error, ValueError) as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(1)

    finally:
        connection.close()


if __name__ == "__main__":
    main()
