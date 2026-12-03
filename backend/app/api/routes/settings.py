"""Settings (/api/settings): engine configuration (Phase 4, 5) + storage info."""
from __future__ import annotations

import shutil

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.core.config import settings as cfg
from app.database.session import get_db
from app.models import AppSetting, Project

router = APIRouter(prefix="/api/settings", tags=["settings"])

DEFAULT_ENGINE = {
    "translator": "gemini_high",
    "auto_switch_model": True,
    "gemini_model": "",
    "quality_mode": "standard",
    "whisper_mode": "fast",
    "whisper_diagnostics": "off",
    "translation_mode": "natural",
    "target_lang": "km",
    "tts_provider": "edge",
    "voice_id": "",
    "voice_gender": "auto",
    "speaking_speed": 1.0,
    "timing_sync": "auto_match",
    "fix_rushed_lines": True,
    "recap_flow_mode": "full_dialogue",
    "audio_offset_ms": 0,
    "separate_mode": "cpu",
    "merge_segments": True,
    "stem_parts": {"drums": True, "bass": True, "other": True, "vocals": True, "background_music": True},
    "diarization": "speaker_diarization",
    "review_uncertain_speakers": True,
    "resolution": "original",
    "aspect": "original",
    "encoder": "cpu",
    "codec": "h264",
    "burn_subtitles": False,
    "subtitle_style": {
        "font": "Noto Sans Khmer", "font_size": 48, "font_color": "&H00FFFFFF",
        "outline_color": "&H00000000", "outline": 2, "shadow": 1,
        "background": False, "position": "bottom", "alignment": "center", "margin_v": 40,
    },
}

KEY = "engine_config"


@router.get("")
def get_settings(_: str = Depends(current_user), db: Session = Depends(get_db)):
    row = db.get(AppSetting, KEY)
    return {"ok": True, "settings": {**DEFAULT_ENGINE, **((row.value if row else {}) or {})}}


class SettingsIn(BaseModel):
    settings: dict = Field(..., description="Partial engine configuration to merge")


@router.put("")
def put_settings(body: SettingsIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    row = db.get(AppSetting, KEY)
    merged = {**DEFAULT_ENGINE, **((row.value if row else {}) or {})}
    merged.update(body.settings or {})
    if row is None:
        row = AppSetting(key=KEY, value=merged)
        db.add(row)
    else:
        row.value = merged
    db.commit()
    return {"ok": True, "settings": merged}


@router.get("/storage")
def storage_info(_: str = Depends(current_user)):
    total, used, free = shutil.disk_usage(cfg.output_dir.parent if cfg.output_dir.parent.exists() else ".")
    out_dir_size = 0
    if cfg.output_dir.exists():
        for f in cfg.output_dir.rglob("*"):
            try:
                if f.is_file():
                    out_dir_size += f.stat().st_size
            except OSError:
                pass
    return {
        "ok": True,
        "disk": {
            "total": total, "used": used, "free": free,
            "total_human": f"{total / 1024**3:.1f} GB",
            "free_human": f"{free / 1024**3:.1f} GB",
        },
        "outputs": {"bytes": out_dir_size, "human": f"{out_dir_size / 1024**3:.2f} GB"},
        "max_upload_gb": cfg.max_upload_gb,
    }


@router.post("/projects/{project_id}/apply")
def apply_to_project(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    """Copy the global engine config into a project's settings."""
    p = db.get(Project, project_id)
    if not p:
        raise HTTPException(404, "Project not found")
    row = db.get(AppSetting, KEY)
    p.settings_json = {**DEFAULT_ENGINE, **((row.value if row else {}) or {})}
    db.commit()
    return {"ok": True}
