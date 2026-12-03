# API Documentation — KIKSMA AI VIDEO STUDIO

REST + WebSocket API served by the FastAPI backend (`backend/app`). The interactive
OpenAPI schema is also available at `/docs` on any running instance.

## Overview

| Property | Value |
| --- | --- |
| Base URL | `http://localhost:8000` (LAN: `http://<host-ip>:8000`; app default for emulators: `http://10.0.2.2:8000`) |
| Interactive docs | `GET /docs` (Swagger UI) |
| Health probe | `GET /health` → `{"ok": true, "app": "KIKSMA AI VIDEO STUDIO", "version": "1.0.0"}` |
| Auth | `Authorization: Bearer <JWT>` **unless** `KIKSMA_AUTH_ENABLED=false` (then all routes are open, single-user mode). Tokens come from `/api/auth/login` or `/api/auth/register` and expire after `KIKSMA_JWT_EXPIRE_MINUTES` (default 1440). |
| Content type | `application/json` for bodies unless marked **multipart**. |
| Response envelope | Success: `{"ok": true, ...payload}`. Errors: `{"ok": false, "error": "<message>", "detail": ...}` (see [Error format](#error-format)). |

---

## Endpoint reference

### Auth — `/api/auth`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| POST | `/api/auth/register` | Create account, returns JWT | `email` (valid email), `password` (8–128 chars) | `{"ok": true, "token": "eyJhbGci...", "email": "a@b.c"}` |
| POST | `/api/auth/login` | Exchange credentials for JWT | `email`, `password` | `{"ok": true, "token": "eyJhbGci...", "email": "a@b.c"}` |
| GET | `/api/auth/me` | Who am I (also validates token) | — (bearer) | `{"ok": true, "user": "a@b.c", "auth_enabled": true}` |

Duplicate registrations return **409** `Email already registered`; bad credentials return **401**.

### Projects — `/api/projects`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/projects` | List projects (with embedded videos) | — | `{"ok": true, "projects": [{"id": 1, "name": "My Film", "safe_folder": "My_Film", "target_lang": "km", "status": "draft", "videos": [...], ...}]}` |
| POST | `/api/projects` | Create project | `name` (1–200), `video_title`?, `source_lang`? (`auto`), `target_lang`? (`km`), `settings`? (dict) | `{"ok": true, "project": {...}}` |
| GET | `/api/projects/{project_id}` | Project detail + last 50 jobs + output files list | — | `{"ok": true, "project": {...}, "jobs": [...], "outputs": [{"name": "Khmer_Dubbed.mp4", "size_human": "412 MB"}]}` |
| PATCH | `/api/projects/{project_id}` | Update project (settings are merged) | same as POST | `{"ok": true, "project": {...}}` — any rename that would change the output folder returns **400** (regardless of whether outputs exist) |
| DELETE | `/api/projects/{project_id}` | Delete project, its videos, and its output folder | `confirm: bool` query — required (`true`) when outputs exist | `{"ok": true}` — missing `confirm` with outputs present returns **409** |

### Videos & upload — `/api/videos`

Uploads are capped at `KIKSMA_MAX_UPLOAD_GB` (default **8 GB**). Only video/audio extensions are accepted. Each upload is probed with FFmpeg — unreadable files are rejected with **400** `Corrupted or unsupported media`.

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| POST | `/api/videos/upload` | Simple one-request upload (**multipart**) | form: `project_id` (int), `file` (binary) | `{"ok": true, "video": {"id": 3, "filename": "ep1.mp4", "size_bytes": 887, "duration_s": 91.2, "width": 1920, "height": 1080}}` |
| POST | `/api/videos/upload/init` | Start a resumable upload session | JSON: `project_id`, `filename`, `total_size` (>0), `total_chunks` (>0) | `{"ok": true, "upload_id": "9xK…token", "chunk_size_hint": 8388608}` |
| POST | `/api/videos/upload/chunk` | Send one chunk (**multipart**) | form: `upload_id`, `index` (0-based), `chunk` (binary ≤ 8 MB recommended) | `{"ok": true, "received": 4, "total": 12}` |
| POST | `/api/videos/upload/complete` | Verify + assemble + register video (**multipart**) | form: `upload_id` | Complete: `{"ok": true, "video": {...}}` · Incomplete: `{"ok": false, "missing_chunks": [0, 3, 7], "message": "Upload incomplete; resume by sending missing chunks."}` |
| GET | `/api/videos/{video_id}` | Video metadata | — | `{"ok": true, "video": {"id": 3, "project_id": 1, "duration_s": 91.2, "codec": "h264", ...}}` |
| DELETE | `/api/videos/{video_id}` | Delete stored video | — | `{"ok": true}` |

**Resumable flow**: `init` → repeat `chunk` for every index → `complete`. If a transfer dies mid-way, call `complete` again; the response lists up to 50 missing chunk indexes so the client can resume just those. Session data lives in `data/uploads/<upload_id>/` (chunk files + `meta.json`).

### Transcription & translation — `/api/translation`, `/api/transcription`

`TranslateIn` (used by both start endpoints) — **full field list**:

| Field | Type / Default | Meaning |
| --- | --- | --- |
| `project_id` | int, required | Target project. |
| `video_id` | int \| null | Use a specific video; otherwise the project's first video. |
| `source_lang` | `"auto"` | ISO code or `auto` (detected by Whisper). |
| `target_lang` | `"km"` | Target language. |
| `translator` | `"gemini_high"` | `gemini_high` (pro-first chain) or `gemini_fast` (flash-first chain). |
| `custom_model` | `""` | Explicit model name tried first (e.g. `"gemini-2.0-flash"`). |
| `auto_switch_model` | `true` | Auto-switch models on rate limits (see [Rate limiting](#rate-limiting-gemini)). |
| `quality_mode` | `"standard"` | `lite` \| `standard` \| `high` — prompt hint for speed vs nuance. |
| `whisper_mode` | `"fast"` | `fast` (`base`, beam 1) \| `accurate` (`large-v3`, beam 5) \| `auto_rescue` (`small`, beam 3, retried with `large-v3` on low confidence). |
| `whisper_diagnostics` | `"off"` | `detailed` logs a translation sample into the processing log. |
| `translation_mode` | `"natural"` | `direct` \| `natural` \| `condense` \| `context` \| `recap` (see table below). |
| `voice_id` | `""` | Force a voice; empty = per-speaker/default resolution. |
| `voice_gender` | `"auto"` | `auto` \| `male` \| `female` (`auto` falls back to female). |
| `speaking_speed` | `0.75` | Float 0.75–1.5 — TTS rate. |
| `timing_sync` | `"auto_match"` | Timing strategy preset. |
| `fix_rushed_lines` | `true` | Extend slot placement when the generated voice is longer than the slot. |
| `audio_offset_ms` | `0` | Shift the whole dub track (can be negative). |
| `keep_background_music` | `true` | Separate stems and mix the original background under the dub. |
| `voice_volume` | `1.0` | 0.0–2.0 gain on the dub voice. |
| `music_volume` | `0.35` | 0.0–1.0 gain on the background/music stem. |
| `diarization` | `"speaker_diarization"` | `speaker_diarization` (pyannote if configured, else pitch-clustering fallback) \| `off`. |
| `review_uncertain_speakers` | `true` | Flag speakers whose assignments are low-confidence for review. |
| `resolution` | `"original"` | `480p` \| `720p` \| `1080p` \| `2k` \| `4k` \| `original`. |
| `aspect` | `"original"` | `original` \| `16:9` \| `9:16` \| `1:1`. |
| `encoder` | `"cpu"` | `cpu` \| `hardware` (auto-detects HW encoder). |
| `codec` | `"h264"` | `h264` \| `h265`. |
| `burn_subtitles` | `false` | Burn ASS subtitles into the dubbed MP4. |
| `merge_segments` | `true` | Merge short adjacent segments for cleaner dubbing. |

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| POST | `/api/translation/start` | Full pipeline: extract → transcribe → diarize → translate → Khmer TTS → sync → mix → render → export | `TranslateIn` above | `{"ok": true, "job": {"id": 12, "type": "translate", "status": "waiting", "progress": 0.0, ...}}` |
| POST | `/api/transcription/transcribe` | Extract + transcribe only (creates subtitle segments; no translation/TTS/render) | `TranslateIn` (internal flags `_transcribe_only`, `_skip_tts_render` are set) | `{"ok": true, "job": {"id": 13, "type": "translate", "status": "waiting", ...}}` |
| GET | `/api/translation/segments/{project_id}` | All subtitle segments in order | — | `{"ok": true, "segments": [{"id": 1, "idx": 0, "start_ms": 400, "end_ms": 1800, "original_text": "Hello", "translated_text": "សួស្តី", "speaker_id": 2, "voice_id": "km-KH-PisethNeural", "uncertain": false, "edited": false}]}` |
| GET | `/api/translation/subtitles/{project_id}` | Export subtitle file content | query `fmt`: `srt` (default) \| `vtt` \| `ass` \| `txt` | `{"ok": true, "format": "srt", "content": "1\n00:00:00,400 --> ..."} ` — invalid `fmt` → **400** |

**Translation modes** (prompt behaviour from `app/ai/prompts.py`):

| Mode | Behaviour |
| --- | --- |
| `direct` | Literal, faithful, line-by-line; sentence count preserved. |
| `natural` (default) | Idiomatic everyday spoken Khmer, easy to listen to. |
| `condense` | Shorten filler/repetition while keeping every important meaning. |
| `context` | First summarizes the storyline with Gemini, then translates with full story continuity, character personality and honorifics. |
| `recap` | Engaging voice-over narration style (used internally by the recap pipeline). |

### Subtitle studio — `/api/subtitles`

All segment operations persist to the DB and mark rows `edited = true`.

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/subtitles/{project_id}` | List segments (idx, timing, texts, flags) | — | `{"ok": true, "segments": [{"idx": 0, "start_ms": 400, "end_ms": 1800, "original_text": "...", "translated_text": "...", "edited": false, "uncertain": false}]}` |
| PATCH | `/api/subtitles/{project_id}/segment/{idx}` | Edit one segment | `start_ms`?, `end_ms`?, `translated_text`?, `original_text`? (all optional; `end_ms` clamps to ≥ start+100) | `{"ok": true}` |
| POST | `/api/subtitles/{project_id}/shift` | Shift all timings | `delta_ms` (int, may be negative) | `{"ok": true, "shifted_by": -250}` |
| POST | `/api/subtitles/{project_id}/merge` | Merge 2+ segments into one | `idxs` (≥2 indexes) | `{"ok": true, "count": 41}` |
| POST | `/api/subtitles/{project_id}/split` | Split a segment | `idx`, optional `at_ms` (defaults to midpoint) | `{"ok": true, "count": 43}` |
| PUT | `/api/subtitles/{project_id}/style` | Save subtitle style (used for ASS burning) | `font` (`Noto Sans Khmer`), `font_size` (10–200, default 48), `font_color` (`&H00FFFFFF`), `outline_color`, `outline` (0–10), `shadow` (0–10), `background` (bool), `position` (`bottom`/`top`/`center`), `alignment`, `margin_v` (0–400) | `{"ok": true, "style": {...}}` |
| GET | `/api/subtitles/{project_id}/preview` | Render current segments as text | query `fmt`: `srt`/`vtt`/`ass`/`txt` | `{"ok": true, "format": "ass", "content": "[Script Info]..."}` |
| POST | `/api/subtitles/{project_id}/import` | Replace project segments from an external subtitle file | `content` (raw text), `fmt`: `srt`/`vtt`/`ass`/`txt` | `{"ok": true, "imported": 128}` — unparsable content → **400** |

### Speakers — `/api/speakers`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/speakers/{project_id}` | Speakers + segment counts | — | `{"ok": true, "speakers": [{"id": 2, "label": "SPEAKER_00", "gender": "female", "voice_id": "km-KH-SreymomNeural", "confidence": 0.7, "review_flag": true, "segments": 63}]}` |
| POST | `/api/speakers/{project_id}` | Add a speaker with a resolved Khmer voice | `label` (1–64), `gender`?, `voice_id`?, `review_flag`? | `{"ok": true, "speaker_id": 5, "assigned_voice": "km-KH-PisethNeural"}` — unsupported voice → **400** with the list of valid ids |
| PATCH | `/api/speakers/segment/{speaker_id}` | Update speaker voice/label/gender/review flag; propagates the voice to all the speaker's segments | `voice_id`?, `gender`?, `label`?, `review_flag`? | `{"ok": true, "voice_id": "km-KH-PisethNeural"}` |
| POST | `/api/speakers/reassign` | Move a segment to another speaker (review workflow) | `segment_id`, `speaker_id` | `{"ok": true}` (segment `uncertain` cleared) |

### Voices — `/api/voices`

Real Khmer voices only — ids outside the `km-KH` voice family are rejected with a clear error; an unknown `km-KH` id falls back to a gender-matched Khmer voice (never a non-Khmer one).

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/voices/catalog` | All available Khmer voices (Edge always; Google when configured) | — | `{"ok": true, "voices": [{"id": "km-KH-SreymomNeural", "name": "Sreymom (Khmer Female)", "language": "km-KH", "gender": "female", "provider": "edge", "supports_pitch": true}, {"id": "km-KH-PisethNeural", ...}]}` |
| POST | `/api/voices/preview` | Synthesize a short sample; returns base64 MP3 | query `voice_id` (default `km-KH-PisethNeural`), `text` (default Khmer greeting) | `{"ok": true, "voice": "km-KH-PisethNeural", "audio_base64": "//uQx..."}` |
| POST | `/api/voices/generate` | Voice Studio export: creates a real `tts` job | `text` (1–20000 chars), `voice_id`?, `gender`? (`female`), `tts_provider`? (`edge`), `speaking_speed`? (0.75–1.5), `pitch`? (−20…20, Hz), `volume`? (0–2), `export_mp3`? (true), `label`? (`Generated`), `project_id`? | `{"ok": true, "job_id": 21, "voice": "km-KH-SreymomNeural"}` — with a project, outputs `Voice_<label>.wav` (+`.mp3`) into the project output folder |
| GET | `/api/voices/providers` | Which TTS providers are configured | — | `{"ok": true, "providers": {"edge": {"configured": true, "provider": "edge"}, "google_cloud": {"configured": false}}}` |

### Story recap — `/api/recap`

Grounded strictly in the transcript; the recap never invents plot events.

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| POST | `/api/recap/start` | Recap pipeline: analyze → script → narration → clip selection → assembly | `project_id`, `video_id`?, `recap_style`? (`movie_summary` \| `dramatic` \| `professional` \| `emotional` \| `documentary`), `recap_length`? (`short` \| `medium` \| `long` \| `custom`), `recap_custom_minutes`? (0–30, default 3.0), `target_lang`? (`km`), `narrator_voice_id`?, `narrator_gender`? (`male`), `speaking_speed`? (0.75–1.5) | `{"ok": true, "job": {"id": 30, "type": "recap", "status": "waiting", ...}}` |
| GET | `/api/recap/script/{project_id}` | Latest recap script | — | `{"ok": true, "recap_id": 4, "style": "dramatic", "length": "medium", "script_text": "...", "paragraphs": [{"text": "...", "clip": {"start_s": 0.0, "end_s": 12.0}, "edited": false}], "video_path": "..."}` — none yet → **404** |
| PUT | `/api/recap/script/{project_id}/paragraph` | Edit one paragraph | `index` (≥0), `text` (non-empty) | `{"ok": true, "paragraphs": [...]}` — script_text re-joined |
| POST | `/api/recap/script/{project_id}/regenerate` | Rewrite ONE paragraph with Gemini (same analysis context, temperature 0.8) | `index` | `{"ok": true, "text": "<new paragraph>"}` — no Gemini key → **400**; Gemini failure → **502** |

**Recap length presets**: `short` ≈ 150–220 words (~1 min) · `medium` ≈ 400–600 words (~3 min) · `long` ≈ 900–1200 words (~6–7 min) · `custom` ≈ `recap_custom_minutes` × 180 words.

### Render — `/api/render`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| POST | `/api/render/start` | Re-render an existing project using its last mixed dub audio + subtitles (no re-translation) | `project_id`, `video_id`?, `resolution`? (`720p`; `480p`/`1080p`/`2k`/`4k`/`original`), `aspect`? (`original`/`16:9`/`9:16`/`1:1`), `encoder`? (`cpu`/`hardware`), `codec`? (`h264`/`h265`), `burn_subtitles`? (default **true**), `voice_volume`? (0–2), `music_volume`? (0–1) | `{"ok": true, "job": {"id": 44, "type": "render", ...}}` — no dubbed audio yet → the job fails with `No dubbed audio found for this project. Run the translation pipeline first.` Output: `Khmer_Dubbed_<resolution>_<codec>.mp4` |

### Jobs — `/api/jobs` + WebSocket

Job types: `translate`, `recap`, `render`, `tts`. Status enum: **`waiting` → `processing` → `completed` \| `failed` \| `cancelled`**. `progress` only ever moves forward (monotonic clamp in the job manager).

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/jobs` | Last 100 jobs, newest first | query `project_id`?, `status`? (alias for the status filter) | `{"ok": true, "jobs": [{"id": 12, "project_id": 1, "type": "translate", "status": "processing", "stage": "translating", "progress": 52.0, "eta_seconds": 120, "options": {...}, "artifacts": {...}, "error": ""}]}` |
| GET | `/api/jobs/{job_id}` | One job (full options + artifacts) | — | `{"ok": true, "job": {...}}` |
| POST | `/api/jobs/{job_id}/cancel` | Cooperative cancel (checked between pipeline stages) | — | `{"ok": true}` — unknown id → **404** |
| POST | `/api/jobs/{job_id}/retry` | Reset a finished job to `waiting` and re-enqueue (resumes from checkpoints) | — | `{"ok": true}` |
| POST | `/api/jobs/queue/pause` | Pause the worker queue (workers re-queue their pulled jobs) | — | `{"ok": true, "paused": true}` |
| POST | `/api/jobs/queue/resume` | Resume the queue | — | `{"ok": true, "paused": false}` |
| POST | `/api/jobs/retry-failed` | Re-enqueue every failed job | query `project_id`? | `{"ok": true, "retried": 3}` |

**WebSocket channels** (handshake auth: append `?token=<jwt>` from `/api/auth/login` when `KIKSMA_AUTH_ENABLED=true`; without a valid token the handshake is denied. Frames after the handshake carry no auth):

| Path | Subscribes to |
| --- | --- |
| `/ws/jobs` | Progress of **all** jobs |
| `/ws/jobs/{job_id}` | Progress of one job |

Payload example (a JSON text frame per stage update; fields `eta`/meta are included when present):

```json
{"job_id": 1, "status": "processing", "stage": "translating", "progress": 42.0, "eta": 120.0}
```

Keep-alive: when nothing is published within **15 seconds** the server sends `{"ping": true}`. Also emitted: `{"job_id": ..., "status": "completed", "stage": "completed", "progress": 100.0}`, `{"job_id": ..., "status": "cancelled"}`, `{"job_id": ..., "status": "failed", "error": "..."}`, and `{"job_id": ..., "status": "waiting", "stage": "", "progress": 0.0}` on submit/retry.

### Settings — `/api/settings`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/settings` | Merged engine config (defaults ∪ stored overrides) | — | `{"ok": true, "settings": {"translator": "gemini_high", "whisper_mode": "fast", "stem_parts": {"drums": true, "bass": true, "other": true, "vocals": true, "background_music": true}, "subtitle_style": {...}, ...}}` |
| PUT | `/api/settings` | Partial merge into the stored engine config | `settings` (dict of any keys below) | `{"ok": true, "settings": {...merged...}}` |
| GET | `/api/settings/storage` | Disk + output usage + upload cap | — | `{"ok": true, "disk": {"total": ..., "free_human": "182.4 GB"}, "outputs": {"bytes": ..., "human": "3.42 GB"}, "max_upload_gb": 8.0}` |
| POST | `/api/settings/projects/{project_id}/apply` | Copy the global engine config into a project's settings | — | `{"ok": true}` |

**Engine config keys** (defaults from `app/api/routes/settings.py`): `translator`=`gemini_high`, `auto_switch_model`=`true`, `gemini_model`=`""`, `quality_mode`=`standard`, `whisper_mode`=`fast`, `whisper_diagnostics`=`off`, `translation_mode`=`natural`, `target_lang`=`km`, `tts_provider`=`edge`, `voice_id`=`""`, `voice_gender`=`auto`, `speaking_speed`=`1.0`, `timing_sync`=`auto_match`, `fix_rushed_lines`=`true`, `recap_flow_mode`=`full_dialogue`, `audio_offset_ms`=`0`, `separate_mode`=`cpu`, `merge_segments`=`true`, **`stem_parts`** = `{"drums": true, "bass": true, "other": true, "vocals": true, "background_music": true}`, `diarization`=`speaker_diarization`, `review_uncertain_speakers`=`true`, `resolution`=`original`, `aspect`=`original`, `encoder`=`cpu`, `codec`=`h264`, `burn_subtitles`=`false`, `subtitle_style` (font/size/colors/outline/shadow/background/position/alignment/margin_v).

### Providers (API keys) — `/api/providers`

Keys are **Fernet-encrypted at rest** (derived from `KIKSMA_SECRET_KEY`) and only ever returned masked. Supported providers: `gemini`, `google_tts`, `pyannote`.

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/providers/keys` | List keys (masked) | — | `{"ok": true, "keys": [{"id": 2, "provider": "gemini", "label": "gemini", "masked": "AIza…x9Qf", "status": "ok", "is_active": true, "last_tested_at": "..."}]}` |
| POST | `/api/providers/keys` | Add a key (stored encrypted) | `provider` (`gemini`/`google_tts`/`pyannote`), `value`, `label`? | `{"ok": true, "id": 3}` — unsupported provider → **400** |
| DELETE | `/api/providers/keys/{key_id}` | Delete a key | — | `{"ok": true}` |
| POST | `/api/providers/keys/{key_id}/test` | Live probe; stores `status` (`ok`/`failed`) | — | Gemini: `{"ok": true, "models": ["gemini-1.5-flash", ...]}` · Google TTS: `{"ok": true, "khmer_voices": 2}` · Pyannote: `{"ok": true}` (token verified when `huggingface_hub` installed) |
| GET | `/api/providers/status` | Where each provider is configured from + recent usage | — | `{"ok": true, "gemini": {"configured": true, "source": "env"}, "edge_tts": {"configured": true, "khmer": true}, "google_tts": {"configured": false}, "pyannote": {"configured": false}, "recent_usage": [{"provider": "gemini", "kind": "translation", "tokens": 8123, "at": "..."}]}` |

`gemini.source` is `env` (from `GEMINI_API_KEY`) or `database` (an active encrypted key). Pipelines prefer the env key, then the DB key.

### History — `/api/history`

| Method | Path | Purpose | Key request fields | Example response |
| --- | --- | --- | --- | --- |
| GET | `/api/history` | Processing event log (e.g. `job_completed`, `job_failed`) | query `project_id`?, `limit`? (default 50, max 200) | `{"ok": true, "history": [{"id": 9, "project_id": 1, "job_id": 12, "event": "job_failed", "detail": {"error": "..."}, "created_at": "..."}]}` |

---

## Processing stages & progress semantics

Progress percentages below are the values emitted on the job and broadcast over WebSocket. The DB stores the monotonic max (progress never regresses within a job).

**Translation pipeline** (`type: "translate"`, weights: extract 5 → transcribe 25 → diarize 10 → translate 20 → tts 20 → synchronize 8 → mix 2 → subtitles 2 → render 6 → export 2):

| Stage | Progress | What happens |
| --- | --- | --- |
| `extracting_audio` | 2 | FFmpeg extracts a 16 kHz mono WAV. |
| `transcribing` | 6 → 28 → 30 → 40 | Whisper transcription (28 includes detected `language` metadata); diarization runs inside this band (31), speaker rows created. |
| `translating` | 42 → 62 | Gemini batched translation (25 lines/batch), model chain + auto-switch; translated text written back per segment; speaker → voice mapping applied. |
| `generating_voice` | 63 → ~80 | Per-segment Khmer TTS (segment MP3s cached on disk for resume). |
| `synchronizing` | 80 → 86 → 88 | Dub timeline assembly (+`fix_rushed_lines` slot fitting), background-stem mix, subtitle SRT/ASS export. |
| `rendering` | 90 → 97 → 99 → 100 | Final MP4 render (resolution/aspect/encoder/codec, optional burned subtitles), export of all deliverables to `KIKSMA_OUTPUT/<Project>/`. |

**Recap pipeline** (`type: "recap"`): `transcribing` (5 → 25, reuses any sibling job's transcript checkpoint) → `analyzing_story` (30 → 45, meta includes character names) → `writing_recap` (50 → 60, meta includes paragraph count) → `generating_voice` (63 → 78) → `synchronizing` (80, clip extraction) → `rendering` (88 → 99 → 100).

**Render pipeline** (`type: "render"`): `rendering` 10 → 100.

**TTS-only pipeline** (`type: "tts"`): `generating_voice` 10 → 70 → 100.

Every stage writes checkpoints to `data/work/<project_id>/<job_id>/` (`transcript.json`, `translation.json`, TTS segment MP3s, `analysis.json`, `recap_script.json`). On retry or backend restart the pipeline skips completed stages — so `POST /api/jobs/{id}/retry` is cheap and safe.

---

## Translation pipeline options → backend defaults

Final option values = `DEFAULTS` (below) ← project settings ← job request body (later wins).

| Option | Default |
| --- | --- |
| `translator` | `gemini_high` |
| `custom_model` | `""` |
| `auto_switch_model` | `true` |
| `quality_mode` | `standard` |
| `whisper_mode` | `fast` |
| `whisper_diagnostics` | `off` |
| `translation_mode` | `natural` |
| `source_lang` | `auto` |
| `target_lang` | `km` |
| `tts_provider` | `edge` |
| `voice_id` | `""` |
| `voice_gender` | `auto` |
| `speaking_speed` | `1.0` |
| `timing_sync` | `auto_match` |
| `fix_rushed_lines` | `true` |
| `recap_flow_mode` | `full_dialogue` |
| `audio_offset_ms` | `0` |
| `separate_mode` | `cpu` |
| `merge_segments` | `true` |
| `keep_background_music` | `true` |
| `voice_volume` | `1.0` |
| `music_volume` | `0.35` |
| `burn_subtitles` | `false` |
| `subtitle_style` | `{}` |
| `resolution` | `original` |
| `aspect` | `original` |
| `encoder` | `cpu` |
| `codec` | `h264` |
| `diarization` | `speaker_diarization` |
| `review_uncertain_speakers` | `true` |

## Job status enum

| Status | Meaning |
| --- | --- |
| `waiting` | In queue (also set by retry and startup recovery). |
| `processing` | A worker is executing the pipeline. |
| `completed` | Finished successfully; `progress` = 100, `stage` = `completed`, artifacts populated. |
| `failed` | Error stored in `error` (≤2000 chars); retryable via `/api/jobs/{id}/retry` or `/api/jobs/retry-failed`. |
| `cancelled` | User cancelled (checked between stages; queued jobs cancel instantly). |

## Error format

All errors share one shape (installed by `app/core/errors.py`):

```json
{"ok": false, "error": "Project not found", "detail": null}
```

| Status | When |
| --- | --- |
| 400 | Domain validation (bad voice id, corrupted media, unsupported subtitle format, …) |
| 401 | Missing/invalid bearer token when auth is enabled |
| 404 | Unknown project/video/job/segment/key |
| 409 | Conflict (delete project with outputs without `confirm=true`; duplicate email) |
| 413 | Upload exceeds `KIKSMA_MAX_UPLOAD_GB` |
| 422 | Request body validation → `{"ok": false, "error": "Invalid request", "detail": [...]}` |
| 500 | Unhandled → `{"ok": false, "error": "Internal server error"}` (stack traces never leak) |
| 502 | Upstream AI failure (e.g. recap paragraph regeneration returned nothing) |

## Rate limiting (Gemini)

The Gemini client (`app/ai/gemini_client.py`) is quota-resilient by design:

1. Requests are batched (25 lines per call) using strict JSON output parsing.
2. On any rate-limit signature (`429`, `resource_exhausted`, `quota`, `rate limit`) it retries with **exponential backoff starting at 2 s and doubling** (2 → 4 → 8 → 16 s), up to 4 attempts per model.
3. When a model is exhausted, it **auto-switches** to the next model in the chain (when `auto_switch_model` is true — the default):
   - `gemini_high` / default: `gemini-1.5-pro` → `gemini-2.0-flash` → `gemini-1.5-flash`
   - `gemini_fast`: `gemini-2.0-flash` → `gemini-1.5-flash` → `gemini-1.5-flash-8b`
   - a `custom_model` is tried first, then the fast chain.
4. If every attempt fails, the job fails with a `Gemini request failed after retries and model fallback` error listing each attempt. Token usage is recorded per request into `UsageRecord` (visible via `GET /api/providers/status`).

The same auto-switch behaviour protects recap analysis/script generation and paragraph regeneration (`gemini-2.0-flash` → `gemini-1.5-flash`).

---

## Worked example (curl)

A complete translate run with auth enabled — `TOKEN` is the JWT from `/api/auth/login`:

```bash
# 1. Create a project
curl -X POST http://localhost:8000/api/projects \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"name": "Episode 1", "source_lang": "auto", "target_lang": "km"}'

# 2. Upload the video (resumable flow, two chunks of 8 MB in this example)
UPLOAD_ID=$(curl -s -X POST http://localhost:8000/api/videos/upload/init \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"project_id": 1, "filename": "ep1.mp4", "total_size": 16777216, "total_chunks": 2}' \
  | python -c 'import sys,json; print(json.load(sys.stdin)["upload_id"])')

curl -X POST http://localhost:8000/api/videos/upload/chunk \
  -H "Authorization: Bearer $TOKEN" \
  -F "upload_id=$UPLOAD_ID" -F "index=0" -F "chunk=@ep1.part0"
curl -X POST http://localhost:8000/api/videos/upload/chunk \
  -H "Authorization: Bearer $TOKEN" \
  -F "upload_id=$UPLOAD_ID" -F "index=1" -F "chunk=@ep1.part1"

curl -X POST http://localhost:8000/api/videos/upload/complete \
  -H "Authorization: Bearer $TOKEN" -F "upload_id=$UPLOAD_ID"

# 3. Start the translation job
curl -X POST http://localhost:8000/api/translation/start \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"project_id": 1, "translation_mode": "natural", "whisper_mode": "fast",
       "keep_background_music": true, "resolution": "1080p", "burn_subtitles": true}'

# 4. Watch progress (WebSocket) — frames like {"job_id":12,"stage":"translating",...}
websocat ws://localhost:8000/ws/jobs

# 5. Poll as fallback / inspect the finished job
curl -s "http://localhost:8000/api/jobs?project_id=1" -H "Authorization: Bearer $TOKEN"

# 6. Fetch the Khmer subtitles
curl -s "http://localhost:8000/api/translation/subtitles/1?fmt=srt" -H "Authorization: Bearer $TOKEN"
```

Small files can skip the 3-step flow entirely (`POST /api/videos/upload` with `-F project_id=1 -F file=@ep1.mp4`).
