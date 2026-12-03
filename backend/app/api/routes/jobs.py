"""Render (/api/render) + job control (/api/jobs + WebSocket)."""
from __future__ import annotations

import asyncio

from fastapi import APIRouter, Depends, HTTPException, Query, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.api.routes.projects import _job_out
from app.api.ws import manager as ws_manager
from app.core.config import settings
from app.core.security import decode_token
from app.database.session import get_db, session_scope
from app.models import Job, Project, VideoAsset
from app.services.job_manager import job_manager

router = APIRouter(tags=["render", "jobs"])


class RenderIn(BaseModel):
    project_id: int
    video_id: int | None = None
    resolution: str = Field("720p", description="480p|720p|1080p|2k|4k|original")
    aspect: str = Field("original", description="original|16:9|9:16|1:1")
    encoder: str = Field("cpu", description="cpu|hardware")
    codec: str = Field("h264", description="h264|h265")
    burn_subtitles: bool = True
    voice_volume: float = Field(1.0, ge=0.0, le=2.0)
    music_volume: float = Field(0.35, ge=0.0, le=1.0)


@router.post("/api/render/start")
async def start_render(body: RenderIn, db: Session = Depends(get_db),
                       _: str = Depends(current_user)):
    project = db.get(Project, body.project_id)
    if not project:
        raise HTTPException(404, "Project not found")
    video = (
        db.get(VideoAsset, body.video_id) if body.video_id
        else db.query(VideoAsset).filter(VideoAsset.project_id == body.project_id).first()
    )
    if not video:
        raise HTTPException(400, "Project has no source video")
    job = Job(project_id=project.id, video_id=video.id, type="render",
              options=body.model_dump())
    db.add(job)
    db.commit()
    await job_manager.submit(job.id)
    return {"ok": True, "job": _job_out(job)}


@router.get("/api/jobs")
def list_jobs(project_id: int | None = Query(None), status_filter: str | None = Query(None, alias="status"),
              db: Session = Depends(get_db), _: str = Depends(current_user)):
    q = db.query(Job).order_by(Job.created_at.desc())
    if project_id:
        q = q.filter(Job.project_id == project_id)
    if status_filter:
        q = q.filter(Job.status == status_filter)
    rows = q.limit(100).all()
    return {"ok": True, "jobs": [_job_out(j) for j in rows]}


@router.get("/api/jobs/{job_id}")
def get_job(job_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    j = db.get(Job, job_id)
    if not j:
        raise HTTPException(404, "Job not found")
    return {"ok": True, "job": _job_out(j)}


@router.post("/api/jobs/{job_id}/cancel")
async def cancel_job(job_id: int, _: str = Depends(current_user)):
    ok = job_manager.cancel(job_id)
    if not ok:
        raise HTTPException(404, "Job not found")
    return {"ok": True}


@router.post("/api/jobs/{job_id}/retry")
async def retry_job(job_id: int, _: str = Depends(current_user)):
    with session_scope() as s:
        if s.get(Job, job_id) is None:
            raise HTTPException(404, "Job not found")
    await job_manager.submit(job_id)
    return {"ok": True}


@router.post("/api/jobs/queue/pause")
async def pause_queue(_: str = Depends(current_user)):
    job_manager.pause()
    return {"ok": True, "paused": True}


@router.post("/api/jobs/queue/resume")
async def resume_queue(_: str = Depends(current_user)):
    job_manager.resume()
    return {"ok": True, "paused": False}


@router.post("/api/jobs/retry-failed")
async def retry_failed(project_id: int | None = None, _: str = Depends(current_user)):
    n = job_manager.retry_failed(project_id)
    return {"ok": True, "retried": n}


async def _ws_auth(ws: WebSocket, token: str | None) -> bool:
    """WebSocket handshake auth: `?token=<jwt>` required when auth is enabled.
    Returns False (and denies the handshake) when the token is missing/invalid."""
    if settings.auth_enabled and (not token or decode_token(token) is None):
        await ws.close(code=4401)
        return False
    await ws.accept()
    return True


@router.websocket("/ws/jobs")
async def ws_all_jobs(ws: WebSocket, token: str | None = Query(None)):
    if not await _ws_auth(ws, token):
        return
    q = ws_manager.subscribe(None)
    try:
        while True:
            try:
                msg = await asyncio.wait_for(q.get(), timeout=15.0)
                await ws.send_text(msg)
            except asyncio.TimeoutError:
                await ws.send_text('{"ping": true}')
    except WebSocketDisconnect:
        pass
    finally:
        ws_manager.unsubscribe(q, None)


@router.websocket("/ws/jobs/{job_id}")
async def ws_one_job(ws: WebSocket, job_id: int, token: str | None = Query(None)):
    if not await _ws_auth(ws, token):
        return
    q = ws_manager.subscribe(job_id)
    try:
        while True:
            try:
                msg = await asyncio.wait_for(q.get(), timeout=15.0)
                await ws.send_text(msg)
            except asyncio.TimeoutError:
                await ws.send_text('{"ping": true}')
    except WebSocketDisconnect:
        pass
    finally:
        ws_manager.unsubscribe(q, job_id)
