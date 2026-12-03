"""Projects + videos routes (/api/projects, /api/videos) incl. resumable uploads."""
from __future__ import annotations

import json
import os
from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.core.config import settings
from app.core.security import new_tmp_token
from app.database.session import get_db
from app.models import Job, Project, VideoAsset
from app.utils.ffmpeg import media_info
from app.utils.files import human_size, safe_name, validate_upload

router = APIRouter(tags=["projects", "videos"])


# ---------------- projects ----------------
class ProjectIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    video_title: str = ""
    source_lang: str = "auto"
    target_lang: str = "km"
    settings: dict = {}


@router.get("/api/projects")
def list_projects(db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = db.query(Project).order_by(Project.updated_at.desc()).all()
    return {"ok": True, "projects": [_project_out(p, db) for p in rows]}


@router.post("/api/projects")
def create_project(body: ProjectIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    p = Project(
        name=body.name, safe_folder=safe_name(body.name),
        video_title=body.video_title or body.name,
        source_lang=body.source_lang, target_lang=body.target_lang,
        settings_json=body.settings,
    )
    db.add(p)
    db.commit()
    return {"ok": True, "project": _project_out(p, db)}


@router.get("/api/projects/{project_id}")
def get_project(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    p = db.get(Project, project_id)
    if not p:
        raise HTTPException(404, "Project not found")
    out = _project_out(p, db)
    out["jobs"] = _jobs_out(db, project_id)
    out["outputs"] = _outputs_out(p)
    return out


@router.patch("/api/projects/{project_id}")
def update_project(project_id: int, body: ProjectIn, db: Session = Depends(get_db),
                   _: str = Depends(current_user)):
    p = db.get(Project, project_id)
    if not p:
        raise HTTPException(404, "Project not found")
    if p.safe_folder and p.safe_folder != safe_name(body.name):
        raise HTTPException(400, "Renaming project folders is not allowed while outputs exist; "
                                 "delete outputs first or create a new project.")
    p.name = body.name
    p.video_title = body.video_title or p.video_title
    p.source_lang = body.source_lang
    p.target_lang = body.target_lang
    if body.settings:
        merged = dict(p.settings_json or {})
        merged.update(body.settings)
        p.settings_json = merged
    db.commit()
    return {"ok": True, "project": _project_out(p, db)}


@router.delete("/api/projects/{project_id}")
def delete_project(project_id: int, confirm: bool = False, db: Session = Depends(get_db),
                   _: str = Depends(current_user)):
    p = db.get(Project, project_id)
    if not p:
        raise HTTPException(404, "Project not found")
    out_dir = settings.output_dir / p.safe_folder
    if out_dir.exists() and any(out_dir.iterdir()) and not confirm:
        raise HTTPException(409, "Project has outputs. Pass confirm=true to delete them too.")
    import shutil
    if out_dir.exists():
        shutil.rmtree(out_dir, ignore_errors=True)
    for v in p.videos:
        try:
            Path(v.stored_path).unlink(missing_ok=True)
        except OSError:
            pass
    db.delete(p)
    db.commit()
    return {"ok": True}


def _project_out(p: Project, db: Session) -> dict:
    videos = db.query(VideoAsset).filter(VideoAsset.project_id == p.id).all()
    return {
        "id": p.id, "name": p.name, "safe_folder": p.safe_folder,
        "video_title": p.video_title, "source_lang": p.source_lang,
        "target_lang": p.target_lang, "status": p.status,
        "settings": p.settings_json or {},
        "created_at": str(p.created_at), "updated_at": str(p.updated_at),
        "videos": [
            {
                "id": v.id, "filename": v.original_filename, "size_bytes": v.size_bytes,
                "size_human": human_size(v.size_bytes), "duration_s": v.duration_s,
                "width": v.width, "height": v.height, "language": v.language,
            }
            for v in videos
        ],
    }


def _jobs_out(db: Session, project_id: int) -> list[dict]:
    rows = (
        db.query(Job).filter(Job.project_id == project_id)
        .order_by(Job.created_at.desc()).limit(50).all()
    )
    return [_job_out(j) for j in rows]


def _outputs_out(p: Project) -> list[dict]:
    from app.utils.files import file_size
    d = settings.output_dir / p.safe_folder
    if not d.exists():
        return []
    return [
        {"name": f.name, "size": file_size(f), "size_human": human_size(file_size(f))}
        for f in sorted(d.iterdir()) if f.is_file()
    ]


def _job_out(j: Job) -> dict:
    return {
        "id": j.id, "project_id": j.project_id, "video_id": j.video_id, "type": j.type,
        "status": j.status, "stage": j.stage, "progress": j.progress,
        "error": j.error, "eta_seconds": j.eta_seconds,
        "options": j.options or {}, "artifacts": j.artifacts or {},
        "created_at": str(j.created_at), "started_at": str(j.started_at or ""),
        "finished_at": str(j.finished_at or ""),
    }


# ---------------- videos: direct + resumable chunked upload ----------------
class UploadInitIn(BaseModel):
    project_id: int
    filename: str
    total_size: int = Field(gt=0)
    total_chunks: int = Field(gt=0)


@router.post("/api/videos/upload/init")
def upload_init(body: UploadInitIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    try:
        validate_upload(body.filename, body.total_size, settings.max_upload_bytes)
    except ValueError as e:
        raise HTTPException(413, str(e))
    project = db.get(Project, body.project_id)
    if not project:
        raise HTTPException(404, "Project not found")
    token = new_tmp_token()
    session_dir = settings.upload_dir / token
    session_dir.mkdir(parents=True, exist_ok=True)
    (session_dir / "meta.json").write_text(json.dumps(body.model_dump()), encoding="utf-8")
    return {"ok": True, "upload_id": token, "chunk_size_hint": 8 * 1024 * 1024}


@router.post("/api/videos/upload/chunk")
async def upload_chunk(
    upload_id: str = Form(...),
    index: int = Form(...),
    chunk: UploadFile = File(...),
    _: str = Depends(current_user),
):
    session_dir = settings.upload_dir / upload_id
    meta_file = session_dir / "meta.json"
    if not meta_file.exists():
        raise HTTPException(404, "Unknown upload_id (expired or invalid)")
    meta = json.loads(meta_file.read_text())
    if index < 0 or index >= meta["total_chunks"]:
        raise HTTPException(400, "Chunk index out of range")
    path = session_dir / f"chunk_{index:06d}"
    size = 0
    with open(path, "wb") as f:
        while content := await chunk.read(1024 * 1024):
            size += len(content)
            if (path.stat().st_size if path.exists() else 0) + size > settings.max_upload_bytes:
                raise HTTPException(413, "Upload exceeds size limit")
            f.write(content)
    received = len(list(session_dir.glob("chunk_*")))
    return {"ok": True, "received": received, "total": meta["total_chunks"]}


@router.post("/api/videos/upload/complete")
def upload_complete(upload_id: str = Form(...), db: Session = Depends(get_db),
                    _: str = Depends(current_user)):
    session_dir = settings.upload_dir / upload_id
    meta_file = session_dir / "meta.json"
    if not meta_file.exists():
        raise HTTPException(404, "Unknown upload_id")
    meta = json.loads(meta_file.read_text())
    missing = [i for i in range(meta["total_chunks"]) if not (session_dir / f"chunk_{i:06d}").exists()]
    if missing:
        return {"ok": False, "missing_chunks": missing[:50], "message": "Upload incomplete; resume by sending missing chunks."}

    final_path = session_dir / meta["filename"]
    with open(final_path, "wb") as out:
        for i in range(meta["total_chunks"]):
            out.write((session_dir / f"chunk_{i:06d}").read_bytes())

    project = db.get(Project, meta["project_id"])
    if not project:
        raise HTTPException(404, "Project not found")
    try:
        info = media_info(final_path)
    except Exception as e:
        final_path.unlink(missing_ok=True)
        raise HTTPException(400, f"Corrupted or unsupported media: {e}")
    v = VideoAsset(
        project_id=project.id,
        original_filename=meta["filename"],
        stored_path=str(final_path),
        size_bytes=final_path.stat().st_size,
        duration_s=info["duration_s"], width=info["width"], height=info["height"],
        codec=info["video_codec"], language=project.source_lang,
    )
    db.add(v)
    db.commit()
    return {"ok": True, "video": {
        "id": v.id, "filename": v.original_filename, "size_bytes": v.size_bytes,
        "size_human": human_size(v.size_bytes), "duration_s": v.duration_s,
        "width": v.width, "height": v.height,
    }}


@router.post("/api/videos/upload")
async def upload_simple(
    project_id: int = Form(...),
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    _: str = Depends(current_user),
):
    """Simple single-request upload (small videos)."""
    validate_upload(file.filename or "video.mp4", None, settings.max_upload_bytes)
    project = db.get(Project, project_id)
    if not project:
        raise HTTPException(404, "Project not found")
    dest = settings.upload_dir / f"{project.id}_{os.getpid()}_{file.filename}"
    size = 0
    with open(dest, "wb") as f:
        while content := await file.read(1024 * 1024):
            size += len(content)
            if size > settings.max_upload_bytes:
                dest.unlink(missing_ok=True)
                raise HTTPException(413, "File exceeds upload limit")
            f.write(content)
    try:
        info = media_info(dest)
    except Exception as e:
        dest.unlink(missing_ok=True)
        raise HTTPException(400, f"Corrupted or unsupported media: {e}")
    v = VideoAsset(
        project_id=project.id, original_filename=file.filename, stored_path=str(dest),
        size_bytes=size, duration_s=info["duration_s"], width=info["width"],
        height=info["height"], codec=info["video_codec"], language=project.source_lang,
    )
    db.add(v)
    db.commit()
    return {"ok": True, "video": {
        "id": v.id, "filename": v.original_filename, "size_bytes": size,
        "size_human": human_size(size), "duration_s": v.duration_s,
        "width": v.width, "height": v.height,
    }}


@router.get("/api/videos/{video_id}")
def get_video(video_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    v = db.get(VideoAsset, video_id)
    if not v:
        raise HTTPException(404, "Video not found")
    return {"ok": True, "video": {
        "id": v.id, "project_id": v.project_id, "filename": v.original_filename,
        "size_bytes": v.size_bytes, "duration_s": v.duration_s,
        "width": v.width, "height": v.height, "codec": v.codec,
    }}


@router.delete("/api/videos/{video_id}")
def delete_video(video_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    v = db.get(VideoAsset, video_id)
    if not v:
        raise HTTPException(404, "Video not found")
    Path(v.stored_path).unlink(missing_ok=True)
    db.delete(v)
    db.commit()
    return {"ok": True}
