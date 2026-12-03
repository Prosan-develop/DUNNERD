"""Translation service: Gemini-backed, mode-aware, batched, rate-limit resilient."""
from __future__ import annotations

import logging

from app.ai.gemini_client import MODEL_PRESETS, GeminiClient, GeminiResult
from app.ai.prompts import translation_prompt
from app.utils.text import batched, clean_translation

logger = logging.getLogger("kiksma.translate")

BATCH_SIZE = 25


class TranslationService:
    def __init__(self, api_key: str):
        self.client = GeminiClient(api_key)

    def models_for(self, translator: str, custom_model: str = "") -> list[str]:
        if custom_model:
            return [custom_model] + MODEL_PRESETS["fast"]
        if translator == "gemini_fast":
            return MODEL_PRESETS["fast"]
        # gemini_high / custom provider default: pro-first chain
        return MODEL_PRESETS["high"]

    async def translate_batch(
        self,
        lines: list[str],
        source_lang: str,
        target_lang: str,
        mode: str = "natural",
        quality: str = "standard",
        translator: str = "gemini_high",
        custom_model: str = "",
        context_summary: str = "",
        character_names: list[str] | None = None,
        auto_switch: bool = True,
    ) -> GeminiResult:
        """Translate a batch of lines. Returns GeminiResult with aligned texts."""
        models = self.models_for(translator, custom_model)

        def build(batch: list[str]) -> str:
            return translation_prompt(
                batch, source_lang, target_lang, mode=mode, quality=quality,
                context_summary=context_summary, character_names=character_names,
            )

        all_texts: list[str] = []
        result = GeminiResult()
        for batch in batched(lines, BATCH_SIZE):
            r = await self.client.translate_lines(
                batch, build, models=models, auto_switch=auto_switch
            )
            all_texts.extend(clean_translation(t) for t in r.texts)
            result.model_used = r.model_used
            result.total_tokens += r.total_tokens
            result.switched_model = result.switched_model or r.switched_model
        result.texts = all_texts
        return result

    async def summarize_context(self, transcript_text: str, max_chars: int = 1500) -> str:
        """Short context summary used by Context-Aware mode (grounded on transcript)."""
        prompt = (
            "Summarize this dialogue's storyline, characters and tone in 5 sentences. "
            "Facts only from the transcript:\n" + transcript_text[:12000]
        )
        ok = await self.client.generate_json(
            prompt, models=MODEL_PRESETS["fast"], temperature=0.2
        )
        text = ok.value if isinstance(ok.value, str) else str(ok.value)
        return text[:max_chars]
