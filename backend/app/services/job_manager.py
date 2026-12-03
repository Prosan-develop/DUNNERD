"""Central job queue: workers, progress, cancellation, pause/resume, retry, persistence.

- Jobs are DB rows; the queue holds their ids.
- Progress updates persist + broadcast over WebSocket.
- Cancel is checked between pipeline stages (cooperative cancellation).
- On backend restart, interrupted jobs are requeued with resume enabled (stage checkpoints).
"""
from __future__ import annotations

import asyncio
import logging
import time
from datetime import datetime, timezone

from app.api.ws import manager as ws_manager
from app.core.errors import JobCancelledError
from app.database.session import session_scope
from app.models import HistoryEntry, Job

logger = logging.getLogger("kiksma.jobs")


class JobManager:
    def __init__(self) -> None:
        self._queue: asyncio.Queue[int] = asyncio.Queue()
        self._cancel_flags: dict[int, asyncio.Event] = {}
        self._running: set[int] = set()
        self._paused = False
        self._workers: list[asyncio.Task] = []
        self._dispatchers = {
            "translate": "app.workers.translation_pipeline:run",
            "recap": "app.workers.recap_pipeline:run",
            "render": "app.workers.render_pipeline:run",
            "tts": "app.workers.translation_pipeline:run_tts_only",
        }
        self._started = False
        self._loop: asyncio.AbstractEventLoop | None = None

    # ---------- lifecycle ----------
    def start(self, num_workers: int = 2) -> None:
        loop = asyncio.get_running_loop()
        if self._loop is not loop:
            # New event loop (e.g. app reload / test harness): rebuild queue + workers.
            self._queue = asyncio.Queue()
            self._started = False
            self._loop = loop
        if self._started:
            return
        self._started = True
        for i in range(max(1, num_workers)):
            t = asyncio.create_task(self._worker_loop(i), name=f"kiksma-worker-{i}")
            self._workers.append(t)
        logger.info("JobManager started with %d workers", len(self._workers))

    async def shutdown(self) -> None:
        for t in self._workers:
            t.cancel()
        self._started = False

    def recover_on_startup(self) -> int:
        """Requeue jobs that were mid-flight when the backend stopped (Phase 14)."""
        requeued = 0
        with session_scope() as s:
            rows = s.query(Job).filter(Job.status.in_(["processing", "waiting"])).all()
            for j in rows:
                if j.status == "processing":
                    j.status = "waiting"
                    j.error = "Recovered after backend restart; resuming from last checkpoint."
                requeued += 1
        with session_scope() as s:
            for j in s.query(Job).filter(Job.status == "waiting").all():
                self._queue.put_nowait(j.id)
        logger.info("Recovered %d jobs for processing", requeued)
        return requeued

    # ---------- public API ----------
    async def submit(self, job_id: int) -> None:
        with session_scope() as s:
            j = s.get(Job, job_id)
            if j and j.status in ("failed", "cancelled", "completed"):
                j.status = "waiting"
                j.error = ""
                j.progress = 0.0
                j.stage = ""
                j.finished_at = None
        await self._queue.put(job_id)
        await self._notify(job_id, {"status": "waiting", "stage": "", "progress": 0.0})

    def cancel(self, job_id: int) -> bool:
        flag = self._cancel_flags.get(job_id)
        if flag:
            flag.set()
        with session_scope() as s:
            j = s.get(Job, job_id)
            if j is None:
                return False
            if j.status in ("waiting",):
                j.status = "cancelled"
                j.finished_at = datetime.now(timezone.utc)
        # drain from queue if not started (re-queue mechanics: workers skip cancelled)
        return True

    def pause(self) -> None:
        self._paused = True

    def resume(self) -> None:
        self._paused = False

    def retry_failed(self, project_id: int | None = None) -> int:
        with session_scope() as s:
            q = s.query(Job).filter(Job.status == "failed")
            if project_id:
                q = q.filter(Job.project_id == project_id)
            ids = [j.id for j in q.all()]
        # schedule on the running loop — safe from any thread (routes may run in
        # the threadpool); replaces the deprecated get_event_loop().create_task
        try:
            loop = asyncio.get_running_loop()
        except RuntimeError:
            loop = self._loop
        if loop is not None and loop.is_running():
            for jid in ids:
                asyncio.run_coroutine_threadsafe(self.submit(jid), loop)
        return len(ids)

    def is_cancelled(self, job_id: int) -> bool:
        flag = self._cancel_flags.get(job_id)
        return bool(flag and flag.is_set())

    # ---------- workers ----------
    async def _worker_loop(self, wid: int) -> None:
        logger.info("Worker %s online", wid)
        while True:
            try:
                job_id = await self._queue.get()
                if self._paused:
                    await asyncio.sleep(1.0)
                    await self._queue.put(job_id)
                    continue
                with session_scope() as s:
                    j = s.get(Job, job_id)
                    if j is None or j.status != "waiting":
                        # cancelled, already terminal (duplicate queue entry) or a
                        # double-submit of an active job: never re-run
                        continue
                    jtype = j.type
                    j.status = "processing"
                    j.started_at = datetime.now(timezone.utc)
                self._running.add(job_id)
                self._cancel_flags.setdefault(job_id, asyncio.Event())
                t0 = time.time()
                try:
                    await self._run_job(job_id, jtype)
                    with session_scope() as s:
                        j = s.get(Job, job_id)
                        if j:
                            j.status = "completed"
                            j.error = ""  # clears notes such as "Recovered after backend restart"
                            j.stage = "completed"
                            j.progress = 100.0
                            j.finished_at = datetime.now(timezone.utc)
                            j.eta_seconds = 0.0
                    await self._notify(job_id, {"status": "completed", "stage": "completed", "progress": 100.0})
                    self._history(job_id, "job_completed", {})
                except JobCancelledError:
                    with session_scope() as s:
                        j = s.get(Job, job_id)
                        if j:
                            j.status = "cancelled"
                            j.finished_at = datetime.now(timezone.utc)
                    await self._notify(job_id, {"status": "cancelled"})
                except Exception as e:
                    logger.exception("Job %s failed", job_id)
                    with session_scope() as s:
                        j = s.get(Job, job_id)
                        if j:
                            j.status = "failed"
                            j.error = str(e)[:2000]
                            j.finished_at = datetime.now(timezone.utc)
                    await self._notify(job_id, {"status": "failed", "error": str(e)[:300]})
                    self._history(job_id, "job_failed", {"error": str(e)[:500]})
                finally:
                    self._running.discard(job_id)
                    self._cancel_flags.pop(job_id, None)
                    logger.info("Job %s finished in %.1fs", job_id, time.time() - t0)
            except asyncio.CancelledError:
                return
            except Exception:
                logger.exception("Worker %s loop error", wid)
                await asyncio.sleep(2.0)

    async def _run_job(self, job_id: int, jtype: str) -> None:
        target = self._dispatchers.get(jtype)
        if not target:
            raise RuntimeError(f"Unknown job type '{jtype}'")
        module, fn = target.split(":")
        import importlib
        func = getattr(importlib.import_module(module), fn)
        await func(
            job_id=job_id,
            progress=self.progress_for(job_id),
            is_cancelled=lambda: self.is_cancelled(job_id),
        )

    # ---------- progress ----------
    def progress_for(self, job_id: int):
        async def cb(stage: str, progress: float, eta: float | None = None, **meta) -> None:
            with session_scope() as s:
                j = s.get(Job, job_id)
                if j is not None:
                    j.stage = stage
                    j.progress = round(min(100.0, max(j.progress, progress)), 1)
                    if eta is not None:
                        j.eta_seconds = round(eta, 0)
            await self._notify(job_id, {"stage": stage, "progress": progress, "eta": eta, **meta})
        return cb

    def _notify_sync(self, job_id: int, payload: dict) -> None:
        try:
            loop = asyncio.get_running_loop()
            loop.create_task(self._notify(job_id, payload))
        except RuntimeError:
            pass

    async def _notify(self, job_id: int, payload: dict) -> None:
        try:
            await ws_manager.broadcast(job_id, payload)
        except Exception:
            logger.exception("WS broadcast failed for job %s", job_id)

    def _history(self, job_id: int, event: str, detail: dict) -> None:
        try:
            with session_scope() as s:
                j = s.get(Job, job_id)
                s.add(HistoryEntry(project_id=j.project_id if j else None, job_id=job_id,
                                   event=event, detail=detail))
        except Exception:
            logger.exception("History write failed")


job_manager = JobManager()
