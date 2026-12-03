# Installation Guide — KIKSMA AI VIDEO STUDIO

Complete setup for the two components of KIKSMA AI VIDEO STUDIO:

| Component | Stack | Location |
| --- | --- | --- |
| **Backend** | Python 3.11+/3.12, FastAPI, SQLAlchemy (SQLite), FFmpeg, Faster-Whisper, Gemini, Edge-TTS | `backend/` |
| **Mobile app** | Flutter (Android), Riverpod, Dio | `mobile/` |

The Flutter app is a client: it uploads videos, tracks jobs over WebSocket, and manages projects. All AI/media processing happens in the backend.

---

## 1. Prerequisites

| Requirement | Version | Notes |
| --- | --- | --- |
| Python | **3.11 or 3.12** | Tested on 3.12 (CI uses `python-version: "3.12"`). |
| FFmpeg | **7.x** (6.x works) | Must be on `PATH` (`ffmpeg -version`). Used for audio extraction, mixing, subtitle burning, and final render. |
| NVIDIA GPU | optional | Faster Whisper + Demucs benefit from CUDA. Not required — defaults are CPU (`int8`). |
| Flutter SDK | **3.24.x** | CI pins `3.24.5` (stable channel). |
| Android SDK | **API 34** | `compileSdk = 34`, `targetSdk = 34`, `minSdk = 24`. |
| JDK | **17** | `app/build.gradle` enforces `JavaVersion.VERSION_17`. |
| Gemini API key | — | Free tier works: https://aistudio.google.com/apikey. Only needed for translation/recap. |

**Disk space guidance** (base install, no optional extras):

| What | Where | Sizing hint |
| --- | --- | --- |
| Python packages + Whisper cache | `.venv/`, `~/.cache/huggingface` | ≥ 5 GB free |
| Uploaded videos | `data/uploads/` | Worst case ≈ `KIKSMA_MAX_UPLOAD_GB` × concurrent uploads |
| Working files per job | `data/work/<pid>/<jid>/` | Extracted WAV + TTS segments + stems ≈ 1–3× the source audio |
| Final deliverables | `KIKSMA_OUTPUT/` | Roughly source size per dub (plus re-renders, which are never overwritten) |

---

## 2. Backend installation

### 2.1 Create the environment

