"""Transcription + translation endpoints (/api/transcription, /api/translation)."""
from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.api.routes.projects import _job_out
from app.database.session import get_db
from app.models import Job, Project, SubtitleSegment, VideoAsset
from app.services.job_manager import job_manager
from app.utils.subtitles import Segment as SubSeg, export as export_subs

router = APIRouter(tags=["transcription", "translation"])


class TranslateIn(BaseModel):
    project_id: int
    video_id: int | None = None
    source_lang: str = "auto"
    target_lang: str = "km"
    translator: str = "gemini_high"
    custom_model: str = ""
    auto_switch_model: bool = True
    quality_mode: str = "standard"
    whisper_mode: str = "fast"
    whisper_diagnostics: str = "off"
    translation_mode: str = "natural"
    voice_id: str = ""
    voice_gender: str = "auto"
    speaking_speed: float = Field(0.75, ge=0.75, le=1.5)
    timing_sync: str = "auto_match"
    fix_rushed_lines: bool = True
    audio_offset_ms: int = 0
    keep_background_music: bool = True
    voice_volume: float = Field(1.0, ge=0.0, le=2.0)
    music_volume: float = Field(0.35, ge=0.0, le=1.0)
    diarization: str = "speaker_diarization"
    review_uncertain_speakers: bool = True
    resolution: str = "original"
    aspect: str = "original"
    encoder: str = "cpu"
    codec: str = "h264"
    burn_subtitles: bool = False
    merge_segments: bool = True


@router.post("/api/transcription/transcribe")
async def transcribe_only(body: TranslateIn, db: Session = Depends(get_db),
                          _: str = Depends(current_user)):
    """Run extraction + transcription only (creates segments; no translation)."""
    video, project = _resolve_video(body.project_id, body.video_id, db)
    job = Job(project_id=project.id, video_id=video.id, type="translate",
              options={**body.model_dump(), "_transcribe_only": True,
                       "_skip_tts_render": True})
    db.add(job)
    db.commit()
    await job_manager.submit(job.id)
    return {"ok": True, "job": _job_out(job)}


@router.post("/api/translation/start")
async def start_translation(body: TranslateIn, db: Session = Depends(get_db),
                            _: str = Depends(current_user)):
    video, project = _resolve_video(body.project_id, body.video_id, db)
    project.source_lang = body.source_lang
    project.target_lang = body.target_lang
    job = Job(project_id=project.id, video_id=video.id, type="translate",
              options=body.model_dump())
    db.add(job)
    db.commit()
    await job_manager.submit(job.id)
    return {"ok": True, "job": _job_out(job)}


@router.get("/api/translation/segments/{project_id}")
def get_segments(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = (
        db.query(SubtitleSegment)
        .filter(SubtitleSegment.project_id == project_id)
        .order_by(SubtitleSegment.idx).all()
    )
    return {"ok": True, "segments": [
        {
            "id": r.id, "idx": r.idx, "start_ms": r.start_ms, "end_ms": r.end_ms,
            "original_text": r.original_text, "translated_text": r.translated_text,
            "speaker_id": r.speaker_id, "voice_id": r.voice_id,
            "uncertain": r.uncertain, "edited": r.edited,
        } for r in rows
    ]}


@router.get("/api/translation/subtitles/{project_id}")
def download_subtitles(project_id: int, fmt: str = "srt",
                       db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = (
        db.query(SubtitleSegment)
        .filter(SubtitleSegment.project_id == project_id)
        .order_by(SubtitleSegment.idx).all()
    )
    segs = [SubSeg(idx=r.idx, start_ms=r.start_ms, end_ms=r.end_ms,
                   original_text=r.original_text, translated_text=r.translated_text)
            for r in rows]
    try:
        return {"ok": True, "format": fmt, "content": export_subs(segs, fmt)}
    except ValueError as e:
        raise HTTPException(400, str(e))


def _resolve_video(project_id: int, video_id: int | None, db: Session):
    project = db.get(Project, project_id)
    if not project:
        raise HTTPException(404, "Project not found")
    video = (
        db.get(VideoAsset, video_id) if video_id
        else db.query(VideoAsset).filter(VideoAsset.project_id == project_id).first()
    )
    if not video:
        raise HTTPException(400, "Project has no source video; upload one first")
    return video, project
