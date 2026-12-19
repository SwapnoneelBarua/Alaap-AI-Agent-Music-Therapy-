"""Async SQLite persistence for sessions, messages, and check-ins."""
from __future__ import annotations

import json
import logging
import secrets
import uuid
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, AsyncIterator

import aiosqlite

logger = logging.getLogger(__name__)

SCHEMA = """
CREATE TABLE IF NOT EXISTS sessions (
    id TEXT PRIMARY KEY,
    token TEXT NOT NULL UNIQUE,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    baseline_valence INTEGER,
    baseline_arousal INTEGER,
    baseline_emotion TEXT,
    goal TEXT NOT NULL DEFAULT 'settle',
    intervention TEXT NOT NULL DEFAULT 'guided_listening',
    turns INTEGER NOT NULL DEFAULT 0,
    safety_active INTEGER NOT NULL DEFAULT 0,
    safety_risk_level TEXT NOT NULL DEFAULT 'none',
    safety_reason TEXT NOT NULL DEFAULT '',
    needs_helpline INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant')),
    content TEXT NOT NULL,
    risk_level TEXT NOT NULL DEFAULT 'none',
    meta_json TEXT,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS checkins (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('before', 'after')),
    valence INTEGER NOT NULL,
    arousal INTEGER NOT NULL,
    emotion TEXT NOT NULL,
    sensor_json TEXT,
    created_at TEXT NOT NULL,
    UNIQUE (session_id, kind)
);

CREATE INDEX IF NOT EXISTS idx_sessions_expires ON sessions(expires_at);
CREATE INDEX IF NOT EXISTS idx_messages_session ON messages(session_id, id);
CREATE INDEX IF NOT EXISTS idx_checkins_session ON checkins(session_id);
"""


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def iso(moment: datetime) -> str:
    return moment.astimezone(timezone.utc).isoformat()


