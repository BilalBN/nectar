"""SQLite storage for the Nectar sync server.

The server keeps only sealed (encrypted) changes and the devices allowed to
read them. It can't read any entry: the key stays on your devices.
"""

from __future__ import annotations

import hashlib
import secrets
import sqlite3
import threading
import time
from contextlib import contextmanager
from pathlib import Path

SCHEMA = """
CREATE TABLE IF NOT EXISTS devices (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    token_hash  TEXT NOT NULL UNIQUE,
    created     INTEGER NOT NULL,
    last_seen   INTEGER,
    revoked     INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS codes (
    code_hash   TEXT PRIMARY KEY,
    kind        TEXT NOT NULL,          -- 'setup' or 'invite'
    expires     INTEGER NOT NULL,
    used        INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS ops (
    seq         INTEGER PRIMARY KEY AUTOINCREMENT,
    op_id       TEXT NOT NULL UNIQUE,
    device_id   TEXT NOT NULL,
    blob        TEXT NOT NULL,
    created     INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""

SETUP_CODE_HOURS = 24
INVITE_MINUTES = 15


def _hash(secret: str) -> str:
    return hashlib.sha256(secret.encode()).hexdigest()


def _now() -> int:
    return int(time.time())


class Store:
    def __init__(self, path: Path | str):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._db = sqlite3.connect(self.path, check_same_thread=False)
        self._db.row_factory = sqlite3.Row
        self._db.execute("PRAGMA journal_mode=WAL")
        self._db.execute("PRAGMA foreign_keys=ON")
        self._db.executescript(SCHEMA)
        self._db.commit()

    @contextmanager
    def tx(self):
        with self._lock:
            try:
                yield self._db
                self._db.commit()
            except Exception:
                self._db.rollback()
                raise

    def close(self) -> None:
        self._db.close()

    # -------------------------------------------------------------- codes

    def new_code(self, kind: str) -> str:
        """A one-time code: 'setup' (24 h, for the first device or recovery)
        or 'invite' (15 min, made by a signed-in device for a new one)."""
        if kind == "setup":
            code = "-".join(secrets.token_hex(2).upper() for _ in range(4))
            ttl = SETUP_CODE_HOURS * 3600
        else:
            code = secrets.token_urlsafe(18)
            ttl = INVITE_MINUTES * 60
        with self.tx() as db:
            db.execute(
                "INSERT INTO codes (code_hash, kind, expires) VALUES (?, ?, ?)",
                (_hash(self._norm(kind, code)), kind, _now() + ttl),
            )
        return code

    @staticmethod
    def _norm(kind: str, code: str) -> str:
        code = code.strip()
        return code.upper().replace(" ", "") if kind == "setup" else code

    def use_code(self, kind: str, code: str) -> bool:
        """Marks the code used. False if unknown, used or expired."""
        with self.tx() as db:
            row = db.execute(
                "SELECT expires, used FROM codes WHERE code_hash = ? AND kind = ?",
                (_hash(self._norm(kind, code)), kind),
            ).fetchone()
            if row is None or row["used"] or row["expires"] < _now():
                return False
            db.execute(
                "UPDATE codes SET used = 1 WHERE code_hash = ?",
                (_hash(self._norm(kind, code)),),
            )
            return True

    # ------------------------------------------------------------ devices

    def add_device(self, name: str) -> tuple[str, str]:
        device_id = secrets.token_hex(6)
        token = secrets.token_urlsafe(32)
        with self.tx() as db:
            db.execute(
                "INSERT INTO devices (id, name, token_hash, created) VALUES (?, ?, ?, ?)",
                (device_id, name[:60] or "Device", _hash(token), _now()),
            )
        return device_id, token

    def device_for_token(self, token: str) -> sqlite3.Row | None:
        with self.tx() as db:
            row = db.execute(
                "SELECT * FROM devices WHERE token_hash = ? AND revoked = 0",
                (_hash(token),),
            ).fetchone()
            if row is not None:
                db.execute(
                    "UPDATE devices SET last_seen = ? WHERE id = ?", (_now(), row["id"])
                )
            return row

    def devices(self) -> list[dict]:
        with self.tx() as db:
            rows = db.execute(
                "SELECT id, name, created, last_seen FROM devices WHERE revoked = 0 ORDER BY created"
            ).fetchall()
        return [dict(r) for r in rows]

    def revoke(self, device_id: str) -> bool:
        with self.tx() as db:
            cur = db.execute(
                "UPDATE devices SET revoked = 1 WHERE id = ? AND revoked = 0",
                (device_id,),
            )
            return cur.rowcount == 1

    def has_devices(self) -> bool:
        with self.tx() as db:
            return db.execute("SELECT 1 FROM devices LIMIT 1").fetchone() is not None

    # ---------------------------------------------------------------- ops

    def push(self, device_id: str, ops: list[tuple[str, str]]) -> int:
        """Stores sealed ops; ones already stored (same id) are skipped."""
        with self.tx() as db:
            for op_id, blob in ops:
                db.execute(
                    "INSERT OR IGNORE INTO ops (op_id, device_id, blob, created) VALUES (?, ?, ?, ?)",
                    (op_id, device_id, blob, _now()),
                )
            return self._last_seq(db)

    def pull(self, since: int, limit: int) -> tuple[list[dict], int, bool]:
        with self.tx() as db:
            rows = db.execute(
                "SELECT seq, op_id, blob FROM ops WHERE seq > ? ORDER BY seq LIMIT ?",
                (since, limit + 1),
            ).fetchall()
            last = self._last_seq(db)
        more = len(rows) > limit
        rows = rows[:limit]
        ops = [{"seq": r["seq"], "id": r["op_id"], "blob": r["blob"]} for r in rows]
        return ops, (rows[-1]["seq"] if rows else since), more

    @staticmethod
    def _last_seq(db) -> int:
        return db.execute("SELECT COALESCE(MAX(seq), 0) FROM ops").fetchone()[0]

    def stats(self) -> dict:
        with self.tx() as db:
            ops = db.execute("SELECT COUNT(*) FROM ops").fetchone()[0]
            devices = db.execute(
                "SELECT COUNT(*) FROM devices WHERE revoked = 0"
            ).fetchone()[0]
        return {"ops": ops, "devices": devices}

    def reset(self) -> None:
        """Erases every device and change: a fresh, empty server."""
        with self.tx() as db:
            db.execute("DELETE FROM ops")
            db.execute("DELETE FROM devices")
            db.execute("DELETE FROM codes")
            db.execute("DELETE FROM sqlite_sequence WHERE name = 'ops'")

    # ------------------------------------------------------------- backup

    def backup_to(self, dest: Path) -> None:
        """A consistent copy of the database, safe while the server runs."""
        dest.parent.mkdir(parents=True, exist_ok=True)
        out = sqlite3.connect(dest)
        with self._lock:
            self._db.backup(out)
        out.close()
