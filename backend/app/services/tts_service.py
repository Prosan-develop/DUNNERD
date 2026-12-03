"""TTS orchestration: provider registry, voice resolution, per-segment synthesis."""
from __future__ import annotations

import asyncio
import logging
from pathlib import Path

from app.ai.tts.base import TTSProvider, TTSRequest, Voice
from app.ai.tts.edge_provider import EdgeTTSProvider, KHMER_VOICES as EDGE_VOICES
from app.core.config import settings

logger = logging.getLogger("kiksma.tts")

_providers: dict[str, TTSProvider] = {}


def get_provider(provider: str = "edge", google_key_json: str | None = None) -> TTSProvider:
    provider = (provider or "edge").lower()
    if provider == "edge":
        if "edge" not in _providers:
            _providers["edge"] = EdgeTTSProvider()
        return _providers["edge"]
    if provider == "google_cloud":
        key = google_key_json or settings.google_tts_key_json
        if not key:
            raise RuntimeError(
                "Google Cloud TTS requires a service-account key. Add it in API Management "
                "or set GOOGLE_TTS_KEY_JSON in the backend .env."
            )
        if "google_cloud" not in _providers:
            _providers["google_cloud"] = __import__(
                "app.ai.tts.google_provider", fromlist=["GoogleCloudTTSProvider"]
            ).GoogleCloudTTSProvider(key)
        return _providers["google_cloud"]
    raise RuntimeError(f"Unknown TTS provider '{provider}'. Supported: edge, google_cloud")


def all_voices(google_key_json: str | None = None) -> list[Voice]:
    voices = list(EDGE_VOICES)
    try:
        g = get_provider("google_cloud", google_key_json)
        voices += g.list_voices("km-KH")
    except RuntimeError:
        pass  # provider not configured — Edge voices still available
    return voices


def resolve_voice(
    voice_id: str, gender: str = "unknown", provider: str = "edge"
) -> Voice:
    """Resolve a voice request to a REAL Khmer voice. Never pretend unsupported support."""
    voices = all_voices()
    by_id = {v.id: v for v in voices}
    if voice_id and voice_id in by_id:
        return by_id[voice_id]
    if voice_id and not voice_id.startswith("km-"):
        raise RuntimeError(
            f"Voice '{voice_id}' does not support Khmer. Choose one of: "
            + ", ".join(v.id for v in voices)
        )
    want_male = gender.lower() == "male"
    want_female = gender.lower() == "female"
    for v in voices:
        if want_male and v.gender == "male":
            return v
        if want_female and v.gender == "female":
            return v
    return voices[0]


async def synthesize_segment(
    text: str,
    voice: Voice,
    out_path: Path,
    speed: float = 1.0,
    pitch: float = 0.0,
    volume: float = 1.0,
) -> Path:
    if not text.strip():
        raise RuntimeError("Cannot synthesize empty text")
    provider = get_provider(voice.provider)
    req = TTSRequest(text=text, voice_id=voice.id, language=voice.language,
                     speed=speed, pitch_hz=pitch, volume=volume)
    for attempt in range(3):
        try:
            return await provider.synthesize(req, out_path)
        except Exception as e:
            if attempt == 2:
                raise RuntimeError(f"TTS failed for voice {voice.id}: {e}") from e
            await asyncio.sleep(1.5 * (attempt + 1))
    raise RuntimeError("TTS failed")  # unreachable