class Database:
    """Small async SQLite wrapper. One short-lived connection per operation."""

    def __init__(self, path: Path | str) -> None:
        self.path = Path(path)

    @asynccontextmanager
    async def connect(self) -> AsyncIterator[aiosqlite.Connection]:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        connection = await aiosqlite.connect(self.path)
        connection.row_factory = aiosqlite.Row
        await connection.execute("PRAGMA foreign_keys = ON")
        await connection.execute("PRAGMA journal_mode = WAL")
        try:
            yield connection
        finally:
            await connection.close()

    async def init(self) -> None:
        async with self.connect() as db:
            await db.executescript(SCHEMA)
            await db.commit()

    async def cleanup_expired(self, now: datetime | None = None) -> int:
        now = now or utcnow()
        async with self.connect() as db:
            cursor = await db.execute(
                "DELETE FROM sessions WHERE expires_at <= ?", (iso(now),)
            )
            await db.commit()
            return cursor.rowcount or 0

    async def count_active(self, now: datetime | None = None) -> int:
        now = now or utcnow()
        async with self.connect() as db:
            cursor = await db.execute(
                "SELECT COUNT(*) FROM sessions WHERE expires_at > ?", (iso(now),)
            )
            row = await cursor.fetchone()
            return int(row[0]) if row else 0

    async def create_session(
        self,
        *,
        ttl_hours: float,
        max_active_sessions: int,
        baseline: dict[str, Any] | None = None,
        goal: str = "settle",
        intervention: str = "guided_listening",
        now: datetime | None = None,
    ) -> dict[str, Any]:
        now = now or utcnow()
        expires = now + timedelta(hours=ttl_hours)
        session_id = uuid.uuid4().hex
        token = secrets.token_urlsafe(32)

        await self.cleanup_expired(now)
        async with self.connect() as db:
            cursor = await db.execute(
                "SELECT id FROM sessions WHERE expires_at > ? "
                "ORDER BY updated_at ASC, created_at ASC",
                (iso(now),),
            )
            active_ids = [row["id"] for row in await cursor.fetchall()]
            excess = len(active_ids) - max_active_sessions + 1
            if excess > 0:
                for old_id in active_ids[:excess]:
                    logger.info("Evicting oldest active session %s (cap=%s)", old_id, max_active_sessions)
                    await db.execute("DELETE FROM sessions WHERE id = ?", (old_id,))
            await db.execute(
                """
                INSERT INTO sessions (
                    id, token, created_at, updated_at, expires_at,
                    baseline_valence, baseline_arousal, baseline_emotion,
                    goal, intervention
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    session_id,
                    token,
                    iso(now),
                    iso(now),
                    iso(expires),
                    baseline.get("valence") if baseline else None,
                    baseline.get("arousal") if baseline else None,
                    baseline.get("emotion") if baseline else None,
                    goal,
                    intervention,
                ),
            )
            if baseline:
                await db.execute(
                    """
                    INSERT INTO checkins (session_id, kind, valence, arousal, emotion, sensor_json, created_at)
                    VALUES (?, 'before', ?, ?, ?, NULL, ?)
                    ON CONFLICT(session_id, kind) DO UPDATE SET
                        valence = excluded.valence,
                        arousal = excluded.arousal,
                        emotion = excluded.emotion,
                        created_at = excluded.created_at
                    """,
                    (
                        session_id,
                        baseline["valence"],
                        baseline["arousal"],
                        baseline["emotion"],
                        iso(now),
                    ),
                )
            await db.commit()
        return {
            "id": session_id,
            "token": token,
            "created_at": iso(now),
            "updated_at": iso(now),
            "expires_at": iso(expires),
            "baseline": baseline,
            "goal": goal,
            "intervention": intervention,
            "turns": 0,
            "safety_active": False,
            "safety_risk_level": "none",
            "safety_reason": "",
            "needs_helpline": False,
        }

    @staticmethod
    def _session_from_row(row: aiosqlite.Row) -> dict[str, Any]:
        baseline = None
        if row["baseline_valence"] is not None:
            baseline = {
                "valence": row["baseline_valence"],
                "arousal": row["baseline_arousal"],
                "emotion": row["baseline_emotion"],
            }
        return {
            "id": row["id"],
            "token": row["token"],
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
            "expires_at": row["expires_at"],
            "baseline": baseline,
            "goal": row["goal"],
            "intervention": row["intervention"],
            "turns": row["turns"],
            "safety_active": bool(row["safety_active"]),
            "safety_risk_level": row["safety_risk_level"],
            "safety_reason": row["safety_reason"],
            "needs_helpline": bool(row["needs_helpline"]),
        }

    async def get_session(
        self, session_id: str, *, now: datetime | None = None
    ) -> dict[str, Any] | None:
        now = now or utcnow()
        async with self.connect() as db:
            cursor = await db.execute("SELECT * FROM sessions WHERE id = ?", (session_id,))
            row = await cursor.fetchone()
            if row is None:
                return None
            if row["expires_at"] <= iso(now):
                await db.execute("DELETE FROM sessions WHERE id = ?", (session_id,))
                await db.commit()
                return None
            return self._session_from_row(row)

    async def touch_session(self, session_id: str, *, now: datetime | None = None) -> None:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                "UPDATE sessions SET updated_at = ? WHERE id = ?", (iso(now), session_id)
            )
            await db.commit()

    async def update_baseline(
        self,
        session_id: str,
        *,
        valence: int,
        arousal: int,
        emotion: str,
        now: datetime | None = None,
    ) -> None:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                "UPDATE sessions SET baseline_valence = ?, baseline_arousal = ?, "
                "baseline_emotion = ?, updated_at = ? WHERE id = ?",
                (valence, arousal, emotion, iso(now), session_id),
            )
            await db.commit()

    async def increment_turns(self, session_id: str, *, now: datetime | None = None) -> None:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                "UPDATE sessions SET turns = turns + 1, updated_at = ? WHERE id = ?",
                (iso(now), session_id),
            )
            await db.commit()

    async def update_safety(
        self,
        session_id: str,
        *,
        risk_level: str,
        active: bool,
        reason: str,
        needs_helpline: bool,
        now: datetime | None = None,
    ) -> None:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                """
                UPDATE sessions
                SET safety_active = ?, safety_risk_level = ?, safety_reason = ?,
                    needs_helpline = ?, updated_at = ?
                WHERE id = ?
                """,
                (
                    int(active),
                    risk_level,
                    reason[:300],
                    int(needs_helpline),
                    iso(now),
                    session_id,
                ),
            )
            await db.commit()

    async def add_message(
        self,
        session_id: str,
        role: str,
        content: str,
        *,
        risk_level: str = "none",
        meta: dict[str, Any] | None = None,
        now: datetime | None = None,
    ) -> None:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                """
                INSERT INTO messages (session_id, role, content, risk_level, meta_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    session_id,
                    role,
                    content,
                    risk_level,
                    json.dumps(meta, ensure_ascii=False) if meta else None,
                    iso(now),
                ),
            )
            await db.execute(
                "UPDATE sessions SET updated_at = ? WHERE id = ?", (iso(now), session_id)
            )
            await db.commit()

    async def get_messages(
        self, session_id: str, *, limit: int = 12
    ) -> list[dict[str, Any]]:
        async with self.connect() as db:
            cursor = await db.execute(
                "SELECT role, content, risk_level, meta_json, created_at FROM messages "
                "WHERE session_id = ? ORDER BY id DESC LIMIT ?",
                (session_id, limit),
            )
            rows = await cursor.fetchall()
        messages: list[dict[str, Any]] = []
        for row in reversed(rows):
            messages.append(
                {
                    "role": row["role"],
                    "content": row["content"],
                    "risk_level": row["risk_level"],
                    "meta": json.loads(row["meta_json"]) if row["meta_json"] else None,
                    "created_at": row["created_at"],
                }
            )
        return messages

    async def upsert_checkin(
        self,
        session_id: str,
        *,
        kind: str,
        valence: int,
        arousal: int,
        emotion: str,
        sensor_snapshot: dict[str, Any] | None = None,
        now: datetime | None = None,
    ) -> dict[str, Any]:
        now = now or utcnow()
        async with self.connect() as db:
            await db.execute(
                """
                INSERT INTO checkins (session_id, kind, valence, arousal, emotion, sensor_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(session_id, kind) DO UPDATE SET
                    valence = excluded.valence,
                    arousal = excluded.arousal,
                    emotion = excluded.emotion,
                    sensor_json = excluded.sensor_json,
                    created_at = excluded.created_at
                """,
                (
                    session_id,
                    kind,
                    valence,
                    arousal,
                    emotion,
                    json.dumps(sensor_snapshot, ensure_ascii=False) if sensor_snapshot else None,
                    iso(now),
                ),
            )
            await db.execute(
                "UPDATE sessions SET updated_at = ? WHERE id = ?", (iso(now), session_id)
            )
            await db.commit()
        return {
            "kind": kind,
            "valence": valence,
            "arousal": arousal,
            "emotion": emotion,
            "sensor_snapshot": sensor_snapshot,
            "created_at": iso(now),
        }

    async def get_checkins(self, session_id: str) -> dict[str, dict[str, Any] | None]:
        async with self.connect() as db:
            cursor = await db.execute(
                "SELECT kind, valence, arousal, emotion, sensor_json, created_at "
                "FROM checkins WHERE session_id = ?",
                (session_id,),
            )
            rows = await cursor.fetchall()
        result: dict[str, dict[str, Any] | None] = {"before": None, "after": None}
        for row in rows:
            result[row["kind"]] = {
                "kind": row["kind"],
                "valence": row["valence"],
                "arousal": row["arousal"],
                "emotion": row["emotion"],
                "sensor_snapshot": json.loads(row["sensor_json"]) if row["sensor_json"] else None,
                "created_at": row["created_at"],
            }
        return result

    async def list_sessions(
        self, *, limit: int = 50, now: datetime | None = None
    ) -> list[dict[str, Any]]:
        now = now or utcnow()
        async with self.connect() as db:
            cursor = await db.execute(
                "SELECT * FROM sessions WHERE expires_at > ? "
                "ORDER BY updated_at DESC LIMIT ?",
                (iso(now), limit),
            )
            rows = await cursor.fetchall()
        return [self._session_from_row(row) for row in rows]

    async def delete_session(self, session_id: str) -> bool:
        async with self.connect() as db:
            cursor = await db.execute("DELETE FROM sessions WHERE id = ?", (session_id,))
            await db.commit()
            return (cursor.rowcount or 0) > 0

    async def delete_all_sessions(self) -> int:
        async with self.connect() as db:
            cursor = await db.execute("DELETE FROM sessions")
            await db.commit()
            return cursor.rowcount or 0

    async def health(self) -> dict[str, Any]:
        try:
            active = await self.count_active()
            return {"status": "ok", "path": str(self.path), "active_sessions": active}
        except Exception as exc:  # pragma: no cover - defensive
            logger.exception("Database health check failed")
            return {"status": "error", "path": str(self.path), "message": str(exc)}
