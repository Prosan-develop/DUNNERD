# User Guide — KIKSMA AI VIDEO STUDIO

> **មគ្គុទ្ទេសក៍ប្រើប្រាស់ (សង្ខេបជាភាសាខ្មែរ)**
>
> KIKSMA AI VIDEO STUDIO ជួប្រែសំឡេងវីដេអូជាភាសាខ្មែរ (dubbing), បង្កើត Recap រឿង, និងផ្តល់អត្ថបទសម្រង (subtitles)។
> ១. **ដំឡើងដំបូង** — បញ្ចូល URL នៃ backend (ឧ. `http://10.0.2.2:8000` សម្រាប់ emulator) ក្នុង **Settings → Backend Connection**; បង្កើតគណនី ឬឆ្លងកាត់ (អាស្រ័យលើការកំណត់); បន្ថែម Gemini API key ក្នុង **API Management**។
> ២. **Projects** — បង្កើត project → នាំយកវីដេអូចូល → ចាប់ផ្ដើមប្រែភាសា → មើលវឌ្ឍនភាពផ្ទាល់ភ្លាម។
> ៣. **កែតម្រូវអត្ថបទសម្រង** មុន render បាន។
> ៤. **Story Recap** — វិភាគរឿងពិតៗតាម transcript ប៉ុណ្ណោះ។
> ៥. **Voice Studio** — សំឡេងខ្មែរពិត `km-KH-PisethNeural` (ប្រុស) / `km-KH-SreymomNeural` (ស្រី)។
> ៦. ទិន្នផលរួមស្ថិតនៅ `KIKSMA_OUTPUT/<ឈ្មោះ Project>/` ក្នុងម៉ាស៊ីន backend។

This guide walks through every screen of the Flutter app. All heavy processing runs on the backend; the phone only uploads videos, watches live progress, and edits results.

---

## 1. First launch

1. **Backend Connection** — the app opens with the default `http://10.0.2.2:8000` (Android emulator → your computer). On a real phone use `http://<computer-LAN-IP>:8000` or your deployed `https://…` server. Change it under **Settings → Backend Connection** (stored securely on the device).
2. **Account (optional)** — if the backend runs with `KIKSMA_AUTH_ENABLED=true`, register or log in once; the app stores your token automatically. Local single-user setups may have auth disabled and skip this.
3. **API Management** — add your **Gemini** key (translation + recap are Gemini-powered). Keys are encrypted at rest on the backend and displayed masked. Edge-TTS Khmer voices need no key. See section 9.

If the backend is unreachable you'll get a connection error on the home screen — fix the URL first.

## 2. Home dashboard

The Home screen is your hub:

| Element | What it does |
| --- | --- |
| Quick action cards | **Video Translation** (dub & subtitle any video into Khmer), **Story Recap** (long videos → short Khmer recaps), **AI Voice Generator** (Khmer voice-overs from text), **Subtitle Generator** (auto subtitles, review & export). |
| "See all" | Full feature list. |
| Processing queue card | Live card for the job currently processing, with stage + progress; shows "Nothing processing" when idle. Tap to open the project. |
| Recent projects | Latest projects; shows "No projects yet" with a shortcut to create one. |
| Storage strip | **Free Space** and **Outputs Size** reported by the backend's storage info. |

## 3. Projects

1. Tap **Projects → create** and give it a name (this also names the output folder on the server).
2. **Import video** — pick from your device. Small files upload in a single request; large files upload in resumable 8 MB chunks, so a dropped connection doesn't restart from zero. You'll see upload progress, and the backend verifies the file with FFmpeg (corrupt files are rejected immediately).
3. The project page shows your videos (duration, resolution, size), recent jobs, and generated outputs.

Tip: keep one project per movie/episode — all its dubbing jobs, subtitles, and outputs live together.

## 4. Video translation

### 4.1 Choose settings

| Setting | Options | What it means |
| --- | --- | --- |
| Languages | Source: `auto` (detected) or a language code; Target: `km` (Khmer) default | Whisper detects the source language; Gemini translates to the target. |
| Translator | `gemini_high` / `gemini_fast`, optional custom model | `high` tries pro-first model chain, `fast` uses flash models (cheaper/faster). |
| Quality | `lite` / `standard` / `high` | Prompt hint: speed vs preserving nuance and emotion. |
| Whisper mode | `fast` / `accurate` / `auto_rescue` | `fast` = base model; `accurate` = large-v3 with beam 5 (slowest, best); `auto_rescue` = small model, auto-retried with large-v3 when confidence is low. |
| Translation mode | `direct` / `natural` / `condense` / `context` | See table below. |
| Diarization | `speaker_diarization` / off | Assigns lines to speakers; each speaker gets a consistent Khmer voice (pyannote when configured, otherwise the built-in pitch-clustering fallback). |
| Voice | gender `auto`/`male`/`female`, speed 0.75–1.5 | `auto` picks per-speaker voices; a specific voice id can be forced. |
| Audio | `fix_rushed_lines`, `audio_offset_ms`, voice volume 0–2, music volume 0–1, keep background music | Controls dub timing and the voice/music mix. |
| Render | resolution `480p`–`4k`/original, aspect `original`/`16:9`/`9:16`/`1:1`, encoder cpu/hardware, codec h264/h265, burn subtitles | Output video format. |

