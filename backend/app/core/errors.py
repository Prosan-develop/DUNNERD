"""Uniform API error handling."""
from __future__ import annotations

import logging

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

logger = logging.getLogger("kiksma.errors")


class KiksmaError(Exception):
    """Domain error with a safe, user-presentable message."""

    def __init__(self, message: str, status_code: int = 400, detail: str | None = None):
        super().__init__(message)
        self.message = message
        self.status_code = status_code
        self.detail = detail


class NotFoundError(KiksmaError):
    def __init__(self, what: str):
        super().__init__(f"{what} not found", status_code=status.HTTP_404_NOT_FOUND)


class JobCancelledError(Exception):
    """Raised by pipelines between stages when the user cancels a job."""
    def __init__(self, job_id: int | None = None):
        super().__init__(f"Job {job_id or ''} cancelled by user".strip())
        self.job_id = job_id


class PipelineError(KiksmaError):
    def __init__(self, stage: str, message: str):
        super().__init__(f"Pipeline failed at stage '{stage}': {message}", status_code=500)


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(KiksmaError)
    async def kiksma_error_handler(_: Request, exc: KiksmaError):
        return JSONResponse(
            status_code=exc.status_code,
            content={"ok": False, "error": exc.message, "detail": exc.detail},
        )

    @app.exception_handler(RequestValidationError)
    async def validation_handler(_: Request, exc: RequestValidationError):
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content={"ok": False, "error": "Invalid request", "detail": exc.errors()},
        )

    @app.exception_handler(Exception)
    async def unhandled_handler(_: Request, exc: Exception):
        # Never leak stack traces or secrets to clients.
        logger.exception("Unhandled server error")
        return JSONResponse(
            status_code=500,
            content={"ok": False, "error": "Internal server error"},
        )
