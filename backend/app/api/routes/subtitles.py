"""Subtitle studio (/api/subtitles): edit, merge/split, timing, style, export."""
from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.database.session import get_db
from app.models import Project, SubtitleSegment
from app.utils.subtitles import (
    Segment as SubSeg,
    export as export_subs,
    merge_segments,
    parse_any,
    renumber,
    shift_all,
    split_segment,
)

router = APIRouter(prefix="/api/subtitles", tags=["subtitles"])


def _rows(db: Session, project_id: int) -> list[SubtitleSegment]:
    return (
        db.query(SubtitleSegment)
        .filter(SubtitleSegment.project_id == project_id)
        .order_by(SubtitleSegment.idx).all()
    )


def _to_objs(rows: list[SubtitleSegment]) -> list[SubSeg]:
    return [SubSeg(idx=r.idx, start_ms=r.start_ms, end_ms=r.end_ms,
                   original_text=r.original_text, translated_text=r.translated_text,
                   voice_id=r.voice_id) for r in rows]


def _write_back(db: Session, project_id: int, objs: list[SubSeg]) -> None:
    """Persist edited timing/text back into DB rows (match by idx)."""
    rows = {r.idx: r for r in _rows(db, project_id)}
    for o in objs:
        r = rows.get(o.idx)
        if r:
            r.start_ms, r.end_ms = o.start_ms, o.end_ms
            if o.original_text is not None:
                r.original_text = o.original_text
            if o.translated_text is not None:
                r.translated_text = o.translated_text
            r.edited = True
    db.commit()


@router.get("/{project_id}")
def get_all(project_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = _rows(db, project_id)
    return {"ok": True, "segments": [
        {"idx": r.idx, "start_ms": r.start_ms, "end_ms": r.end_ms,
         "original_text": r.original_text, "translated_text": r.translated_text,
         "edited": r.edited, "uncertain": r.uncertain}
        for r in rows
    ]}


class UpdateSegmentIn(BaseModel):
    start_ms: int | None = None
    end_ms: int | None = None
    translated_text: str | None = None
    original_text: str | None = None


@router.patch("/{project_id}/segment/{idx}")
def update_segment(project_id: int, idx: int, body: UpdateSegmentIn,
                   db: Session = Depends(get_db), _: str = Depends(current_user)):
    row = next((r for r in _rows(db, project_id) if r.idx == idx), None)
    if not row:
        raise HTTPException(404, "Segment not found")
    if body.start_ms is not None:
        row.start_ms = max(0, body.start_ms)
    if body.end_ms is not None:
        row.end_ms = max(row.start_ms + 100, body.end_ms)
    if body.translated_text is not None:
        row.translated_text = body.translated_text
    if body.original_text is not None:
        row.original_text = body.original_text
    row.edited = True
    db.commit()
    return {"ok": True}


class ShiftIn(BaseModel):
    delta_ms: int


@router.post("/{project_id}/shift")
def shift(project_id: int, body: ShiftIn, db: Session = Depends(get_db),
          _: str = Depends(current_user)):
    objs = _to_objs(_rows(db, project_id))
    shift_all(objs, body.delta_ms)
    _write_back(db, project_id, objs)
    return {"ok": True, "shifted_by": body.delta_ms}


class MergeIn(BaseModel):
    idxs: list[int] = Field(min_length=2)


@router.post("/{project_id}/merge")
def merge(project_id: int, body: MergeIn, db: Session = Depends(get_db),
          _: str = Depends(current_user)):
    rows = _rows(db, project_id)
    objs = _to_objs(rows)
    merged = merge_segments(objs, body.idxs)
    _replace_all(db, project_id, merged)
    return {"ok": True, "count": len(merged)}


class SplitIn(BaseModel):
    idx: int
    at_ms: int | None = None


@router.post("/{project_id}/split")
def split(project_id: int, body: SplitIn, db: Session = Depends(get_db),
          _: str = Depends(current_user)):
    objs = _to_objs(_rows(db, project_id))
    out = split_segment(objs, body.idx, body.at_ms)
    _replace_all(db, project_id, out)
    return {"ok": True, "count": len(out)}


def _replace_all(db: Session, project_id: int, objs: list[SubSeg]) -> None:
    rows = _rows(db, project_id)
    by_idx = {r.idx: r for r in rows}
    for r in rows:
        if r.idx not in {o.idx for o in objs}:
            db.delete(r)
    for o in objs:
        r = by_idx.get(o.idx)
        if r is None:
            r = SubtitleSegment(project_id=project_id)
            db.add(r)
        r.idx, r.start_ms, r.end_ms = o.idx, o.start_ms, o.end_ms
        r.original_text, r.translated_text = o.original_text, o.translated_text
        r.edited = True
    db.commit()


class StyleIn(BaseModel):
    font: str = "Noto Sans Khmer"
    font_size: int = Field(48, ge=10, le=200)
    font_color: str = "&H00FFFFFF"
    outline_color: str = "&H00000000"
    outline: int = Field(2, ge=0, le=10)
    shadow: int = Field(1, ge=0, le=10)
    background: bool = False
    position: str = "bottom"     # bottom|top|center
    alignment: str = "center"
    margin_v: int = Field(40, ge=0, le=400)


@router.put("/{project_id}/style")
def set_style(project_id: int, body: StyleIn, db: Session = Depends(get_db),
              _: str = Depends(current_user)):
    p = db.get(Project, project_id)
    if not p:
        raise HTTPException(404, "Project not found")
    settings = dict(p.settings_json or {})
    settings["subtitle_style"] = body.model_dump()
    p.settings_json = settings
    db.commit()
    return {"ok": True, "style": settings["subtitle_style"]}


@router.get("/{project_id}/preview")
def preview(project_id: int, fmt: str = "srt", db: Session = Depends(get_db),
            _: str = Depends(current_user)):
    rows = _rows(db, project_id)
    try:
        return {"ok": True, "format": fmt,
                "content": export_subs(_to_objs(rows), fmt)}
    except ValueError as e:
        raise HTTPException(400, str(e))


class ImportIn(BaseModel):
    content: str
    fmt: str = "srt"   # srt|vtt|ass|txt


@router.post("/{project_id}/import")
def import_file(project_id: int, body: ImportIn, db: Session = Depends(get_db),
                _: str = Depends(current_user)):
    """Import an existing subtitle file as this project's segments."""
    try:
        segs = parse_any(body.content, body.fmt)
    except Exception as e:
        raise HTTPException(400, f"Could not parse subtitle file: {e}")
    if not segs:
        raise HTTPException(400, "No cues found in the file")
    renumber(segs)
    for r in _rows(db, project_id):
        db.delete(r)
    for o in segs:
        db.add(SubtitleSegment(project_id=project_id, idx=o.idx, start_ms=o.start_ms,
                               end_ms=o.end_ms, original_text=o.original_text,
                               translated_text=o.translated_text))
    db.commit()
    return {"ok": True, "imported": len(segs)}
