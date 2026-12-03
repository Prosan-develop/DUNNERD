"""Speakers (/api/speakers): assignment, review, voice presets per character."""
from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.database.session import get_db
from app.models import Project, Speaker, SubtitleSegment
from app.services.tts_service import all_voices, resolve_voice

router = APIRouter(prefix="/api/speakers", tags=["speakers"])


@router.get("/{project_id}")
def list_speakers(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = db.query(Speaker).filter(Speaker.project_id == project_id).all()
    seg_counts: dict[int, int] = {}
    for seg in db.query(SubtitleSegment).filter(SubtitleSegment.project_id == project_id):
        if seg.speaker_id:
            seg_counts[seg.speaker_id] = seg_counts.get(seg.speaker_id, 0) + 1
    return {"ok": True, "speakers": [
        {
            "id": s.id, "label": s.label, "gender": s.gender, "voice_id": s.voice_id,
            "confidence": s.confidence, "review_flag": s.review_flag,
            "segments": seg_counts.get(s.id, 0),
        } for s in rows
    ]}


class SpeakerIn(BaseModel):
    label: str = Field(min_length=1, max_length=64)
    gender: str = "unknown"
    voice_id: str = ""
    review_flag: bool = False


@router.post("/{project_id}")
def add_speaker(project_id: int, body: SpeakerIn, db: Session = Depends(get_db),
                _: str = Depends(current_user)):
    if not db.get(Project, project_id):
        raise HTTPException(404, "Project not found")
    voice = resolve_voice(body.voice_id, body.gender)
    s = Speaker(project_id=project_id, label=body.label, gender=body.gender,
                voice_id=voice.id, review_flag=body.review_flag)
    db.add(s)
    db.commit()
    return {"ok": True, "speaker_id": s.id, "assigned_voice": voice.id}


class UpdateIn(BaseModel):
    voice_id: str = ""
    gender: str = ""
    label: str = ""
    review_flag: bool | None = None


@router.patch("/segment/{speaker_id}")
def update_speaker(speaker_id: int, body: UpdateIn, db: Session = Depends(get_db),
                   _: str = Depends(current_user)):
    s = db.get(Speaker, speaker_id)
    if not s:
        raise HTTPException(404, "Speaker not found")
    if body.voice_id:
        voice = resolve_voice(body.voice_id, s.gender)
        s.voice_id = voice.id
    if body.gender:
        s.gender = body.gender
        if not body.voice_id:
            s.voice_id = resolve_voice("", body.gender).id
    if body.label:
        s.label = body.label
    if body.review_flag is not None:
        s.review_flag = body.review_flag
    # propagate voice to the speaker's segments
    for seg in db.query(SubtitleSegment).filter(SubtitleSegment.speaker_id == s.id):
        seg.voice_id = s.voice_id
    db.commit()
    return {"ok": True, "voice_id": s.voice_id}


class ReassignIn(BaseModel):
    segment_id: int
    speaker_id: int


@router.post("/reassign")
def reassign(body: ReassignIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    """Review uncertain speakers: move a segment to a different speaker."""
    seg = db.get(SubtitleSegment, body.segment_id)
    if not seg:
        raise HTTPException(404, "Segment not found")
    speaker = db.get(Speaker, body.speaker_id)
    if not speaker:
        raise HTTPException(404, "Speaker not found")
    seg.speaker_id = speaker.id
    seg.voice_id = speaker.voice_id
    seg.uncertain = False
    seg.edited = True
    db.commit()
    return {"ok": True}
