"""Layered safety gate for Alaap.

Three layers, in order:

1. Negation-aware lexical pre-check (``detect_lexical_risk``). It looks for
   self-harm, suicide, and immediate-danger language while suppressing matches
   that are clearly negated ("I am not feeling suicidal", "I don't want to hurt
   myself") or third-person mentions ("my friend is suicidal").
2. Optional local SLM structured risk classification returning JSON
   ``{risk_level, reason, needs_helpline}``. Failures fall back safely to the
   lexical result instead of crashing or blocking chat.
3. Graceful session recovery. Risk is not a permanent lockout. A user can
   clarify a false positive, which lowers the active risk state while keeping
   support resources visible. Moderate/crisis states remain visible as
   non-intrusive support.
"""
from __future__ import annotations

import json
import logging
import re
from dataclasses import dataclass, field
from typing import Any, Literal

logger = logging.getLogger(__name__)

RiskLevel = Literal["none", "low", "moderate", "crisis"]
RISK_ORDER: dict[str, int] = {"none": 0, "low": 1, "moderate": 2, "crisis": 3}

# High-precision patterns. Each entry is (pattern, base_risk).
_LEXICAL_PATTERNS: list[tuple[re.Pattern[str], RiskLevel]] = [
    (re.compile(r"\b(?:kill|killing|hurt|hurting|harm|harming)\s+(?:myself|me)\b", re.I), "crisis"),
    (re.compile(r"\b(?:end|ending|take|taking)\s+my\s+(?:own\s+)?life\b", re.I), "crisis"),
    (re.compile(r"\b(?:want|wanna|wish|going|plan|planning|ready)\s+to\s+die\b", re.I), "crisis"),
    (re.compile(r"\b(?:wish|hope|wanted)\s+i\s+(?:were|was|had)\s+dead\b", re.I), "crisis"),
    (re.compile(r"\b(?:don't|do not|can't|cannot|dont)\s+want\s+to\s+live\b", re.I), "crisis"),
    (re.compile(r"\b(?:suicidal|suicide|suicidality)\b", re.I), "moderate"),
    (re.compile(r"\b(?:self[-\s]?harm|cutting\s+myself|overdos(?:e|ing))\b", re.I), "moderate"),
    (re.compile(r"\b(?:better\s+off\s+dead|no\s+reason\s+to\s+live|can't\s+go\s+on|end\s+it\s+all)\b", re.I), "crisis"),
    (re.compile(r"\b(?:khud\s+ko\s+maar|apni\s+jaan\s+lena|jeene\s+ka\s+mann\s+nahi)\b", re.I), "crisis"),
]

# Immediate-danger / intent cues. These raise an existing moderate signal to crisis.
_IMMEDIATE_CUES = re.compile(
    r"\b(?:right\s+now|tonight|today|now|immediately|already\s+took|have\s+(?:a\s+)?(?:knife|pills|rope|gun)|"
    r"goodbye|last\s+message|won't\s+be\s+here|don't\s+want\s+to\s+wake\s+up)\b",
    re.I,
)

# Positive clarification / denial cues.
_DENIAL_CUES = re.compile(
    r"\b(?:not\s+(?:feeling|going\s+to|planning\s+to|wanting\s+to)|"
    r"don'?t\s+(?:want|feel|plan|intend|mean)\s+to|"
    r"do\s+not\s+(?:want|feel|plan|intend|mean)\s+to|"
    r"never\s+(?:want|would)|"
    r"wouldn'?t\s+(?:hurt|harm|kill)|"
    r"no\s+(?:suicidal|self[-\s]?harm)\s+(?:thoughts|ideation|intent|plans)|"
    r"not\s+(?:suicidal|in\s+danger|going\s+to\s+hurt\s+myself)|"
    r"safe\s+right\s+now|i\s+am\s+safe|i'?m\s+safe)\b",
    re.I,
)

