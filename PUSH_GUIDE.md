# KIKSMA AI VIDEO STUDIO — GitHub Push Guide

The local project is a **fully prepared git repository**: 11 organized commits
(all pre-flight checks passed — backend tests 39/39, Dart imports/assets, CI
workflows, docs-vs-code audit, runtime boot smoke test, no hardcoded secrets),
124 files, clean working tree, branch
`main`. The only thing left is the `git push` — this sandbox has no GitHub
credentials (its internal token cannot create or write to repositories), so
the push happens in one of the two ways below.

Target repo: `https://github.com/Prosan-develop/kiksma-ai-video-studio` (private)

---

## Option A — Push it yourself from your machine (recommended, nothing shared)

### 1. Create the empty repo
1. Go to <https://github.com/new>
2. Repository name: `kiksma-ai-video-studio`
3. Owner: `Prosan-develop` · Visibility: **Private**
4. **Do NOT** check "Add a README", ".gitignore" or "license" (the repo must be
   completely empty so the push is accepted).
5. Click **Create repository**.

### 2. Get the project
Download `kiksma-ai-video-studio.zip` **and** `make-commits.sh` (both delivered
alongside this guide), then:

```bash
unzip kiksma-ai-video-studio.zip
bash make-commits.sh kiksma-ai-video-studio   # recreates the complete history locally (11 commits, all 124 files incl. every audit fix)
cd kiksma-ai-video-studio
```

(`make-commits.sh` is the one-shot bootstrap script. If your git is older
than 2.28 and `git init -b main` fails, run `git branch -M main` after it.)

### 3. Push
```bash
git remote add origin https://github.com/Prosan-develop/kiksma-ai-video-studio.git
git push -u origin main
```

Done. GitHub will detect both workflows on push.

---

## Option B — Let the agent push from the sandbox

1. Create the empty repo exactly as in Option A step 1.
2. Create a **fine-grained Personal Access Token**:
   <https://github.com/settings/personal-access-tokens/new>
   - Repository access: **Only select repositories** → `kiksma-ai-video-studio`
   - Permissions → Contents: **Read and write** (nothing else needed)
   - Short expiration (e.g. 7 days)
3. Send the token in the chat (or upload it as a file) together with "repo is
   created". The agent will add the remote, push `main`, then you **revoke the
   token** immediately after confirmation.

---

## After the push — CI builds your APK

1. On GitHub open the repo → **Actions** tab.
2. The `build-apk.yml` workflow runs automatically on push to `main`
   (or trigger it manually: Actions → *Build APK & AAB* → **Run workflow**).
3. When it finishes (~10–20 min on first run), open the run and download the
   `app-release-apk` artifact — that is your installable APK.
   The `backend-tests` workflow runs the 39 pytest tests the same way.

## After CI — runtime keys the app/backend still need

These are **not** hard-coded anywhere; you provide them at runtime:

| What | Where | Why |
|---|---|---|
| `GEMINI_API_KEY` | Mobile: Settings → API Keys screen (stored encrypted) | real translation / recap |
| `faster-whisper` model | backend auto-downloads on first transcribe (`--model_size` in settings) | ASR |
| Internet access | backend host | Edge-TTS km-KH voices stream from Microsoft |

---

## Commit history

`make-commits.sh` recreates exactly this history (11 commits; hashes differ
per machine — commit timestamps differ — but the tree content is identical to
the verified deliverable zip):

```
chore: project skeleton (README, .gitignore) + CI workflows
feat(backend): core foundation - config, security, errors, DB session, entities, utils
feat(backend): AI services - Gemini client with rate-limit fallback, prompts, Edge-TTS & Google-TTS providers
feat(backend): services - Whisper ASR, diarization, audio timeline mixing, renderer, stem separator, storage, job manager
feat(backend): checkpointed pipelines - translation, recap and render workers
feat(backend): REST API - 11 route modules, WebSocket progress, FastAPI app
test(backend): 39 tests incl. real-FFmpeg E2E pipeline verification
feat(backend): containerized deployment - Dockerfile + docker-compose
feat(mobile): Flutter core - app bootstrap, Midnight Blue theme, models, Dio API client with resumable uploads, Riverpod providers, Android config, assets
feat(mobile): 13 feature screens + shared widgets (dashboard, projects, queue, subtitle studio, recap, voice studio, render, settings, API keys, history)
docs: installation, build-APK, deployment, API reference, user guide, testing report
```
