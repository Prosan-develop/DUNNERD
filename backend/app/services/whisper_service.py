"""Faster-Whisper transcription + language detection (real service)."""
from __future__ import annotations

import asyncio
import logging
from pathlib import Path

from app.core.config import settings

logger = logging.getLogger("kiksma.whisper")

# whisper mode → (model size, beam)
WHISPER_MODES = {
    "fast": ("base", 1),
    "accurate": ("large-v3", 5),
    "auto_rescue": ("small", 3),  # retried with large-v3 when confidence is low
}

_model_cache: dict[str, object] = {}


def _load_model(size: str, device: str, compute: str):
    key = f"{size}|{device}|{compute}"
    if key in _model_cache:
        return _model_cache[key]
    try:
        from faster_whisper import WhisperModel
    except ImportError as e:
        raise RuntimeError(
            "faster-whisper is not installed. Run: pip install faster-whisper"
        ) from e
    logger.info("Loading Whisper model %s (%s/%s)", size, device, compute)
    model = WhisperModel(size, device=device, compute_type=compute)
    _model_cache[key] = model
    return model


async def transcribe(
    wav_path: Path,
    whisper_mode: str = "fast",
    language: str | None = None,
    device: str = "cpu",
    compute: str = "int8",
    progress_cb=None,
) -> dict:
    """Transcribe audio. Returns {language, language_probability, segments:[{start,end,text,words}]}.

    auto_rescue: retries with a bigger model when average log-prob is low.
    """
    size, beam = WHISPER_MODES.get(
        whisper_mode, (settings.whisper_model_default, 5))  # unknown mode = explicit model size, server default honored

    def _run(size: str, beam: int) -> dict:
        model = _load_model(size, device, compute)
        segments_iter, info = model.transcribe(
            str(wav_path),
            language=None if language in (None, "", "auto") else language,
            beam_size=beam,
            vad_filter=True,
            word_timestamps=True,
        )
        segments = []
        for seg in segments_iter:
            words = [
                {"start": w.start, "end": w.end, "word": w.word}
                for w in (seg.words or [])
            ]
            segments.append({
                "start": round(seg.start, 3),
                "end": round(seg.end, 3),
                "text": seg.text.strip(),
                "avg_logprob": round(getattr(seg, "avg_logprob", 0.0), 3),
                "words": words,
            })
        return {
            "language": info.language,
            "language_probability": round(float(info.language_probability), 3),
            "duration": round(float(info.duration), 2),
            "model": size,
            "segments": segments,
        }

    result = await asyncio.to_thread(_run, size, beam)

    low_conf = (
        not result["segments"]
        or (sum(s.get("avg_logprob", 0) for s in result["segments"]) / len(result["segments"]) < -0.75)
    )
    if whisper_mode == "auto_rescue" and low_conf and size != "large-v3":
        logger.info("Whisper auto-rescue: retrying with large-v3")
        if progress_cb:
            await progress_cb("rescue")
        result = await asyncio.to_thread(_run, "large-v3", 5)
    return result
