# Personal AI Ecosystem

Your own private, 24/7 personal AI assistant powered by **Hermes Agent** in Docker—accessible from any desktop browser (**Web App**) and from the official **iOS / Android app**, at home or on the go.

## What it can do

- **Chat from PC and phone:** use the built-in desktop Web App at your computer and the native Hermes Mobile App on your phone, with encrypted push notifications for replies, approvals, and reminders.
- **Remember you over time:** learns your preferences, projects, and routines (`USER.md`, `MEMORY.md`) and searches past conversations whenever needed.
- **Connect your everyday apps in 1 click:** link Google Calendar, Notion, Slack, and dozens of other tools directly from **Web App → Connect**—no manual API projects required.
- **Stay proactive:** ask for scheduled morning briefings, reminders, or live web research (via Tavily) delivered straight to your phone.
- **Help with code and GitHub:** inspect repositories, run commands in an isolated workspace, commit, and push—with automatic file snapshots (`/rollback`) so you can undo changes anytime.
- **Stay private and under your control:** runs on your own machine with no public ports open to the internet; only your own devices can reach it over private Tailscale HTTPS + password sign-in.

This repository contains only templates, scripts, and documentation. **Your passwords, API keys, and personal data stay local and are never committed to Git.**

---

## Repository structure

```text
ai-ecosystem/
├── README.md
├── .gitignore / .gitattributes
├── hermes/
│   ├── docker-compose.yml        # Pinned Hermes container, local port 9120, 4 GB RAM cap, persistent volume
│   ├── hermes.env.example        # Credentials template -> hermes/hermes.env
│   ├── config.example.yaml       # Initial assistant settings -> hermes/config.yaml
│   └── SOUL.example.md           # Assistant personality template -> hermes/SOUL.md
└── scripts/
    ├── init-hermes.ps1 / .sh     # Create local files from templates (never overwrites)
    └── push-hermes-config.ps1/.sh# Seed config.yaml & SOUL.md (auto-backs up live copy first)
```

---

## Models and capabilities

To keep responses fast, private (0-day ZDR), and well within the $10 OpenCode Go plan, everyday chat, native vision, and helper tasks run on **`deepseek-v4.1-flash`** (`low` reasoning effort by default; supported levels on OpenCode Go: `low`, `high`, `max`). **`muse-ember-1.1`** is the automatic fallback. High-drain $15/mo-tier models (Haiku, GPT-6 Luna, Kimi K3.2 Flash) are kept out of automatic routing:

| Task | Model / engine |
|---|---|
| Main chat, planning, native images (`image_input_mode: native`), and coding tasks | `deepseek-v4.1-flash` (`reasoning_effort: low`; switchable to `high` / `max` in-chat) |
| Automatic backup if the primary model is down | `muse-ember-1.1` |
| Post-turn `background_review` loop | **Disabled** (`auxiliary.background_review.enabled: false`) — memory/skills written only on explicit request or `/refine` |
| Weekly `curator` (prune-only, `consolidate: false` → 0 LLM calls) and `/review` | `curator`: `deepseek-v4.1-flash`; `/review` (`provider: auto`) inherits main model, effort, and fallback chain |
| Compression, Smart Approvals (`thinking` off), session titles, goal judge, MCP & `vision_analyze` tool fallback | `deepseek-v4.1-flash` (`low`; `approval` leaves effort unset so Hermes disables thinking for instant verdicts) |
| Chained voice chat (`auxiliary.voice_chat`) | Inherits main model and effort (`low`, keeping prompt cache warm) |
| Post-turn composer prompt suggestions | **Disabled** (`display.prompt_suggestions: false`) — avoids extra full-context replay calls after every turn |
| Voice note input (STT) | Local `faster-whisper` (`turbo`, Silero VAD, auto RAM unload after 5 min) |
| Web search & page reading | Tavily (no extra LLM calls) |
| Past chat search | Local SQLite search on demand (no extra LLM calls) |

