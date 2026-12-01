#!/usr/bin/env python3
"""
PostgreSQL VACUUM and Maintenance: MVCC, Dead Tuples, VACUUM and ANALYZE.

A self-contained simulation of PostgreSQL tuple-version management,
transaction visibility, dead-tuple reclamation, transaction ID freezing,
statistics collection, and automatic maintenance decisions.

Python 3.10+
Standard library only.
"""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from typing import Optional
import logging
import random
import statistics
import time


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("vacuum-maintenance")


class TransactionState(Enum):
    ACTIVE = "active"
    COMMITTED = "committed"
    ABORTED = "aborted"


class VacuumMode(Enum):
    STANDARD = "standard"
    FULL = "full"
    FREEZE = "freeze"
    ANALYZE = "analyze"


@dataclass
class TupleVersion:
    tuple_id: int
    key: str
    value: object
    xmin: int
    xmax: Optional[int] = None
    frozen: bool = False

    @property
    def deleted(self) -> bool:
        return self.xmax is not None


@dataclass
class Transaction:
    xid: int
    state: TransactionState = TransactionState.ACTIVE


@dataclass
class TableStatistics:
    live_tuples: int = 0
    dead_tuples: int = 0
    modifications_since_analyze: int = 0
    last_vacuum: Optional[float] = None
    last_analyze: Optional[float] = None
    frozen_tuples: int = 0


@dataclass
class VacuumReport:
    table_name: str
    scanned: int
    removed: int
    retained: int
    frozen: int
    duration_seconds: float


class MVCCError(Exception):
    """Base exception for transaction and MVCC failures."""


class TransactionError(MVCCError):
    pass


class MaintenanceError(Exception):
    pass