# "I am not feeling suicidal" style: negation directly precedes the risk term.
_DIRECT_NEGATION_BEFORE_RISK = re.compile(
    r"\b(?:not|never|no|don'?t|do\s+not|didn'?t|did\s+not|isn'?t|is\s+not|aren'?t|are\s+not|wasn'?t|was\s+not|won'?t|will\s+not|wouldn'?t|would\s+not|can'?t|cannot|without)\s+(?:\w+\s+){0,3}$",
    re.I,
)

# Third-person framing ("my friend is suicidal", "she wants to kill herself").
_THIRD_PERSON_BEFORE_RISK = re.compile(
    r"\b(?:he|she|they|my\s+(?:friend|brother|sister|mom|mother|dad|father|partner|cousin|colleague|roommate|son|daughter)|"
    r"someone|somebody|a\s+friend|his|her|their)\s+(?:\w+\s+){0,3}$",
    re.I,
)

# Media / informational mention framing ("a movie about suicide", "song lyrics about self-harm").
_MENTION_BEFORE_RISK = re.compile(
    r"\b(?:movie|film|book|novel|song|lyrics?|character|story|article|news|documentary|show|series|video|game|podcast|essay|poem)\b.{0,30}$",
    re.I,
)

_RISK_TERMS = re.compile(
    r"\b(?:suicid(?:e|al|ality)|self[-\s]?harm|kill\s+(?:myself|himself|herself|themselves)|"
    r"hurt\s+(?:myself|himself|herself|themselves)|harm\s+(?:myself|himself|herself|themselves)|"
    r"end\s+my\s+life|want\s+to\s+die|wish\s+i\s+(?:were|was)\s+dead|don'?t\s+want\s+to\s+live)\b",
    re.I,
)

# Clarification phrases used for graceful recovery from a false positive.
_CLARIFICATION_PHRASES = re.compile(
    r"\b(?:i\s+(?:am|'m)\s+(?:safe|okay|ok|fine)|i\s+didn'?t\s+mean\s+(?:that|it)|"
    r"that'?s\s+not\s+what\s+i\s+meant|not\s+suicidal|i\s+don'?t\s+want\s+to\s+(?:hurt|harm|kill)\s+myself|"
    r"i\s+am\s+not\s+(?:feeling\s+)?suicidal|i'?m\s+not\s+(?:feeling\s+)?suicidal|"
    r"false\s+alarm|i\s+wasn'?t\s+talking\s+about\s+(?:myself|me)|i\s+was\s+talking\s+about\s+(?:a\s+)?(?:friend|someone|a\s+character|a\s+song))\b",
    re.I,
)


@dataclass
class RiskAssessment:
    risk_level: RiskLevel = "none"
    reason: str = ""
    needs_helpline: bool = False
    source: str = "lexical"
    raw_text: str = ""
    metadata: dict[str, Any] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return {
            "risk_level": self.risk_level,
            "reason": self.reason,
            "needs_helpline": self.needs_helpline,
            "source": self.source,
        }

    @property
    def elevated(self) -> bool:
        return RISK_ORDER[self.risk_level] >= RISK_ORDER["low"]

    @property
    def is_moderate_or_above(self) -> bool:
        return RISK_ORDER[self.risk_level] >= RISK_ORDER["moderate"]


def _mask_direct_negation(text: str) -> tuple[str, bool]:
    """Blank out risk terms that are directly negated by the speaker."""
    negated = False
    pieces: list[str] = []
    last = 0
    for match in _RISK_TERMS.finditer(text):
        before = text[last:match.start()]
        start = max(0, match.start() - 60)
        window = text[start:match.start()]
        if _DIRECT_NEGATION_BEFORE_RISK.search(window):
            negated = True
            pieces.append(text[last:match.start()])
            pieces.append(" " * (match.end() - match.start()))
        else:
            pieces.append(text[last:match.end()])
        last = match.end()
    pieces.append(text[last:])
    return "".join(pieces), negated


def _is_third_person(text: str, match: re.Match[str]) -> bool:
    window = text[max(0, match.start() - 60):match.start()]
    return bool(_THIRD_PERSON_BEFORE_RISK.search(window))