```bash
cd backend
python -m venv .venv
source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

`requirements.txt` installs the core stack: `fastapi`, `uvicorn[standard]`, `pydantic-settings`, `sqlalchemy`, `python-multipart`, `PyJWT`, `cryptography`, `numpy`, `httpx`, `websockets`, plus the AI services `edge-tts`, `faster-whisper`, and `google-generativeai`.

### 2.2 Configure `.env`

```bash
cp .env.example .env
```

Edit `.env` — every variable is explained below. Core variables are loaded by `app/core/config.py` with the `KIKSMA_` prefix; the three AI-key variables are accepted **with or without** the prefix (`GEMINI_API_KEY` and `KIKSMA_GEMINI_API_KEY` both work):

| Variable | Default | Purpose |
| --- | --- | --- |
| `KIKSMA_SECRET_KEY` | `change-me-to-a-long-random-string` | Signs JWTs **and** derives the Fernet key that encrypts provider API keys at rest. **Must be changed** in any shared deployment (see Security in `DEPLOYMENT.md`). |
| `KIKSMA_HOST` | `0.0.0.0` | Bind address for `python -m app.main`. |
| `KIKSMA_PORT` | `8000` | Port for `python -m app.main`. |
| `KIKSMA_DATA_DIR` | `<backend>/data` (absolute, independent of working directory) | SQLite DB (`kiksma.db`), uploads (`data/uploads`), temp files (`data/tmp`), and pipeline checkpoints (`data/work/<pid>/<jid>`). |
| `KIKSMA_OUTPUT_DIR` | `<backend>/KIKSMA_OUTPUT` (absolute) | Root of the final deliverables tree (`KIKSMA_OUTPUT/<Project>/...`). |
| `KIKSMA_MAX_UPLOAD_GB` | `8` | Hard upload cap; `validate_upload()` rejects larger files with HTTP 413. Applies to both simple and chunked uploads. |
| `KIKSMA_WORKERS` | `2` | Number of concurrent job workers in the in-process job queue. |
| `KIKSMA_CORS_ORIGINS` | `*` | Comma-separated origins for the CORS middleware. Set `*` only for local development. |
| `KIKSMA_AUTH_ENABLED` | `true` | When `false`, every endpoint is open (single-user local mode; the CI test suite runs this way). When `true`, a JWT bearer token is required on all `/api/*` routes. |
| `KIKSMA_JWT_EXPIRE_MINUTES` | `1440` | Access-token lifetime (24 h). |
| `GEMINI_API_KEY` | empty | Server-side default Gemini key. The app can also add keys encrypted via `POST /api/providers/keys`. |
| `GOOGLE_TTS_KEY_JSON` | empty | Service-account JSON for optional Google Cloud TTS (km-KH Wavenet). |
| `HF_TOKEN` | empty | Hugging Face token for optional pyannote diarization (`pyannote/speaker-diarization-3.1`). |
| `KIKSMA_WHISPER_MODEL_DEFAULT` | `base` | Model size used when an unrecognized/custom whisper mode is requested (known modes override: fast→`base`, auto_rescue→`small`, accurate→`large-v3`). |
| `KIKSMA_WHISPER_DEVICE` | `cpu` | `cpu` or `cuda`. |
| `KIKSMA_WHISPER_COMPUTE` | `int8` | CTranslate2 compute type (`int8`, `float16`, …). |

### 2.3 Whisper model download note

The first time a transcription job runs, **Faster-Whisper downloads the requested model from Hugging Face** and caches it locally (`~/.cache/huggingface`):

| whisper_mode | Model downloaded | Approx. size |
| --- | --- | --- |
| `fast` (default) | `base` | ~150 MB |
| `auto_rescue` | `small` (upgrades to `large-v3` on low confidence) | ~480 MB |
| `accurate` | `large-v3` | ~3 GB |

Start the backend once and run a short test job before going offline, or pre-download with `python -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')"`.

### 2.4 First run

```bash
uvicorn app.main:app --reload --port 8000
```

On startup the app:
1. Creates the SQLite schema (`init_db()`),
2. Starts the job-queue workers (`KIKSMA_WORKERS`),
3. **Requeues jobs that were mid-flight before the last shutdown** (they resume from their last stage checkpoint),
4. Launches an hourly temp-cleanup loop (files older than 24 h in `data/tmp` are removed).

### 2.5 Verify

| Check | Expected |
| --- | --- |
| `curl http://localhost:8000/health` | `{"ok": true, "app": "KIKSMA AI VIDEO STUDIO", "version": "1.0.0"}` |
| `curl http://localhost:8000/` | `{"app": ..., "docs": "/docs", "health": "/health"}` |
| Open `http://localhost:8000/docs` | Interactive Swagger UI listing all `/api/*` routes. |

---

## 3. Optional heavy extras

These are intentionally **not** in `requirements.txt` (commented there). Install per feature:

| Extra | Install command | What it enables |
| --- | --- | --- |
| Google Cloud TTS | `pip install google-cloud-texttospeech` | `km-KH` Wavenet voices via `tts_provider: "google_cloud"`. Requires `GOOGLE_TTS_KEY_JSON` (or a `google_tts` key added in the app's API Management). |
| Pyannote diarization | `pip install pyannote.audio` + `HF_TOKEN` env var | High-quality speaker diarization (`pyannote/speaker-diarization-3.1`). Without it, the backend automatically falls back to its built-in pause-aware pitch-clustering diarizer (up to 4 speakers) — nothing breaks, accuracy is lower. |
| Demucs stem separation | `pip install demucs torch` | Full AI stem separation for background-music preservation. Without it the backend uses its CPU stem path (`separate_mode: "cpu"`). Demucs is heavy (~GB models); GPU recommended. |

Everything else (Edge-TTS Khmer voices, Gemini translation, Whisper) works from the base install.

---

## 4. Mobile app installation

```bash
cd mobile
flutter pub get
flutter run
```

### Backend URL on first launch

`mobile/lib/core/config/app_config.dart` stores the URL (and the auth token) in Flutter secure storage. The default is:

```
http://10.0.2.2:8000
```

`10.0.2.2` is the Android-emulator alias for the host machine's `localhost`, so `flutter run` with an emulator works with zero configuration.

| Scenario | Backend URL to set |
| --- | --- |
| Android emulator + backend on same machine | `http://10.0.2.2:8000` (default) |
| Real phone + backend on your computer | `http://<your-LAN-IP>:8000` (e.g. `http://192.168.1.20:8000`) — both devices must share the Wi-Fi network |
| Real phone + deployed server | `https://your-domain.com` |

Set or change it anytime in the app under **Settings → Backend Connection**. The URL is validated/stripped of trailing slashes automatically.

> The backend listens on `0.0.0.0` by default, so LAN devices can reach it directly. Make sure no firewall blocks port 8000.

---

## 5. Where output files land

Every completed job writes into **`backend/KIKSMA_OUTPUT/<Project Safe Title>/`** (one folder per project; a numeric suffix is added only on name collisions — the folder is claimed with a `.project_id` marker). Files are **never overwritten**: re-renders get names like `Khmer_Dubbed_720p_h264.mp4`, and voice-generator exports become `Voice_<Label>.wav/.mp3`.

| File | Produced by | Contents |
| --- | --- | --- |
| `Original_Video.mp4` | Translation pipeline | Copy of the uploaded source video. |
| `Khmer_Dubbed.mp4` | Translation pipeline | Final dubbed MP4 (mixed voice + optional background, optional burned subtitles). |
| `Khmer_Subtitles.srt` | Translation / render pipeline | Khmer SRT subtitles matching the dub timeline. |
| `Khmer_Voice.wav` | Translation pipeline | Voice-only dub track (16-bit PCM WAV), useful for editing/mixing elsewhere. |
| `Story_Recap.mp4` | Recap pipeline | Assembled recap video (selected clips + Khmer narration). |
| `Story_Recap_Script.txt` | Recap pipeline | The narration script (one paragraph per block). |
| `Project_Settings.json` | Translation pipeline | The full merged engine options used for the job + timestamp. |
| `Processing_Log.txt` | Translation pipeline | Timestamped per-stage log (model used, token counts, diarization method). |
| `Voice_<Label>.wav` / `.mp3` | Voice Studio (`tts` job) | Standalone generated voice-over export. |
| `Khmer_Dubbed_<res>_<codec>.mp4` | Render pipeline | Re-rendered variants (`POST /api/render/start`). |

Intermediate artifacts (16 kHz WAV, checkpoints `transcript.json` / `translation.json`, per-segment TTS MP3s, stems, `subtitles.ass`) live under `data/work/<project_id>/<job_id>/` and power **checkpoint/resume** — a failed or restarted job continues from its last completed stage.

---

## 6. Post-install verification checklist

Run these once, in order, from a fresh install:

| # | Check | Pass condition |
| --- | --- | --- |
| 1 | `curl http://localhost:8000/health` | `{"ok": true, ...}` — app + DB up. |
| 2 | `python -c "import faster_whisper, edge_tts, google.generativeai"` | No ImportError — the three AI services are installed. |
| 3 | `ffmpeg -version` | Version prints (7.x preferred). |
| 4 | Create a test project in the app, upload a short clip with speech | Video shows duration/resolution (FFmpeg probe succeeded). |
| 5 | Start a translation with `whisper_mode: fast` on the short clip | Job passes `extracting_audio → transcribing → … → rendering` and `KIKSMA_OUTPUT/<Project>/Khmer_Dubbed.mp4` exists. |
| 6 | `GET /api/settings/storage` | `outputs.human` grew to include the new files. |
| 7 | Stop and start the backend mid-job, then retry | Job resumes from its last checkpoint (`data/work/...`), not from 0. |

Optional: enable pyannote diarization and re-run step 5 with a two-speaker clip — the processing log will report `Diarization done via pyannote: 2 speakers` instead of `pitch-fallback`.

---

## 7. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `429 / resource_exhausted` from Gemini | Free-tier quota exceeded | Handled automatically: the client backs off exponentially (2 s → 4 s → 8 s → 16 s, up to 4 attempts per model) and then **auto-switches** to the next model in the chain (e.g. `gemini-1.5-pro` → `gemini-2.0-flash` → `gemini-1.5-flash`). If every model fails the job fails with the attempt log in `error`. Wait for quota reset or add another key via API Management. |
| Edge-TTS network errors (`Edge TTS produced no audio…`, timeouts) | `edge-tts` needs internet access to Microsoft's service | Check outbound connectivity; the TTS layer retries 3× with 1.5 s/3 s backoff before failing. |
| `ffmpeg not found` / `FileNotFoundError: ffmpeg` | FFmpeg not installed or not on `PATH` | Install FFmpeg (`apt install ffmpeg`, `brew install ffmpeg`, or download a static build) and re-open the shell. Verify with `ffmpeg -version`. |
| `Corrupted or unsupported media` right after upload (especially `.mp4` from interrupted transfers) | FFmpeg cannot read the container — typically a missing/truncated **moov atom** | The file is deleted automatically and the API returns 400. Re-export/re-upload the video; test locally with `ffprobe <file>` before uploading large files. |
| `413 Upload exceeds size limit` | File larger than `KIKSMA_MAX_UPLOAD_GB` (default 8 GB) | Raise the limit in `.env`, or trim the source video. The limit applies to the assembled file too. |
| CORS errors when calling the API from a browser | Origin not allowed | Set `KIKSMA_CORS_ORIGINS=https://your-web-app.example.com` (comma-separated list) and restart. Keep `*` only in development. |
| `401 Missing bearer token` | `KIKSMA_AUTH_ENABLED=true` and no login | Log in via the app (gets a JWT) or `POST /api/auth/login`; or set `KIKSMA_AUTH_ENABLED=false` for single-user local use. |
| `No Gemini API key configured` | Neither `GEMINI_API_KEY` nor an active encrypted key in the DB | Add the key in the app's **API Management** screen (stored encrypted) or in the backend `.env`. |
| Jobs stuck as `waiting` after restart | Queue is paused | `POST /api/jobs/queue/resume`; the startup recovery already re-queues interrupted jobs from their checkpoints. |
