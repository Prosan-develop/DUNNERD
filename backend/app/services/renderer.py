"""Final renderer (Phase 10): mux video + mixed audio + optional burned subtitles."""
from __future__ import annotations

import asyncio
import logging
from pathlib import Path

from app.utils.ffmpeg import pick_encoder, run

logger = logging.getLogger("kiksma.render")

RESOLUTIONS = {
    "480p": (854, 480), "720p": (1280, 720), "1080p": (1920, 1080),
    "2k": (2560, 1440), "4k": (3840, 2160), "original": (0, 0),
}
ASPECTS = {"original": None, "16:9": (16, 9), "9:16": (9, 16), "1:1": (1, 1)}


def build_scale_filter(res: str, aspect: str, src_w: int, src_h: int) -> str:
    tw, th = RESOLUTIONS.get(res, (0, 0))
    if aspect in ASPECTS and ASPECTS[aspect]:
        aw, ah = ASPECTS[aspect]
        # crop-to-aspect then scale
        src_ratio = src_w / max(1, src_h)
        target_ratio = aw / ah
        if src_ratio > target_ratio:  # too wide → crop width
            crop_w = int(src_h * target_ratio)
            crop = f"crop={crop_w - crop_w % 2}:{src_h - src_h % 2}"
        else:
            crop_h = int(src_w / target_ratio)
            crop = f"crop={src_w - src_w % 2}:{crop_h - crop_h % 2}"
        if tw:
            return f"{crop},scale={tw}:{th}"
        return crop
    if tw:
        # keep aspect, fit inside target box
        return f"scale={tw}:{th}:force_original_aspect_ratio=decrease,pad={tw}:{th}:(ow-iw)/2:(oh-ih)/2"
    return "null"


async def render_video(
    video_path: Path,
    audio_path: Path,
    out_path: Path,
    resolution: str = "original",
    aspect: str = "original",
    encoder_pref: str = "cpu",
    codec: str = "h264",          # h264 | h265
    subtitles_ass: Path | None = None,
    progress_cb=None,
) -> Path:
    """Render the final MP4. Real ffmpeg pipeline; hardware auto-detect when requested."""
    info_probe = await asyncio.to_thread(_probe, video_path)
    vf = build_scale_filter(resolution, aspect, info_probe.get("width") or 1920, info_probe.get("height") or 1080)

    enc = pick_encoder(prefer_hw=(encoder_pref == "hardware"))
    vcodec = enc["video"] if codec == "h264" else ("hevc_nvenc" if enc["hw"] == "cuda" else "libx265")
    crf = "23" if codec == "h264" else "26"

    args: list[str] = ["-i", str(video_path), "-i", str(audio_path)]
    filters = []
    if vf != "null":
        filters.append(vf)
    if subtitles_ass is not None:
        # fontsdir lets libass find the bundled Khmer font
        fonts_dir = subtitles_ass.parent.parent / "fonts"
        sub_arg = str(subtitles_ass).replace("\\", "/").replace(":", "\\:")
        filters.append(f"subtitles='{sub_arg}':fontsdir='{str(fonts_dir).replace(':', '\\:')}'")
    if filters:
        args += ["-vf", ",".join(filters)]
    args += [
        "-map", "0:v:0", "-map", "1:a:0",
        "-c:v", vcodec, "-preset", "veryfast", "-crf", crf,
        "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
        "-movflags", "+faststart",
        "-shortest",
        str(out_path),
    ]
    out_path.parent.mkdir(parents=True, exist_ok=True)

    def _render():
        import subprocess
        from app.utils.ffmpeg import FFMPEG
        proc = subprocess.run(
            [FFMPEG, "-hide_banner", "-loglevel", "warning", "-y", *args],
            capture_output=True, text=True, timeout=60 * 60 * 6,
        )
        if proc.returncode != 0:
            raise RuntimeError(proc.stderr[-1500:] or "Render failed")
        return proc

    proc = await asyncio.to_thread(_render)
    logger.info("Rendered %s with encoder %s", out_path.name, enc["label"])
    if progress_cb:
        await progress_cb(100.0, enc["label"])
    return out_path


def _probe(path: Path) -> dict:
    try:
        from app.utils.ffmpeg import media_info
        return media_info(path)
    except Exception:
        return {"width": 1920, "height": 1080}
