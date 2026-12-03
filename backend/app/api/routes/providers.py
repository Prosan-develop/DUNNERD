"""API key management (/api/providers): encrypted at rest, never returned raw (Phase 12)."""
from __future__ import annotations

import asyncio

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import current_user
from app.core.config import settings as cfg
from app.core.security import decrypt_secret, encrypt_secret, mask_secret
from app.database.session import get_db
from app.models import ProviderKey, UsageRecord

router = APIRouter(prefix="/api/providers", tags=["providers"])

SUPPORTED = ["gemini", "google_tts", "pyannote"]


class KeyIn(BaseModel):
    provider: str
    value: str = Field(min_length=1)
    label: str = ""


@router.get("/keys")
def list_keys(db: Session = Depends(get_db), _: str = Depends(current_user)):
    rows = db.query(ProviderKey).order_by(ProviderKey.created_at.desc()).all()
    return {"ok": True, "keys": [
        {
            "id": r.id, "provider": r.provider, "label": r.label,
            "masked": mask_secret(decrypt_secret(r.encrypted_value)),
            "status": r.status, "is_active": r.is_active,
            "last_tested_at": str(r.last_tested_at or ""),
        } for r in rows
    ]}


@router.post("/keys")
def add_key(body: KeyIn, db: Session = Depends(get_db), _: str = Depends(current_user)):
    if body.provider not in SUPPORTED:
        raise HTTPException(400, f"Unsupported provider. Use one of: {', '.join(SUPPORTED)}")
    key = ProviderKey(provider=body.provider, label=body.label or body.provider,
                      encrypted_value=encrypt_secret(body.value.strip()))
    db.add(key)
    db.commit()
    return {"ok": True, "id": key.id}


@router.delete("/keys/{key_id}")
def delete_key(key_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    row = db.get(ProviderKey, key_id)
    if not row:
        raise HTTPException(404, "Key not found")
    db.delete(row)
    db.commit()
    return {"ok": True}


@router.post("/keys/{key_id}/test")
async def test_key(key_id: int, db: Session = Depends(get_db), _: str = Depends(current_user)):
    row = db.get(ProviderKey, key_id)
    if not row:
        raise HTTPException(404, "Key not found")
    value = decrypt_secret(row.encrypted_value)
    result = await _probe(row.provider, value)
    row.status = "ok" if result.get("ok") else "failed"
    row.last_tested_at = __import__("datetime").datetime.utcnow()
    db.commit()
    return {"ok": result.get("ok", False), **result}


@router.get("/status")
async def status(db: Session = Depends(get_db), _: str = Depends(current_user)):
    """Connection status for every provider the backend knows about."""
    out = {}
    env_gemini = bool(cfg.gemini_api_key)
    db_gemini = (
        db.query(ProviderKey)
        .filter(ProviderKey.provider == "gemini", ProviderKey.is_active.is_(True))
        .first()
    )
    out["gemini"] = {
        "configured": env_gemini or db_gemini is not None,
        "source": "env" if env_gemini else ("database" if db_gemini else "none"),
    }
    out["edge_tts"] = {"configured": True, "khmer": True}
    out["google_tts"] = {"configured": bool(cfg.google_tts_key_json) or any(
        r.provider == "google_tts" for r in db.query(ProviderKey).all()
    )}
    out["pyannote"] = {"configured": bool(cfg.hf_token) or any(
        r.provider == "pyannote" for r in db.query(ProviderKey).all()
    )}
    usage = db.query(UsageRecord).order_by(UsageRecord.created_at.desc()).limit(10).all()
    out["recent_usage"] = [
        {"provider": u.provider, "kind": u.kind, "tokens": u.tokens, "at": str(u.created_at)}
        for u in usage
    ]
    return {"ok": True, **out}


async def _probe(provider: str, value: str) -> dict:
    if provider == "gemini":
        try:
            from app.ai.gemini_client import GeminiClient
            client = GeminiClient(value)
            models = await asyncio.to_thread(client.list_models)
            return {"ok": bool(models), "models": models[:10]}
        except Exception as e:
            return {"ok": False, "error": str(e)[:300]}
    if provider == "google_tts":
        try:
            from app.ai.tts.google_provider import GoogleCloudTTSProvider
            p = GoogleCloudTTSProvider.__new__(GoogleCloudTTSProvider)
            p.key_json = value
            p._client = None
            voices = p.list_voices("km-KH")
            return {"ok": len(voices) > 0, "khmer_voices": len(voices)}
        except Exception as e:
            return {"ok": False, "error": str(e)[:300]}
    if provider == "pyannote":
        try:
            from huggingface_hub import HfApi
            api = HfApi(token=value)
            await asyncio.to_thread(api.whoami)
            return {"ok": True}
        except ImportError:
            return {"ok": bool(value), "note": "pyannote.audio not installed; token stored"}
        except Exception as e:
            return {"ok": False, "error": str(e)[:300]}
    return {"ok": False, "error": "unknown provider"}
