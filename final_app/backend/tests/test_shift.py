"""Tests for emotion shift calculation and music fallback."""
from __future__ import annotations

import pytest

from app.music import recommend_offline, recommend_tracks
from app.shift import build_shift


def test_shift_with_before_and_after() -> None:
    result = build_shift(
        before={"valence": -30, "arousal": 40, "emotion": "Anxious"},
        after={"valence": 10, "arousal": 10, "emotion": "Calm"},
    )
    assert result["available"] is True
    assert result["self_report"]["valence_delta"] == 40
    assert result["self_report"]["arousal_delta"] == -30
    assert result["self_report"]["valence_direction"] == "more pleasant"
    assert result["self_report"]["arousal_direction"] == "calmer"
    assert "not a clinical" in result["summary"].lower()


def test_shift_steady_when_small_change() -> None:
    result = build_shift(
        before={"valence": 0, "arousal": 0, "emotion": "Calm"},
        after={"valence": 2, "arousal": -1, "emotion": "Calm"},
    )
    assert result["self_report"]["valence_direction"] == "steady"
    assert result["self_report"]["arousal_direction"] == "steady"


def test_shift_includes_sensor_trends() -> None:
    result = build_shift(
        before={"valence": -20, "arousal": 50, "emotion": "Stressed"},
        after={"valence": 20, "arousal": 0, "emotion": "Calm"},
        sensor_before={"heart_rate": 88, "hrv": 32, "stress_index": 0.72},
        sensor_after={"heart_rate": 74, "hrv": 48, "stress_index": 0.35},
    )
    trends = result["sensor_trends"]
    assert trends["heart_rate"]["delta"] == -14.0
    assert trends["hrv"]["delta"] == 16.0
    assert trends["stress_index"]["delta"] == -0.37
    assert any("Heart rate -14" in note for note in result["sensor_notes"])
    assert any("HRV +16.0" in note for note in result["sensor_notes"])


def test_shift_without_after_checkin_is_not_available() -> None:
    result = build_shift(before={"valence": 0, "arousal": 0, "emotion": "Calm"}, after=None)
    assert result["available"] is False
    assert result["self_report"] is None


def test_offline_recommendation_has_three_phases() -> None:
    tracks = recommend_offline(valence=-40, arousal=60, goal="settle")
    assert [track["phase"] for track in tracks] == ["Match", "Shift", "Sustain"]
    assert all(track["source"] == "offline" for track in tracks)


@pytest.mark.asyncio
async def test_recommend_tracks_falls_back_without_jamendo() -> None:
    result = await recommend_tracks(
        valence=-20, arousal=30, goal="lift", jamendo_client_id=None
    )
    assert result["source"] == "offline"
    assert len(result["tracks"]) == 3
