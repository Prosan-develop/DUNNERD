# Deployment — KIKSMA AI VIDEO STUDIO

Taking the backend from `uvicorn --reload` on a laptop to a stable, secured server. The Flutter app is distributed as an APK/AAB (see `BUILD_APK.md`); only the backend is deployed.

---

## 1. Local production run

Run several Uvicorn workers (HTTP handling). The **job queue is in-process**, so keep one backend instance per machine and scale its workers with `KIKSMA_WORKERS` instead:

```bash
cd backend
source .venv/bin/activate
export KIKSMA_SECRET_KEY="$(python -c 'import secrets; print(secrets.token_urlsafe(48))')"
uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 4 --no-access-log
```

> `--reload` must be OFF in production. Note that with multiple Uvicorn worker processes the in-memory job queue exists per process; single-instance deployments (default `--workers 1` in the Dockerfile, or `KIKSMA_WORKERS` ≥ 2 inside one process) are the supported topology. Jobs persist in SQLite, so a restart recovers them.

### 1.1 systemd unit

`/etc/systemd/system/kiksma.service`:

```ini
[Unit]
Description=KIKSMA AI VIDEO STUDIO backend
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=kiksma
Group=kiksma
WorkingDirectory=/opt/kiksma/backend
EnvironmentFile=/opt/kiksma/backend/.env
ExecStart=/opt/kiksma/backend/.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 1
Restart=on-failure
RestartSec=5
# Uploaded videos + outputs can be large; don't kill mid-write:
TimeoutStopSec=60
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now kiksma
systemctl status kiksma
```

`EnvironmentFile` loads your `.env` (all `KIKSMA_*` variables, `GEMINI_API_KEY`, …). The Docker image already defaults `KIKSMA_DATA_DIR=/data` and `KIKSMA_OUTPUT_DIR=/data/KIKSMA_OUTPUT`; on a bare server keep the repo-relative defaults or point both at a dedicated disk.

## 2. Reverse proxy (nginx)

WebSocket progress **and** multi-GB uploads both need special directives:

```nginx
server {
    listen 80;
    server_name video.example.com;

    # Large resumable uploads — never buffer to disk, never cap size:
    client_max_body_size 0;
    proxy_request_buffering off;

    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;

        # WebSocket upgrade for /ws/jobs (and everything else):
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $proxy_connection;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # Long processing/upload timeouts:
        proxy_read_timeout  3600s;
        proxy_send_timeout  3600s;
        proxy_connect_timeout 60s;
    }
}
```

`proxy_read_timeout 3600` matters: chunked uploads and long-polling WS idle frames (`{"ping": true}` every 15 s) must not be cut. Add the `map` for `$proxy_connection` in the `http {}` block:

```nginx
map $http_upgrade $proxy_connection {
    default upgrade;
    '' close;
}
```

## 3. HTTPS

```bash
sudo apt install certbot python3-certbot-nginx
sudo certbot --nginx -d video.example.com
```

Certbot rewrites the server block to 443 with a redirect from 80. Notes:

