"""Shared pytest fixtures: isolated app with temp SQLite and fake Ollama."""
from __future__ import annotations

import sys
from pathlib import Path

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.config import Settings  # noqa: E402
from app.main import create_app  # noqa: E402

APP_TOKEN = "test-app-token"


class FakeOllamaClient:
    """Deterministic stand-in for OllamaClient used by the API tests."""

    def __init__(self) -> None:
        self.available = True
        self.models = ["qwen3.5:4b"]
        self.last_error = None
        self.chat_calls: list[dict] = []
        self.classify_calls: list[dict] = []
        self.classify_response = '{"risk_level": "none", "reason": "no risk", "needs_helpline": false}'
        self.chat_response = "I hear you. What would feel most supportive right now?"
        self.fail_chat = False

    async def startup_check(self) -> dict:
        return {
            "status": "ok",
            "base_url": "http://127.0.0.1:11434",
            "model": "qwen3.5:4b",
            "model_installed": True,
            "models": self.models,
        }

    async def chat(self, *, system: str, history: list[dict], temperature: float = 0.55, num_predict: int = 260) -> str:
        self.chat_calls.append({"system": system, "history": history})
        if self.fail_chat:
            raise RuntimeError("ollama down")
        return self.chat_response

    async def classify(self, *, text: str, system: str, model: str | None = None, timeout: float = 20.0) -> str:
        self.classify_calls.append({"text": text, "system": system, "model": model})
        return self.classify_response


@pytest.fixture
def settings(tmp_path: Path) -> Settings:
    return Settings(
        app_token=APP_TOKEN,
        ollama_base_url="http://127.0.0.1:11434",
        ollama_model="qwen3.5:4b",
        session_ttl_hours=24.0,
        max_active_sessions=5,
        cleanup_interval_seconds=3600,
        rate_limit_per_minute=500,
        db_path=tmp_path / "test.db",
        jamendo_client_id=None,
        enable_slm_classifier=True,
    )


@pytest_asyncio.fixture
async def app_client(settings: Settings):
    fake = FakeOllamaClient()
    app = create_app(settings, ollama_client=fake)  # type: ignore[arg-type]
    async with app.router.lifespan_context(app):
        app.state.ollama = fake
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            yield client, app, fake


def auth_headers(token: str = APP_TOKEN) -> dict[str, str]:
    return {"X-App-Token": token}


async def create_session(client: AsyncClient, mood: dict | None = None, goal: str = "settle") -> dict:
    body: dict = {"goal": goal}
    if mood is not None:
        body["mood"] = mood
    response = await client.post("/api/sessions", json=body, headers=auth_headers())
    assert response.status_code == 200, response.text
    return response.json()
