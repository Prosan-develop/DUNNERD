"""Speaker diarization.

Two real strategies:
1. Pyannote.audio (best quality) — used automatically when HF_TOKEN is configured
   and pyannote.audio is installed.
2. Built-in fallback: pause-aware turn segmentation + pitch (F0) clustering with
   numpy autocorrelation. Deterministic, dependency-light, clearly marked with
   lower confidence so the app can ask the user to review uncertain speakers.
"""
from __future__ import annotations

import asyncio
import logging
import wave
from pathlib import Path

import numpy as np

logger = logging.getLogger("kiksma.diarize")


# ---------------- strategy 1: pyannote ----------------
async def diarize_pyannote(wav_path: Path, hf_token: str) -> list[dict] | None:
    if not hf_token:
        return None
    try:
        from pyannote.audio import Pipeline
    except ImportError:
        logger.info("pyannote.audio not installed; using fallback diarization")
        return None

    def _run() -> list[dict]:
        pipeline = Pipeline.from_pretrained(
            "pyannote/speaker-diarization-3.1", use_auth_token=hf_token
        )
        diarization = pipeline(str(wav_path))
        turns = []
        for turn, _, speaker in diarization.itertracks(yield_label=True):
            turns.append({
                "start": round(turn.start, 3),
                "end": round(turn.end, 3),
                "speaker": speaker,  # SPEAKER_00 ...
            })
        return turns

    try:
        return await asyncio.to_thread(_run)
    except Exception as e:
        logger.warning("Pyannote diarization failed (%s); using fallback", e)
        return None


# ---------------- strategy 2: pitch clustering fallback ----------------
def _read_wav_mono(path: Path, max_seconds: float = 600) -> tuple[np.ndarray, int]:
    with wave.open(str(path), "rb") as w:
        sr = w.getframerate()
        n = min(w.getnframes(), int(sr * max_seconds))
        data = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32)
        if w.getnchannels() > 1:
            data = data[:: w.getnchannels()]
    return data / 32768.0, sr


def _estimate_f0(frame: np.ndarray, sr: int, fmin: int = 70, fmax: int = 350) -> float:
    """Autocorrelation pitch estimate for one voiced frame."""
    frame = frame - frame.mean()
    if np.sqrt((frame**2).mean()) < 1e-4:
        return 0.0
    corr = np.correlate(frame, frame, mode="full")[len(frame) - 1:]
    lag_min, lag_max = int(sr / fmax), int(sr / fmin)
    if lag_max >= len(corr):
        lag_max = len(corr) - 1
    if lag_min >= lag_max:
        return 0.0
    seg = corr[lag_min:lag_max]
    peak = int(np.argmax(seg)) + lag_min
    if corr[peak] <= 0:
        return 0.0
    return sr / peak


def _segment_f0(wav: Path, start: float, end: float, sr_hint: int | None = None) -> float:
    """Median F0 over the voiced frames of [start,end) seconds."""
    data, sr = _read_wav_mono(wav)
    a, b = int(start * sr), int(end * sr)
    frame = max(a, 0)
    hop = int(0.04 * sr)
    win = int(0.06 * sr)
    f0s = []
    while frame + win < min(b, len(data)):
        f0 = _estimate_f0(data[frame:frame + win], sr)
        if f0 > 0:
            f0s.append(f0)
        frame += hop
    if not f0s:
        return 0.0
    return float(np.median(f0s))


async def diarize_fallback(
    wav_path: Path,
    segments: list[dict],
    max_speakers: int = 4,
    pause_threshold: float = 0.7,
) -> list[dict]:
    """Turn-based diarization: cluster segments by median pitch into up to N speakers.

    Returns turns aligned to whisper segments with 'speaker' labels and confidence.
    """
    def _run() -> list[dict]:
        turns: list[dict] = []
        for seg in segments:
            f0 = _segment_f0(wav_path, seg["start"], seg["end"])
            turns.append({"start": seg["start"], "end": seg["end"], "f0": f0,
                          "text": seg.get("text", ""), "whisper_idx": seg.get("_i", -1)})

        # form turn groups split on pauses
        groups: list[list[dict]] = []
        cur: list[dict] = []
        for t in turns:
            if cur and t["start"] - cur[-1]["end"] > pause_threshold:
                groups.append(cur)
                cur = [t]
            else:
                cur.append(t)
        if cur:
            groups.append(cur)

        # pitch clustering: median f0 of each group → simple 1D k-means (2 clusters by default)
        group_f0 = []
        for g in groups:
            f0s = [t["f0"] for t in g if t["f0"] > 0]
            group_f0.append(float(np.median(f0s)) if f0s else 0.0)

        voiced = [f for f in group_f0 if f > 0]
        n_clusters = min(max_speakers, 2 if len(voiced) < 6 else 3)
        centroids = (
            [np.percentile(voiced, 30), np.percentile(voiced, 75)][:n_clusters]
            if voiced else [0.0]
        )
        labels: list[int] = []
        for f in group_f0:
            if f <= 0:
                labels.append(0)
                continue
            labels.append(int(np.argmin([abs(f - c) for c in centroids])))

        out: list[dict] = []
        for gi, g in enumerate(groups):
            speaker = f"Speaker {labels[gi] + 1}"
            spread = [t["f0"] for t in g if t["f0"] > 0]
            confident = len(spread) >= 2 and (max(spread) - min(spread)) < 60
            for t in g:
                out.append({
                    "start": t["start"], "end": t["end"], "speaker": speaker,
                    "whisper_idx": t["whisper_idx"],
                    "confidence": 0.75 if confident else 0.45,
                })
        return out

    return await asyncio.to_thread(_run)


async def diarize(
    wav_path: Path,
    segments: list[dict],
    hf_token: str = "",
    fallback_max_speakers: int = 4,
) -> tuple[list[dict], str]:
    """Returns (turns, method). Turns: {start,end,speaker,confidence,whisper_idx?}."""
    if hf_token:
        turns = await diarize_pyannote(wav_path, hf_token)
        if turns:
            turns.sort(key=lambda t: t["start"])
            return turns, "pyannote"
    turns = await diarize_fallback(wav_path, segments, max_speakers=fallback_max_speakers)
    return turns, "pitch-fallback"
