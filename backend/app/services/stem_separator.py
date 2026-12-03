"""Stem separation (Phase 5): Demucs when installed, ffmpeg center-channel fallback.

Honest capability notes surfaced through `method` in the result.
"""
from __future__ import annotations

import asyncio
import logging
from pathlib import Path

from app.utils.ffmpeg import run

logger = logging.getLogger("kiksma.stems")

STEMS = ["vocals", "drums", "bass", "other"]


async def separate_with_demucs(audio_path: Path, out_dir: Path, model: str = "htdemucs") -> dict:
    """Full AI separation. Requires: pip install demucs torch."""
    def _run() -> dict:
        import shutil
        if shutil.which("demucs") is None:
            raise RuntimeError("demucs CLI not installed")
        out_dir.mkdir(parents=True, exist_ok=True)
        proc = run([
            "--two-stems", "vocals", "-n", model,
            "-o", str(out_dir), str(audio_path),
        ])
        # demucs writes <out_dir>/model/<track>/vocals.wav & no_vocals.wav
        produced = list(out_dir.rglob("*.wav"))
        return {"method": "demucs", "files": [str(p) for p in produced], "log": proc[-300:]}
    try:
        return await asyncio.to_thread(_run)
    except Exception as e:
        logger.warning("Demucs unavailable (%s); falling back to ffmpeg filters", e)
        return await separate_with_ffmpeg(audio_path, out_dir)


async def separate_with_ffmpeg(audio_path: Path, out_dir: Path) -> dict:
    """Center-channel vocal isolation + residual 'background' (drums/bass/other combined).

    This is a fast DSP approximation (mid/side), NOT full AI separation; the result
    reports method='ffmpeg-mid-side' so the UI can show it honestly.
    """
    def _run() -> dict:
        out_dir.mkdir(parents=True, exist_ok=True)
        vocals = out_dir / "vocals.wav"
        bg = out_dir / "background.wav"
        # mid/side approximation: vocals ≈ mid (L+R)/2, background ≈ side (L−R)/2
        run([
            "-i", str(audio_path), "-af",
            "pan=stereo|c0=0.5*c0+0.5*c1|c1=0.5*c0+0.5*c1", "-vn", str(vocals),
        ])
        run([
            "-i", str(audio_path), "-af",
            "pan=stereo|c0=0.5*c0-0.5*c1|c1=0.5*c1-0.5*c0", "-vn", str(bg),
        ])
        return {"method": "ffmpeg-mid-side", "files": [str(vocals), str(bg)]}
    return await asyncio.to_thread(_run)


async def separate(audio_path: Path, out_dir: Path, use_gpu: bool = False) -> dict:
    try:
        return await separate_with_demucs(audio_path, out_dir)
    except Exception as e:
        logger.info("Stem separation fallback engaged: %s", e)
        return await separate_with_ffmpeg(audio_path, out_dir)
