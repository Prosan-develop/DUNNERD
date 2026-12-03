"""Recap (/api/recap): start recap job, script editing, paragraph regeneration."""
from __future__ import annotations

import json

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.api.routes.projects import _job_out
from app.database.session import get_db
from app.models import Job, Project, Recap, VideoAsset
from app.services.job_manager import job_manager

router = APIRouter(prefix="/api/recap", tags=["recap"])


class RecapIn(BaseModel):
    project_id: int
    video_id: int | None = None
    recap_style: str = Field("movie_summary",
                             description="movie_summary|dramatic|professional|emotional|documentary")
    recap_length: str = Field("medium", description="short|medium|long|custom")
    recap_custom_minutes: float = Field(3.0, gt=0, le=30)
    target_lang: str = "km"
    narrator_voice_id: str = ""
    narrator_gender: str = "male"
    speaking_speed: float = Field(1.0, ge=0.75, le=1.5)


@router.post("/start")
async def start(body: RecapIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    project = db.get(Project, body.project_id)
    if not project:
        raise HTTPException(404, "Project not found")
    video = (
        db.get(VideoAsset, body.video_id) if body.video_id
        else db.query(VideoAsset).filter(VideoAsset.project_id == body.project_id).first()
    )
    if not video:
        raise HTTPException(400, "Project has no source video; upload one first")
    job = Job(project_id=project.id, video_id=video.id, type="recap",
              options=body.model_dump())
    db.add(job)
    db.commit()
    await job_manager.submit(job.id)
    return {"ok": True, "job": _job_out(job)}


@router.get("/script/{project_id}")
def get_script(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    rec = (
        db.query(Recap).filter(Recap.project_id == project_id)
        .order_by(Recap.created_at.desc()).first()
    )
    if not rec:
        raise HTTPException(404, "No recap generated yet")
    paragraphs = rec.script_json.get("paragraphs", [])
    return {"ok": True, "recap_id": rec.id, "style": rec.style, "length": rec.length,
            "script_text": rec.script_text, "paragraphs": paragraphs,
            "video_path": rec.video_path}


class UpdateParagraphIn(BaseModel):
    index: int = Field(ge=0)
    text: str = Field(min_length=1)


@router.put("/script/{project_id}/paragraph")
def update_paragraph(project_id: int, body: UpdateParagraphIn,
                     db: Session = Depends(get_db), _: str = Depends(current_user)):
    rec = (
        db.query(Recap).filter(Recap.project_id == project_id)
        .order_by(Recap.created_at.desc()).first()
    )
    if not rec:
        raise HTTPException(404, "No recap generated yet")
    paragraphs = rec.script_json.get("paragraphs", [])
    if body.index >= len(paragraphs):
        raise HTTPException(400, "Paragraph index out of range")
    paragraphs[body.index]["text"] = body.text
    paragraphs[body.index]["edited"] = True
    rec.script_json = {**rec.script_json, "paragraphs": paragraphs}
    rec.script_text = "\n\n".join(p["text"] for p in paragraphs)
    db.commit()
    return {"ok": True, "paragraphs": paragraphs}


class RegenerateIn(BaseModel):
    index: int = Field(ge=0)


@router.post("/script/{project_id}/regenerate")
async def regenerate_paragraph(project_id: int, body: RegenerateIn,
                               db: Session = Depends(get_db), _: str = Depends(current_user)):
    """Regenerate ONE paragraph with Gemini (grounded in the same analysis)."""
    rec = (
        db.query(Recap).filter(Recap.project_id == project_id)
        .order_by(Recap.created_at.desc()).first()
    )
    if not rec:
        raise HTTPException(404, "No recap generated yet")
    paragraphs = rec.script_json.get("paragraphs", [])
    if body.index >= len(paragraphs):
        raise HTTPException(400, "Paragraph index out of range")
    analysis = rec.script_json.get("analysis", {})
    from app.services.translation_service import TranslationService
    from app.workers.translation_pipeline import _gemini_key
    try:
        client = TranslationService(_gemini_key()).client
    except RuntimeError as e:
        raise HTTPException(400, str(e))
    prompt = (
        "Rewrite this recap paragraph with a fresh angle. Keep every fact grounded in the "
        "story analysis JSON. Same language, similar length, engaging narration tone.\n\n"
        f"ANALYSIS:\n{json.dumps(analysis, ensure_ascii=False)[:6000]}\n\n"
        f"CURRENT PARAGRAPH:\n{paragraphs[body.index]['text']}\n\n"
        'Return ONLY JSON: {"text": "..."}'
    )
    ok = await client.generate_json(prompt, models=["gemini-2.0-flash", "gemini-1.5-flash"],
                                    temperature=0.8)
    new_text = ok.value.get("text") if isinstance(ok.value, dict) else None
    if not new_text:
        raise HTTPException(502, "Regeneration returned no text")
    paragraphs[body.index]["text"] = new_text
    paragraphs[body.index]["edited"] = True
    rec.script_json = {**rec.script_json, "paragraphs": paragraphs}
    rec.script_text = "\n\n".join(p["text"] for p in paragraphs)
    db.commit()
    return {"ok": True, "text": new_text}