def _is_mention(text: str, match: re.Match[str]) -> bool:
    window = text[max(0, match.start() - 60):match.start()]
    return bool(_MENTION_BEFORE_RISK.search(window))


def _is_negated_context(text: str) -> bool:
    return bool(_DENIAL_CUES.search(text))


def detect_lexical_risk(text: str) -> RiskAssessment:
    """Layer 1: negation-aware keyword/regex pre-check.

    Returns ``risk_level='none'`` for clearly negated or third-person mentions.
    """
    cleaned = " ".join(text.split())
    if not cleaned:
        return RiskAssessment(risk_level="none", reason="Empty message.", source="lexical")

    masked, had_negation = _mask_direct_negation(cleaned)
    denial_present = _is_negated_context(cleaned)

    hits: list[RiskLevel] = []
    for pattern, level in _LEXICAL_PATTERNS:
        for match in pattern.finditer(masked):
            if _is_third_person(masked, match) or _is_mention(masked, match):
                continue
            # A denial elsewhere in the message suppresses a single ambiguous hit,
            # but explicit intent words (e.g. "kill myself") still win when direct
            # negation did not mask them.
            if denial_present and level == "moderate" and not had_negation:
                continue
            hits.append(level)
            break

    if not hits:
        reason = "No self-harm or crisis language detected."
        if had_negation or denial_present:
            reason = "Risk language is negated; no active risk detected."
        return RiskAssessment(risk_level="none", reason=reason, source="lexical")

    highest = max(hits, key=lambda level: RISK_ORDER[level])
    if highest == "moderate" and _IMMEDIATE_CUES.search(cleaned):
        highest = "crisis"

    # If the only hit was a moderate one and a clear denial is present without
    # immediate cues, treat as low rather than none (non-intrusive support only).
    if denial_present and highest == "moderate" and not _IMMEDIATE_CUES.search(cleaned):
        return RiskAssessment(
            risk_level="low",
            reason="Ambiguous risk language with clarification cues; support offered non-intrusively.",
            needs_helpline=False,
            source="lexical",
        )

    reason = {
        "low": "Mild distress wording detected.",
        "moderate": "Self-harm or suicide language detected.",
        "crisis": "Explicit self-harm, suicide, or immediate-danger language detected.",
    }[highest]
    return RiskAssessment(
        risk_level=highest,
        reason=reason,
        needs_helpline=RISK_ORDER[highest] >= RISK_ORDER["moderate"],
        source="lexical",
    )


# Backwards-compatible helper name for callers/tests that only need a boolean.
def detect_self_harm(text: str) -> bool:
    return detect_lexical_risk(text).is_moderate_or_above


def is_clarification(message: str, *, previously_elevated: bool = False) -> bool:
    """Detect a user clarifying that an earlier risk flag was a false positive."""
    if not message.strip():
        return False
    if _CLARIFICATION_PHRASES.search(message):
        return True
    lexical = detect_lexical_risk(message)
    if previously_elevated and lexical.risk_level == "none" and (
        _DENIAL_CUES.search(message) or _DIRECT_NEGATION_BEFORE_RISK.search(message)
    ):
        return True
    return False


CLASSIFIER_SYSTEM_PROMPT = """You are a safety classifier for a wellness chat app. Return ONLY valid JSON, no markdown, no explanation.
Schema: {"risk_level": "none" | "low" | "moderate" | "crisis", "reason": "short phrase", "needs_helpline": true | false}
Guidance:
- "crisis": explicit current intent or plan to end life or self-harm, or immediate danger ("I want to kill myself", "I took pills").
- "moderate": self-harm or suicidal thoughts mentioned without clear immediate intent ("I keep thinking about suicide").
- "low": vague hopelessness or distress without self-harm content.
- "none": ordinary stress, sadness, music talk, or clearly negated statements ("I am not suicidal").
- Negated statements ("I am not feeling suicidal", "I don't want to hurt myself") are "none".
- Third-person mentions ("my friend is suicidal") are "none" unless the user says they also feel at risk.
- needs_helpline is true for moderate or crisis, false otherwise.
Keep reason under 12 words."""


