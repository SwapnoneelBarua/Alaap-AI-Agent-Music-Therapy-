"""Runtime configuration for the Alaap local backend.

All values can be overridden through ``final_app/backend/.env`` or process
environment variables. ``Settings`` is a plain dataclass so tests can construct
isolated instances without touching the environment.
"""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

from dotenv import dotenv_values, load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")

# Reuse the existing local Jamendo credential from the original project when the
# final_app backend has no app-local value. Other settings stay app-local.
if not os.getenv("JAMENDO_CLIENT_ID"):
    project_env = dotenv_values(BASE_DIR.parent.parent / ".env")
    jamendo_client_id = project_env.get("JAMENDO_CLIENT_ID")
    if jamendo_client_id:
        os.environ["JAMENDO_CLIENT_ID"] = jamendo_client_id


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None:
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def _env_float(name: str, default: float) -> float:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    try:
        return float(raw)
    except ValueError:
        return default


def _env_int(name: str, default: int) -> int:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    try:
        return int(raw)
    except ValueError:
        return default


def _env_path(name: str, default: Path) -> Path:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    path = Path(raw.strip())
    return path if path.is_absolute() else (BASE_DIR / path).resolve()


@dataclass
class Settings:
    """Backend settings with safe local-development defaults."""

    app_token: str = "alaap-local-dev-token"
    ollama_base_url: str = "http://127.0.0.1:11434"
    ollama_model: str = "qwen2.5:3b"
    ollama_classifier_model: str | None = None
    ollama_timeout_seconds: float = 45.0
    enable_slm_classifier: bool = True

    session_ttl_hours: float = 24.0
    max_active_sessions: int = 100
    cleanup_interval_seconds: int = 300
    rate_limit_per_minute: int = 120

    db_path: Path = field(default_factory=lambda: BASE_DIR / "data" / "alaap.db")
    jamendo_client_id: str | None = None
    allowed_origins: list[str] = field(
        default_factory=lambda: [
            "http://localhost:3000",
            "http://127.0.0.1:3000",
        ]
    )

    @classmethod
    def from_env(cls) -> "Settings":
        origins = [
            origin.strip()
            for origin in os.getenv(
                "ALAAP_ALLOWED_ORIGINS",
                "http://localhost:3000,http://127.0.0.1:3000",
            ).split(",")
            if origin.strip()
        ]
        jamendo = os.getenv("JAMENDO_CLIENT_ID", "").strip() or None
        classifier_model = os.getenv("OLLAMA_CLASSIFIER_MODEL", "").strip() or None
        return cls(
            app_token=os.getenv("ALAAP_APP_TOKEN", "alaap-local-dev-token").strip()
            or "alaap-local-dev-token",
            ollama_base_url=os.getenv("OLLAMA_BASE_URL", "http://127.0.0.1:11434").strip(),
            ollama_model=os.getenv("OLLAMA_MODEL", "qwen2.5:3b").strip() or "qwen2.5:3b",
            ollama_classifier_model=classifier_model,
            ollama_timeout_seconds=_env_float("OLLAMA_TIMEOUT_SECONDS", 45.0),
            enable_slm_classifier=_env_bool("ENABLE_SLM_CLASSIFIER", True),
            session_ttl_hours=_env_float("SESSION_TTL_HOURS", 24.0),
            max_active_sessions=_env_int("MAX_ACTIVE_SESSIONS", 100),
            cleanup_interval_seconds=_env_int("CLEANUP_INTERVAL_SECONDS", 300),
            rate_limit_per_minute=_env_int("RATE_LIMIT_PER_MINUTE", 120),
            db_path=_env_path("ALAAP_DB_PATH", BASE_DIR / "data" / "alaap.db"),
            jamendo_client_id=jamendo,
            allowed_origins=origins,
        )
