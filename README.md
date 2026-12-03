# KIKSMA AI VIDEO STUDIO

**Khmer AI Video Translator & Story Recap** — a production-grade mobile application (Android) plus processing backend that dubs videos into Khmer, generates story recaps, and produces professional subtitles.

Inspired by SR DUBBER PRO v1.2.0, rebuilt from scratch with a clean architecture and **real** AI services — no mocked pipelines.

## Architecture

```
┌─────────────────────┐        HTTPS/REST + WebSocket        ┌──────────────────────────┐
│  Flutter Android App │  ─────────────────────────────────▶  │  FastAPI Backend          │
│  (Riverpod, Dio)     │   upload video / track jobs          │  Job queue + pipelines    │
└─────────────────────┘                                       └────────────┬─────────────┘
                                                                             │
                             ┌───────────────┬───────────────┬───────────────┤
                             ▼               ▼               ▼               ▼
                        FFmpeg 7        Faster-Whisper   Gemini API      Khmer TTS
                        audio/render    transcription    translation     Edge-TTS (km-KH)
                                                                         Google Cloud TTS (km-KH)
```

- **Mobile**: Flutter + Dart + Material 3 + Riverpod, midnight-blue dark UI, Khmer Unicode fonts.
- **Backend**: Python 3.11+ / FastAPI / SQLAlchemy / SQLite, resumable uploads, WebSocket progress, background job workers.
- **AI**: Faster-Whisper speech recognition + language detection, Gemini translation (5 translation modes, auto model switch on rate limits), speaker diarization (Pyannote or built-in pitch-clustering fallback), pluggable Khmer TTS (Edge-TTS default — real `km-KH` neural voices; Google Cloud TTS optional).
- **Media**: FFmpeg for extraction, stem separation, audio mixing, subtitle burning and final render (480p → 4K, H.264/H.265, AAC).

## Repository layout

```
kiksma-ai-video-studio/
├── mobile/            Flutter app (Android APK target)
├── backend/           FastAPI processing server
├── docs/              Installation, API docs, build & user guides
└── .github/workflows  CI that builds the release APK
```

## Quick start

### Backend

```bash
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env                 # add your GEMINI_API_KEY
uvicorn app.main:app --reload --port 8000
```

Open http://localhost:8000/docs for the interactive API. Full guide: `docs/INSTALLATION.md`.

### Mobile

```bash
cd mobile
flutter pub get
flutter run                # set backend URL in Settings → Backend Connection
```

Release APK (also built automatically by CI): `docs/BUILD_APK.md`.

## Feature map (all functional, wired end-to-end)

| Area | What works |
| --- | --- |
| Video queue | Import single/multiple videos, reorder, pause/resume/cancel/retry, live per-stage progress |
| Translation engine | Extract → detect language → transcribe → diarize → translate (Gemini) → Khmer TTS → sync → mix → render → MP4+SRT |
| Story recap | Character/event/chronology analysis grounded in the transcript, Khmer narration, recap video assembly, 4 styles × 4 lengths |
| Subtitle studio | Editor, timeline adjust, merge/split, preview, export SRT/VTT/ASS/TXT, full styling |
| Voice studio | Real Khmer voices (male/female), speed/pitch/volume, per-speaker character assignment, WAV/MP3 export |
| Rendering | 480p→4K, aspect presets, H.264/H.265, hardware encoder auto-detect, voice/music volume mix |
| Output | `KIKSMA_OUTPUT/<Title>/` with dubbed MP4, subtitles, voice WAV, recap files, settings JSON, logs |
| API center | Add/test/delete keys (encrypted at rest), provider status, rate-limit handling |
| Settings | Full SR-DUBBER-style engine config: translator, whisper, quality, TTS, timing, stems |

## Security notes

- API keys are never hardcoded: backend stores them **Fernet-encrypted** in its database and only exposes masked values.
- Secrets are read from environment variables; `.env` is git-ignored.
- HTTPS is enforced in the deployed configuration; see `docs/DEPLOYMENT.md`.

## License

Private project. All rights reserved.