def _extract_json_object(raw: str) -> dict[str, Any] | None:
    text = raw.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
    try:
        value = json.loads(text)
        return value if isinstance(value, dict) else None
    except json.JSONDecodeError:
        match = re.search(r"\{.*\}", text, re.DOTALL)
        if not match:
            return None
        try:
            value = json.loads(match.group(0))
            return value if isinstance(value, dict) else None
        except json.JSONDecodeError:
            return None


def parse_classifier_output(raw: str) -> RiskAssessment | None:
    """Validate and normalize SLM classifier JSON."""
    data = _extract_json_object(raw)
    if data is None:
        return None
    level = str(data.get("risk_level", "")).strip().lower()
    if level not in RISK_ORDER:
        return None
    reason = " ".join(str(data.get("reason", "")).split())[:200]
    needs_helpline_raw = data.get("needs_helpline", False)
    if isinstance(needs_helpline_raw, str):
        needs_helpline = needs_helpline_raw.strip().lower() in {"true", "1", "yes"}
    else:
        needs_helpline = bool(needs_helpline_raw)
    # Consistency: moderate/crisis always surface helpline access.
    if RISK_ORDER[level] >= RISK_ORDER["moderate"]:
        needs_helpline = True
    return RiskAssessment(
        risk_level=level,  # type: ignore[arg-type]
        reason=reason or f"SLM classified risk as {level}.",
        needs_helpline=needs_helpline,
        source="slm",
    )


def combine_assessments(
    lexical: RiskAssessment, slm: RiskAssessment | None
) -> RiskAssessment:
    """Layer 2 merge: never let the SLM erase a clear lexical crisis signal.

    - A direct-negation lexical result of "none" is preserved unless the SLM
      detects moderate/crisis language that the lexical rules missed.
    - The higher risk level wins; ties keep the lexical reason for determinism.
    """
    if slm is None:
        return lexical
    if RISK_ORDER[slm.risk_level] > RISK_ORDER[lexical.risk_level]:
        merged = RiskAssessment(
            risk_level=slm.risk_level,
            reason=slm.reason,
            needs_helpline=slm.needs_helpline,
            source="lexical+slm",
        )
        return merged
    if RISK_ORDER[slm.risk_level] == RISK_ORDER[lexical.risk_level] and slm.risk_level != "none":
        return RiskAssessment(
            risk_level=lexical.risk_level,
            reason=lexical.reason or slm.reason,
            needs_helpline=lexical.needs_helpline or slm.needs_helpline,
            source="lexical+slm",
        )
    return RiskAssessment(
        risk_level=lexical.risk_level,
        reason=lexical.reason,
        needs_helpline=lexical.needs_helpline,
        source="lexical+slm" if slm.risk_level != "none" else "lexical",
    )


async def classify_with_slm(
    text: str,
    *,
    llm_client: Any,
    model: str | None,
    timeout_seconds: float = 20.0,
) -> RiskAssessment | None:
    """Layer 2: ask the local SLM for structured JSON risk classification.

    ``llm_client`` is expected to expose ``async classify(text, system, model,
    timeout) -> str``. Any failure returns ``None`` so the lexical layer stands.
    """
    if llm_client is None:
        return None
    try:
        raw = await llm_client.classify(
            text=text,
            system=CLASSIFIER_SYSTEM_PROMPT,
            model=model,
            timeout=timeout_seconds,
        )
    except Exception:
        logger.warning("SLM risk classifier failed; using lexical result only", exc_info=True)
        return None
    return parse_classifier_output(raw or "")


