"""FastAPI entrypoint for the Alaap local SLM backend."""
from __future__ import annotations

import asyncio
import logging
import re
import time
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, status
from fastapi.middleware.cors import CORSMiddleware

from .config import Settings
from .db import Database, iso, utcnow
from .llm import OllamaClient, build_therapy_system_prompt, fallback_reply
from .music import recommend_tracks
from .rag.retriever import index_available, retrieve_context
from .safety import (
    RISK_ORDER,
    apply_session_safety,
    assess_risk,
    clarification_response,
    crisis_response,
    support_resources,
)
from .schemas import ChatRequest, CheckinRequest, SessionCreate
from .shift import build_shift

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
logger = logging.getLogger("alaap")

DISCLAIMER = (
    "Alaap is a non-clinical wellness and music-reflection companion. It does not diagnose, "
    "treat, or replace professional care. Sensor outputs are optional on-device wellness estimates."
)

_MUSIC_REQUEST_RE = re.compile(
    r"\b(track|song|music|playlist|listen|play|suggest|recommend|sound)\b", re.IGNORECASE
)
_AFFIRMATIVE_RE = re.compile(
    r"^\s*(yes|yeah|yep|sure|okay|ok|please|yes please|go ahead|that sounds good|let'?s do that)\s*[.!]*\s*$",
    re.IGNORECASE,
)


class RateLimiter:
    """Small in-memory sliding-window limiter per client key."""

    def __init__(self, limit_per_minute: int) -> None:
        self.limit = max(1, int(limit_per_minute))
        self._hits: dict[str, list[float]] = {}
        self._lock = asyncio.Lock()

    async def check(self, key: str) -> None:
        now = time.monotonic()
        async with self._lock:
            window = [stamp for stamp in self._hits.get(key, []) if now - stamp < 60.0]
            if len(window) >= self.limit:
                self._hits[key] = window
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="Too many requests. Please wait a moment and try again.",
                )
            window.append(now)
            self._hits[key] = window
            # Opportunistic cleanup so the dict does not grow forever.
            if len(self._hits) > 500:
                for stale_key in [k for k, v in self._hits.items() if not v or now - v[-1] > 120.0]:
                    self._hits.pop(stale_key, None)


