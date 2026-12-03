"""Prompt templates for Gemini translation and story recap.

Rules: never invent plot events for recaps; keep dialogue order; preserve names.
"""
from __future__ import annotations

LANG_NAMES = {
    "km": "Khmer (ខ្មែរ)", "en": "English", "th": "Thai", "vi": "Vietnamese",
    "zh": "Chinese", "ja": "Japanese", "ko": "Korean",
}

TRANSLATION_MODES = {
    "direct": "Translate literally and faithfully line by line. Keep the same sentence count.",
    "natural": "Translate naturally so it sounds like everyday spoken Khmer. Idiomatic, easy to listen to.",
    "condense": "Translate concisely: shorten filler and repetition while keeping every important meaning.",
    "context": (
        "Translate with full story context. Maintain character personality, honorifics and continuity "
        "across the whole dialogue. Refer to the conversation summary provided."
    ),
    "recap": (
        "This is narration for a story recap. Keep it engaging, flowing and dramatic, suitable for "
        "voice-over. Short sentences that are easy to read aloud."
    ),
}

QUALITY_HINT = {
    "lite": "Prefer speed; keep translations short.",
    "standard": "",
    "high": "Highest quality: keep nuance, tone and emotional weight of each line.",
}


def translation_prompt(
    lines: list[str],
    source_lang: str,
    target_lang: str,
    mode: str = "natural",
    quality: str = "standard",
    context_summary: str = "",
    character_names: list[str] | None = None,
) -> str:
    target = LANG_NAMES.get(target_lang, target_lang)
    src = source_lang if source_lang not in ("auto", "") else "the source language"
    mode_rule = TRANSLATION_MODES.get(mode, TRANSLATION_MODES["natural"])
    quality_rule = QUALITY_HINT.get(quality, "")
    names = ", ".join(character_names) if character_names else "(none detected)"
    ctx = f"\nStory context (for meaning only, do NOT translate it):\n{context_summary}\n" if context_summary else ""
    numbered = "\n".join(f"{i}: {line}" for i, line in enumerate(lines))
    return f"""You are a professional subtitle/dialogue translator for video dubbing.
Translate each numbered line from {src} into {target}.

Rules:
1. {mode_rule} {quality_rule}
2. Preserve character names and proper nouns naturally for {target}.
3. Keep the dialogue order. One translated line per input line - the output MUST have exactly {len(lines)} items.
4. Do not add explanations, notes or romanization. Never return the original text unchanged unless it is already {target}.
{ctx}5. Known character names: {names}

Input lines:
{numbered}

Return ONLY a JSON array of translated strings, e.g. ["...", "..."]. No markdown fences."""


def recap_analysis_prompt(transcript_digest: str, source_lang: str) -> str:
    return f"""You are a story analyst for a video recap service.
Below is a timestamped transcript of a video (language: {source_lang}).

Analyze it and return ONLY a JSON object with this exact shape:
{{
  "title": "short title of the story",
  "characters": [{{"name": "...", "description": "one line", "first_seen_s": 12.3}}],
  "events": [{{"at_s": 12.3, "summary": "one line describing what happens", "importance": 1-10}}],
  "chronology": ["ordered key beat 1", "beat 2", "..."],
  "highlights": [{{"start_s": 10.0, "end_s": 25.0, "reason": "why this clip matters"}}],
  "context_summary": "3-6 sentence summary of the whole story"
}}

Hard rules:
- Use ONLY facts present in the transcript. Do NOT invent plot events, characters or dialogue.
- Timestamps must be taken from the transcript lines, in seconds.
- highlights should cover the most important moments; keep each clip 5-40 seconds.

Transcript:
{transcript_digest}"""


def recap_script_prompt(
    analysis_json: str,
    transcript_digest: str,
    target_lang: str,
    style: str,
    length: str,
    target_minutes: float | None = None,
) -> str:
    target = LANG_NAMES.get(target_lang, target_lang)
    style_rule = {
        "movie_summary": "Clean movie-summary narration.",
        "dramatic": "Dramatic storytelling: tension, cliffhangers, emotional beats.",
        "professional": "Professional narrator tone, neutral and polished.",
        "emotional": "Emotional storytelling that highlights feelings and relationships.",
        "documentary": "Documentary style: calm, factual, explanatory.",
    }.get(style, "Professional narration.")
    length_rule = {
        "short": "about 150-220 words (~1 minute of narration)",
        "medium": "about 400-600 words (~3 minutes of narration)",
        "long": "about 900-1200 words (~6-7 minutes of narration)",
    }.get(length, f"about {int((target_minutes or 3) * 180)} words (~{target_minutes or 3} minutes)")
    return f"""You are a video narrator scriptwriter. Using the story analysis and transcript below,
write a {length_rule} recap narration in {target}.

Style: {style_rule}

Hard rules:
- Ground every statement in the analysis/transcript. Do NOT invent plot events not supported there.
- Skip repetitive dialogue; summarize it instead.
- Keep the true chronological order of the story.
- Start with a hook. End with a short teaser-style outro.

Return ONLY JSON: {{"paragraphs": [{{"text": "recap paragraph in {target}", "clip": {{"start_s": 0.0, "end_s": 0.0}}}}]}}
Each paragraph should be 2-4 spoken sentences. "clip" picks the video moment that best matches the paragraph
(use transcript timestamps; use the highlights from the analysis when they fit).

STORY ANALYSIS (JSON):
{analysis_json}

TRANSCRIPT DIGEST:
{transcript_digest}"""
