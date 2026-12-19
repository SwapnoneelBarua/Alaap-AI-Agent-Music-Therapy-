"""End-to-end API flow tests: session, check-in, shift, chat, music, deletion."""
from __future__ import annotations

import pytest

from tests.conftest import auth_headers, create_session

MOOD_BEFORE = {"valence": -30, "arousal": 40, "emotion": "Anxious"}
MOOD_AFTER = {"valence": 15, "arousal": 5, "emotion": "Calm"}


@pytest.mark.asyncio
async def test_health_reports_ollama_and_database(app_client) -> None:
    client, _, _ = app_client
    response = await client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "ok"
    assert data["database"]["status"] == "ok"
    assert data["ollama"]["model"] == "qwen3.5:4b"


@pytest.mark.asyncio
async def test_full_session_flow_and_shift(app_client) -> None:
    client, _, _ = app_client
    session = await create_session(client, MOOD_BEFORE, goal="settle")
    sid = session["session_id"]
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}

    chat = await client.post(
        f"/api/sessions/{sid}/chat",
        json={"message": "I feel tense today", "sensor_summary": {"heart_rate": 82, "hrv": 35}},
        headers=headers,
    )
    assert chat.status_code == 200, chat.text
    body = chat.json()
    assert body["safety_mode"] is False
    assert body["assistant_message"]

    after = await client.post(
        f"/api/sessions/{sid}/checkin",
        json={
            "kind": "after",
            "valence": MOOD_AFTER["valence"],
            "arousal": MOOD_AFTER["arousal"],
            "emotion": MOOD_AFTER["emotion"],
            "sensor_snapshot": {"heart_rate": 72, "hrv": 46},
        },
        headers=headers,
    )
    assert after.status_code == 200, after.text

    shift = await client.get(f"/api/sessions/{sid}/shift", headers=headers)
    assert shift.status_code == 200
    data = shift.json()
    assert data["available"] is True
    assert data["self_report"]["valence_delta"] == 45
    assert data["self_report"]["arousal_delta"] == -35
    assert data["sensor_trends"]["heart_rate"]["delta"] == -10.0


@pytest.mark.asyncio
async def test_music_request_returns_offline_tracks(app_client) -> None:
    client, _, _ = app_client
    session = await create_session(client, MOOD_BEFORE, goal="settle")
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}
    response = await client.post(
        f"/api/sessions/{session['session_id']}/chat",
        json={"message": "Can you recommend some music for me?"},
        headers=headers,
    )
    assert response.status_code == 200
    body = response.json()
    assert body["music_source"] == "offline"
    assert len(body["tracks"]) == 3
    assert {t["phase"] for t in body["tracks"]} == {"Match", "Shift", "Sustain"}


@pytest.mark.asyncio
async def test_music_recommend_endpoint(app_client) -> None:
    client, _, _ = app_client
    response = await client.get(
        "/api/music/recommend?valence=-20&arousal=30&goal=lift",
        headers=auth_headers(),
    )
    assert response.status_code == 200
    body = response.json()
    assert body["source"] == "offline"
    assert len(body["tracks"]) == 3


@pytest.mark.asyncio
async def test_safety_gate_in_chat_and_recovery(app_client) -> None:
    client, app, fake = app_client
    session = await create_session(client, MOOD_BEFORE)
    sid = session["session_id"]
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}

    # Negated message should not trigger safety mode.
    negated = await client.post(
        f"/api/sessions/{sid}/chat",
        json={"message": "I am not feeling suicidal, just exhausted"},
        headers=headers,
    )
    assert negated.json()["safety_mode"] is False

    # Explicit crisis language triggers crisis response and helpline resources.
    crisis = await client.post(
        f"/api/sessions/{sid}/chat",
        json={"message": "I want to kill myself right now"},
        headers=headers,
    )
    crisis_body = crisis.json()
    assert crisis_body["safety_mode"] is True
    assert crisis_body["safety"]["risk_level"] == "crisis"
    assert crisis_body["support_visible"] is True
    assert len(crisis_body["support_resources"]) >= 3

    # Clarification allows recovery rather than permanent lockout.
    clarify = await client.post(
        f"/api/sessions/{sid}/chat",
        json={"message": "I'm safe, I didn't mean that. I was talking about a song."},
        headers=headers,
    )
    clarify_body = clarify.json()
    assert clarify_body["safety_mode"] is False
    assert clarify_body["safety"]["risk_level"] == "none"


@pytest.mark.asyncio
async def test_chat_falls_back_when_ollama_fails(app_client) -> None:
    client, _, fake = app_client
    session = await create_session(client, MOOD_BEFORE)
    headers = {**auth_headers(), "Authorization": f"Bearer {session['session_token']}"}
    fake.fail_chat = True
    response = await client.post(
        f"/api/sessions/{session['session_id']}/chat",
        json={"message": "Hello"},
        headers=headers,
    )
    assert response.status_code == 200
    assert response.json()["assistant_message"]
    # After a failure the client is marked unavailable so the next turn uses fallback directly.
    assert fake.available is False
