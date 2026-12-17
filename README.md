# Personal AI Ecosystem

A reproducible, security-hardened **Hermes Agent** stack in Docker, accessed through the built-in **Hermes Web App** (PC browser) and the official **Hermes Mobile App** (iOS/Android) over private HTTPS.

- **Single process, single loopback port (`127.0.0.1:9120`):** `hermes gateway run` serves the prebuilt Desktop-grade Web App and the authenticated Mobile App API—no legacy Dashboard (`9119`), no third-party chat wrappers, and no LAN or public port exposure.
- **Private remote access:** [Tailscale Serve](https://tailscale.com/kb/1312/serve) terminates HTTPS on your machine (`https://<host>.<tailnet>.ts.net`) for your devices only, layered over Hermes's fail-closed `scrypt` authentication gate.
- **Persistent personal assistant:** long-term memory (`USER.md`, `MEMORY.md`), SQLite FTS5 session search, E2E-encrypted mobile push notifications (`deliver: push`), optional opt-in phone tools (`mobile_device`), Tavily web search, Google Calendar (Calendar-only OAuth), and GitHub repository workflows.

The repository contains only templates, scripts and documentation. **Your credentials, hashes, tokens and runtime data are created locally and are never intentionally committed.**

---

## Repository map

```text
ai-ecosystem/
├── README.md
├── .gitignore / .gitattributes
├── hermes/
│   ├── docker-compose.yml        # Hermes gateway, pinned image, 127.0.0.1:9120, native volume
│   ├── .env.example              # Secret template -> hermes/.env
│   ├── config.example.yaml       # Hermes template -> hermes/config.yaml
│   └── SOUL.example.md           # Persona template -> hermes/SOUL.md
└── scripts/
    ├── init-hermes.ps1 / .sh     # Create local files from templates (never overwrites)
    └── push-hermes-config.ps1/.sh# Sync config.yaml & SOUL.md (0600) and restart
```

---

## Architecture and model routing

All inference routes through **OpenCode Go** (`opencode-go`) exclusively for Hermes Agent:

| Operation | Model / behavior |
|---|---|
| Main chat, planning and coding delegation | `deepseek-v4-pro` on `opencode-go` |
| Automatic fallback on primary outage | `gpt-6-luna` on `opencode-go` |
| Post-turn memory/skill review (`background_review`) | Inherit `deepseek-v4-pro` (warm prompt cache, `120k` input cap) |
| Explicit `/review` command | `claude-haiku-5-5` on `opencode-go` |
| Compression, titles, vision, smart approval, curator, goal judge, query rewrite | `deepseek-v4.1-flash` |
| Web search and extraction | Tavily (`web_extract` is deterministic, no auxiliary LLM) |
| Historical session search | SQLite FTS5, on demand (no auxiliary LLM) |
| Memory | `MEMORY.md`, `USER.md`, session history and procedural skills |

- **Interfaces:** Hermes Gateway Webapp (browser UI on port `9120`, prebuilt inside the image) + official Hermes Mobile App (*Connect to self-hosted*) via the official `hermes-mobile-app-connector` plugin.
- **Toolsets (`platform_toolsets.cli`):** `web`, `terminal` (defaulting to `/opt/data/workspace`), `file`, `vision`, `skills`, `todo`, `cronjob`, `memory`, `session_search`, `clarify`, `delegation`, `code_execution`, `mobile_device`. Chromium browser, voice TTS/STT and image generation are intentionally omitted to keep latency and RAM low.
- **Mobile device access:** `hermes-mobile-app-connector` provides E2E-encrypted push notifications (AES-256-GCM previews via APNs/FCM), Live Activity snapshots, `deliver: push` for proactive cron reminders, and 16 `mobile_device` tools (calendar, reminders, health, contacts, location, alarms, timers). **Every device capability starts off** until explicitly granted inside the mobile app.

---

## Requirements

- Git
- Docker Desktop (Windows/macOS) or Docker Engine with Compose (Linux)
- An [OpenCode Go](https://opencode.ai) subscription and API key
- A [Tailscale](https://tailscale.com) account (free personal tier) on your computer and phone for private HTTPS remote access
- A [Tavily](https://app.tavily.com) API key (1,000 searches/month free)

Tested versions: Hermes Agent **1.0.4**, Docker Compose **5.8.1**. The Hermes image is pinned by digest in `hermes/docker-compose.yml`.

### Windows prerequisites (first time only)

Run PowerShell as Administrator, then reboot:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
wsl --install --no-distribution
```

After reboot, open Docker Desktop and wait for the engine to start. Verify:

```powershell
git --version; docker info --format "Docker Engine: {{.ServerVersion}}"; wsl --status
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

---

## Setup from scratch

### 1. OpenCode Go settings

In the OpenCode Console:

1. Subscribe to Go and configure billing.
2. Disable **Use balance / Extra Usage** if you do not want pay-as-you-go charges beyond included limits.
3. Disable **Allow paid endpoints that train on request data**.
4. Configure **Regions / privacy** as required by your models (DeepSeek may require the Global region).
5. Generate an API key for Hermes. Never commit it.

### 2. Initialize local files

**Windows PowerShell:**

```powershell
git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
```

**Linux / macOS / VPS:**

```bash
git clone https://github.com/samuele-lolli/ai-ecosystem.git ~/ai-ecosystem
cd ~/ai-ecosystem
chmod +x scripts/*.sh
./scripts/init-hermes.sh
```

Edit `hermes/SOUL.md` (replace `{{NOME}}` with your name) and set `OPENCODE_GO_API_KEY` and `TAVILY_API_KEY` in `hermes/.env`.

### 3. Generate Web App & Mobile App credentials (no plaintext password on disk)

Hermes's non-loopback auth gate (`webapp.host: "0.0.0.0"` inside the container) fails closed unless an auth provider is configured. Credentials live in `hermes/.env` as an **`scrypt` password hash** and a **32-byte signing secret** (read with `format: raw` in Docker Compose so `$` characters are never interpolated, and never overwritten by `push-hermes-config`).

First start the container once (or use an ephemeral container from the pinned image) to generate your hash and signing secret without echoing or saving the plaintext password:

**Windows PowerShell:**

```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d

# Hidden password prompt -> computes scrypt hash + 32-byte base64 secret directly into hermes/.env
$user = Read-Host "Webapp username (e.g. admin)"
$sec  = Read-Host "Webapp password" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
$pw   = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
$hash = ($pw + "`n") | docker exec -i -u hermes hermes-gateway python -c "import sys; from plugins.dashboard_auth.basic import hash_password; print(hash_password(sys.stdin.readline().rstrip('\r\n')))"
$pw   = $null
$rand = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($rand)
$secret = [Convert]::ToBase64String($rand)

$envFile = "$HOME\ai-ecosystem\hermes\.env"
$lines = Get-Content $envFile | ForEach-Object {
  if ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_USERNAME=') { "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=$user" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=') { "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=$hash" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_SECRET=') { "HERMES_DASHBOARD_BASIC_AUTH_SECRET=$secret" }
  else { $_ }
}
[IO.File]::WriteAllText($envFile, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
```

**Linux / macOS:**

```bash
(cd ~/ai-ecosystem/hermes && docker compose up -d)
read -rp "Webapp username (e.g. admin): " USER_NAME
read -rsp "Webapp password: " PW; echo
HASH=$(printf '%s\n' "$PW" | docker exec -i -u hermes hermes-gateway python -c "import sys; from plugins.dashboard_auth.basic import hash_password; print(hash_password(sys.stdin.readline().rstrip('\r\n')))")
unset PW
SECRET=$(openssl rand -base64 32)
# Paste USER_NAME, HASH and SECRET into hermes/.env under HERMES_DASHBOARD_BASIC_AUTH_*
```

Apply configuration and restart with the new `.env`:

```powershell
cd $HOME\ai-ecosystem
.\scripts\push-hermes-config.ps1
cd $HOME\ai-ecosystem\hermes
docker compose up -d
```

On the PC, open `http://127.0.0.1:9120` and sign in with your username and password.

### 4. Private HTTPS remote access (Tailscale Serve) & Mobile App pairing

Because Docker binds strictly to `127.0.0.1:9120`, nothing is exposed on your LAN or the public internet. Use **Tailscale Serve** to expose a private HTTPS endpoint reachable only by your own devices (works on Wi-Fi and 4G/5G):

1. Install **Tailscale** on Windows (`winget install Tailscale.Tailscale`) and on your phone (App Store / Google Play), and sign in to the same account on both.
2. In the [Tailscale Admin Console](https://login.tailscale.com/admin/dns), ensure **MagicDNS** and **HTTPS Certificates** are enabled.
3. Publish port `9120` over private HTTPS:
   ```powershell
   tailscale serve --bg 9120
   tailscale serve status
   ```
   Copy the generated `https://<machine>.<tailnet>.ts.net` URL.
4. Set `webapp.public_url: "https://<machine>.<tailnet>.ts.net"` in your local `hermes/config.yaml` and run `.\scripts\push-hermes-config.ps1` (Linux: `./scripts/push-hermes-config.sh`).
5. On your phone, install the official **Hermes Agent** app:
   - Tap **Connect to self-hosted** below the cloud sign-in options.
   - Enter `https://<machine>.<tailnet>.ts.net` and sign in with your username and password.
   - In the app's **Settings → Notifications** (and optionally **Device Access**), complete pairing. Encrypted push notifications, Live Activity, and `deliver: push` cron reminders start working immediately without restarting the gateway.

### 5. Verify

```powershell
docker logs hermes-gateway --tail=30
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway hermes fallback check
docker exec -u hermes hermes-gateway hermes security
docker exec -u hermes hermes-gateway hermes plugins list --plain
docker exec -u hermes hermes-gateway gh auth status
# Auth gate check (must return HTTP 401; /api/status returns 200 with auth_required: true):
curl.exe -s -o NUL -w "%{http_code}\n" http://127.0.0.1:9120/api/sessions
```

---

## GitHub workflow (from Web App or Mobile App)

Hermes and its delegated coding workers operate **inside the container** (`/opt/data/workspace`), not on the host checkout.

1. Clone a repository into the persistent workspace as `hermes`:
   ```bash
   docker exec -u hermes hermes-gateway git clone https://github.com/samuele-lolli/ai-ecosystem.git /opt/data/workspace/ai-ecosystem
   ```
2. Authenticate GitHub CLI once:
   ```bash
   docker exec -it -u hermes hermes-gateway gh auth login
   ```
3. Ask Hermes from the Web App or Mobile App to inspect, edit, commit and push.

Compose sets `HOME=/opt/data/home` and includes `/opt/data/bin` in `PATH`, so `gh` and its credentials persist across container recreations. Always pass `-u hermes` on manual `docker exec` commands touching `/opt/data` so files keep `hermes:hermes` (`10000:10000`) ownership. **Backups therefore contain your `gh` credentials as well.**

**Push policy:** normal pushes are allowed in attended sessions under `approvals.mode: "smart"` (force pushes and mirrors are denied; cron/unattended runs are denied). Ask explicitly or keep confirmation rules in `SOUL.md` if you want an extra prompt before every push.

---

## Google Calendar

Hermes uses the official bundled `google-workspace` skill restricted to **Google Calendar only** (`https://www.googleapis.com/auth/calendar`). OAuth credentials (`google_client_secret.json` and `google_token.json`) live solely inside `/opt/data` with `0600` permissions—never in Git—and are automatically included in `hermes backup` archives.

### 1. One-time Google Cloud setup (free)

1. Create a Google Cloud project (e.g. `hermes-calendar`) at [console.cloud.google.com/projectcreate](https://console.cloud.google.com/projectcreate).
2. Enable **only** the **Google Calendar API** at [console.cloud.google.com/apis/library/calendar-json.googleapis.com](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
3. Configure **Google Auth Platform** ([console.cloud.google.com/auth/overview](https://console.cloud.google.com/auth/overview)):
   - **Branding:** set an app name and your email. To unlock publishing, also add a Home page URL and Privacy policy URL (e.g. your public GitHub repo URL) and `github.com` under Authorized domains.
   - **Audience:** choose **External**, then either click **Publish app** (no verification submission required for personal use; refresh tokens do not expire weekly; first login shows "Google hasn't verified this app" → **Advanced** → continue) or remain in **Testing** and add your email under Test users (token expires every 7 days).
4. Under **Clients** ([console.cloud.google.com/auth/clients](https://console.cloud.google.com/auth/clients)), create an OAuth client ID of type **Desktop app** (the "AI agent" checkbox is supported) and download the JSON outside the repository (e.g. `~/Downloads`).

### 2. Install skill and authorize (Calendar-only scope)

Run in PowerShell (on Linux/macOS define `P='...'` with single quotes and run the same `docker exec` commands):

```powershell
# 1. Install the official bundled skill into the persistent volume
docker exec -u hermes hermes-gateway hermes skills install official/productivity/google-workspace --yes

# 2. Helper prefix restricting OAuth to Google Calendar only
$P = "import os,site,sys,importlib.util as u; site.addsitedir(os.environ.get('HERMES_SITE','/opt/hermes')); sp=u.spec_from_file_location('gsetup','/opt/data/skills/productivity/google-workspace/scripts/setup.py'); s=u.module_from_spec(sp); sp.loader.exec_module(s); s.SCOPES=['https://www.googleapis.com/auth/calendar'];"

# 3. Store client secret into /opt/data/google_client_secret.json (0600)
docker cp "$HOME\Downloads\<client_secret>.json" hermes-gateway:/tmp/gcs.json
docker exec hermes-gateway chown hermes:hermes /tmp/gcs.json
docker exec -u hermes hermes-gateway python -c "$P s.store_client_secret('/tmp/gcs.json')"
docker exec hermes-gateway rm -f /tmp/gcs.json

# 4. Generate authorization URL, approve in browser, then copy the full http://localhost:1/?... URL
#    (the browser error page on localhost:1 is expected)
docker exec -u hermes hermes-gateway python -c "$P s.get_auth_url()"

# 5. Exchange the redirected URL for a refresh token (/opt/data/google_token.json, 0600)
docker exec -u hermes hermes-gateway python -c "$P s.exchange_auth_code(sys.argv[1])" "<full redirected URL>"

# 6. Verify live API access and list upcoming events
docker exec -u hermes hermes-gateway python -c "$P sys.exit(0 if s.check_auth_live() else 1)"
docker exec -u hermes hermes-gateway python /opt/data/skills/productivity/google-workspace/scripts/google_api.py calendar list
```

To revoke access at any time, run `docker exec -u hermes hermes-gateway python -c "$P s.revoke()"` and/or remove the app at [myaccount.google.com/permissions](https://myaccount.google.com/permissions).

---

## Maintenance

- Changed `hermes/config.yaml` or `hermes/SOUL.md`? Run `.\scripts\push-hermes-config.ps1` (Linux: `./scripts/push-hermes-config.sh`).
- Changed `hermes/.env` or `hermes/docker-compose.yml`? Run `(cd hermes && docker compose up -d)`; memories remain in `hermes_data`.
- Read saved memory (local data only; do not paste it publicly):
  ```powershell
  docker exec -u hermes hermes-gateway sh -c "cat /opt/data/memories/USER.md /opt/data/memories/MEMORY.md"
  ```

---

## Backup and restore

Your repository holds only templates. All live assistant data—`.env`, `config.yaml`, `SOUL.md`, `auth.json`, memories (`MEMORY.md`, `USER.md`), chat history (`state.db`), cron jobs, `gh` binary/credentials (`/opt/data/bin`, `/opt/data/home`), mobile push pairing (`plugin-data/`), and Google Calendar OAuth tokens—lives inside the `hermes_data` Docker volume. Nested `.git` folders inside `/opt/data/workspace` are excluded, so push repository commits to GitHub as usual. **Backups contain credentials and tokens: store them outside the repository (e.g. `$HOME/hermes-backups`) and never share or commit them.**

Create a hot, WAL-safe SQLite snapshot while Hermes is running (`--routines-paused` prevents duplicate cron runs if restored elsewhere):

**Windows PowerShell:**

```powershell
New-Item -ItemType Directory -Force -Path "$HOME\hermes-backups" | Out-Null
docker exec -u hermes hermes-gateway hermes backup --routines-paused -o /opt/data/backups/hermes-backup.zip
docker cp "hermes-gateway:/opt/data/backups/hermes-backup.zip" "$HOME\hermes-backups\hermes-backup-$(Get-Date -Format 'yyyyMMdd-HHmm').zip"
docker exec -u hermes hermes-gateway rm -f /opt/data/backups/hermes-backup.zip
```

**Linux / macOS:**

```bash
mkdir -p "$HOME/hermes-backups"
docker exec -u hermes hermes-gateway hermes backup --routines-paused -o /opt/data/backups/hermes-backup.zip
docker cp "hermes-gateway:/opt/data/backups/hermes-backup.zip" "$HOME/hermes-backups/hermes-backup-$(date +%Y%m%d-%H%M).zip"
docker exec -u hermes hermes-gateway rm -f /opt/data/backups/hermes-backup.zip
```

To restore onto a fresh or stopped environment (stop `hermes-gateway` first so `state.db` is not locked, and re-apply `+x` on `/opt/data/bin` because `.zip` extraction strips Unix execute bits):

```bash
(cd hermes && docker compose stop)
IMAGE=$(awk '/image:/{print $2}' hermes/docker-compose.yml)
docker run --rm -u 10000:10000 -v hermes_data:/opt/data -v "$HOME/hermes-backups:/backups:ro" "$IMAGE" import --force /backups/<file>.zip
docker run --rm -v hermes_data:/opt/data "$IMAGE" sh -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
(cd hermes && docker compose up -d)
```

---

## Security and privacy

- **Loopback-only container port + private HTTPS:** Docker publishes `127.0.0.1:9120:9120` only (unreachable from LAN or the public internet). Remote access uses Tailscale Serve over WireGuard + TLS certificates restricted to your own tailnet devices.
- **Fail-closed Webapp/Mobile authentication:** `webapp.host: "0.0.0.0"` inside the container engages Hermes's mandatory auth gate (cannot be bypassed). Login uses `scrypt` password hashing (constant-time verification, built-in `429` rate limiting), stateless HMAC-SHA256 signed cookies (`HttpOnly`, `SameSite=Lax`, `Secure` under HTTPS) with logout revocation, and `dashboard.trusted_proxies` restricted strictly to the deterministic Docker bridge gateway (`172.30.91.1`).
- **Secrets outside Git:** `.env`, `config.yaml`, personalized `SOUL.md`, OAuth/pairing/session JSON files, databases, logs and backup archives are excluded by `.gitignore`. `hermes/.env` is loaded via Compose `format: raw` (no `$` interpolation) and restricted with user-only permissions.
- **Runtime guardrails:** `approvals.deny` blocks secret-printing patterns (API keys, `HERMES_DASHBOARD_BASIC_AUTH`, session/pairing files, `gh` tokens, Google OAuth files), dangerous download pipelines (`curl|sh`, `wget|sh`), and force/mirror pushes. It is a guardrail, **not a complete sandbox**—terminal and code execution remain powerful tools.
- **Container hardening:** pinned image digest, native Linux Docker volume, `no-new-privileges:true`, `stop_grace_period: 30s`, explicit log rotation (`10m` × 3), 4 GB memory cap and 512 PID limit.
- **Mobile push & device privacy:** `hermes-mobile-app-connector` encrypts notification previews end-to-end (AES-256-GCM) and sends only aggregate counts/HMAC ids in Live Activity snapshots (never names or message text). `mobile_device` tools have zero device access until explicitly granted per capability in the app.
- **Google Calendar OAuth:** minimal `calendar` scope only, `0600` inside `/opt/data`.
- **LLM provider retention:** no `*-contributor*` training-opt-in models are configured. **Zero contributor is not automatic zero retention:** OpenCode retains limited request metadata for up to 30 days, and upstream model retention/ZDR terms depend on the active provider agreement on OpenCode Go. Always verify active retention badges in the OpenCode Console before handling confidential data.

---

## Future scope

Migrating the identical Docker Compose stack to an always-on Linux VPS (with the same Tailscale Serve setup) is a future project and is not yet deployed.