**Translation modes explained:**

| Mode | Best for | Behaviour |
| --- | --- | --- |
| `direct` | Technical content, exact wording | Literal line-by-line translation, sentence count preserved. |
| `natural` *(default)* | Most films & series | Idiomatic everyday spoken Khmer, easy to listen to. |
| `condense` | Fast dialogue, dense scenes | Shortens filler and repetition while keeping the meaning. |
| `context` | Long stories with recurring characters | Gemini first summarizes the storyline, then translates with character personality, honorifics and continuity. |

### 4.2 Start & watch the queue

Press start → a `translate` job enters the queue. The app tracks it live over WebSocket:

| Status / stage you see | Meaning |
| --- | --- |
| `waiting` | Queued behind other jobs (pause/resume the queue in Settings). |
| `extracting_audio` (2%) | FFmpeg extracts the audio track. |
| `transcribing` (6 → 40%) | Whisper transcription + language detection, then speaker diarization. |
| `translating` (42 → 62%) | Gemini translates in batches; auto-switches models on rate limits — no action needed. |
| `generating_voice` (63 → 80%) | Khmer neural TTS per line. |
| `synchronizing` (80 → 88%) | Dub timeline fitted to original timing, background music mixed in, subtitles built. |
| `rendering` (90 → 100%) | Final MP4 rendered and exported. |
| `completed` | Outputs ready (see section 11). |
| `failed` | Error message shown; retry with one tap (the job resumes from its last completed stage, so retries are fast). |
| `cancelled` | You cancelled it. |

### 4.3 Edit subtitles before render

Open **Edit Subtitles** (subtitle review) while the job is paused after transcription, or any time before the final render: fix mistranslated lines, adjust timing per segment, merge/split lines, then continue. Edits are marked and used in the dub + burned subtitles. For deeper editing use the Subtitle Studio (section 7).

### 4.4 Re-render without re-translating