class MVCCDatabase:
    """
    Simplified MVCC engine.

    Each update creates a new tuple version.
    xmax identifies the transaction that invalidated an older version.
    An old version is removable only when no active transaction can
    require its visibility.
    """

    FREEZE_XID_AGE = 50

    def __init__(self):
        self.next_xid = 1
        self.next_tuple_id = 1
        self.transactions: dict[int, Transaction] = {}
        self.tables: dict[str, list[TupleVersion]] = defaultdict(list)
        self.statistics: dict[str, TableStatistics] = defaultdict(
            TableStatistics
        )

    def begin(self) -> Transaction:
        tx = Transaction(self.next_xid)
        self.next_xid += 1
        self.transactions[tx.xid] = tx
        logger.info("Transaction %s started", tx.xid)
        return tx

    def _validate_transaction(self, tx: Transaction) -> None:
        stored = self.transactions.get(tx.xid)
        if stored is None or stored.state != TransactionState.ACTIVE:
            raise TransactionError(
                f"Transaction {tx.xid} is not active"
            )

    def commit(self, tx: Transaction) -> None:
        self._validate_transaction(tx)
        tx.state = TransactionState.COMMITTED
        self.transactions[tx.xid].state = TransactionState.COMMITTED

    def rollback(self, tx: Transaction) -> None:
        self._validate_transaction(tx)

        # Versions inserted by an aborted transaction are invisible.
        tx.state = TransactionState.ABORTED
        self.transactions[tx.xid].state = TransactionState.ABORTED

    def insert(
        self,
        tx: Transaction,
        table: str,
        key: str,
        value: object
    ) -> int:
        self._validate_transaction(tx)

        if not table or not key:
            raise ValueError("Table and key must not be empty")

        version = TupleVersion(
            tuple_id=self.next_tuple_id,
            key=key,
            value=value,
            xmin=tx.xid
        )
        self.next_tuple_id += 1
        self.tables[table].append(version)
        self.statistics[table].modifications_since_analyze += 1

        return version.tuple_id

    def update(
        self,
        tx: Transaction,
        table: str,
        key: str,
        value: object
    ) -> None:
        self._validate_transaction(tx)

        visible = self.read(tx, table, key)

        if visible is None:
            raise MVCCError(f"Key {key!r} does not exist")

        for version in reversed(self.tables[table]):
            if (
                version.key == key
                and version.tuple_id == visible.tuple_id
            ):
                version.xmax = tx.xid
                break

        self.insert(tx, table, key, value)

    def delete(
        self,
        tx: Transaction,
        table: str,
        key: str
    ) -> None:
        self._validate_transaction(tx)

        visible = self.read(tx, table, key)

        if visible is None:
            raise MVCCError(f"Key {key!r} does not exist")

        for version in self.tables[table]:
            if version.tuple_id == visible.tuple_id:
                version.xmax = tx.xid
                self.statistics[table].modifications_since_analyze += 1
                return

    def _committed(self, xid: int) -> bool:
        tx = self.transactions.get(xid)
        return tx is not None and tx.state == TransactionState.COMMITTED

    def _visible(
        self,
        version: TupleVersion,
        tx: Transaction
    ) -> bool:
        creator_visible = (
            version.xmin == tx.xid
            or self._committed(version.xmin)
        )

        if not creator_visible:
            return False

        if version.xmin in self.transactions:
            creator = self.transactions[version.xmin]
            if creator.state == TransactionState.ABORTED:
                return False

        # A deletion by the reading transaction is immediately visible.
        if version.xmax == tx.xid:
            return False

        # An uncommitted or aborted deletion cannot hide the old version.
        if version.xmax is None:
            return True

        deleting_tx = self.transactions.get(version.xmax)

        if deleting_tx is None:
            return False

        if deleting_tx.state != TransactionState.COMMITTED:
            return True

        return False

    def read(
        self,
        tx: Transaction,
        table: str,
        key: str
    ) -> Optional[TupleVersion]:
        self._validate_transaction(tx)

        for version in reversed(self.tables[table]):
            if version.key == key and self._visible(version, tx):
                return version

        return None

    def scan(
        self,
        tx: Transaction,
        table: str
    ) -> list[TupleVersion]:
        self._validate_transaction(tx)

        latest: dict[str, TupleVersion] = {}

        for version in self.tables[table]:
            if self._visible(version, tx):
                latest[version.key] = version

        return list(latest.values())

    def oldest_active_xid(self) -> int:
        active = [
            xid
            for xid, tx in self.transactions.items()
            if tx.state == TransactionState.ACTIVE
        ]
        return min(active, default=self.next_xid)

    def vacuum(
        self,
        table: str,
        mode: VacuumMode = VacuumMode.STANDARD
    ) -> VacuumReport:
        if table not in self.tables:
            raise MaintenanceError(f"Unknown table: {table}")

        started = time.perf_counter()
        versions = self.tables[table]
        oldest_xid = self.oldest_active_xid()

        scanned = len(versions)
        removed = 0
        retained = 0
        frozen = 0
        survivors: list[TupleVersion] = []

        for version in versions:
            creator = self.transactions.get(version.xmin)

            # Aborted insertions can never become visible.
            if creator and creator.state == TransactionState.ABORTED:
                removed += 1
                continue

            deleting_tx = (
                self.transactions.get(version.xmax)
                if version.xmax is not None
                else None
            )

            # A committed deletion is removable only when every
            # potentially interested active transaction is newer.
            safely_deleted = (
                deleting_tx is not None
                and deleting_tx.state == TransactionState.COMMITTED
                and version.xmax < oldest_xid
            )

            if safely_deleted:
                removed += 1
                continue

            # A committed creator older than the freeze threshold can
            # be marked frozen to reduce future transaction-age work.
            if (
                mode in (VacuumMode.FREEZE, VacuumMode.STANDARD)
                and self._committed(version.xmin)
                and self.next_xid - version.xmin >= self.FREEZE_XID_AGE
                and not version.frozen
            ):
                version.frozen = True
                frozen += 1

            survivors.append(version)

            if version.deleted:
                retained += 1

        self.tables[table] = survivors

        stats = self.statistics[table]
        stats.live_tuples = sum(
            1 for v in survivors if not v.deleted
        )
        stats.dead_tuples = sum(
            1 for v in survivors if v.deleted
        )
        stats.frozen_tuples = sum(
            1 for v in survivors if v.frozen
        )
        stats.last_vacuum = time.time()
        duration = time.perf_counter() - started

        report = VacuumReport(
            table_name=table,
            scanned=scanned,
            removed=removed,
            retained=retained,
            frozen=frozen,
            duration_seconds=duration
        )

        logger.info(
            "VACUUM %s: scanned=%d removed=%d retained=%d frozen=%d",
            table, scanned, removed, retained, frozen
        )

        return report

    def analyze(self, table: str) -> dict:
        if table not in self.tables:
            raise MaintenanceError(f"Unknown table: {table}")

        live = [
            v for v in self.tables[table]
            if not v.deleted
            and self._committed(v.xmin)
        ]

        stats = self.statistics[table]
        stats.live_tuples = len(live)
        stats.dead_tuples = sum(
            1 for v in self.tables[table] if v.deleted
        )
        stats.modifications_since_analyze = 0
        stats.last_analyze = time.time()

        values = [
            v.value for v in live
            if isinstance(v.value, (int, float))
            and not isinstance(v.value, bool)
        ]

        result = {
            "table": table,
            "live_tuples": len(live),
            "dead_tuples": stats.dead_tuples,
            "numeric_mean": (
                statistics.mean(values) if values else None
            ),
            "distinct_keys": len({v.key for v in live})
        }

        logger.info("ANALYZE %s: %s", table, result)
        return result

    def vacuum_analyze(self, table: str) -> tuple:
        report = self.vacuum(table, VacuumMode.STANDARD)
        analysis = self.analyze(table)
        return report, analysis

    def health_report(self, table: str) -> dict:
        stats = self.statistics[table]
        total = stats.live_tuples + stats.dead_tuples

        dead_ratio = (
            stats.dead_tuples / total if total else 0.0
        )

        return {
            "table": table,
            "live_tuples": stats.live_tuples,
            "dead_tuples": stats.dead_tuples,
            "dead_tuple_ratio": round(dead_ratio, 4),
            "analyze_modifications": (
                stats.modifications_since_analyze
            ),
            "vacuum_recommended": (
                stats.dead_tuples >= 20 or dead_ratio >= 0.20
            ),
            "analyze_recommended": (
                stats.modifications_since_analyze >= 10
            )
        }


