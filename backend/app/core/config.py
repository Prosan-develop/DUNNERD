"""Application configuration, loaded from environment / .env (pydantic-settings)."""
from __future__ import annotations

import os
from pathlib import Path

from pydantic import AliasChoices, Field
from pydantic_settings import BaseSettings

BASE_DIR = Path(__file__).resolve().parent.parent.parent  # backend/

APP_NAME = "KIKSMA AI VIDEO STUDIO"
APP_VERSION = "1.0.0"


class Settings(BaseSettings):
    # --- core ---
    secret_key: str = "change-me-to-a-long-random-string"
    host: str = "0.0.0.0"
    port: int = 8000
    data_dir: Path = BASE_DIR / "data"
    output_dir: Path = BASE_DIR / "KIKSMA_OUTPUT"
    max_upload_gb: float = 8.0
    workers: int = 2
    cors_origins: str = "*"

    # --- auth ---
    auth_enabled: bool = True
    jwt_expire_minutes: int = 1440

    # --- AI keys (server-level defaults) ---
    # Accept BOTH the documented names (GEMINI_API_KEY, ...) and KIKSMA_-prefixed
    # variants: env_prefix alone would silently ignore the documented names.
    gemini_api_key: str = Field("", validation_alias=AliasChoices(
        "GEMINI_API_KEY", "gemini_api_key", "KIKSMA_GEMINI_API_KEY"))
    google_tts_key_json: str = Field("", validation_alias=AliasChoices(
        "GOOGLE_TTS_KEY_JSON", "google_tts_key_json", "KIKSMA_GOOGLE_TTS_KEY_JSON"))
    hf_token: str = Field("", validation_alias=AliasChoices(
        "HF_TOKEN", "hf_token", "KIKSMA_HF_TOKEN"))

    # --- whisper ---
    whisper_model_default: str = "base"
    whisper_device: str = "cpu"
    whisper_compute: str = "int8"

    model_config = {"env_prefix": "KIKSMA_", "env_file": ".env", "extra": "ignore"}

    # ---- derived ----
    @property
    def max_upload_bytes(self) -> int:
        return int(self.max_upload_gb * 1024**3)

    @property
    def upload_dir(self) -> Path:
        p = self.data_dir / "uploads"
        p.mkdir(parents=True, exist_ok=True)
        return p

    @property
    def tmp_dir(self) -> Path:
        p = self.data_dir / "tmp"
        p.mkdir(parents=True, exist_ok=True)
        return p

    @property
    def db_path(self) -> Path:
        p = self.data_dir
        p.mkdir(parents=True, exist_ok=True)
        return p / "kiksma.db"

    @property
    def cors_list(self) -> list[str]:
        return ["*"] if self.cors_origins.strip() == "*" else [
            o.strip() for o in self.cors_origins.split(",") if o.strip()
        ]


settings = Settings()
