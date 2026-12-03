"""Project storage: KIKSMA_OUTPUT/<Safe Title>/ layout (Phase 11)."""
from __future__ import annotations

import logging
from pathlib import Path

from app.core.config import settings
from app.utils.files import safe_name, unique_path

logger = logging.getLogger("kiksma.storage")


def project_dir(project_name: str, project_id: int) -> Path:
    """KIKSMA_OUTPUT/<Safe_Title>/ — id-suffixed only when the name is already taken."""
    base = settings.output_dir / safe_name(project_name, f"Project_{project_id}")
    if base.exists() and _is_other_project(base, project_id):
        base = settings.output_dir / safe_name(f"{project_name} ({project_id})")
    base.mkdir(parents=True, exist_ok=True)
    return base


def _is_other_project(path: Path, project_id: int) -> bool:
    marker = path / ".project_id"
    if marker.exists():
        try:
            return marker.read_text().strip() != str(project_id)
        except OSError:
            return True
    # empty pre-existing folder: claim it
    return any(path.iterdir())


def claim_dir(path: Path, project_id: int) -> None:
    try:
        (path / ".project_id").write_text(str(project_id), encoding="utf-8")
    except OSError:
        pass


def work_dir(project_id: int, job_id: int | None = None) -> Path:
    """Intermediate artifacts (checkpoints) under data/work/<pid>[/jid]."""
    p = settings.data_dir / "work" / str(project_id)
    if job_id:
        p = p / str(job_id)
    p.mkdir(parents=True, exist_ok=True)
    return p


def project_output_file(project_dir_path: Path, filename: str) -> Path:
    """Output file inside the project folder; never overwrites existing artifacts."""
    return unique_path(project_dir_path, Path(filename).stem, Path(filename).suffix)


STANDARD_OUTPUTS = {
    "original": "Original_Video.mp4",
    "dubbed": "Khmer_Dubbed.mp4",
    "subtitles": "Khmer_Subtitles.srt",
    "voice": "Khmer_Voice.wav",
    "recap_video": "Story_Recap.mp4",
    "recap_script": "Story_Recap_Script.txt",
    "settings": "Project_Settings.json",
    "log": "Processing_Log.txt",
}
