"""KIKSMA AI VIDEO STUDIO — FastAPI application entrypoint."""
from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse

from app.api.routes import (
    auth,
    history,
    jobs,
    projects,
    providers,
    recap,
    settings as settings_routes,
    speakers,
    subtitles,
    translation,
    voices,
)
from app.core.config import APP_NAME, APP_VERSION, settings
from app.core.errors import install_error_handlers
from app.models import init_db
from app.services.job_manager import job_manager
from app.utils.files import cleanup_tmp

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
logger = logging.getLogger("kiksma")


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    job_manager.start(settings.workers)
    recovered = job_manager.recover_on_startup()
    logger.info("Startup complete. Jobs recovered: %d", recovered)
    cleanup_task = asyncio.create_task(_cleanup_loop())
    yield
    cleanup_task.cancel()
    await job_manager.shutdown()
    logger.info("Shutdown complete")


async def _cleanup_loop():
    while True:
        await asyncio.sleep(3600)
        removed = cleanup_tmp(settings.tmp_dir, max_age_hours=24)
        if removed:
            logger.info("Temp cleanup removed %d files", removed)


app = FastAPI(
    title=APP_NAME,
    version=APP_VERSION,
    description=(
        "Khmer AI Video Translator & Story Recap backend. "
        "REST + WebSocket API for the Flutter mobile app."
    ),
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
app.add_middleware(GZipMiddleware, minimum_size=1024)
install_error_handlers(app)

API_MODULES = [
    auth.router, projects.router, translation.router, voices.router,
    speakers.router, subtitles.router, recap.router, jobs.router,
    settings_routes.router, providers.router, history.router,
]
for m in API_MODULES:
    app.include_router(m)


@app.get("/health")
async def health():
    return JSONResponse({"ok": True, "app": APP_NAME, "version": APP_VERSION})


@app.get("/")
async def root():
    return {"app": APP_NAME, "docs": "/docs", "health": "/health"}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("app.main:app", host=settings.host, port=settings.port, reload=False)
