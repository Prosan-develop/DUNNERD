"""Voices (/api/voices): real Khmer voice catalogue, preview, voice studio synthesis."""
from __future__ import annotations

from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.database.session import get_db
from app.models import Job, Project
from app.services.job_manager import job_manager
from app.services.tts_service import all_voices, get_provider, resolve_voice, synthesize_segment
from app.core.config import settings

router = APIRouter(prefix="/api/voices", tags=["voices"])


class GenerateIn(BaseModel):
    project_id: int | None = None
    text: str = Field(min_length=1, max_length=20000)
    voice_id: str = ""
    gender: str = "female"
    tts_provider: str = "edge"
    speaking_speed: float = Field(1.0, ge=0.75, le=1.5)
    pitch: float = Field(0.0, ge=-20.0, le=20.0)
    volume: float = Field(1.0, ge=0.0, le=2.0)
    export_mp3: bool = True
    label: str = "Generated"


@router.get("/catalog")
def voice_catalog(_: str = Depends(current_user)):
    voices = all_voices()
    return {"ok": True, "voices": [
        {"id": v.id, "name": v.name, "language": v.language, "gender": v.gender,
         "provider": v.provider, "supports_pitch": v.supports_pitch}
        for v in voices
    ]}


@router.post("/preview")
async def preview(voice_id: str = "km-KH-PisethNeural",
                  text: str = "សួស្តី! នេះគឺជាការធ្វើពាក្យសម្តី AI។",
                  _: str = Depends(current_user)):
    """Generate a short preview; returns base64 audio (small)."""
    import base64
    try:
        voice = resolve_voice(voice_id)
    except RuntimeError as e:
        raise HTTPException(400, str(e))
    out = settings.tmp_dir / "preview" / f"{voice.id}.mp3"
    try:
        await synthesize_segment(text, voice, out, speed=1.0)
    except RuntimeError as e:
        raise HTTPException(502, str(e))
    return {"ok": True, "voice": voice.id, "audio_base64": base64.b64encode(out.read_bytes()).decode()}


@router.post("/generate")
async def generate(body: GenerateIn, db: Session = Depends(get_db),
                   _: str = Depends(current_user)):
    """Khmer AI Voice Studio → create a real TTS job (WAV/MP3 export)."""
    try:
        voice = resolve_voice(body.voice_id, body.gender, body.tts_provider)
    except RuntimeError as e:
        raise HTTPException(400, str(e))
    job = Job(
        project_id=body.project_id, type="tts",
        options={
            "text": body.text, "voice_id": voice.id, "gender": body.gender,
            "tts_provider": body.tts_provider, "speaking_speed": body.speaking_speed,
            "pitch": body.pitch, "volume": body.volume,
            "export_mp3": body.export_mp3, "label": body.label,
        },
    )
    db.add(job)
    db.commit()
    await job_manager.submit(job.id)
    return {"ok": True, "job_id": job.id, "voice": voice.id}


@router.get("/providers")
def providers_status(_: str = Depends(current_user)):
    out = {}
    try:
        p = get_provider("edge")
        out["edge"] = {"configured": True, "provider": "edge"}
    except RuntimeError:
        out["edge"] = {"configured": False}
    try:
        get_provider("google_cloud")
        out["google_cloud"] = {"configured": True}
    except RuntimeError:
        out["google_cloud"] = {"configured": False}
    return {"ok": True, "providers": out}
