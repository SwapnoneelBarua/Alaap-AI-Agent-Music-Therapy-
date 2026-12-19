"""Music recommendation matched to current vs target mood, with offline fallback."""
from __future__ import annotations

import logging
from typing import Any

import httpx

logger = logging.getLogger(__name__)

# Offline catalog always available so the emulator/demo works without Jamendo
# credentials or internet. Tracks are royalty-free/public-domain-style demo
# entries; audio_url may be empty and the client shows them as preview options.
OFFLINE_CATALOG: list[dict[str, Any]] = [
    {
        "id": "offline-match-slow",
        "name": "Still Water",
        "artist": "Alaap Offline Ensemble",
        "phase": "Match",
        "mood": "low_energy",
        "valence": -0.3,
        "energy": 0.2,
        "tempo_bpm": 64,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-match-warm",
        "name": "Warm Hearth",
        "artist": "Alaap Offline Ensemble",
        "phase": "Match",
        "mood": "mid",
        "valence": 0.0,
        "energy": 0.45,
        "tempo_bpm": 84,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-match-bright",
        "name": "Open Window",
        "artist": "Alaap Offline Ensemble",
        "phase": "Match",
        "mood": "high_energy",
        "valence": 0.3,
        "energy": 0.75,
        "tempo_bpm": 112,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-shift-settle",
        "name": "Slow Exhale",
        "artist": "Alaap Offline Ensemble",
        "phase": "Shift",
        "mood": "settle",
        "valence": 0.1,
        "energy": 0.22,
        "tempo_bpm": 60,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-shift-process",
        "name": "Quiet Room",
        "artist": "Alaap Offline Ensemble",
        "phase": "Shift",
        "mood": "process",
        "valence": -0.1,
        "energy": 0.4,
        "tempo_bpm": 76,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-shift-lift",
        "name": "First Light",
        "artist": "Alaap Offline Ensemble",
        "phase": "Shift",
        "mood": "lift",
        "valence": 0.45,
        "energy": 0.62,
        "tempo_bpm": 104,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-sustain-calm",
        "name": "Long Tide",
        "artist": "Alaap Offline Ensemble",
        "phase": "Sustain",
        "mood": "sustain",
        "valence": 0.35,
        "energy": 0.3,
        "tempo_bpm": 68,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
    {
        "id": "offline-sustain-uplift",
        "name": "Steady Sun",
        "artist": "Alaap Offline Ensemble",
        "phase": "Sustain",
        "mood": "sustain",
        "valence": 0.5,
        "energy": 0.55,
        "tempo_bpm": 96,
        "audio_url": "",
        "url": "https://www.jamendo.com",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "image": None,
        "source": "offline",
    },
]

GOAL_TARGETS: dict[str, dict[str, float]] = {
    "settle": {"valence": 0.25, "energy": 0.2},
    "process": {"valence": 0.0, "energy": 0.45},
    "lift": {"valence": 0.55, "energy": 0.68},
}


def normalize_mood(valence: int, arousal: int) -> tuple[float, float]:
    """Convert -100..100 self-report to -1..1 valence and 0..1 energy."""
    v = max(-100.0, min(100.0, float(valence))) / 100.0
    e = (max(-100.0, min(100.0, float(arousal))) + 100.0) / 200.0
    return round(v, 3), round(e, 3)


def _distance(track: dict[str, Any], target_v: float, target_e: float) -> float:
    return (float(track["valence"]) - target_v) ** 2 + (float(track["energy"]) - target_e) ** 2


def recommend_offline(
    *, valence: int, arousal: int, goal: str, current: bool = True, target_valence: int | None = None
) -> list[dict[str, Any]]:
    """Pick a Match -> Shift -> Sustain progression from the offline catalog."""
    v, e = normalize_mood(valence, arousal)
    target = GOAL_TARGETS.get(goal, GOAL_TARGETS["settle"])
    if target_valence is not None:
        target = {"valence": max(-1.0, min(1.0, target_valence / 100.0)), "energy": target["energy"]}

    # Match: closest to current mood.
    match_pool = [t for t in OFFLINE_CATALOG if t["phase"] == "Match"]
    match = min(match_pool, key=lambda t: _distance(t, v, e))

    # Shift: between current and target, leaning toward target.
    shift_v = round((v * 0.35) + (target["valence"] * 0.65), 3)
    shift_e = round((e * 0.35) + (target["energy"] * 0.65), 3)
    shift_pool = [t for t in OFFLINE_CATALOG if t["phase"] == "Shift"]
    shift = min(shift_pool, key=lambda t: _distance(t, shift_v, shift_e))

    # Sustain: at target mood.
    sustain_pool = [t for t in OFFLINE_CATALOG if t["phase"] == "Sustain"]
    sustain = min(sustain_pool, key=lambda t: _distance(t, target["valence"], target["energy"]))

    result: list[dict[str, Any]] = []
    for item, reason in (
        (match, "Matches your current energy so the shift starts gently."),
        (shift, f"Bridges from where you are toward feeling {goal}."),
        (sustain, f"Holds the {goal} direction once you arrive."),
    ):
        copy = dict(item)
        copy["reason"] = reason
        copy["phase"] = item["phase"]
        result.append(copy)
    return result


def jamendo_ready(client_id: str | None) -> bool:
    return bool(client_id)


def _jamendo_query_for_phase(goal: str, phase: str, valence: int, arousal: int) -> tuple[str, str]:
    if phase == "Match":
        if arousal < -20:
            return "relaxation+instrumental", "verylow+low"
        if arousal > 20:
            return "energetic+instrumental", "medium+high"
        return "reflective+instrumental", "low+medium"
    if phase == "Sustain":
        return {
            "settle": ("relaxation+instrumental", "verylow+low"),
            "process": ("acoustic+instrumental", "low+medium"),
            "lift": ("uplifting+instrumental", "medium+high"),
        }.get(goal, ("relaxation+instrumental", "verylow+low"))
    # Shift: midpoint query based on target direction.
    return {
        "settle": ("ambient+instrumental", "low"),
        "process": ("acoustic+instrumental", "low+medium"),
        "lift": ("positive+instrumental", "medium"),
    }.get(goal, ("acoustic+instrumental", "low+medium"))


async def fetch_jamendo_tracks(
    *,
    client_id: str,
    valence: int,
    arousal: int,
    goal: str,
    limit: int = 3,
) -> list[dict[str, Any]]:
    """Query Jamendo for Match/Shift/Sustain tracks. Raises on transport errors."""
    tracks: list[dict[str, Any]] = []
    async with httpx.AsyncClient(timeout=12.0) as client:
        for phase in ("Match", "Shift", "Sustain"):
            tags, speed = _jamendo_query_for_phase(goal, phase, valence, arousal)
            params: dict[str, Any] = {
                "client_id": client_id,
                "format": "json",
                "limit": limit,
                "fuzzytags": tags,
                "speed": speed,
                "audioformat": "mp32",
                "include": "musicinfo",
                "order": "popularity_total",
            }
            response = await client.get("https://api.jamendo.com/v3.0/tracks/", params=params)
            response.raise_for_status()
            payload = response.json()
            if payload.get("headers", {}).get("status") != "success":
                raise RuntimeError("Jamendo rejected the catalog request.")
            for item in payload.get("results", []):
                if not item.get("audio"):
                    continue
                tracks.append(
                    {
                        "id": str(item.get("id")),
                        "name": item.get("name") or "Untitled track",
                        "artist": item.get("artist_name") or "Unknown artist",
                        "phase": phase,
                        "audio_url": item.get("audio"),
                        "url": item.get("shareurl") or "https://www.jamendo.com",
                        "license_url": item.get("license_ccurl") or "",
                        "image": item.get("image") or item.get("album_image"),
                        "source": "jamendo",
                        "reason": {
                            "Match": "Matches your current mood and energy.",
                            "Shift": f"Gently moves toward feeling {goal}.",
                            "Sustain": f"Supports the {goal} direction.",
                        }[phase],
                    }
                )
    return tracks


async def recommend_tracks(
    *,
    valence: int,
    arousal: int,
    goal: str,
    jamendo_client_id: str | None,
    target_valence: int | None = None,
    prefer_offline: bool = False,
) -> dict[str, Any]:
    """Return tracks plus a reliable offline fallback when Jamendo is unavailable."""
    fallback = recommend_offline(
        valence=valence, arousal=arousal, goal=goal, target_valence=target_valence
    )
    if prefer_offline or not jamendo_client_id:
        return {
            "tracks": fallback,
            "source": "offline",
            "jamendo_configured": jamendo_ready(jamendo_client_id),
            "note": "Using the built-in offline catalog. Add JAMENDO_CLIENT_ID for streamable catalog tracks.",
        }
    try:
        tracks = await fetch_jamendo_tracks(
            client_id=jamendo_client_id, valence=valence, arousal=arousal, goal=goal
        )
        if tracks:
            return {"tracks": tracks, "source": "jamendo", "jamendo_configured": True, "note": None}
    except Exception as exc:
        logger.warning("Jamendo recommendation failed; using offline catalog: %s", exc)
    return {
        "tracks": fallback,
        "source": "offline",
        "jamendo_configured": True,
        "note": "Jamendo was unavailable, so the offline catalog is shown.",
    }
