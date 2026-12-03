"""Google Cloud TTS provider (km-KH Wavenet voices). Optional — requires a service-account JSON key."""
from __future__ import annotations

import json
from pathlib import Path

from app.ai.tts.base import TTSProvider, TTSRequest, Voice

KHMER_VOICES = [
    Voice(id="km-KH-Wavenet-A", name="Khmer Wavenet A (Female)", language="km-KH",
          gender="female", provider="google_cloud", supports_pitch=True),
    Voice(id="km-KH-Wavenet-B", name="Khmer Wavenet B (Male)", language="km-KH",
          gender="male", provider="google_cloud", supports_pitch=True),
    Voice(id="km-KH-Wavenet-C", name="Khmer Wavenet C (Male)", language="km-KH",
          gender="male", provider="google_cloud", supports_pitch=True),
    Voice(id="km-KH-Wavenet-D", name="Khmer Wavenet D (Female)", language="km-KH",
          gender="female", provider="google_cloud", supports_pitch=True),
]


class GoogleCloudTTSProvider(TTSProvider):
    name = "google_cloud"
    supports_pitch = True
    supports_style = False

    def __init__(self, key_json: str | Path):
        self.key_json = str(key_json)
        self._client = None

    def _lib_client(self):
        if self._client is None:
            try:
                from google.cloud import texttospeech
            except ImportError as e:
                raise RuntimeError(
                    "google-cloud-texttospeech is not installed. "
                    "Run: pip install google-cloud-texttospeech"
                ) from e
            self._client = texttospeech
            import os
            os.environ.setdefault("GOOGLE_APPLICATION_CREDENTIALS", self.key_json)
        return self._client

    def list_voices(self, language: str | None = None) -> list[Voice]:
        lang = (language or "km-KH").lower()
        if lang.startswith("km"):
            return list(KHMER_VOICES)
        try:
            tts = self._lib_client()
            client = tts.TextToSpeechClient()
            resp = client.list_voices(language_code=language)
            return [
                Voice(id=v.name, name=v.name, language=language,
                      gender="female" if "FEMALE" in str(v.ssml_gender) else "male",
                      provider="google_cloud", supports_pitch=True)
                for v in resp.voices
            ]
        except Exception:
            return []

    async def synthesize(self, req: TTSRequest, out_path: Path) -> Path:
        import asyncio
        tts = self._lib_client()

        def _call() -> bytes:
            client = tts.TextToSpeechClient()
            synth = tts.SynthesisInput(text=req.text)
            voice = tts.VoiceSelectionParams(
                language_code=req.language or "km-KH",
                name=req.voice_id,
            )
            audio_cfg = tts.AudioConfig(
                audio_encoding=tts.AudioEncoding.MP3,
                speaking_rate=max(0.25, min(4.0, req.speed)),
                pitch=req.pitch_hz,          # semitones-compatible float
                volume_gain_db=max(-16.0, min(16.0, (req.volume - 1.0) * 6.0)),
            )
            resp = client.synthesize_speech(input=synth, voice=voice, audio_config=audio_cfg)
            return resp.audio_content

        audio = await asyncio.to_thread(_call)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_bytes(audio)
        return out_path
