"""AI Story Recap service (Phase 8).

Pipeline: transcript digest → Gemini analysis (characters/events/chronology/highlights)
→ recap script paragraphs (grounded; no invented events) → narrator TTS →
highlight-clip selection → concat + narration mix → recap video + script txt.
"""
from __future__ import annotations

import asyncio
import json
import logging
from pathlib import Path

from app.ai.gemini_client import MODEL_PRESETS, GeminiClient
from app.ai.prompts import recap_analysis_prompt, recap_script_prompt
from app.services import audio as audio_svc
from app.services.tts_service import resolve_voice, synthesize_segment
from app.utils.ffmpeg import concat_clips, extract_audio_wav, media_info, set_volume
from app.utils.subtitles import Segment
from app.utils.text import dedupe_repetition

logger = logging.getLogger("kiksma.recap")

LENGTH_SECONDS = {"short": 60, "medium": 180, "long": 360}


def build_digest(segments: list[dict], max_chars: int = 14000) -> str:
    lines = []
    for s in segments:
        lines.append(f"[{s['start']:8.1f}s - {s['end']:8.1f}s] {s['text']}")
    return dedupe_repetition("\n".join(lines))[:max_chars]


async def analyze_story(client: GeminiClient, transcript_digest: str, source_lang: str) -> dict:
    prompt = recap_analysis_prompt(transcript_digest, source_lang)
    ok = await client.generate_json(prompt, models=MODEL_PRESETS["high"], temperature=0.3)
    analysis = ok.value
    if not isinstance(analysis, dict):
        raise RuntimeError("Story analysis returned unexpected shape")
    return analysis


async def write_recap_script(
    client: GeminiClient,
    analysis: dict,
    transcript_digest: str,
    target_lang: str,
    style: str,
    length: str,
) -> list[dict]:
    prompt = recap_script_prompt(
        json.dumps(analysis, ensure_ascii=False), transcript_digest,
        target_lang, style, length,
    )
    ok = await client.generate_json(prompt, models=MODEL_PRESETS["high"], temperature=0.6)
    script = ok.value
    if isinstance(script, dict):
        paragraphs = script.get("paragraphs", [])
    elif isinstance(script, list):
        paragraphs = script
    else:
        raise RuntimeError("Recap script returned unexpected shape")

    clean: list[dict] = []
    for p in paragraphs:
        if isinstance(p, dict) and p.get("text"):
            clean.append({
                "text": str(p["text"]).strip(),
                "clip": p.get("clip") if isinstance(p.get("clip"), dict) else None,
            })
    if not clean:
        raise RuntimeError("Recap script was empty")
    return clean


def select_clips(paragraphs: list[dict], highlights: list[dict], duration_s: float) -> list[tuple[float, float]]:
    """Pick video windows for each paragraph: paragraph.clip → highlights → fallback.
    Never invent timestamps beyond the video duration."""
    out: list[tuple[float, float]] = []
    hl = sorted(highlights, key=lambda h: float(h.get("start_s", 0)))
    for i, p in enumerate(paragraphs):
        window = None
        clip = p.get("clip") or {}
        try:
            s, e = float(clip.get("start_s", -1)), float(clip.get("end_s", -1))
            if 0 <= s < e <= duration_s:
                window = (s, min(e, duration_s))
        except (TypeError, ValueError):
            pass
        if window is None and i < len(hl):
            try:
                s, e = float(hl[i]["start_s"]), float(hl[i]["end_s"])
                if 0 <= s < e <= duration_s:
                    window = (s, min(e, duration_s))
            except (TypeError, ValueError, KeyError):
                pass
        if window is None:
            # spread fallback windows evenly across the video
            step = max(30.0, duration_s / max(1, len(paragraphs)))
            s = min(i * step, max(0.0, duration_s - 15))
            window = (s, min(s + 15, duration_s))
        out.append(window)
    return out


