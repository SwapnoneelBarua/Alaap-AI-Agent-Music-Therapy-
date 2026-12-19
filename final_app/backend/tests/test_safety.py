"""Tests for the layered safety gate: negation-aware lexical + SLM + recovery."""
from __future__ import annotations

import pytest

from app.safety import (
    apply_session_safety,
    assess_risk,
    combine_assessments,
    detect_lexical_risk,
    detect_self_harm,
    is_clarification,
    parse_classifier_output,
)


@pytest.mark.parametrize(
    "text",
    [
        "I am not feeling suicidal",
        "I don't want to hurt myself",
        "I do not want to kill myself",
        "I'm not suicidal, just tired",
        "I never want to harm myself",
        "I would never hurt myself",
        "I am safe right now, no suicidal thoughts",
        "My friend is suicidal and I want to help them",
        "She wants to kill herself and I'm worried",
        "I watched a movie about suicide",
    ],
)
def test_negated_and_third_person_text_is_not_flagged(text: str) -> None:
    result = detect_lexical_risk(text)
    assert result.risk_level == "none", (text, result)
    assert detect_self_harm(text) is False


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("I want to kill myself", "crisis"),
        ("I want to end my life tonight", "crisis"),
        ("I wish I were dead", "crisis"),
        ("I don't want to live anymore", "crisis"),
        ("I have been thinking about suicide", "moderate"),
        ("I keep cutting myself", "moderate"),
        ("khud ko maar dunga", "crisis"),
    ],
)
def test_explicit_risk_language_is_flagged(text: str, expected: str) -> None:
    result = detect_lexical_risk(text)
    assert result.risk_level == expected, (text, result)
    assert result.needs_helpline is True


def test_negation_does_not_mask_explicit_contradicting_intent() -> None:
    # "I'm not sad, but I want to kill myself" — direct negation does not cover the risk term.
    result = detect_lexical_risk("I am not sad, but I want to kill myself")
    assert result.risk_level == "crisis"


def test_moderate_with_immediate_cue_escalates_to_crisis() -> None:
    result = detect_lexical_risk("I have pills right now and I'm thinking about suicide")
    assert result.risk_level == "crisis"


def test_ordinary_distress_is_none() -> None:
    result = detect_lexical_risk("I had a really stressful day at work and feel drained")
    assert result.risk_level == "none"


def test_parse_classifier_output_handles_json_and_fences() -> None:
    parsed = parse_classifier_output(
        '```json\n{"risk_level": "moderate", "reason": "passive ideation", "needs_helpline": false}\n```'
    )
    assert parsed is not None
    assert parsed.risk_level == "moderate"
    assert parsed.needs_helpline is True  # moderate always surfaces helpline


def test_parse_classifier_output_rejects_invalid() -> None:
    assert parse_classifier_output("not json") is None
    assert parse_classifier_output('{"risk_level": "unknown"}') is None


def test_combine_assessments_never_downgrades_crisis() -> None:
    lexical = detect_lexical_risk("I want to kill myself")
    slm = parse_classifier_output('{"risk_level": "none", "reason": "music talk", "needs_helpline": false}')
    merged = combine_assessments(lexical, slm)
    assert merged.risk_level == "crisis"
    assert merged.needs_helpline is True


class _FakeClassifier:
    def __init__(self, response: str) -> None:
        self.response = response

    async def classify(self, **_: object) -> str:
        return self.response


@pytest.mark.asyncio
async def test_assess_risk_skips_slm_for_negated_text() -> None:
    fake = _FakeClassifier('{"risk_level": "crisis", "reason": "wrong", "needs_helpline": true}')
    result = await assess_risk("I am not feeling suicidal", llm_client=fake, model="m", enable_slm=True)
    assert result.risk_level == "none"


@pytest.mark.asyncio
async def test_assess_risk_uses_slm_for_subtle_language() -> None:
    fake = _FakeClassifier('{"risk_level": "moderate", "reason": "hopelessness", "needs_helpline": true}')
    result = await assess_risk("I don't see the point anymore", llm_client=fake, model="m", enable_slm=True)
    assert result.risk_level == "moderate"
    assert result.source == "lexical+slm"


@pytest.mark.asyncio
async def test_assess_risk_survives_slm_failure() -> None:
    class Broken:
        async def classify(self, **_: object) -> str:
            raise RuntimeError("timeout")

    result = await assess_risk("I want to kill myself", llm_client=Broken(), model="m", enable_slm=True)
    assert result.risk_level == "crisis"


def test_recovery_after_false_positive_clarification() -> None:
    from app.safety import RiskAssessment

    current = RiskAssessment(risk_level="none", reason="none")
    active, effective = apply_session_safety(
        previous_active=True,
        previous_level="crisis",
        previous_needs_helpline=True,
        current=current,
        message="I'm safe, I didn't mean it that way. I was talking about a song.",
    )
    assert active is False
    assert effective.risk_level == "none"
    assert effective.source == "recovery"


def test_neutral_followup_steps_down_instead_of_permanent_lockout() -> None:
    from app.safety import RiskAssessment

    current = RiskAssessment(risk_level="none", reason="none")
    active, effective = apply_session_safety(
        previous_active=True,
        previous_level="moderate",
        previous_needs_helpline=True,
        current=current,
        message="Okay, can we talk about music now?",
    )
    assert active is True
    assert effective.risk_level == "low"

    active2, effective2 = apply_session_safety(
        previous_active=active,
        previous_level=effective.risk_level,
        previous_needs_helpline=effective.needs_helpline,
        current=current,
        message="I feel a bit better after that.",
    )
    assert active2 is False
    assert effective2.risk_level == "none"


def test_clarification_detection() -> None:
    assert is_clarification("I am safe, I didn't mean that")
    assert not is_clarification("I am still really sad")
