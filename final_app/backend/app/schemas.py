"""Pydantic request/response schemas with strict length and privacy validation."""
from __future__ import annotations

import math
import re
from typing import Annotated, Any, Literal

from pydantic import BaseModel, Field, field_validator

Goal = Literal["settle", "process", "lift"]
Intervention = Literal["guided_listening", "songwriting"]
CheckinKind = Literal["before", "after"]

_FORBIDDEN_SENSOR_KEY_PARTS = (
    "image",
    "frame",
    "audio",
    "raw",
    "video",
    "pixel",
    "photo",
    "waveform",
    "buffer",
    "stream",
)
_SENSOR_KEY_RE = re.compile(r"^[a-z][a-z0-9_]{0,39}$")


class MoodInput(BaseModel):
    valence: int = Field(ge=-100, le=100)
    arousal: int = Field(ge=-100, le=100)
    emotion: str = Field(min_length=1, max_length=40)

    @field_validator("emotion")
    @classmethod
    def _clean_emotion(cls, value: str) -> str:
        cleaned = " ".join(value.split())
        if not cleaned:
            raise ValueError("emotion must not be blank")
        return cleaned


def _validate_sensor_summary(value: dict[str, Any] | None) -> dict[str, Any] | None:
    """Allow only small aggregated numeric/string summaries.

    Raw camera frames, microphone audio, accelerometer streams, or other
    high-volume payloads are rejected so privacy boundaries are enforced by the
    API contract as well as by the Android client.
    """
    if value is None:
        return None
    if len(value) > 30:
        raise ValueError("sensor summary must contain at most 30 entries")
    cleaned: dict[str, Any] = {}
    for raw_key, raw_value in value.items():
        key = str(raw_key).strip().lower()
        if not _SENSOR_KEY_RE.match(key):
            raise ValueError(f"sensor key '{raw_key}' must be a short snake_case name")
        if any(part in key for part in _FORBIDDEN_SENSOR_KEY_PARTS):
            raise ValueError(f"raw sensor field '{raw_key}' is not accepted; send aggregated scores only")
        if isinstance(raw_value, bool):
            cleaned[key] = raw_value
        elif isinstance(raw_value, (int, float)):
            number = float(raw_value)
            if not math.isfinite(number) or abs(number) > 100_000:
                raise ValueError(f"sensor value for '{raw_key}' is out of range")
            cleaned[key] = round(number, 4)
        elif isinstance(raw_value, str):
            text = " ".join(raw_value.split())
            if len(text) > 48:
                raise ValueError(f"sensor text for '{raw_key}' is too long")
            cleaned[key] = text
        else:
            raise ValueError(f"sensor value for '{raw_key}' must be a number, boolean, or short label")
    return cleaned


SensorSummary = Annotated[dict[str, Any], Field(default_factory=dict)]


class SessionCreate(BaseModel):
    mood: MoodInput | None = None
    goal: Goal = "settle"
    intervention: Intervention = "guided_listening"
    sensor_summary: dict[str, Any] | None = None

    @field_validator("sensor_summary")
    @classmethod
    def _sensor(cls, value: dict[str, Any] | None) -> dict[str, Any] | None:
        return _validate_sensor_summary(value)


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=2000)
    goal: Goal | None = None
    intervention: Intervention | None = None
    sensor_summary: dict[str, Any] | None = None

    @field_validator("message")
    @classmethod
    def _clean_message(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("message must not be blank")
        return cleaned

    @field_validator("sensor_summary")
    @classmethod
    def _sensor(cls, value: dict[str, Any] | None) -> dict[str, Any] | None:
        return _validate_sensor_summary(value)


class CheckinRequest(BaseModel):
    kind: CheckinKind
    valence: int = Field(ge=-100, le=100)
    arousal: int = Field(ge=-100, le=100)
    emotion: str = Field(min_length=1, max_length=40)
    sensor_snapshot: dict[str, Any] | None = None

    @field_validator("emotion")
    @classmethod
    def _clean_emotion(cls, value: str) -> str:
        cleaned = " ".join(value.split())
        if not cleaned:
            raise ValueError("emotion must not be blank")
        return cleaned

    @field_validator("sensor_snapshot")
    @classmethod
    def _sensor(cls, value: dict[str, Any] | None) -> dict[str, Any] | None:
        return _validate_sensor_summary(value)
