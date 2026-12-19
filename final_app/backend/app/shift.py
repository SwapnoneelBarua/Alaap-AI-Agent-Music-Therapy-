"""Emotion shift calculation: pre vs post self-report plus sensor trends."""
from __future__ import annotations

from typing import Any


def _signed(value: float, digits: int = 0) -> str:
    rounded = round(value, digits)
    if digits == 0:
        rounded = int(rounded)
        return f"+{rounded}" if rounded > 0 else str(rounded)
    return f"{rounded:+.{digits}f}"


def _trend_label(delta: float, *, positive_word: str, negative_word: str, threshold: float) -> str:
    if delta >= threshold:
        return positive_word
    if delta <= -threshold:
        return negative_word
    return "steady"


def _numeric_snapshot(snapshot: dict[str, Any] | None) -> dict[str, float]:
    if not snapshot:
        return {}
    return {
        key: float(value)
        for key, value in snapshot.items()
        if isinstance(value, (int, float)) and not isinstance(value, bool)
    }


def compute_sensor_trends(
    before: dict[str, Any] | None, after: dict[str, Any] | None
) -> dict[str, Any]:
    """Compare numeric aggregated sensor summaries.

    Recognizes common wellness fields when present: heart_rate, hrv,
    resting_hr, sleep_hours, stress_index, calm_index, restlessness,
    smile_probability, eye_openness, motion_index, ambient_light, valence,
    arousal, tension. Unknown numeric fields are compared generically.
    """
    before_num = _numeric_snapshot(before)
    after_num = _numeric_snapshot(after)
    common = sorted(set(before_num) & set(after_num))
    deltas: dict[str, dict[str, float]] = {}
    for key in common:
        deltas[key] = {
            "before": round(before_num[key], 3),
            "after": round(after_num[key], 3),
            "delta": round(after_num[key] - before_num[key], 3),
        }
    return deltas


def _sensor_summary_text(deltas: dict[str, dict[str, float]]) -> list[str]:
    notes: list[str] = []
    if "heart_rate" in deltas:
        d = deltas["heart_rate"]["delta"]
        notes.append(
            f"Heart rate {_signed(d)} bpm ({'calmer' if d <= -3 else 'higher' if d >= 3 else 'steady'})"
        )
    if "hrv" in deltas:
        d = deltas["hrv"]["delta"]
        notes.append(f"HRV {_signed(d, 1)} ms ({'more settled' if d >= 3 else 'lower' if d <= -3 else 'steady'})")
    if "stress_index" in deltas:
        d = deltas["stress_index"]["delta"]
        notes.append(f"Stress index {_signed(d, 2)} ({'lower' if d <= -0.05 else 'higher' if d >= 0.05 else 'steady'})")
    if "calm_index" in deltas:
        d = deltas["calm_index"]["delta"]
        notes.append(f"Calm index {_signed(d, 2)} ({'higher' if d >= 0.05 else 'lower' if d <= -0.05 else 'steady'})")
    if "restlessness" in deltas:
        d = deltas["restlessness"]["delta"]
        notes.append(f"Restlessness {_signed(d, 2)} ({'lower' if d <= -0.05 else 'higher' if d >= 0.05 else 'steady'})")
    if "smile_probability" in deltas:
        d = deltas["smile_probability"]["delta"]
        notes.append(f"Smile estimate {_signed(d, 2)} ({'higher' if d >= 0.05 else 'lower' if d <= -0.05 else 'steady'})")
    if "motion_index" in deltas:
        d = deltas["motion_index"]["delta"]
        notes.append(f"Motion index {_signed(d, 2)} ({'calmer' if d <= -0.05 else 'more active' if d >= 0.05 else 'steady'})")
    return notes


def build_shift(
    *,
    before: dict[str, Any] | None,
    after: dict[str, Any] | None,
    sensor_before: dict[str, Any] | None = None,
    sensor_after: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Compute self-report deltas, sensor trends, and a brief reflective summary."""
    if before is None and after is None:
        return {
            "available": False,
            "message": "Add a before and after check-in to see your shift.",
            "before": None,
            "after": None,
            "self_report": None,
            "sensor_trends": {},
            "summary": "No check-ins saved yet.",
            "disclaimer": "Wellness reflection only, not a clinical measure or diagnosis.",
        }

    self_report: dict[str, Any] | None = None
    if before is not None and after is not None:
        d_val = int(after["valence"]) - int(before["valence"])
        d_aro = int(after["arousal"]) - int(before["arousal"])
        self_report = {
            "valence_delta": d_val,
            "arousal_delta": d_aro,
            "valence_direction": _trend_label(d_val, positive_word="more pleasant", negative_word="less pleasant", threshold=5),
            "arousal_direction": _trend_label(d_aro, positive_word="more energized", negative_word="calmer", threshold=5),
            "valence_shift": _signed(d_val),
            "arousal_shift": _signed(d_aro),
        }

    sensor_deltas = compute_sensor_trends(sensor_before, sensor_after)
    sensor_notes = _sensor_summary_text(sensor_deltas)

    parts: list[str] = []
    if self_report is not None:
        v_dir = self_report["valence_direction"]
        a_dir = self_report["arousal_direction"]
        parts.append(
            f"Your check-in moved {self_report['valence_shift']} in pleasantness ({v_dir}) and "
            f"{self_report['arousal_shift']} in energy ({a_dir})."
        )
    elif before is not None:
        parts.append("Before check-in saved. Add an after check-in to compare.")
    else:
        parts.append("After check-in saved. No before check-in was recorded.")

    if sensor_notes:
        parts.append("Sensor estimates: " + "; ".join(sensor_notes) + ".")
    elif sensor_before is not None or sensor_after is not None:
        parts.append("Sensor summary was partially recorded; no comparable numeric pairs were found.")

    parts.append("Whatever changed or stayed the same, you gave yourself a moment to notice. This is a wellness estimate, not a clinical result.")

    return {
        "available": before is not None and after is not None,
        "before": before,
        "after": after,
        "self_report": self_report,
        "sensor_trends": sensor_deltas,
        "sensor_notes": sensor_notes,
        "summary": " ".join(parts),
        "disclaimer": "Non-clinical wellness estimate. Not a diagnosis, treatment, or measure of effectiveness.",
    }