Changed your mind about resolution/aspect/codec/subtitle burning? Use the render action (`POST /api/render/start` from the app's rendering screen): it re-uses the last mixed dub audio and subtitles, renders `Khmer_Dubbed_<resolution>_<codec>.mp4`, and finishes in a fraction of the original job. Voice/music volumes and burn-subtitles can be adjusted here.

## 5. Story Recap

Turn a long video into a short Khmer narrated recap:

1. Choose **style**: `movie_summary`, `dramatic`, `professional`, `emotional`, or `documentary`.
2. Choose **length**: `short` (~1 min), `medium` (~3 min), `long` (~6–7 min), or `custom` minutes (up to 30).
3. Pick the narrator voice (male by default) and speaking speed.
4. Start. Stages: transcribing (reuses an existing transcript when available) → analyzing story → writing recap → generating voice → clip selection → rendering.
5. **Script editing**: open the recap script, edit any paragraph's text, or press regenerate on a single paragraph — Gemini rewrites it from the same story analysis with a fresh angle. Everything you regenerate stays grounded in the transcript.

The pipeline analyzes characters, events and chronology from the transcript and selects matching video clips for each paragraph.

## 6. Khmer Voice Studio

Real Microsoft Khmer neural voices via Edge-TTS:

| Voice | Gender | Notes |
| --- | --- | --- |
| `km-KH-PisethNeural` | Male | Supports pitch. |
| `km-KH-SreymomNeural` | Female | Supports pitch. |

- **Preview** any voice with the sample sentence before using it (returns instant audio).
- Type text (up to 20,000 characters), then adjust **speed** (0.75–1.5), **pitch** (−20…+20) and **volume** (0–2).
- **Generate** creates a real job; with a project selected it exports `Voice_<label>.wav` and `.mp3` into that project's output folder (48 kHz WAV).
- If Google Cloud TTS is configured (service-account key added in API Management), its `km-KH` Wavenet voices appear in the catalog too.

> Only genuine Khmer voices are listed. Ids outside the `km-KH` voice family are rejected with a clear message; an unknown `km-KH` id falls back to a gender-matched Khmer voice, so a job never silently uses a non-Khmer voice.

## 7. Subtitle Studio

Full subtitle editing for a project:

- **Timeline** — every segment with start/end in milliseconds; nudge timings individually or shift everything at once by a delta (e.g. −250 ms for late audio).
- **Merge / Split** — combine short lines or split a long line at a chosen time.
- **Import** — replace segments from an existing `SRT`, `VTT`, `ASS`, or plain `TXT` file (paste the content; format is detected by your choice).
- **Styling** — font (`Noto Sans Khmer` recommended for Khmer glyphs), size, colors (ASS hex like `&H00FFFFFF`), outline, shadow, background box, position (bottom/top/center), and vertical margin. The style is used when subtitles are burned into the render.
- **Preview & export** — preview as text and export in **SRT / VTT / ASS / TXT**.

## 8. Speaker voices

When diarization ran, each detected speaker (SPEAKER_00, …) is a row with:

- **assigned Khmer voice** — change it per speaker; the choice propagates to all their lines;
- **confidence + review flag** — low-confidence assignments are flagged; review them, reassign individual lines to the correct speaker, and the uncertain marker clears.

This is how a two-person dialogue ends up with one male and one female Khmer voice.

## 9. API key management

Screen: **API Management** (providers: Gemini Translator, Google Cloud TTS, Pyannote Diarization).

| Action | What happens |
| --- | --- |
| **Add key** | Stored **Fernet-encrypted** in the backend database. Never shown again in full — only a masked preview (`AIza…x9Qf`). |
| **Test key** | Live probe: Gemini lists models; Google TTS counts km-KH voices; Pyannote verifies your HF token. Status becomes `ok`/`failed`. |
| **Delete** | Removes the key immediately. |
| **Provider status** | Shows where each provider is configured from (`env` vs `database`) and recent usage (tokens per Gemini call). |

**Rate-limit handling (why jobs keep going):** when Gemini returns 429/quota errors, the backend automatically backs off (2 s → 4 s → 8 s → 16 s) and then **switches to the next model in the chain** (e.g. `gemini-1.5-pro` → `gemini-2.0-flash` → `gemini-1.5-flash`). You'll see translation continue, usually at slightly different quality. Only if all models fail does the job fail — wait for your quota to reset and retry.

## 10. Settings & queue control

The **Settings** screen exposes the global engine configuration — the defaults every new job starts from:

| Group | Keys you can change |
| --- | --- |
| Translation | translator (`gemini_high`/`gemini_fast`), custom model, auto-switch on rate limits, quality mode, translation mode, target language |
| Transcription | whisper mode (`fast`/`accurate`/`auto_rescue`), diagnostics |
| Voice | TTS provider (`edge`/`google_cloud`), voice id / gender, speaking speed, timing sync, fix rushed lines, audio offset |
| Stems | `separate_mode` (`cpu`/demucs), which **stem parts** to keep: drums, bass, other, vocals, background music (each on/off) |
| Speakers | diarization on/off, review uncertain speakers |
| Output | resolution, aspect, encoder, codec, burn subtitles, subtitle style (font/size/colors/position) |
| Recap | recap flow mode |

- **Apply to a project** copies the whole global config onto one project.
- **Storage** shows disk free, total output size, and the upload cap (`max_upload_gb`).
- **Backend Connection** is where the server URL lives.
- **Queue controls** pause and resume processing globally (useful before a big upload or when you want the machine quiet for a while). Paused workers re-queue whatever they had pulled; nothing is lost.

## 11. History

The **History** screen lists every processing event per project (job completed / failed, with error details and timestamps), so you can audit what ran and when.

## 12. Outputs folder contents

All final files live on the **backend machine** under `KIKSMA_OUTPUT/<Project>/`:

| File | Description |
| --- | --- |
| `Khmer_Dubbed.mp4` | The final dubbed video. |
| `Khmer_Subtitles.srt` | Khmer subtitles. |
| `Khmer_Voice.wav` | Voice-only dub track. |
| `Original_Video.mp4` | Copy of the source video. |
| `Story_Recap.mp4`, `Story_Recap_Script.txt` | Recap video + narration script (after a recap job). |
| `Project_Settings.json` | Exact settings used by the job. |
| `Processing_Log.txt` | Stage-by-stage log. |
| `Voice_<label>.wav/.mp3` | Voice Studio exports. |
| `Khmer_Dubbed_<res>_<codec>.mp4` | Re-rendered variants. |

The app's output screen lists these with sizes and lets you open/share them (download happens from the backend storage you configured).

## 13. FAQ

**Which Khmer voices are available — are they real?**
Yes. Edge-TTS ships two genuine Microsoft `km-KH` neural voices: `km-KH-PisethNeural` (male) and `km-KH-SreymomNeural` (female). Ids outside the `km-KH` voice family are rejected; an unknown `km-KH` id falls back to a gender-matched Khmer voice, never a non-Khmer one. Google Cloud TTS adds more `km-KH` voices when configured.

**Does the recap invent plot details?**
No. The recap pipeline is explicitly constrained to analyze **only facts present in the transcript** — its analysis prompt forbids inventing plot events, characters or dialogue, and paragraph regeneration stays grounded in the same story analysis.

**A job failed mid-way — do I redo everything?**
No. Every stage writes checkpoints (`transcript.json`, `translation.json`, generated audio, …). Retry resumes from the last completed stage, and jobs interrupted by a backend restart are re-queued automatically on startup.

**Gemini hit its quota, is my job lost?**
No — backoff + auto model switching handles most 429s invisibly. If everything is exhausted, retry later; checkpoints avoid re-paying for completed stages.

**My upload is huge (multi-GB). Any advice?**
Keep the app and server on the same network, keep the screen open during upload (resumable chunks let you recover), and raise `KIKSMA_MAX_UPLOAD_GB` on the server if needed (default 8 GB).

**Where do I change the backend later?**
Settings → Backend Connection; the URL is re-validated and stored securely.

**The dub starts slightly too early/late.**
Adjust `audio_offset_ms` (shifts the whole dub track) or use the Subtitle Studio's shift action; then re-render.