async def extract_clips(video: Path, windows: list[tuple[float, float]], tmp: Path) -> list[Path]:
    clips: list[Path] = []
    for i, (s, e) in enumerate(windows):
        clip = tmp / f"clip_{i:03d}.mp4"
        from app.utils.ffmpeg import run
        await asyncio.to_thread(
            run,
            ["-ss", f"{max(0, s):.2f}", "-to", f"{max(0.1, e - s):.2f}", "-i", str(video),
             "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
             "-c:a", "aac", "-b:a", "160k", "-avoid_negative_ts", "make_zero", str(clip)],
        )
        if clip.exists() and clip.stat().st_size > 0:
            clips.append(clip)
    if not clips:
        raise RuntimeError("No recap clips could be extracted from the source video")
    return clips


async def generate_narration(
    paragraphs: list[dict],
    voice_id: str,
    gender: str,
    speed: float,
    work_dir: Path,
    progress_cb=None,
) -> tuple[Path, float]:
    """Narrate the recap script with a real Khmer voice; returns (wav, duration_s)."""
    voice = resolve_voice(voice_id, gender)
    seg_files: list[Path] = []
    for i, p in enumerate(paragraphs):
        out = work_dir / f"narration_{i:03d}.mp3"
        await synthesize_segment(p["text"], voice, out, speed=speed)
        seg_files.append(out)
        if progress_cb:
            await progress_cb(i + 1, len(paragraphs))

    # decode all narration segments to pcm and concat with small gaps
    from app.utils.ffmpeg import encode_segment_to_wav
    silence_gap = 0.45
    buf_parts: list = []
    total_len = 0
    for f in seg_files:
        wav = work_dir / (f.stem + ".wav")
        encode_segment_to_wav(f, wav, sr=audio_svc.SR)
        pcm = audio_svc.decode_to_f32(wav, audio_svc.SR)
        buf_parts.append(pcm)
        gap = audio_svc.np.zeros(int(silence_gap * audio_svc.SR), dtype=audio_svc.np.float32)
        buf_parts.append(gap)
    full = audio_svc.np.concatenate([b for b in buf_parts if len(b)])
    out_wav = work_dir / "narration_full.wav"
    audio_svc.save_wav_f32(full, out_wav, audio_svc.SR)
    return out_wav, len(full) / audio_svc.SR


async def assemble_recap_video(
    clips: list[Path], narration_wav: Path, out_path: Path, tmp: Path
) -> Path:
    """Concat highlight clips, then overlay narration audio (music bed kept at low vol)."""
    joined = tmp / "recap_joined.mp4"
    await asyncio.to_thread(concat_clips, clips, joined, True)
    info = media_info(joined)
    narr = audio_svc.decode_to_f32(narration_wav, audio_svc.SR)
    target_len = int(info["duration_s"] * audio_svc.SR)
    if len(narr) > target_len:
        narr = narr[:target_len]
    else:
        narr = audio_svc.np.pad(narr, (0, target_len - len(narr)))
    narr = audio_svc.fade_out(narr, 1200)
    mixed = tmp / "recap_mix.wav"
    # keep the clips' own audio quietly under narration
    from app.utils.ffmpeg import encode_segment_to_wav
    clip_audio_wav = tmp / "clip_audio.wav"
    import subprocess
    from app.utils.ffmpeg import FFmpeg, run as ff_run  # noqa
    subprocess.run(
        [FFmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", str(joined),
         "-vn", "-acodec", "pcm_s16le", "-ar", str(audio_svc.SR), "-ac", "1", str(clip_audio_wav)],
        capture_output=True, timeout=1800,
    )
    if clip_audio_wav.exists():
        bed = audio_svc.decode_to_f32(clip_audio_wav, audio_svc.SR)[:target_len]
        audio_svc.save_wav_f32(audio_svc.np.clip(narr + bed * 0.18, -1, 1), mixed)
    else:
        audio_svc.save_wav_f32(narr, mixed)

    await asyncio.to_thread(
        run,
        ["-i", str(joined), "-i", str(mixed),
         "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
         "-shortest", str(out_path)],
    )
    return out_path


def recap_script_text(paragraphs: list[dict]) -> str:
    return "\n\n".join(p["text"] for p in paragraphs)