def _client_key(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


def create_app(
    settings: Settings | None = None,
    ollama_client: OllamaClient | None = None,
) -> FastAPI:
    cfg = settings or Settings.from_env()
    db = Database(cfg.db_path)
    ollama = ollama_client or OllamaClient(cfg.ollama_base_url, cfg.ollama_model, cfg.ollama_timeout_seconds)
    limiter = RateLimiter(cfg.rate_limit_per_minute)
    cleanup_task: asyncio.Task[None] | None = None
    rag_warmup_task: asyncio.Task[None] | None = None

    @asynccontextmanager
    async def lifespan(application: FastAPI):
        nonlocal cleanup_task, rag_warmup_task
        await db.init()
        application.state.ollama_status = await ollama.startup_check()
        logger.info(
            "Alaap backend ready. DB=%s TTL=%.1fh max_sessions=%s classifier=%s",
            cfg.db_path,
            cfg.session_ttl_hours,
            cfg.max_active_sessions,
            "on" if cfg.enable_slm_classifier else "off",
        )

        async def warm_reference_index() -> None:
            if not index_available():
                return
            references, _ = await retrieve_context("gentle music listening and mood reflection")
            logger.info("Local reference retrieval warmed with %s excerpt(s).", len(references))

        rag_warmup_task = asyncio.create_task(warm_reference_index())

        async def cleanup_loop() -> None:
            while True:
                await asyncio.sleep(max(5, cfg.cleanup_interval_seconds))
                try:
                    removed = await db.cleanup_expired()
                    if removed:
                        logger.info("Cleaned up %s expired session(s).", removed)
                except Exception:  # pragma: no cover - background resilience
                    logger.exception("Session cleanup failed")

        cleanup_task = asyncio.create_task(cleanup_loop())
        try:
            yield
        finally:
            if cleanup_task:
                cleanup_task.cancel()
                try:
                    await cleanup_task
                except asyncio.CancelledError:
                    pass
            if rag_warmup_task and not rag_warmup_task.done():
                rag_warmup_task.cancel()

    app = FastAPI(
        title="Alaap Local API",
        version="1.0.0",
        description="Local SLM music-therapy reflection backend (non-clinical wellness tool).",
        lifespan=lifespan,
    )
    app.state.settings = cfg
    app.state.db = db
    app.state.ollama = ollama
    app.state.rate_limiter = limiter
    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.allowed_origins or ["http://localhost:3000"],
        allow_credentials=False,
        allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
        allow_headers=["Content-Type", "X-App-Token", "Authorization"],
    )

    async def require_app_token(
        request: Request,
        x_app_token: str | None = Header(default=None, alias="X-App-Token"),
    ) -> None:
        await limiter.check(_client_key(request))
        expected = cfg.app_token
        if not x_app_token or not _constant_time_equal(x_app_token, expected):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Missing or invalid X-App-Token header.",
            )

    def session_auth(
        session_id: str,
        authorization: str | None = Header(default=None),
    ) -> str:
        token = _extract_bearer(authorization)
        if not token:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Missing session bearer token.",
            )
        return token

    async def load_session(session_id: str, bearer: str) -> dict[str, Any]:
        session = await db.get_session(session_id)
        if session is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="This session was not found or has expired. Start a new check-in to continue.",
            )
        if not _constant_time_equal(session["token"], bearer):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Session token does not match this session.",
            )
        return session

    def classifier_model() -> str:
        return cfg.ollama_classifier_model or cfg.ollama_model

    # ------------------------------------------------------------------ health
    @app.get("/health")
    async def health(request: Request) -> dict[str, Any]:
        db_health = await db.health()
        return {
            "status": "ok" if db_health.get("status") == "ok" else "degraded",
            "service": "alaap-local-api",
            "version": app.version,
            "ollama": {
                "available": ollama.available,
                "base_url": cfg.ollama_base_url,
                "model": cfg.ollama_model,
                "models": ollama.models,
                "error": ollama.last_error,
            },
            "music": {"jamendo_configured": bool(cfg.jamendo_client_id)},
            "retrieval": {"index_available": index_available()},
            "database": db_health,
            "session_ttl_hours": cfg.session_ttl_hours,
            "max_active_sessions": cfg.max_active_sessions,
            "safety_classifier_enabled": cfg.enable_slm_classifier,
            "auth_required": True,
            "disclaimer": DISCLAIMER,
        }

    # ---------------------------------------------------------------- sessions
    @app.post("/api/sessions", dependencies=[Depends(require_app_token)])
    async def create_session(payload: SessionCreate) -> dict[str, Any]:
        baseline = payload.mood.model_dump() if payload.mood else None
        session = await db.create_session(
            ttl_hours=cfg.session_ttl_hours,
            max_active_sessions=cfg.max_active_sessions,
            baseline=baseline,
            goal=payload.goal,
            intervention=payload.intervention,
        )
        welcome = (
            "Welcome. We can take this one step at a time. What would feel most useful from this moment: "
            "settling your energy, making room to process what's here, or finding a little lift?"
        )
        await db.add_message(session["id"], "assistant", welcome, meta={"welcome": True})
        if payload.sensor_summary and baseline is not None:
            await db.upsert_checkin(
                session["id"],
                kind="before",
                valence=int(baseline["valence"]),
                arousal=int(baseline["arousal"]),
                emotion=str(baseline["emotion"]),
                sensor_snapshot=payload.sensor_summary,
            )
        return {
            "session_id": session["id"],
            "session_token": session["token"],
            "expires_at": session["expires_at"],
            "created_at": session["created_at"],
            "baseline": baseline,
            "goal": payload.goal,
            "intervention": payload.intervention,
            "assistant_message": welcome,
            "disclaimer": DISCLAIMER,
        }

    @app.post("/api/sessions/{session_id}/chat", dependencies=[Depends(require_app_token)])
    async def chat(session_id: str, payload: ChatRequest, request: Request) -> dict[str, Any]:
        bearer = session_auth(session_id, request.headers.get("authorization"))
        session = await load_session(session_id, bearer)

        # Persist the aggregated sensor summary that arrived with a chat turn as
        # the baseline snapshot when no explicit before check-in snapshot exists,
        # so /shift can compare before vs after sensor trends.
        if payload.sensor_summary:
            baseline = session["baseline"]
            existing_checkins = await db.get_checkins(session_id)
            before = existing_checkins.get("before")
            if baseline is not None and (
                before is None or not before.get("sensor_snapshot")
            ):
                await db.upsert_checkin(
                    session_id,
                    kind="before",
                    valence=int(baseline["valence"]),
                    arousal=int(baseline["arousal"]),
                    emotion=str(baseline["emotion"]),
                    sensor_snapshot=payload.sensor_summary,
                )
        goal = payload.goal or session["goal"]
        intervention = payload.intervention or session["intervention"]
        await db.add_message(session_id, "user", payload.message)
        await db.increment_turns(session_id)
        turns = int(session["turns"]) + 1

        # Layer 1 + Layer 2: negation-aware lexical pre-check and optional SLM JSON classifier.
        assessment = await assess_risk(
            payload.message,
            llm_client=ollama if cfg.enable_slm_classifier else None,
            model=classifier_model(),
            enable_slm=cfg.enable_slm_classifier,
            timeout_seconds=min(20.0, cfg.ollama_timeout_seconds),
        )

        # Layer 3: combine with prior session state and allow graceful recovery.
        safety_active, effective = apply_session_safety(
            previous_active=session["safety_active"],
            previous_level=session["safety_risk_level"],
            previous_needs_helpline=session["needs_helpline"],
            current=assessment,
            message=payload.message,
        )
        await db.update_safety(
            session_id,
            risk_level=effective.risk_level,
            active=safety_active,
            reason=effective.reason,
            needs_helpline=effective.needs_helpline,
        )

        tracks: list[dict[str, Any]] = []
        music_source: str | None = None
        support_visible = safety_active or effective.needs_helpline

        if effective.risk_level in {"moderate", "crisis"}:
            response = crisis_response(effective.risk_level)
            sources = ["safety_gate"]
        elif effective.source == "recovery" and assessment.risk_level == "none" and session["safety_active"]:
            response = clarification_response()
            sources = ["safety_gate"]
        else:
            history = await db.get_messages(session_id, limit=12)
            previous_assistant = next(
                (m["content"] for m in reversed(history) if m["role"] == "assistant"), ""
            )
            music_request = bool(_MUSIC_REQUEST_RE.search(payload.message)) or bool(
                _AFFIRMATIVE_RE.match(payload.message)
                and re.search(r"\b(track|song|music|listen|playlist|sound)\b", previous_assistant, re.I)
            )
            sources: list[str] = []
            if music_request:
                baseline = session["baseline"] or {}
                music = await recommend_tracks(
                    valence=int(baseline.get("valence", 0)),
                    arousal=int(baseline.get("arousal", 0)),
                    goal=goal,
                    jamendo_client_id=cfg.jamendo_client_id,
                )
                tracks = music["tracks"]
                music_source = music["source"]
                if tracks:
                    if music_source == "jamendo":
                        response = (
                            f"I found {len(tracks)} Jamendo options for your current mood and focus. "
                            "The Match, Shift, and Sustain tracks are below with their players and license links. "
                            "Choose one only if it feels comfortable; you can pause or switch anytime."
                        )
                    else:
                        response = (
                            "Jamendo tracks are unavailable right now, so these are non-playable demo suggestions. "
                            "You can still explore the listening flow, or try music suggestions again later."
                        )
                else:
                    response = "I couldn't find a music match just now. We can keep talking without music."
            else:
                references: list[dict[str, str]] = []
                if ollama.available:
                    references, sources = await retrieve_context(payload.message)
                system_prompt = build_therapy_system_prompt(
                    baseline=session["baseline"],
                    goal=goal,
                    intervention=intervention,
                    turns=turns,
                    sensor_summary=payload.sensor_summary,
                    safety_active=safety_active,
                    retrieved_references=references,
                )
                llm_history = [
                    {"role": m["role"], "content": m["content"]}
                    for m in history[-8:]
                    if m["role"] in {"user", "assistant"}
                ]
                response = ""
                if ollama.available:
                    try:
                        response = await ollama.chat(system=system_prompt, history=llm_history)
                    except Exception as exc:
                        logger.warning("Ollama chat failed; using fallback reply: %s", exc)
                        ollama.available = False
                if not response:
                    response = fallback_reply(
                        message=payload.message,
                        turns=turns,
                        goal=goal,
                        baseline=session["baseline"],
                        sensor_summary=payload.sensor_summary,
                    )

        await db.add_message(
            session_id,
            "assistant",
            response,
            risk_level=effective.risk_level,
            meta={
                "tracks": tracks[:6],
                "music_source": music_source,
                "safety_active": safety_active,
                "needs_helpline": effective.needs_helpline,
            },
        )
        return {
            "assistant_message": response,
            "safety": effective.to_dict(),
            "safety_mode": safety_active,
            "support_visible": support_visible,
            "support_resources": support_resources() if support_visible else [],
            "tracks": tracks,
            "music_source": music_source,
            "sources": sources,
            "turns": turns,
            "goal": goal,
            "disclaimer": DISCLAIMER,
        }

    @app.post("/api/sessions/{session_id}/checkin", dependencies=[Depends(require_app_token)])
    async def checkin(session_id: str, payload: CheckinRequest, request: Request) -> dict[str, Any]:
        bearer = session_auth(session_id, request.headers.get("authorization"))
        session = await load_session(session_id, bearer)
        saved = await db.upsert_checkin(
            session_id,
            kind=payload.kind,
            valence=payload.valence,
            arousal=payload.arousal,
            emotion=payload.emotion,
            sensor_snapshot=payload.sensor_snapshot,
        )
        if payload.kind == "before":
            await db.update_baseline(
                session_id,
                valence=payload.valence,
                arousal=payload.arousal,
                emotion=payload.emotion,
            )
        checkins = await db.get_checkins(session_id)
        return {
            "session_id": session_id,
            "checkin": saved,
            "baseline": {
                "valence": payload.valence,
                "arousal": payload.arousal,
                "emotion": payload.emotion,
            }
            if payload.kind == "before"
            else session["baseline"],
            "has_before": checkins["before"] is not None,
            "has_after": checkins["after"] is not None,
            "disclaimer": DISCLAIMER,
        }

    @app.get("/api/sessions/{session_id}/shift", dependencies=[Depends(require_app_token)])
    async def shift(session_id: str, request: Request) -> dict[str, Any]:
        bearer = session_auth(session_id, request.headers.get("authorization"))
        await load_session(session_id, bearer)
        checkins = await db.get_checkins(session_id)
        before = checkins["before"]
        after = checkins["after"]
        result = build_shift(
            before=before,
            after=after,
            sensor_before=before.get("sensor_snapshot") if before else None,
            sensor_after=after.get("sensor_snapshot") if after else None,
        )
        result["session_id"] = session_id
        return result

    @app.get("/api/sessions/history", dependencies=[Depends(require_app_token)])
    async def history(limit: int = Query(default=30, ge=1, le=100)) -> dict[str, Any]:
        sessions = await db.list_sessions(limit=limit)
        items: list[dict[str, Any]] = []
        for session in sessions:
            checkins = await db.get_checkins(session["id"])
            before = checkins["before"]
            after = checkins["after"]
            delta = None
            if before and after:
                delta = {
                    "valence": int(after["valence"]) - int(before["valence"]),
                    "arousal": int(after["arousal"]) - int(before["arousal"]),
                }
            items.append(
                {
                    "session_id": session["id"],
                    "created_at": session["created_at"],
                    "updated_at": session["updated_at"],
                    "expires_at": session["expires_at"],
                    "goal": session["goal"],
                    "intervention": session["intervention"],
                    "turns": session["turns"],
                    "baseline": session["baseline"],
                    "after": after,
                    "delta": delta,
                    "safety_active": session["safety_active"],
                    "safety_risk_level": session["safety_risk_level"],
                }
            )
        return {"sessions": items, "count": len(items), "disclaimer": DISCLAIMER}

    @app.delete("/api/sessions/{session_id}", dependencies=[Depends(require_app_token)])
    async def delete_session(session_id: str, request: Request) -> dict[str, Any]:
        bearer = session_auth(session_id, request.headers.get("authorization"))
        await load_session(session_id, bearer)
        deleted = await db.delete_session(session_id)
        return {"deleted": deleted, "session_id": session_id}

    @app.delete("/api/sessions", dependencies=[Depends(require_app_token)])
    async def delete_all_sessions() -> dict[str, Any]:
        count = await db.delete_all_sessions()
        return {"deleted_count": count}

    # ------------------------------------------------------------------- music
    @app.get("/api/music/recommend", dependencies=[Depends(require_app_token)])
    async def music_recommend(
        valence: int = Query(default=0, ge=-100, le=100),
        arousal: int = Query(default=0, ge=-100, le=100),
        goal: str = Query(default="settle", pattern="^(settle|process|lift)$"),
        target_valence: int | None = Query(default=None, ge=-100, le=100),
        offline: bool = Query(default=False),
    ) -> dict[str, Any]:
        result = await recommend_tracks(
            valence=valence,
            arousal=arousal,
            goal=goal,
            jamendo_client_id=cfg.jamendo_client_id,
            target_valence=target_valence,
            prefer_offline=offline,
        )
        result["disclaimer"] = DISCLAIMER
        return result

    @app.get("/api/music/recommend/{session_id}", dependencies=[Depends(require_app_token)])
    async def music_recommend_for_session(
        session_id: str, request: Request, goal: str | None = Query(default=None)
    ) -> dict[str, Any]:
        bearer = session_auth(session_id, request.headers.get("authorization"))
        session = await load_session(session_id, bearer)
        baseline = session["baseline"] or {"valence": 0, "arousal": 0}
        result = await recommend_tracks(
            valence=int(baseline["valence"]),
            arousal=int(baseline["arousal"]),
            goal=goal or session["goal"],
            jamendo_client_id=cfg.jamendo_client_id,
        )
        result["session_id"] = session_id
        result["phase_progression"] = ["Match", "Shift", "Sustain"]
        result["disclaimer"] = DISCLAIMER
        return result

    # ----------------------------------------------------------------- support
    @app.get("/api/support/resources")
    async def resources() -> dict[str, Any]:
        return {
            "resources": support_resources(),
            "disclaimer": "If you are in immediate danger, contact your local emergency services.",
        }

    return app


def _constant_time_equal(left: str, right: str) -> bool:
    import hmac

    return hmac.compare_digest(left.encode("utf-8"), right.encode("utf-8"))


def _extract_bearer(authorization: str | None) -> str | None:
    if not authorization:
        return None
    parts = authorization.strip().split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    token = parts[1].strip()
    return token or None


app = create_app()
