"""Gemini client: real google-generativeai integration with rate-limit resilience.

- Batches lines, parses strict JSON arrays.
- On 429/resource-exhausted: exponential backoff, then AUTO-SWITCH to the next model.
- Usage recorded per request (tokens when available).
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import time
from dataclasses import dataclass, field

logger = logging.getLogger("kiksma.gemini")

# Ordered candidate models per quality preset (first available is used).
MODEL_PRESETS: dict[str, list[str]] = {
    "fast": ["gemini-2.0-flash", "gemini-1.5-flash", "gemini-1.5-flash-8b"],
    "high": ["gemini-1.5-pro", "gemini-2.0-flash", "gemini-1.5-flash"],
}


@dataclass
class GeminiResult:
    texts: list[str] = field(default_factory=list)
    model_used: str = ""
    total_tokens: int = 0
    switched_model: bool = False


def _import_genai():
    try:
        import google.generativeai as genai
        return genai
    except ImportError as e:  # pragma: no cover
        raise RuntimeError(
            "google-generativeai is not installed. Run: pip install google-generativeai"
        ) from e


class GeminiClient:
    def __init__(self, api_key: str):
        if not api_key:
            raise RuntimeError("Missing Gemini API key. Add one in the API Management screen.")
        genai = _import_genai()
        genai.configure(api_key=api_key)
        self._genai = genai

    def list_models(self) -> list[str]:
        try:
            models = [
                m.name.replace("models/", "")
                for m in self._genai.list_models()
                if "generateContent" in getattr(m, "supported_generation_methods", [])
            ]
            return sorted(m for m in models if m.startswith("gemini"))
        except Exception:
            return [m for ms in MODEL_PRESETS.values() for m in ms]

    def _gen_model(self, name: str, temperature: float):
        return self._genai.GenerativeModel(
            model_name=name,
            generation_config={
                "temperature": temperature,
                "max_output_tokens": 8192,
                "response_mime_type": "application/json",
            },
        )

    async def generate_json(
        self,
        prompt: str,
        models: list[str],
        temperature: float = 0.3,
        max_retries: int = 4,
        auto_switch: bool = True,
    ) -> "_Ok":
        """Generate and parse JSON, retrying and switching models on rate limits."""
        attempts: list[str] = []
        switched = False
        for model in models:
            model_obj = self._gen_model(model, temperature)
            delay = 2.0
            for attempt in range(max_retries):
                try:
                    def _call():
                        return model_obj.generate_content(prompt)

                    resp = await asyncio.to_thread(_call)
                    tokens = 0
                    try:
                        tokens = int(resp.usage_metadata.total_token_count)
                    except Exception:
                        pass
                    parsed = self._parse_json(resp.text)
                    if parsed is None:
                        raise ValueError("Model returned unparsable JSON")
                    return _Ok(parsed, model, tokens, switched)
                except Exception as e:
                    msg = str(e)
                    attempts.append(f"{model}: {msg[:200]}")
                    rate_limited = any(
                        k in msg.lower()
                        for k in ("429", "resource_exhausted", "quota", "rate limit")
                    )
                    if rate_limited:
                        logger.warning("Gemini rate-limited on %s (attempt %d)", model, attempt + 1)
                        if attempt < max_retries - 1:
                            await asyncio.sleep(delay)
                            delay *= 2
                            continue
                        # give up on this model → auto-switch
                        if auto_switch and model != models[-1]:
                            switched = True
                            logger.warning("Auto-switching Gemini model %s -> next", model)
                            break
                        break
                    # Non-rate-limit error: retry quickly, then switch
                    if attempt == max_retries - 1:
                        if auto_switch and model != models[-1]:
                            switched = True
                            break
                    else:
                        await asyncio.sleep(1.0)
            else:
                continue
        raise RuntimeError(
            "Gemini request failed after retries and model fallback. Attempts:\n" + "\n".join(attempts)
        )

    async def translate_lines(
        self,
        lines: list[str],
        prompt_builder,
        models: list[str],
        temperature: float = 0.3,
        auto_switch: bool = True,
    ) -> GeminiResult:
        prompt = prompt_builder(lines)
        ok = await self.generate_json(
            prompt, models=models, temperature=temperature, auto_switch=auto_switch
        )
        texts, tokens, model_used, switched = ok.value, ok.tokens, ok.model, ok.switched
        if not isinstance(texts, list) or len(texts) != len(lines):
            raise RuntimeError(
                f"Gemini returned {len(texts) if isinstance(texts, list) else '?'} lines, expected {len(lines)}"
            )
        return GeminiResult(
            texts=[str(t) for t in texts],
            model_used=model_used,
            total_tokens=tokens,
            switched_model=switched,
        )

    @staticmethod
    def _parse_json(text: str):
        text = text.strip()
        text = re.sub(r"^```(?:json)?\s*|\s*```$", "", text, flags=re.S)
        try:
            return json.loads(text)
        except json.JSONDecodeError:
            # try to find the first [...] or {...} block
            for pattern in (r"\[.*\]", r"\{.*\}"):
                m = re.search(pattern, text, flags=re.S)
                if m:
                    try:
                        return json.loads(m.group(0))
                    except json.JSONDecodeError:
                        continue
        return None


class _Ok:
    """Internal carrier carrying parsed value + metadata."""

    def __init__(self, value, model: str, tokens: int, switched: bool):
        self.value = value
        self.model = model
        self.tokens = tokens
        self.switched = switched
