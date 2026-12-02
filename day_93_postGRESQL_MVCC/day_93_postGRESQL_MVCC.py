#!/usr/bin/env python3
"""
PostgreSQL MVCC: Multi-Version Concurrency Control
--------------------------------------------------
Executable MVCC simulation covering:
- Transaction identifiers and transaction states
- Tuple version creation
- Snapshot isolation and tuple visibility
- INSERT, UPDATE and DELETE version semantics
- Read Committed and Repeatable Read behavior
- Concurrent transaction scenarios
- Write-write conflict detection
- Vacuum and dead tuple cleanup
- Transaction history and debugging
- Automated assertions

Python 3.10+
Standard library only.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Any
from copy import deepcopy
from threading import RLock


class IsolationLevel(Enum):
    READ_COMMITTED = "READ COMMITTED"
    REPEATABLE_READ = "REPEATABLE READ"
    SERIALIZABLE = "SERIALIZABLE"


class TransactionStatus(Enum):
    IN_PROGRESS = "IN_PROGRESS"
    COMMITTED = "COMMITTED"
    ABORTED = "ABORTED"


class MVCCError(Exception):
    pass


class TransactionAborted(MVCCError):
    pass


class WriteConflict(MVCCError):
    pass


class RecordNotFound(MVCCError):
    pass


@dataclass(frozen=True)
class Snapshot:
    xmin: int
    xmax: int
    active_xids: frozenset[int]
    owner_xid: int

    def contains(self, xid: int) -> bool:
        """Determine whether an XID was visible to this snapshot."""
        if xid == self.owner_xid:
            return True

        if xid < self.xmin or xid >= self.xmax:
            return False

        return xid not in self.active_xids


@dataclass
class TupleVersion:
    key: Any
    data: dict[str, Any]
    xmin: int
    xmax: int | None = None
    ctid: int = 0

    def __repr__(self) -> str:
        return (
            f"TupleVersion(key={self.key!r}, "
            f"data={self.data}, xmin={self.xmin}, "
            f"xmax={self.xmax}, ctid={self.ctid})"
        )


@dataclass
class Transaction:
    xid: int
    isolation: IsolationLevel
    snapshot: Snapshot | None = None
    status: TransactionStatus = TransactionStatus.IN_PROGRESS
    write_keys: set[Any] = field(default_factory=set)
    read_versions: dict[Any, int] = field(default_factory=dict)


class MVCCDatabase:
    """
    Educational MVCC engine.

    Each UPDATE creates a new physical tuple version.
    The old version receives xmax.
    Transaction commit status determines visibility.
    """

    def __init__(self):
        self._next_xid = 1
        self._next_ctid = 1
        self.transactions: dict[int, TransactionStatus] = {}
        self.versions: dict[Any, list[TupleVersion]] = {}
        self.active: dict[int, Transaction] = {}
        self.history: list[str] = []
        self.lock = RLock()

    def _log(self, message: str) -> None:
        self.history.append(message)
        print(f"[MVCC] {message}")

    def begin(
        self,
        isolation: IsolationLevel = IsolationLevel.READ_COMMITTED,
    ) -> Transaction:
        with self.lock:
            xid = self._next_xid
            self._next_xid += 1

            transaction = Transaction(xid, isolation)
            self.transactions[xid] = TransactionStatus.IN_PROGRESS
            self.active[xid] = transaction

            transaction.snapshot = self._create_snapshot(xid)

            self._log(
                f"BEGIN xid={xid}, isolation={isolation.value}"
            )
            return transaction

    def _create_snapshot(self, owner_xid: int) -> Snapshot:
        active = frozenset(self.active.keys())
        xmax = self._next_xid
        xmin = min(active) if active else xmax

        return Snapshot(xmin, xmax, active, owner_xid)

    def _validate_transaction(self, tx: Transaction) -> None:
        if tx.status != TransactionStatus.IN_PROGRESS:
            raise TransactionAborted(
                f"Transaction {tx.xid} is not active."
            )

    def _statement_snapshot(self, tx: Transaction) -> Snapshot:
        self._validate_transaction(tx)

        if tx.isolation == IsolationLevel.READ_COMMITTED:
            return self._create_snapshot(tx.xid)

        assert tx.snapshot is not None
        return tx.snapshot

    def _committed(self, xid: int) -> bool:
        if xid == 0:
            return True

        return (
            self.transactions.get(xid)
            == TransactionStatus.COMMITTED
        )

    def _visible(
        self,
        version: TupleVersion,
        snapshot: Snapshot,
    ) -> bool:
        """
        Tuple visibility rules:

        1. Insert must be committed and visible.
        2. Own transaction inserts are visible.
        3. A tuple deleted by an invisible transaction remains visible.
        4. A tuple deleted by a visible transaction is invisible.
        """

        inserted_visible = (
            version.xmin == snapshot.owner_xid
            or (
                self._committed(version.xmin)
                and snapshot.contains(version.xmin)
            )
        )

        if not inserted_visible:
            return False

        if version.xmax is None:
            return True

        deleted_visible = (
            version.xmax == snapshot.owner_xid
            or (
                self._committed(version.xmax)
                and snapshot.contains(version.xmax)
            )
        )

        return not deleted_visible

    def _visible_version(
        self,
        key: Any,
        snapshot: Snapshot,
    ) -> TupleVersion | None:
        candidates = self.versions.get(key, [])

        for version in reversed(candidates):
            if self._visible(version, snapshot):
                return version

        return None

    def get(self, tx: Transaction, key: Any) -> dict | None:
        with self.lock:
            snapshot = self._statement_snapshot(tx)
            version = self._visible_version(key, snapshot)

            if version is None:
                self._log(
                    f"READ xid={tx.xid}, key={key}: NOT FOUND"
                )
                return None

            tx.read_versions[key] = version.ctid

            self._log(
                f"READ xid={tx.xid}, key={key}, "
                f"ctid={version.ctid}, xmin={version.xmin}"
            )

            return deepcopy(version.data)

    def scan(self, tx: Transaction) -> list[dict]:
        with self.lock:
            snapshot = self._statement_snapshot(tx)
            result = []

            for key in sorted(
                self.versions,
                key=lambda item: str(item),
            ):
                version = self._visible_version(key, snapshot)

                if version is not None:
                    result.append({
                        "key": key,
                        "data": deepcopy(version.data),
                        "xmin": version.xmin,
                        "ctid": version.ctid,
                    })

            return result

    def insert(
        self,
        tx: Transaction,
        key: Any,
        data: dict[str, Any],
    ) -> None:
        with self.lock:
            self._validate_transaction(tx)

            if not isinstance(data, dict) or not data:
                raise ValueError("Record data must be a nonempty dictionary.")

            if self.get(tx, key) is not None:
                raise MVCCError(f"Duplicate visible key: {key}")

            self._create_version(tx, key, data)
            tx.write_keys.add(key)

            self._log(f"INSERT xid={tx.xid}, key={key}")

    def update(
        self,
        tx: Transaction,
        key: Any,
        changes: dict[str, Any],
    ) -> None:
        with self.lock:
            self._validate_transaction(tx)

            if not changes:
                raise ValueError("Update changes cannot be empty.")

            snapshot = self._statement_snapshot(tx)
            old = self._visible_version(key, snapshot)

            if old is None:
                raise RecordNotFound(key)

            if old.xmax is not None:
                raise WriteConflict(
                    f"Tuple {key} has already been modified."
                )

            # Repeatable Read cannot update a tuple changed
            # by another transaction after its snapshot.
            if (
                tx.isolation != IsolationLevel.READ_COMMITTED
                and old.xmin != tx.xid
                and not snapshot.contains(old.xmin)
            ):
                raise WriteConflict(
                    "Tuple is outside the transaction snapshot."
                )

            if old.xmin != tx.xid:
                if not self._committed(old.xmin):
                    raise WriteConflict("Uncommitted tuple cannot be updated.")

            merged = deepcopy(old.data)
            merged.update(changes)

            old.xmax = tx.xid
            self._create_version(tx, key, merged)
            tx.write_keys.add(key)

            self._log(
                f"UPDATE xid={tx.xid}, key={key}, "
                f"old_ctid={old.ctid}"
            )

    def delete(self, tx: Transaction, key: Any) -> None:
        with self.lock:
            self._validate_transaction(tx)

            snapshot = self._statement_snapshot(tx)
            old = self._visible_version(key, snapshot)

            if old is None:
                raise RecordNotFound(key)

            if old.xmax is not None:
                raise WriteConflict("Tuple already has a deletion marker.")

            old.xmax = tx.xid
            tx.write_keys.add(key)

            self._log(
                f"DELETE xid={tx.xid}, key={key}, "
                f"ctid={old.ctid}"
            )

    def _create_version(
        self,
        tx: Transaction,
        key: Any,
        data: dict,
    ) -> None:
        version = TupleVersion(
            key=key,
            data=deepcopy(data),
            xmin=tx.xid,
            ctid=self._next_ctid,
        )

        self._next_ctid += 1
        self.versions.setdefault(key, []).append(version)

    def commit(self, tx: Transaction) -> None:
        with self.lock:
            self._validate_transaction(tx)

            # Validate that the transaction has not overwritten
            # a concurrently committed version.
            for key in tx.write_keys:
                own_versions = [
                    v for v in self.versions.get(key, [])
                    if v.xmin == tx.xid
                ]

                if not own_versions:
                    continue

                for version in self.versions[key]:
                    if (
                        version.xmin != tx.xid
                        and version.xmax == tx.xid
                        and not self._committed(version.xmin)
                    ):
                        self.abort(tx)
                        raise WriteConflict(
                            f"Concurrent modification of {key}"
                        )

            tx.status = TransactionStatus.COMMITTED
            self.transactions[tx.xid] = TransactionStatus.COMMITTED
            self.active.pop(tx.xid, None)

            self._log(f"COMMIT xid={tx.xid}")

    def abort(self, tx: Transaction) -> None:
        with self.lock:
            self._validate_transaction(tx)

            tx.status = TransactionStatus.ABORTED
            self.transactions[tx.xid] = TransactionStatus.ABORTED
            self.active.pop(tx.xid, None)

            self._log(f"ABORT xid={tx.xid}")

    def vacuum(self) -> int:
        """
        Remove obsolete versions safely.

        Active transactions define the oldest cleanup horizon.
        Aborted inserts are removable.
        Committed deletions are removable when no active
        transaction can still require the old version.
        """

        with self.lock:
            horizon = (
                min(self.active.keys())
                if self.active
                else self._next_xid
            )

            removed = 0

            for key in list(self.versions):
                retained = []

                for version in self.versions[key]:
                    xmin_status = self.transactions.get(version.xmin)

                    inserted_aborted = (
                        xmin_status == TransactionStatus.ABORTED
                    )

                    deleted_committed = (
                        version.xmax is not None
                        and version.xmax < horizon
                        and self.transactions.get(version.xmax)
                        == TransactionStatus.COMMITTED
                    )

                    if inserted_aborted or deleted_committed:
                        removed += 1
                    else:
                        retained.append(version)

                if retained:
                    self.versions[key] = retained
                else:
                    del self.versions[key]

            self._log(
                f"VACUUM horizon={horizon}, removed={removed}"
            )

            return removed

    def inspect(self, key: Any) -> None:
        print(f"\nPhysical tuple versions for {key}:")
        for version in self.versions.get(key, []):
            print(" ", version)

    def show_transactions(self) -> None:
        print("\nTransaction status:")
        for xid, status in sorted(self.transactions.items()):
            print(f"  xid={xid}: {status.value}")


def run_demo() -> None:
    print("=" * 65)
    print("POSTGRESQL MVCC SIMULATION")
    print("=" * 65)

    db = MVCCDatabase()

    # Initial committed tuple.
    tx1 = db.begin()
    db.insert(
        tx1,
        101,
        {"name": "Alice", "balance": 5000},
    )
    db.commit(tx1)

    # A long-running transaction captures a snapshot.
    reader = db.begin(IsolationLevel.REPEATABLE_READ)

    print("\nReader's initial result:")
    assert db.get(reader, 101)["balance"] == 5000

    # Another transaction creates a new tuple version.
    writer = db.begin()
    db.update(writer, 101, {"balance": 7000})
    db.commit(writer)

    # Old snapshot continues to see the previous committed version.
    print("\nRepeatable Read result after concurrent UPDATE:")
    assert db.get(reader, 101)["balance"] == 5000

    # A fresh transaction sees the updated version.
    fresh = db.begin()
    assert db.get(fresh, 101)["balance"] == 7000
    db.commit(fresh)

    # Reader ends.
    db.commit(reader)

    db.inspect(101)

    # Read Committed obtains a new snapshot for each statement.
    rc = db.begin(IsolationLevel.READ_COMMITTED)
    assert db.get(rc, 101)["balance"] == 7000

    modifier = db.begin()
    db.update(modifier, 101, {"balance": 9000})
    db.commit(modifier)

    assert db.get(rc, 101)["balance"] == 9000
    db.commit(rc)

    # DELETE creates a logical deletion marker.
    deleter = db.begin()
    db.delete(deleter, 101)
    db.commit(deleter)

    check = db.begin()
    assert db.get(check, 101) is None
    db.commit(check)

    # Insert an aborted tuple.
    failed = db.begin()
    db.insert(
        failed,
        202,
        {"name": "Temporary", "balance": 100},
    )
    db.abort(failed)

    # Aborted insertion must never become visible.
    verifier = db.begin()
    assert db.get(verifier, 202) is None
    db.commit(verifier)

    db.inspect(101)
    db.show_transactions()

    removed = db.vacuum()
    print(f"\nVacuum removed {removed} obsolete tuple versions.")

    db.inspect(101)

    print("\nAll MVCC assertions passed.")
    print("Final visible rows:")

    final_tx = db.begin()
    print(db.scan(final_tx))
    db.commit(final_tx)


if __name__ == "__main__":
    run_demo()