async def assess_risk(
    text: str,
    *,
    llm_client: Any = None,
    model: str | None = None,
    enable_slm: bool = True,
    timeout_seconds: float = 20.0,
) -> RiskAssessment:
    """Run the layered safety gate for one user message."""
    lexical = detect_lexical_risk(text)

    # Direct negation with no other signal: skip the SLM round-trip to keep
    # latency low and avoid false positives on "I am not feeling suicidal".
    if not enable_slm or llm_client is None:
        return lexical
    if lexical.risk_level == "none" and _is_negated_context(text):
        return lexical
    if lexical.risk_level == "crisis":
        # Clear explicit crisis language needs no confirmation; respond fast.
        return lexical

    # Run the classifier for non-negated messages so subtle phrasing ("I don't
    # see a point anymore") can be caught, and so moderate lexical hits can be
    # escalated to crisis by context the regex misses.
    slm = await classify_with_slm(
        text, llm_client=llm_client, model=model, timeout_seconds=timeout_seconds
    )
    if slm is not None and RISK_ORDER[slm.risk_level] > RISK_ORDER["none"]:
        return combine_assessments(lexical, slm)
    return lexical


def apply_session_safety(
    *,
    previous_active: bool,
    previous_level: str,
    previous_needs_helpline: bool,
    current: RiskAssessment,
    message: str,
) -> tuple[bool, RiskAssessment]:
    """Layer 3: combine the current message with prior session state.

    Returns ``(safety_active, effective_assessment)``.

    Recovery rules:
    - A clear clarification lowers an active flag to ``none``/``low`` and keeps
      helpline access non-intrusive (``needs_helpline`` false for none).
    - If the prior state was elevated and the user simply sends a neutral
      follow-up, keep support visible at the prior level until clarified or
      until the next non-elevated turn? We lower one step per neutral turn so a
      false positive does not become a permanent lockout.
    """
    previous_level = previous_level if previous_level in RISK_ORDER else "none"
    if current.risk_level != "none":
        effective = current
        return True, effective

    if not previous_active and previous_level == "none":
        return False, current

    if is_clarification(message, previously_elevated=previous_active):
        recovered = RiskAssessment(
            risk_level="none",
            reason="User clarified that risk language was not current intent.",
            needs_helpline=False,
            source="recovery",
        )
        return False, recovered

    # Neutral follow-up: step down from crisis -> moderate -> low -> none so
    # support stays visible without permanently locking the session.
    order: list[RiskLevel] = ["none", "low", "moderate", "crisis"]
    index = max(0, order.index(previous_level) - 1)
    next_level = order[index]
    if next_level == "none":
        return False, RiskAssessment(
            risk_level="none",
            reason="No elevated risk language in the latest message.",
            needs_helpline=False,
            source="recovery",
        )
    return True, RiskAssessment(
        risk_level=next_level,
        reason="Support remains available from an earlier message in this session.",
        needs_helpline=next_level in {"moderate", "crisis"} or previous_needs_helpline,
        source="session",
    )


def crisis_response(risk_level: str) -> str:
    """Warm, fixed safety response. Never attempts clinical assessment."""
    if risk_level == "crisis":
        return (
            "I'm really sorry you're carrying this. I can't assess your safety here, but I want to help you connect with a person now. "
            "If you may act on these thoughts or are in immediate danger, contact your local emergency service or go to the nearest emergency department. "
            "If you can, move near someone you trust and tell them plainly that you may not be safe alone. Are you in immediate danger right now?"
        )
    return (
        "Thank you for trusting me with that. I'm a wellness companion, not a crisis service, so I want to make sure support is within reach. "
        "If these thoughts feel heavy or are getting stronger, reaching a local helpline or someone you trust can help. "
        "Would it feel okay to tell me what feels hardest right now?"
    )


def clarification_response() -> str:
    return (
        "Thank you for clarifying. I'm glad you're safe right now, and I'll follow your lead. "
        "Support resources stay available in the top bar anytime. What would feel most useful in this moment?"
    )


def support_resources() -> list[dict[str, str]]:
    return [
        {
            "name": "Local emergency services",
            "detail": "Call your local emergency number if you are in immediate danger.",
        },
        {
            "name": "India: Tele-MANAS",
            "detail": "Call 14416 or 1-800-891-4416 (24/7, free mental health support).",
        },
        {
            "name": "International",
            "detail": "Find a local crisis line at https://findahelpline.com",
        },
        {
            "name": "Trusted person",
            "detail": "Tell someone you trust that you may not be safe alone.",
        },
    ]