- **Included capabilities (`platform_toolsets.cli`):** web search, terminal (`/opt/data/workspace`), files, native image analysis, local voice-note transcription (plus Edge TTS for chained voice chat), skills, todos, scheduled reminders (`cronjob`), long-term memory, session search, delegation, code execution, opt-in phone tools (`mobile_device`), and 1-click app connectors (`connections`).
- **Kept off by default to stay fast and lean:** headless Chromium `browser`, `computer_use`, autonomous LLM `tts` tool (chained voice chat playback via `/api/audio/speak` still works), `image_gen`, unused `google` LLM plugin, and multi-agent Kanban dispatcher (`agent.disabled_toolsets` applies across Web App, Mobile, and scheduled jobs).
- **Personal slash commands:** the skills `recap` (full status: calendar, reminders, todos, open items; also the 09:00 morning briefing) and `abbonamenti` (subscriptions table + renewal reminders) are invoked as `/recap` and `/abbonamenti` (a skill name is its slash command and autocompletes in the Web and Mobile apps; `quick_commands` aliases do not autocomplete when typed). Skills, memories and routines live in the `hermes_data` volume (covered by the backup zip), not in this repo.
- **Automatic context & safety hygiene:** file checkpoints before edits (`/rollback`, 7-day auto-prune), context compression capped at `120k` tokens (`proactive_prune_tokens: 0` so warm 97–98%-discounted prompt caches are never broken mid-session, keeping free cold-cache pruning + `idle_compact_after_seconds: 3600`), weekly skill curation in prune-only mode (`curator.consolidate: false` — no LLM merge pass, stale skills archived only), and full searchable chat history preserved in SQLite (`sessions.auto_prune: false`). The post-turn background review loop is disabled (`auxiliary.background_review.enabled: false`): memory and skills are written only on explicit in-chat request, never automatically.

---

## Requirements

