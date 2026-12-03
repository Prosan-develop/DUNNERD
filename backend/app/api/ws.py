"""WebSocket connection manager for live job progress."""
from __future__ import annotations

import asyncio
import json
import logging
from collections import defaultdict

from fastapi import WebSocket

logger = logging.getLogger("kiksma.ws")


class ConnectionManager:
    def __init__(self) -> None:
        # None key = global subscribers (all jobs); int key = per-job subscribers
        self._subs: dict[int | None, set[asyncio.Queue]] = defaultdict(set)

    def subscribe(self, job_id: int | None = None) -> asyncio.Queue:
        q: asyncio.Queue = asyncio.Queue(maxsize=256)
        self._subs[job_id].add(q)
        return q

    def unsubscribe(self, q: asyncio.Queue, job_id: int | None = None) -> None:
        self._subs[job_id].discard(q)

    async def broadcast(self, job_id: int, payload: dict) -> None:
        msg = json.dumps({"job_id": job_id, **payload}, ensure_ascii=False, default=str)
        for target in (None, job_id):
            for q in list(self._subs.get(target, ())):
                try:
                    q.put_nowait(msg)
                except asyncio.QueueFull:
                    logger.warning("WS subscriber queue full; dropping frame for job %s", job_id)


manager = ConnectionManager()
