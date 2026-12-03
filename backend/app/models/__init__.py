"""Model imports + DB initialization (create_all + migrations-safe default)."""
from __future__ import annotations

import logging

from app.database.session import get_engine
from app.models.entities import (
    Base,
    AppSetting,
    HistoryEntry,
    Job,
    Project,
    ProviderKey,
    Recap,
    Speaker,
    SubtitleSegment,
    UsageRecord,
    User,
    VideoAsset,
)

logger = logging.getLogger("kiksma.db")

__all__ = [
    "AppSetting", "HistoryEntry", "Job", "Project", "ProviderKey", "Recap",
    "Speaker", "SubtitleSegment", "UsageRecord", "User", "VideoAsset",
]


def init_db() -> None:
    """Create tables. Lightweight 'migration': additive create_all keeps existing data."""
    engine = get_engine()
    Base.metadata.create_all(bind=engine)
    logger.info("Database ready at engine %s", engine.url)