- Git
- Docker Desktop (Windows/macOS — recommend **6–8 GiB** VM RAM in *Settings → Resources*) or Docker Engine with Compose (Linux)
- An [OpenCode Go](https://opencode.ai) subscription and API key
- A [Tailscale](https://tailscale.com) account (free personal tier) on your computer and phone
- A [Tavily](https://app.tavily.com) API key (1,000 searches/month free)

Tested versions: Hermes Agent **1.0.8**, Docker Compose **5.8.1**. The Hermes image is pinned by digest in `hermes/docker-compose.yml`.

### Windows first-time prerequisites

Run PowerShell as Administrator, then reboot:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
wsl --install --no-distribution
```

After reboot, start Docker Desktop and verify:

```powershell
git --version; docker info --format "Docker Engine: {{.ServerVersion}}"
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

---

## Setup from scratch

### 1. Configure OpenCode Go

In the OpenCode Console:

1. Subscribe to Go and configure billing.
2. Disable **Use balance / Extra Usage** if you want a hard cap at your included quota.
3. Disable **Allow paid endpoints that train on request data**.
4. Set **Regions / privacy** to allow your chosen models (DeepSeek may require the Global region).
5. Generate an API key for Hermes.

### 2. Clone and initialize templates

**Windows PowerShell:**

```powershell
git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
```

**Linux / macOS:**

```bash
git clone https://github.com/samuele-lolli/ai-ecosystem.git ~/ai-ecosystem
cd ~/ai-ecosystem
chmod +x scripts/*.sh
./scripts/init-hermes.sh
```

Edit `hermes/SOUL.md` (replace `{{NOME}}` with your name) and fill `OPENCODE_GO_API_KEY` and `TAVILY_API_KEY` in `hermes/hermes.env`. If you are outside `Europe/Rome` or speak another language, also update `TZ` in `hermes/hermes.env` plus `timezone` and `stt.language` in `hermes/config.yaml`.

### 3. Generate Web App & Mobile App credentials (no plaintext password on disk)

Credentials are stored in `hermes/hermes.env` as an **`scrypt` password hash** and a **32-byte random signing secret** (loaded by Docker Compose in `format: raw` so `$` characters are never altered).

Start the container once, then generate your hash and secret via hidden prompt:

**Windows PowerShell:**

```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d

$OutputEncoding = New-Object Text.UTF8Encoding($false)
$user = Read-Host "Webapp username (e.g. admin)"
$sec  = Read-Host "Webapp password" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
$pw   = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
$hash = ($pw + "`n") | docker exec -i -u hermes hermes-gateway python -c "import sys; from plugins.dashboard_auth.basic import hash_password; print(hash_password(sys.stdin.readline().rstrip('\r\n')))"
$pw   = $null
if (-not ($hash -match '^scrypt\$')) { throw "Invalid hash generated" }
$rand = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($rand)
$secret = [Convert]::ToBase64String($rand)

$envFile = "$HOME\ai-ecosystem\hermes\hermes.env"
$lines = Get-Content $envFile | ForEach-Object {
  if ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_USERNAME=') { "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=$user" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=') { "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=$hash" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_SECRET=') { "HERMES_DASHBOARD_BASIC_AUTH_SECRET=$secret" }
  else { $_ }
}
[IO.File]::WriteAllText($envFile, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
```

**Linux / macOS (`bash` & `zsh`):**

```bash
(cd ~/ai-ecosystem/hermes && docker compose up -d)
printf "Webapp username (e.g. admin): "; IFS= read -r USER_NAME
printf "Webapp password: "; stty -echo; IFS= read -r PW; stty echo; printf "\n"
HASH=$(printf '%s\n' "$PW" | docker exec -i -u hermes hermes-gateway python -c "import sys; from plugins.dashboard_auth.basic import hash_password; print(hash_password(sys.stdin.readline().rstrip('\r\n')))")
unset PW
case "$HASH" in scrypt\$*) ;; *) echo "Invalid hash generated" >&2; exit 1 ;; esac
SECRET=$(openssl rand -base64 32)
ENV_FILE="$HOME/ai-ecosystem/hermes/hermes.env"
USER_NAME="$USER_NAME" HASH="$HASH" SECRET="$SECRET" ENV_FILE="$ENV_FILE" python3 - <<'PY'
import os, pathlib
p = pathlib.Path(os.environ["ENV_FILE"])
updates = {
    "HERMES_DASHBOARD_BASIC_AUTH_USERNAME": os.environ["USER_NAME"],
    "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH": os.environ["HASH"],
    "HERMES_DASHBOARD_BASIC_AUTH_SECRET": os.environ["SECRET"],
}
out = []
for line in p.read_text(encoding="utf-8").splitlines():
    key = line.split("=", 1)[0]
    out.append(f"{key}={updates[key]}" if key in updates else line)
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
chmod 600 "$ENV_FILE"
```

### 4. Set up Tailscale Serve (private HTTPS) and start Hermes

1. Install **Tailscale** on your computer (`winget install Tailscale.Tailscale` on Windows, or [tailscale.com/download](https://tailscale.com/download)) and on your phone, and sign in to the same account on both.
2. In the [Tailscale Admin Console](https://login.tailscale.com/admin/dns), enable **MagicDNS** and **HTTPS Certificates**.
3. Expose loopback port `9120` privately to your tailnet over HTTPS:
   ```powershell
   tailscale serve --bg 9120
   tailscale serve status
   ```
   Copy your `https://<host>.<tailnet>.ts.net` URL and set it as `webapp.public_url` in your local `hermes/config.yaml`.
4. Seed initial config and apply `hermes.env`:
   ```powershell
   cd $HOME\ai-ecosystem
   .\scripts\push-hermes-config.ps1
   cd $HOME\ai-ecosystem\hermes
   docker compose up -d
   ```
   *(Linux/macOS: `./scripts/push-hermes-config.sh && (cd hermes && docker compose up -d)`.)*

### 5. Connect PC Browser, Mobile App, and external apps

- **PC Browser (Web App):** open `https://<host>.<tailnet>.ts.net` (or `http://127.0.0.1:9120`) and sign in with your username and password.
- **Official Hermes Mobile App (iOS / Android):** with Tailscale active on your phone, tap **Connect to self-hosted**, enter `https://<host>.<tailnet>.ts.net`, and sign in. Open **Settings → Notifications** to pair E2E-encrypted push alerts, Live Activity, and `deliver: push` cron reminders. Optionally grant individual phone capabilities under **Device Access** (all start off by default).
- **Apps (Google Calendar, Notion, Slack, etc.):** connect them in one click inside **Web App → Connect** (enabled via the `connections` toolset; credentials are stored in `/opt/data/auth.json` inside the persistent volume).

### 6. Verify

```powershell
docker logs hermes-gateway --tail=30
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway hermes fallback check
docker exec -u hermes hermes-gateway hermes security
docker exec -u hermes hermes-gateway hermes plugins list --plain
# Auth gate check (must return HTTP 401; /api/status returns 200 with auth_required: true):
# Windows PowerShell:
curl.exe -s -o NUL -w "%{http_code}\n" http://127.0.0.1:9120/api/sessions
# Linux / macOS:
# curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9120/api/sessions
```

---

## GitHub workflow (inside the container)

Hermes operates inside `/opt/data/workspace` (isolated from your host checkout).

1. Install the official GitHub CLI (`gh`) once into the persistent `/opt/data/bin` directory (works in PowerShell, `bash`, and `zsh`):
   ```bash
   docker exec -u hermes hermes-gateway python -c "import json,os,platform,shutil,tarfile,tempfile,urllib.request as u; a='arm64' if platform.machine() in ('aarch64','arm64') else 'amd64'; v=json.load(u.urlopen('https://api.github.com/repos/cli/cli/releases/latest'))['tag_name'].lstrip('v'); d=tempfile.mkdtemp(); t=os.path.join(d,'gh.tgz'); u.urlretrieve(f'https://github.com/cli/cli/releases/download/v{v}/gh_{v}_linux_{a}.tar.gz',t); tarfile.open(t).extractall(d,filter='data'); os.makedirs('/opt/data/bin',exist_ok=True); dst='/opt/data/bin/gh'; shutil.move(os.path.join(d,f'gh_{v}_linux_{a}','bin','gh'),dst); os.chmod(dst,0o755); shutil.rmtree(d); print('Installed gh',v)"
   ```
2. Authenticate GitHub CLI once and configure Git identity:
   ```bash
   docker exec -it -u hermes hermes-gateway gh auth login
   docker exec -u hermes hermes-gateway git config --global user.name "Your Name"
   docker exec -u hermes hermes-gateway git config --global user.email "you@example.com"
   ```
3. Clone a repository into the persistent workspace as `hermes`:
   ```bash
   docker exec -u hermes hermes-gateway git clone https://github.com/<user>/<repo>.git /opt/data/workspace/<repo>
   ```
4. Ask Hermes from the Web App or Mobile App to inspect, edit, commit, and push.

`GH_CONFIG_DIR=/opt/data/.config/gh`, `GIT_CONFIG_GLOBAL=/opt/data/.gitconfig`, and `PATH` including `/opt/data/bin` keep `gh` and Git identity shared cleanly between `docker exec` and the agent's isolated terminal shell (`/opt/data/home`) across container recreations. Always pass `-u hermes` on manual `docker exec` commands touching `/opt/data`. Force pushes, mirrors, and unattended/cron pushes are denied by `approvals.deny`.

---

## Daily operation (Web App first)

After initial bootstrap, **the Docker volume `hermes_data` (`/opt/data`) is the live source of truth**:

- **Everyday changes (apps via Connect, settings, persona, memories, skills, cron jobs):** manage them directly in the **Web App**—no host file edits or scripts required.
- **Host-side updates (rare):**
  - Updated `hermes/hermes.env` (e.g. rotated password) or `hermes/docker-compose.yml` (e.g. bumped pinned image digest): run `cd hermes; docker compose up -d` (Linux/macOS: `(cd hermes && docker compose up -d)`).
  - If you intentionally push a host `hermes/config.yaml` or `SOUL.md` via `push-hermes-config`, the script automatically backs up the live `/opt/data` copy to `/opt/data/backups/pre-push-*` first.

---

## Backup and restore

All live assistant state—`config.yaml`, `SOUL.md`, `auth.json` (connected apps), `state.db` (sessions), `memories/`, cron jobs, skills, `gh` binary/credentials (`/opt/data/bin`, `/opt/data/.config/gh`), and mobile push pairing (`plugin-data/`)—lives inside the `hermes_data` volume. Nested `.git` directories inside `/opt/data/workspace` are excluded automatically. **Backups contain credentials and tokens: store them outside the repository (e.g. `$HOME/hermes-backups`) and never share or commit them.**

Create a hot, WAL-safe snapshot while Hermes is running (add `--routines-paused` **only** when cloning to a second machine; omit it for primary disaster-recovery backups so restored cron jobs remain active):

**Windows PowerShell:**

```powershell
New-Item -ItemType Directory -Force -Path "$HOME\hermes-backups" | Out-Null
docker exec -u hermes hermes-gateway hermes backup -o /opt/data/backups/hermes-backup.zip
docker cp "hermes-gateway:/opt/data/backups/hermes-backup.zip" "$HOME\hermes-backups\hermes-backup-$(Get-Date -Format 'yyyyMMdd-HHmm').zip"
docker exec -u hermes hermes-gateway rm -f /opt/data/backups/hermes-backup.zip
```

**Linux / macOS:**

```bash
mkdir -p "$HOME/hermes-backups"
docker exec -u hermes hermes-gateway hermes backup -o /opt/data/backups/hermes-backup.zip
docker cp "hermes-gateway:/opt/data/backups/hermes-backup.zip" "$HOME/hermes-backups/hermes-backup-$(date +%Y%m%d-%H%M).zip"
docker exec -u hermes hermes-gateway rm -f /opt/data/backups/hermes-backup.zip
```

Restore onto a fresh or stopped host (run `init-hermes` first on a brand-new host so `hermes/hermes.env` exists; stop `hermes-gateway` so SQLite is not locked; pass `--entrypoint` so `s6-overlay` does not boot concurrently during import; restore `+x` on `/opt/data/bin` after `.zip` extraction):

**Windows PowerShell:**

```powershell
cd $HOME\ai-ecosystem
Push-Location hermes; docker compose stop; Pop-Location
$image = (Select-String -Path hermes\docker-compose.yml -Pattern '^\s*image:\s*(\S+)').Matches[0].Groups[1].Value
docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME\hermes-backups:/backups:ro" $image import --force /backups/<file>.zip
docker run --rm --entrypoint sh -v hermes_data:/opt/data $image -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
Push-Location hermes; docker compose up -d; Pop-Location
```

**Linux / macOS:**

```bash
(cd hermes && docker compose stop)
IMAGE=$(awk '/^[[:space:]]*image:/{print $2; exit}' hermes/docker-compose.yml)
docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME/hermes-backups:/backups:ro" "$IMAGE" import --force /backups/<file>.zip
docker run --rm --entrypoint sh -v hermes_data:/opt/data "$IMAGE" -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
(cd hermes && docker compose up -d)
```

---

## Security and privacy

- **Loopback-only port + private HTTPS:** Docker publishes `127.0.0.1:9120:9120` only (unreachable from LAN or the public internet). Remote access uses Tailscale Serve (WireGuard + TLS, tailnet-only).
- **Fail-closed authentication:** `webapp.host: "0.0.0.0"` inside the container engages Hermes's mandatory auth gate. Login uses constant-time `scrypt` verification, `429` rate limiting, HMAC-SHA256 `HttpOnly`/`SameSite=Lax`/`Secure` cookies with logout revocation, `native_pkce` for the Mobile App, and `dashboard.trusted_proxies` restricted strictly to the deterministic Docker bridge gateway (`172.30.91.1`).
- **Secrets isolated from Git:** `*.env`, `config.yaml`, `SOUL.md`, `auth.json`, pairing/session JSON files, databases, logs, and backup archives are excluded by `.gitignore`. `hermes/hermes.env` is loaded via `format: raw` and restricted to owner-only permissions.
- **Container hardening:** pinned image digest, non-root `hermes` runtime user (`10000:10000`), `no-new-privileges:true`, `stop_grace_period: 30s`, `10m` × 3 log rotation, 4 GB RAM cap, and 512 PID limit.
- **Runtime guardrails:** `approvals.deny` blocks secret-printing patterns, credential paths, `curl|sh` / `wget|sh` pipelines, and force/mirror pushes. It is a guardrail, **not a full sandbox**—terminal and code execution remain powerful tools.
- **Data flows:**
  - *Mobile push:* `hermes-mobile-app-connector` encrypts notification previews end-to-end (AES-256-GCM) and sends only counts/HMAC ids in Live Activity snapshots.
  - *Web App Connect:* connected third-party apps (e.g. Google Calendar) route OAuth and tool calls through the Nous Tool Gateway.
  - *LLM provider:* no `*-contributor*` training-opt-in models are configured; verify current OpenCode Go retention/ZDR badges in the OpenCode Console before handling confidential data.