- Keep **force-HTTPS** on (certbot's redirect does this).
- The app talks to `https://video.example.com` — set that exact URL in **Settings → Backend Connection**. Plain `http://` on a public deployment exposes tokens and video data.
- Certificates renew automatically (`certbot renew` systemd timer).
- Behind a TLS-terminating proxy, Uvicorn still serves plain HTTP on 8000 — bind it to `127.0.0.1` so the port is not directly reachable.

## 4. Docker

The image is `python:3.12-slim` + FFmpeg; data and outputs live on a single volume `/data`.

```bash
cd backend
cp .env.example .env         # set KIKSMA_SECRET_KEY + GEMINI_API_KEY
docker compose up -d --build
curl -s http://localhost:8000/health
```

`docker-compose.yml` (as shipped) mounts a named volume `kiksma-data` at `/data`, which holds **both** the SQLite DB (`/data/kiksma.db`, because `KIKSMA_DATA_DIR=/data`) **and** the outputs (`/data/KIKSMA_OUTPUT`). The image has a built-in `HEALTHCHECK` hitting `/health` every 30 s.

For a bind-mount instead of a named volume (easier backups):

```yaml
services:
  kiksma-backend:
    build: .
    env_file: .env
    ports: ["8000:8000"]
    volumes:
      - /srv/kiksma/data:/data      # DB + uploads + work + outputs
    restart: unless-stopped
```

### Optional GPU (NVIDIA, for Whisper/Demucs)

Uncomment the commented block already present in `docker-compose.yml`:

```yaml
    # deploy:
    #   resources:
    #     reservations:
    #       devices:
    #         - driver: nvidia
    #           count: all
    #           capabilities: [gpu]
```

Then set `KIKSMA_WHISPER_DEVICE=cuda` and `KIKSMA_WHISPER_COMPUTE=float16` in `.env` (requires the NVIDIA container toolkit and CUDA-enabled torch build for Demucs/pyannote).

## 5. Scaling notes

| Concern | How to scale |
| --- | --- |
| Database | SQLite (single file `data/kiksma.db`) is fine for one server. For multi-process/HA setups swap to Postgres by changing the SQLAlchemy URL in the DB session layer — the schema is plain SQLAlchemy 2.0. Keep `KIKSMA_DATA_DIR` shared or migrate `data/work` checkpoints too (they power job resume). |
| Job throughput | `KIKSMA_WORKERS` (default 2) = concurrent pipelines inside one process. Whisper `large-v3` + rendering are the bottlenecks; add CPU/RAM or a GPU before adding workers. One backend instance per machine; job recovery requeues interrupted work after any restart. |
| Upload size | `KIKSMA_MAX_UPLOAD_GB` (default 8) — raise it for feature-length 4K sources; nginx `client_max_body_size 0` already allows it. |
| Disk | Outputs + `data/work` both grow; monitor with `GET /api/settings/storage` and prune old project folders (`DELETE /api/projects/{id}?confirm=true`). Temp files (`data/tmp`) are auto-cleaned hourly after 24 h. |

## 6. Security checklist

- [ ] **`KIKSMA_SECRET_KEY` is a long random value** (not the `change-me…` default). It signs JWTs **and** derives the Fernet key encrypting provider keys. ⚠️ **Rotating it invalidates every stored encrypted API key — users must re-add keys in API Management afterwards.**
- [ ] **`KIKSMA_AUTH_ENABLED=true`** in production. `false` opens every endpoint with no token.
- [ ] **`KIKSMA_CORS_ORIGINS`** tightened to your exact origins (comma-separated). `*` is for development only.
- [ ] **Port 8000 not exposed publicly** without auth: bind Uvicorn to `127.0.0.1` behind the proxy, or firewall it (`ufw deny 8000`). Never publish the port directly when auth is disabled.
- [ ] `.env` is readable only by the service user (`chmod 600`), git-ignored, and never baked into images.
- [ ] Provider keys stored via API Management are encrypted at rest and masked in every response — raw keys never appear in logs.
- [ ] **Backups**: `data/kiksma.db` (accounts, projects, jobs, provider keys, settings, history) + `KIKSMA_OUTPUT/` (deliverables) + `data/work/` (optional: in-flight checkpoints). E.g. nightly: `sqlite3 data/kiksma.db ".backup '/backups/kiksma-$(date +%F).db'"` + rsync of `KIKSMA_OUTPUT/`.
- [ ] Update packages regularly (`pip list --outdated`); `cryptography`/`PyJWT` track security releases.

## 7. Monitoring

| What | How |
| --- | --- |
| Liveness | `GET /health` → `{"ok": true, "app": ..., "version": "1.0.0"}` (the Docker HEALTHCHECK uses it every 30 s). |
| Logs | Everything goes to stdout/stderr in the format `%(asctime)s %(levelname)s [%(name)s]` — capture with journald (`journalctl -u kiksma -f`) or Docker (`docker logs -f kiksma-backend`). Loggers: `kiksma` (startup), `kiksma.pipeline.*` (per-job stages), `kiksma.jobs` (queue), `kiksma.ws`, `kiksma.gemini` (rate-limit warnings). |
| Queue state | `GET /api/jobs?status=processing` / `?status=failed`; failed jobs carry their error string. |
| Disk | `GET /api/settings/storage` (disk free + outputs size). |
| API usage | `GET /api/providers/status` → `recent_usage` (Gemini tokens per call). |
| Processing audit | `GET /api/history` (job_completed / job_failed events with details). |

## 8. Backup script example

Nightly cron-friendly script (adjust paths):

```bash
#!/usr/bin/env bash
set -euo pipefail
STAMP=$(date +%F)
BACKUP_ROOT=/srv/backups/kiksma
KIKSMA_DIR=/opt/kiksma/backend

mkdir -p "$BACKUP_ROOT/$STAMP"
# consistent DB snapshot (safe while the backend is running):
sqlite3 "$KIKSMA_DIR/data/kiksma.db" ".backup '$BACKUP_ROOT/$STAMP/kiksma.db'"
# deliverables + checkpoints:
rsync -a --delete "$KIKSMA_DIR/KIKSMA_OUTPUT/" "$BACKUP_ROOT/$STAMP/KIKSMA_OUTPUT/"
rsync -a "$KIKSMA_DIR/data/work/" "$BACKUP_ROOT/$STAMP/work/"
# keep 14 days:
find "$BACKUP_ROOT" -maxdepth 1 -type d -mtime +14 -exec rm -rf {} +
```

Restore = stop the service, copy the DB + outputs back into place, start it; queued jobs in the recovered DB are requeued on startup from their checkpoints.

## 9. Update procedure

```bash
sudo systemctl stop kiksma          # or: docker compose down
cd /opt/kiksma && git pull
cd backend && .venv/bin/pip install -r requirements.txt
sudo systemctl start kiksma
```

(Docker: `git pull && docker compose up -d --build`.)

What happens to running work on restart:

1. `init_db()` applies schema state; startup logs `Startup complete. Jobs recovered: N`.
2. Jobs that were `processing`/`waiting` when the backend stopped are **requeued automatically** with the note *"Recovered after backend restart; resuming from last checkpoint."*
3. Each pipeline stage checks its checkpoint under `data/work/<project>/<job>/` (`transcript.json`, `translation.json`, TTS segment MP3s, `analysis.json`, `recap_script.json`, …), so resumed jobs redo only the interrupted stage — transcription and translation are never re-billed if they had already completed.

Mobile clients need no update when the backend changes version — the API is versioned by compatibility, and the app only stores the base URL.
