"""TTS provider abstraction. Only providers with REAL Khmer support are included."""
from __future__ import annotations

import abc
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Voice:
    id: str
    name: str
    language: str          # BCP-47, e.g. km-KH
    gender: str            # male|female
    provider: str          # edge|google_cloud
    supports_pitch: bool = False
    supports_style: bool = False
    preview_url: str = ""


@dataclass
class TTSRequest:
    text: str
    voice_id: str
    language: str = "km-KH"
    speed: float = 1.0        # 0.5..2.0
    pitch_hz: float = 0.0     # +50 deeper/higher adjustments where supported
    volume: float = 1.0
    style: str = ""           # emotion/style tag when provider supports it


class TTSProvider(abc.ABC):
    name: str = "base"
    supports_pitch: bool = False
    supports_style: bool = False

    @abc.abstractmethod
    async def synthesize(self, req: TTSRequest, out_path: Path) -> Path:
        """Generate speech audio (mp3/wav) to out_path. Raise RuntimeError with a
        clear message when the voice/language is genuinely unsupported."""

    @abc.abstractmethod
    def list_voices(self, language: str | None = None) -> list[Voice]:
        """Real voice catalogue of this provider."""

    async def health_check(self) -> dict:
        try:
            voices = self.list_voices("km-KH")
            return {"ok": True, "khmer_voices": len(voices)}
        except Exception as e:
            return {"ok": False, "error": str(e)[:300]}
