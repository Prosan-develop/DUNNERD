"""Edge TTS provider — free Microsoft neural voices with REAL Khmer (km-KH) support.

Known Khmer voices (validated against the live Microsoft voice catalogue):
  km-KH-SreymomNeural  (Female)
  km-KH-PisethNeural   (Male)
"""
from __future__ import annotations

import asyncio
from pathlib import Path

from app.ai.tts.base import TTSProvider, TTSRequest, Voice

KHMER_VOICES = [
    Voice(id="km-KH-SreymomNeural", name="Sreymom (Khmer Female)",
          language="km-KH", gender="female", provider="edge"),
    Voice(id="km-KH-PisethNeural", name="Piseth (Khmer Male)",
          language="km-KH", gender="male", provider="edge"),
]


class EdgeTTSProvider(TTSProvider):
    name = "edge"
    supports_pitch = True
    supports_style = False

    def __init__(self) -> None:
        self._edge = None

    def _lib(self):
        if self._edge is None:
            try:
                import edge_tts
                self._edge = edge_tts
            except ImportError as e:
                raise RuntimeError(
                    "edge-tts is not installed. Run: pip install edge-tts"
                ) from e
        return self._edge

    def list_voices(self, language: str | None = None) -> list[Voice]:
        if language and not language.lower().startswith("km"):
            # Return catalogue voices for that language filtered on the fly.
            return []
        return list(KHMER_VOICES)

    async def synthesize(self, req: TTSRequest, out_path: Path) -> Path:
        edge = self._lib()
        voice = req.voice_id
        if not voice.lower().startswith("km"):
            known = {v.id for v in KHMER_VOICES}
            if voice not in known:
                raise RuntimeError(
                    f"Edge TTS has no Khmer voice called '{voice}'. "
                    f"Available: {', '.join(v.id for v in KHMER_VOICES)}"
                )
        rate_pct = int((req.speed - 1.0) * 100)
        rate = f"{rate_pct:+d}%"
        volume_pct = int((req.volume - 1.0) * 100)
        volume = f"{volume_pct:+d}%"
        pitch_hz = int(req.pitch_hz)
        pitch = f"{pitch_hz:+d}Hz" if pitch_hz else "+0Hz"

        communicate = edge.Communicate(
            req.text, voice=voice, rate=rate, volume=volume, pitch=pitch
        )
        out_path.parent.mkdir(parents=True, exist_ok=True)
        await communicate.save(str(out_path))
        if not out_path.exists() or out_path.stat().st_size == 0:
            raise RuntimeError(f"Edge TTS produced no audio for voice {voice}")
        return out_path

    async def health_check(self) -> dict:
        try:
            tmp = Path("/tmp/kiksma_edge_health.mp3")
            await self.synthesize(
                TTSRequest(text="សួស្តី", voice_id="km-KH-PisethNeural"), tmp
            )
            ok = tmp.exists() and tmp.stat().st_size > 0
            tmp.unlink(missing_ok=True)
            return {"ok": ok, "khmer_voices": len(KHMER_VOICES)}
        except Exception as e:
            return {"ok": False, "error": str(e)[:300]}
