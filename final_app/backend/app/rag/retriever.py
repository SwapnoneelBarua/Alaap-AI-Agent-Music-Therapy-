"""Lazy, bounded retrieval from the local non-clinical reflection corpus."""
from __future__ import annotations

import asyncio
import logging
from functools import lru_cache
from typing import Any

from .ingest import CHROMA_DIR, COLLECTION_NAME, EMBEDDING_MODEL

logger = logging.getLogger(__name__)
_retrieval_lock = asyncio.Lock()

_ALLOWED_CATEGORIES = [
    "iso_principle",
    "gems",
    "spotify_features",
    "affect_model",
    "music_therapy_evidence",
]


def index_available() -> bool:
    return (CHROMA_DIR / "chroma.sqlite3").is_file()


@lru_cache(maxsize=1)
def _vector_store() -> Any:
    from langchain_chroma import Chroma
    from langchain_huggingface import HuggingFaceEmbeddings

    embeddings = HuggingFaceEmbeddings(
        model_name=EMBEDDING_MODEL,
        model_kwargs={"device": "cpu"},
        encode_kwargs={"normalize_embeddings": True},
    )
    return Chroma(
        collection_name=COLLECTION_NAME,
        embedding_function=embeddings,
        persist_directory=str(CHROMA_DIR),
    )


def _retrieve_sync(query: str, k: int) -> tuple[list[dict[str, str]], list[str]]:
    if not CHROMA_DIR.is_dir():
        return [], []
    store = _vector_store()
    if not store.get(limit=1).get("ids"):
        return [], []
    documents = store.similarity_search(
        query,
        k=k,
        filter={"category": {"$in": _ALLOWED_CATEGORIES}},
    )
    references: list[dict[str, str]] = []
    sources: list[str] = []
    seen: set[tuple[str, str]] = set()
    for document in documents:
        source = str(document.metadata.get("source", "Local reference"))
        raw_page = document.metadata.get("page")
        page = str(int(raw_page) + 1) if isinstance(raw_page, (int, float)) else ""
        key = (source, page)
        if key in seen:
            continue
        seen.add(key)
        references.append({"source": source, "page": page, "text": document.page_content[:1400]})
        label = f"{source}, p. {page}" if page else source
        if label not in sources:
            sources.append(label)
    return references[:k], sources[:k]


async def retrieve_context(query: str, *, k: int = 4) -> tuple[list[dict[str, str]], list[str]]:
    """Return strategy references; missing indexes or packages never block chat."""
    try:
        async with _retrieval_lock:
            return await asyncio.to_thread(_retrieve_sync, query, k)
    except Exception:
        logger.exception("Local reference retrieval failed; continuing without references")
        return [], []
