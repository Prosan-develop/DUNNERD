"""Sample-accurate audio assembly with numpy: place TTS segments on the timeline,
mix with background, export WAV. No pydub dependency, exact offsets.
"""
from __future__ import annotations

import subprocess
import tempfile
from pathlib import Path

import numpy as np

from app.utils.ffmpeg import FFmpegError, encode_segment_to_wav, run

SR = 48000


def decode_to_f32(path: Path, sr: int = SR) -> np.ndarray:
    """Decode any audio file to mono float32 PCM at `sr` via ffmpeg."""
    cmd = [
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
        "-i", str(path), "-vn", "-ac", "1", "-ar", str(sr),
        "-f", "f32le", "-",
    ]
    proc = subprocess.run(cmd, capture_output=True, timeout=600)
    if proc.returncode != 0:
        raise FFmpegError(proc.stderr.decode()[-500:] or "decode failed")
    data = np.frombuffer(proc.stdout, dtype=np.float32).copy()
    return data


def place_segment(buf: np.ndarray, seg_pcm: np.ndarray, offset_s: float) -> tuple[int, int]:
    """Overlay seg_pcm into buf at offset; returns (start_sample, end_sample_clamped).
    Audio that runs past the buffer end is trimmed (report via end_sample)."""
    start = int(offset_s * SR)
    if start >= len(buf):
        return start, start  # beyond timeline: skipped
    end = min(start + len(seg_pcm), len(buf))
    n = end - start
    if n <= 0:
        return start, start
    buf[start:end] += seg_pcm[:n]
    return start, end


def build_timeline(
    total_seconds: float,
    segments: list[dict],
    seg_dir: Path,
    speed: float = 1.0,
    extend_when_needed: bool = True,
    progress_cb=None,
) -> tuple[np.ndarray, list[dict]]:
    """Mix per-segment voice files onto one timeline.

    segments: [{start_ms, end_ms, audio_path, ...}]
    - extend_when_needed: allow audio to spill past its slot (prevents rushed speech)
      unless it would collide with the next segment.
    Returns (mixed_buffer, placed list with actual_start_ms/actual_end_ms).
    """
    total_samples = int(total_seconds * SR) + SR  # 1s headroom
    buf = np.zeros(total_samples, dtype=np.float32)
    placed: list[dict] = []
    segs = sorted(segments, key=lambda s: s["start_ms"])

    with tempfile.TemporaryDirectory(dir=str(seg_dir.parent)) as td:
        for i, seg in enumerate(segs):
            src = Path(seg["audio_path"])
            if not src.exists():
                continue
            wav = Path(td) / f"seg_{i}.wav"
            encode_segment_to_wav(src, wav, sr=SR)
            pcm = decode_to_f32(wav, sr=SR)
            if speed != 1.0:
                adjusted = Path(td) / f"seg_{i}_t.wav"
                run(["-i", str(wav), "-filter:a", f"atempo={max(0.5, min(2.0, speed)):.4f}", str(adjusted)])
                pcm = decode_to_f32(adjusted, sr=SR)

            slot_start = seg["start_ms"] / 1000.0
            slot_end = seg["end_ms"] / 1000.0
            natural_end = slot_start + len(pcm) / SR

            # collision boundary: the next segment's voice must not be overlapped
            next_start = segs[i + 1]["start_ms"] / 1000.0 if i + 1 < len(segs) else float("inf")

            if natural_end > slot_end:
                if extend_when_needed and natural_end <= next_start:
                    pass  # spills into silence: keep the natural pace (no rushed lines)
                else:
                    # hard fit: compress into the room that exists up to the next voice
                    # (fix rushed lines OFF: fit the slot; ON: fit up to the collision)
                    allowed = max(0.2, (next_start if extend_when_needed else slot_end) - slot_start)
                    need = len(pcm) / SR
                    if need > allowed:
                        factor = need / allowed
                        tmp = Path(td) / f"seg_{i}_fit.wav"
                        run(["-i", str(wav), "-filter:a", f"atempo={min(2.0, factor):.4f}", str(tmp)])
                        pcm = decode_to_f32(tmp, sr=SR)

            s, e = place_segment(buf, pcm, slot_start)
            placed.append({
                **seg,
                "actual_start_ms": int(s / SR * 1000),
                "actual_end_ms": int(e / SR * 1000),
            })
            if progress_cb:
                progress_cb(i + 1, len(segs))

    return buf, placed


def save_wav_f32(buf: np.ndarray, out_path: Path, sr: int = SR) -> Path:
    """Export float32 buffer to WAV via ffmpeg (pcm_s16le)."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    raw = out_path.with_suffix(".f32")
    raw.write_bytes(buf.astype(np.float32).tobytes())
    run(["-f", "f32le", "-ar", str(sr), "-ac", "1", "-i", str(raw), str(out_path)])
    raw.unlink(missing_ok=True)
    return out_path


def mix_tracks(
    voice_wav: Path, background: Path | None, out_path: Path,
    voice_volume: float = 1.0, bg_volume: float = 0.35,
) -> Path:
    """Final mix: dubbed voice over background music/stems at static volumes."""
    voice = decode_to_f32(voice_wav)
    if voice_volume != 1.0:
        voice = voice * voice_volume
    if background is None or not Path(background).exists():
        return save_wav_f32(np.clip(voice, -1.0, 1.0), out_path)
    bg = decode_to_f32(background)
    if len(bg) < len(voice):
        # loop-pad background to voice length
        reps = int(np.ceil(len(voice) / len(bg)))
        bg = np.tile(bg, reps)
    bg = bg[: len(voice)] * bg_volume
    mixed = np.clip(voice + bg, -1.0, 1.0)
    return save_wav_f32(mixed, out_path)


def fade_out(buf: np.ndarray, ms: int = 800, sr: int = SR) -> np.ndarray:
    n = int(ms / 1000 * sr)
    if n <= 0 or n >= len(buf):
        return buf
    buf[-n:] = buf[-n:] * np.linspace(1, 0, n, dtype=np.float32)
    return buf
