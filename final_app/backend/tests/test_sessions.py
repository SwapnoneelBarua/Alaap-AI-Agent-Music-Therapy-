"""Tests for session expiry, auth, cap, and deletion."""
from __future__ import annotations

from datetime import timedelta

import pytest

from app.db import Database, iso, utcnow
from tests.conftest import APP_TOKEN, auth_headers, create_session

MOOD = {"valence": 10, "arousal": -5, "emotion": "Calm"}


@pytest.mark.asyncio
async def test_create_session_requires_app_token(app_client) -> None:
    client, _, _ = app_client
    missing = await client.post("/api/sessions", json={"mood": MOOD})
    assert missing.status_code == 401
    wrong = await client.post("/api/sessions", json={"mood": MOOD}, headers=auth_headers("nope"))
    assert wrong.status_code == 401


@pytest.mark.asyncio
async def test_session_token_required_for_chat_and_isolated(app_client) -> None:
    client, _, _ = app_client
    first = await create_session(client, MOOD)
    second = await create_session(client, MOOD)

    no_bearer = await client.post(
        f"/api/sessions/{first['session_id']}/chat",
        json={"message": "hello"},
        headers=auth_headers(),
    )
    assert no_bearer.status_code == 401

    wrong_bearer = await client.post(
        f"/api/sessions/{first['session_id']}/chat",
        json={"message": "hello"},
        headers={**auth_headers(), "Authorization": f"Bearer {second['session_token']}"},
    )
    assert wrong_bearer.status_code == 403

    ok = await client.post(
        f"/api/sessions/{first['session_id']}/chat",
        json={"message": "hello"},
        headers={**auth_headers(), "Authorization": f"Bearer {first['session_token']}"},
    )
    assert ok.status_code == 200, ok.text


@pytest.mark.asyncio
async def test_expired_session_returns_404(app_client) -> None:
    client, app, _ = app_client
    session = await create_session(client, MOOD)
    db: Database = app.state.db
    past = iso(utcnow() - timedelta(hours=25))
    async with db.connect() as conn:
        await conn.execute("UPDATE sessions SET expires_at = ? WHERE id = ?", (past, session["session_id"]))
        await conn.commit()

    response = await client.post(
        f"/api/sessions/{session['session_id']}/chat",
        json={"message": "hello"},
        headers={**auth_headers(), "Authorization": f"Bearer {session['session_token']}"},
    )
    assert response.status_code == 404
    # Expired session is deleted on access.
    assert await db.get_session(session["session_id"]) is None


@pytest.mark.asyncio
async def test_cleanup_expired_removes_rows(settings) -> None:
    db = Database(settings.db_path)
    await db.init()
    old = await db.create_session(ttl_hours=1, max_active_sessions=10, baseline=MOOD)
    fresh = await db.create_session(ttl_hours=24, max_active_sessions=10, baseline=MOOD)
    future = utcnow() + timedelta(hours=2)
    removed = await db.cleanup_expired(now=future)
    assert removed == 1
    assert await db.get_session(old["id"]) is None
    assert await db.get_session(fresh["id"]) is not None


@pytest.mark.asyncio
async def test_max_active_sessions_cap_evicts_oldest(settings) -> None:
    db = Database(settings.db_path)
    await db.init()
    created = []
    for index in range(settings.max_active_sessions + 2):
        session = await db.create_session(
            ttl_hours=24,
            max_active_sessions=settings.max_active_sessions,
            baseline=MOOD,
            now=utcnow() + timedelta(seconds=index),
        )
        created.append(session["id"])
    active = await db.list_sessions(limit=100)
    assert len(active) == settings.max_active_sessions
    assert created[0] not in {s["id"] for s in active}
    assert created[-1] in {s["id"] for s in active}


@pytest.mark.asyncio
async def test_delete_session_and_history(app_client) -> None:
    client, _, _ = app_client
    session = await create_session(client, MOOD)
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}
    history = await client.get("/api/sessions/history", headers=auth_headers())
    assert history.status_code == 200
    assert history.json()["count"] == 1

    deleted = await client.delete(f"/api/sessions/{session['session_id']}", headers=headers)
    assert deleted.status_code == 200
    assert deleted.json()["deleted"] is True

    history_after = await client.get("/api/sessions/history", headers=auth_headers())
    assert history_after.json()["count"] == 0


@pytest.mark.asyncio
async def test_input_length_validation(app_client) -> None:
    client, _, _ = app_client
    session = await create_session(client, MOOD)
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}
    too_long = await client.post(
        f"/api/sessions/{session['session_id']}/chat",
        json={"message": "a" * 2001},
        headers=headers,
    )
    assert too_long.status_code == 422

    bad_mood = await client.post(
        "/api/sessions",
        json={"mood": {"valence": 500, "arousal": 0, "emotion": "Calm"}},
        headers=auth_headers(),
    )
    assert bad_mood.status_code == 422


@pytest.mark.asyncio
async def test_raw_sensor_payload_is_rejected(app_client) -> None:
    client, _, _ = app_client
    session = await create_session(client, MOOD)
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}
    response = await client.post(
        f"/api/sessions/{session['session_id']}/chat",
        json={"message": "hi", "sensor_summary": {"raw_camera_frame": 1}},
        headers=headers,
    )
    assert response.status_code == 422