class MaintenanceScheduler:
    """
    Simplified autovacuum decision model.

    PostgreSQL uses more detailed per-table settings, insert thresholds,
    cost limits, worker availability and transaction-age safeguards.
    """

    def __init__(
        self,
        vacuum_threshold: int = 20,
        vacuum_scale_factor: float = 0.20,
        analyze_threshold: int = 10,
        analyze_scale_factor: float = 0.10
    ):
        if not 0 <= vacuum_scale_factor <= 1:
            raise ValueError("Invalid vacuum scale factor")

        if not 0 <= analyze_scale_factor <= 1:
            raise ValueError("Invalid analyze scale factor")

        self.vacuum_threshold = vacuum_threshold
        self.vacuum_scale_factor = vacuum_scale_factor
        self.analyze_threshold = analyze_threshold
        self.analyze_scale_factor = analyze_scale_factor

    def evaluate(
        self,
        live_tuples: int,
        dead_tuples: int,
        modifications: int
    ) -> dict:
        if min(live_tuples, dead_tuples, modifications) < 0:
            raise ValueError("Tuple counts cannot be negative")

        vacuum_limit = (
            self.vacuum_threshold
            + self.vacuum_scale_factor * live_tuples
        )

        analyze_limit = (
            self.analyze_threshold
            + self.analyze_scale_factor * live_tuples
        )

        return {
            "vacuum_limit": vacuum_limit,
            "analyze_limit": analyze_limit,
            "vacuum_due": dead_tuples > vacuum_limit,
            "analyze_due": modifications > analyze_limit
        }


def demonstrate() -> None:
    print("\n=== PostgreSQL MVCC and Maintenance Simulation ===")

    db = MVCCDatabase()

    # Initial committed records.
    tx1 = db.begin()
    for i in range(1, 31):
        db.insert(tx1, "employees", f"E{i}", i * 1000)
    db.commit(tx1)

    # A long-running transaction retains an older visibility horizon.
    reader = db.begin()

    # Updates create new tuple versions.
    writer = db.begin()

    for i in range(1, 16):
        db.update(writer, "employees", f"E{i}", i * 1200)

    db.commit(writer)

    print("\nLong-running transaction snapshot:")
    old_record = db.read(reader, "employees", "E1")
    print("E1 value visible to reader:", old_record.value)

    # New transactions observe the latest committed versions.
    observer = db.begin()
    current_record = db.read(observer, "employees", "E1")
    print("E1 value visible to observer:", current_record.value)
    db.commit(observer)

    # VACUUM cannot reclaim versions still potentially visible
    # to the long-running transaction.
    print("\nFirst VACUUM while reader is active:")
    first_report = db.vacuum("employees")
    print(first_report)

    db.commit(reader)

    print("\nSecond VACUUM after reader completes:")
    second_report = db.vacuum("employees")
    print(second_report)

    print("\nANALYZE:")
    print(db.analyze("employees"))

    # Demonstrate rollback and invisible inserted versions.
    aborted = db.begin()
    db.insert(aborted, "employees", "E99", 99000)
    db.rollback(aborted)

    cleanup = db.vacuum("employees", VacuumMode.FREEZE)
    print("\nAborted transaction cleanup:")
    print(cleanup)

    print("\nTable health:")
    print(db.health_report("employees"))

    scheduler = MaintenanceScheduler()

    print("\nAutovacuum threshold evaluation:")
    print(
        scheduler.evaluate(
            live_tuples=1000,
            dead_tuples=250,
            modifications=200
        )
    )

    # Invalid operations must fail explicitly.
    try:
        db.commit(aborted)
    except TransactionError as exc:
        print("\nExpected transaction error:", exc)

    print("\n=== Simulation completed ===")


if __name__ == "__main__":
    demonstrate()
