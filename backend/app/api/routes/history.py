"""History (/api/history): processing history + per-project event log."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.database.session import get_db
from app.models import HistoryEntry

router = APIRouter(prefix="/api/history", tags=["history"])


@router.get("")
def history(project_id: int | None = Query(None), limit: int = Query(50, le=200),
            db: Session = Depends(get_db), _: str = Depends(current_user)):
    q = db.query(HistoryEntry).order_by(HistoryEntry.created_at.desc())
    if project_id:
        q = q.filter(HistoryEntry.project_id == project_id)
    rows = q.limit(limit).all()
    return {"ok": True, "history": [
        {
            "id": h.id, "project_id": h.project_id, "job_id": h.job_id,
            "event": h.event, "detail": h.detail or {}, "created_at": str(h.created_at),
        } for h in rows
    ]}
