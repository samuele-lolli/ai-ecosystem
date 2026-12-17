# Personal AI Ecosystem

A reproducible personal AI workspace for **local coding** and a **private Telegram assistant**.

- **OpenCode CLI v2 (+ optional OpenChamber):** efficient OpenCode Go routing with two selectable primary agents and specialized background workers.
- **Hermes Agent (Docker):** a private Telegram assistant inspired by personal-assistant workflows such as persistent memory, proactive reminders, web search, image analysis and tool execution.

The repository contains only templates, scripts and documentation. **Your accounts, credentials and runtime data are created locally and are never intentionally committed.**

> **Scope:** Steps 0–2 are the working setup. VPS/Tailscale migration is a future project and is not included.

---

## Repository map

```text
ai-ecosystem/
├── README.md
├── .gitignore / .gitattributes
├── opencode/
│   └── opencode.json             # OpenCode CLI routing and permissions
├── hermes/
│   ├── docker-compose.yml        # Hermes gateway, pinned image, native volume
│   ├── .env.example              # Credential template -> hermes/.env
│   ├── config.example.yaml       # Hermes template -> hermes/config.yaml
│   └── SOUL.example.md           # Personality template -> hermes/SOUL.md
└── scripts/
    ├── setup-opencode.ps1 / .sh  # Apply OpenCode routing globally
    ├── init-hermes.ps1 / .sh     # Create local files from templates
    └── push-hermes-config.ps1/.sh# Copy Hermes config/persona to the container
```

## Architecture and routing

### OpenCode / OpenChamber

OpenChamber shows only **primary** agents. Background workers are invoked with `@worker` / `@reviewer` or automatically; they are not separate primary categories.

| Purpose | Agent | OpenCode Go model |
|---|---|---|
| Development | `build` | `deepseek-v4-pro` |
| Planning | `plan` | `deepseek-v4-pro` |
| Code review | `@reviewer` | `claude-haiku-5-5` |
| Tests and repetitive fixes | `@worker` | `deepseek-v4.1-flash` |
| File exploration, titles, summaries, compaction | automatic | `gpt-6-luna` |

`coder-eco` is kept as a hidden legacy alias using the same DeepSeek model as `build` and `plan`, so it does not appear as a third selectable category. The configuration uses four models, not six, and `warming` is disabled. The built-in `general` worker is left unmodified; there is no custom architect worker.

- The repository config is applied to `~/.config/opencode/opencode.json`; OpenChamber reads that global config.
- `build` and `plan` share a model to keep cache/routing simple and efficient.
- Read-only subagents (`@reviewer`, `@explore`) deny file edits, external directories, secret/token/database/backup reads, and unsafe Git diff/output flags; `@worker` denies `git push`, external directories, and secret reads/edits. Normal `git push` requires approval in primary agents, while force and mirror pushes are denied.
- OpenCode Go meters a shared dollar-valued allowance across 5-hour (20%), weekly (50%) and monthly windows. Model availability, list prices and upstream data-retention/ZDR terms vary by model and tier—verify your active settings in the OpenCode Console.

### Hermes / Telegram

| Operation | Model / behavior |
|---|---|
| Main chat and coding decisions | `deepseek-v4-pro` on `opencode-go` |
| `delegate_task` subagents | Inherit `deepseek-v4-pro` |
| Automatic fallback on primary outage | `gpt-6-luna` on `opencode-go` |
| Post-turn memory/skill review (`background_review`) | Inherit `deepseek-v4-pro` (warm prompt cache, `120k` input cap) |
| Explicit `/review` command | `claude-haiku-5-5` on `opencode-go` |
| Compression, titles, vision, smart approval, curator, goal judge, query rewrite | `deepseek-v4.1-flash` |
| Web search and extraction | Tavily; `web_extract` is deterministic, not an auxiliary LLM task |
| Historical session search | SQLite FTS5, on demand; no auxiliary LLM |
| Memory | `MEMORY.md`, `USER.md`, session history and procedural skills |

Telegram uses **outbound long polling** (no host port published) and restricts access to `TELEGRAM_ALLOWED_USERS`. Live draft streaming, `👀`/`✅`/`❌` status reactions, single-bubble progress cleanup, `/verbose` toggle, and a `🟢 Online` / `⚪ Offline` bot bio indicator are enabled out of the box.

Telegram tools: `web`, `terminal` (defaulting to `/opt/data/workspace`), `file`, `vision`, `skills`, `todo`, `cronjob`, `memory`, `session_search`, `clarify`, `delegation`, `code_execution`. Browser Chromium, voice TTS/STT and image generation are intentionally omitted to keep the container fast and well within the 2 GB RAM budget.

---

## Requirements

Install:

- Git
- Node.js 20+
- Docker Desktop (Windows/macOS) or Docker Engine with Compose (Linux)
- An OpenCode Go subscription and API key for the configured models
- A Telegram bot token and your numeric Telegram user ID
- A Tavily API key (optional: selected Tavily setups also support keyless access)

Tested versions: OpenCode CLI **2.5.1**, Hermes Agent **1.0.4**, Docker Compose **5.8.1**. The Hermes image is pinned by digest in `hermes/docker-compose.yml`.

### Windows prerequisites (first time only)

Run PowerShell as Administrator, then reboot:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
wsl --install --no-distribution
```

After reboot, open Docker Desktop and wait for the engine to start. Verify:

```powershell
git --version; node -v; npm -v; docker info --format "Docker Engine: {{.ServerVersion}}"; wsl --status
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

## Step 0 — OpenCode Go settings

In the OpenCode Console:

1. Subscribe to Go and configure billing.
2. Disable **Use balance / Extra Usage** if you do not want pay-as-you-go usage after included limits.
3. Disable **Allow paid endpoints that train on request data**.
4. Configure **Regions / privacy** as required by the models you select. DeepSeek may require the Global region.
5. Generate an API key for Hermes. Do not put this key in the repository.

## Step 1 — OpenCode CLI

Clone and apply the routing:

**Windows PowerShell:**

```powershell
git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem
cd $HOME\ai-ecosystem
npm install -g @opencode/cli
opencode --version
opencode auth login
.\scripts\setup-opencode.ps1
```

**Linux / macOS:**

```bash
git clone https://github.com/samuele-lolli/ai-ecosystem.git ~/ai-ecosystem
cd ~/ai-ecosystem
npm install -g @opencode/cli
opencode --version
opencode auth login
chmod +x scripts/*.sh
./scripts/setup-opencode.sh
```

Test:

```powershell
opencode run "Confirm your active model, then ask @explore to list files in this folder."
```

The setup script backs up an existing global OpenCode config before replacing it. Re-run it after changing `opencode/opencode.json`.

## Step 2 — Hermes Agent

### 2.1 Prepare credentials

Create these values:

1. `OPENCODE_GO_API_KEY`: OpenCode Console → API keys.
2. `TELEGRAM_BOT_TOKEN`: message `/newbot` to [@BotFather](https://t.me/BotFather).
3. `TELEGRAM_ALLOWED_USERS` and `TELEGRAM_HOME_CHANNEL`: message `/start` to [@userinfobot](https://t.me/userinfobot) and use your numeric ID in both fields.
4. `TAVILY_API_KEY`: create a key at [app.tavily.com](https://app.tavily.com).

Do not commit these values.

### 2.2 Initialize and start Hermes

**Windows PowerShell:**

```powershell
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
notepad .\hermes\.env
notepad .\hermes\SOUL.md
```

Fill the four credentials in `hermes/.env` and replace `{{NOME}}` with your name in `hermes/SOUL.md`.

```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
cd $HOME\ai-ecosystem
.\scripts\push-hermes-config.ps1
```

**Linux / VPS:**

```bash
cd ~/ai-ecosystem
chmod +x scripts/*.sh
./scripts/init-hermes.sh
nano hermes/.env
nano hermes/SOUL.md
(cd hermes && docker compose up -d)
./scripts/push-hermes-config.sh
```

The native `hermes_data` volume stores Hermes state in Docker's Linux filesystem: database, memories, cron jobs, skills and local CLI credentials. Do not run two Hermes gateways against this volume simultaneously.

### 2.3 Verify

```powershell
docker logs hermes-gateway --tail=30
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway gh auth status
```

On Telegram, press **Start** and test:

1. Memory: “Remember my name and the projects I work on.”
2. Web: “Find today's three most important technology stories and include links.”
3. Proactive delivery: “Set a reminder for two minutes from now.”
4. Model: `/status`; switch with `/model opencode-go:kimi-k3.1-pro` and return with `/model opencode-go:deepseek-v4-pro`.

Optional `@BotFather` UX boosts (30 seconds, supported natively by Hermes):
- Send `/setinline` to `@BotFather` to unlock searchable inline command/skill lookup (`@your_bot <query>`).
- Enable **Threaded Mode** in `@BotFather` (or use `/topic`) to organize separate project threads inside your private bot chat.

### 2.4 Use Telegram to work on GitHub repositories

The main Telegram agent and delegated coding workers use `deepseek-v4-pro`. They operate **inside the Hermes container**, not on the host's repository.

To work on this repository from Telegram:

1. The container needs the repository. For example, clone it inside the persistent workspace:
   ```bash
   docker exec -u hermes hermes-gateway git clone https://github.com/samuele-lolli/ai-ecosystem.git /opt/data/workspace/ai-ecosystem
   ```
   Replace this URL for other repositories. If `/opt/data/workspace/ai-ecosystem` already exists, do not clone over it.
2. Authenticate GitHub CLI once. Use `docker exec -it -u hermes` for interactive flows:
   ```bash
   docker exec -it -u hermes hermes-gateway gh auth login
   ```
3. Check the repository status from Telegram, then ask for an edit, commit and push.

The Compose configuration sets `HOME=/opt/data/home` and includes `/opt/data/bin` in `PATH`, so `gh` is available directly and its credentials survive container recreation. Because `s6` supervises the container as root while the gateway runs as `hermes` (`UID 10000`), manual `docker exec` commands touching `/opt/data` should always pass `-u hermes` so repository and Git config files keep `hermes:hermes` ownership. GitHub credentials are stored under the persistent Hermes home, not on the host. **Backups therefore contain those credentials as well.**

**Push policy:** normal pushes are allowed in attended Telegram sessions under the `smart` approval policy. Hermes does not necessarily display a separate approval prompt for a normal `git push`; force pushes and mirrors are denied, and cron/unattended operations remain restricted. Keep Telegram allowlists limited to yourself. For an explicit confirmation before every push, do the push manually or add that requirement to your local persona/instructions.

The supplied `hermes/config.example.yaml` and the `git push` deny rules were updated for this workflow. If you have an older local config, replace only those deny rules, then run `push-hermes-config`. Do not overwrite unrelated personal settings.

## Google Calendar

Hermes uses the official bundled `google-workspace` skill restricted to **Google Calendar only** (`https://www.googleapis.com/auth/calendar`). OAuth credentials (`google_client_secret.json` and `google_token.json`) live solely inside `/opt/data` with `0600` permissions—never in Git—and are automatically included in `hermes backup` archives.

### 1. One-time Google Cloud setup (free)

1. Create a Google Cloud project (e.g. `hermes-calendar`) at [console.cloud.google.com/projectcreate](https://console.cloud.google.com/projectcreate).
2. Enable **only** the **Google Calendar API** at [console.cloud.google.com/apis/library/calendar-json.googleapis.com](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
3. Configure **Google Auth Platform** ([console.cloud.google.com/auth/overview](https://console.cloud.google.com/auth/overview)):
   - **Branding:** set an app name and your email. To unlock publishing, also add a Home page URL and Privacy policy URL (e.g. your public GitHub repo URL) and `github.com` under Authorized domains.
   - **Audience:** choose **External**, then either click **Publish app** (no verification submission required for personal use; refresh tokens do not expire weekly; first login shows "Google hasn't verified this app" → **Advanced** → continue) or remain in **Testing** and add your email under Test users (token expires every 7 days).
4. Under **Clients** ([console.cloud.google.com/auth/clients](https://console.cloud.google.com/auth/clients)), create an OAuth client ID of type **Desktop app** (the "AI agent" checkbox is supported) and download the JSON file outside the repository (e.g. `~/Downloads`).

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

On Telegram you can then ask, for example, *"What's on my calendar tomorrow?"* or *"Add a dentist appointment Friday at 15:00"* (event mutations require confirmation per `SOUL.md`).

## Maintenance

- Changed `hermes/config.yaml` or `hermes/SOUL.md`? Run `.\scripts\push-hermes-config.ps1` (Linux: `./scripts/push-hermes-config.sh`).
- Changed `hermes/.env`? Run `(cd hermes && docker compose up -d)`; memories remain in `hermes_data`.
- Changed `opencode/opencode.json`? Run `.\scripts\setup-opencode.ps1`.
- Read saved memory (local data only; do not paste it publicly):
  ```powershell
  docker exec -u hermes hermes-gateway sh -c "cat /opt/data/memories/USER.md /opt/data/memories/MEMORY.md"
  ```

## Backup and restore

Your repository holds only templates. All live assistant data—`.env`, `config.yaml`, `SOUL.md`, `auth.json`, memories (`MEMORY.md`, `USER.md`), chat history (`state.db`), cron jobs, `gh` binary/credentials (`/opt/data/bin`, `/opt/data/home`), and OAuth tokens—lives inside the `hermes_data` Docker volume. Nested `.git` folders inside `/opt/data/workspace` are excluded, so push repository commits to GitHub as usual. **Backups contain credentials and tokens: store them outside the repository (e.g. `$HOME/hermes-backups`) and never share or commit them.**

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

## Security and privacy

- `.env`, `config.yaml`, personalized `SOUL.md`, databases, logs and backup archives are excluded by `.gitignore`.
- Never paste credentials in Telegram or commit them. Use `gh auth login` for GitHub.
- `approvals.deny` blocks secret-printing patterns, dangerous shell download pipelines and force pushes. It is a guardrail, **not a complete sandbox**. Terminal and code execution are powerful capabilities.
- Docker uses a pinned image, a native volume, `no-new-privileges`, `stop_grace_period: 30s` (clean shutdown without `SIGKILL`), explicit log rotation (`10m` × 3), a 2 GB memory cap and a PID limit. No host port is exposed.
- Google Calendar OAuth uses minimal `calendar` scope, stores credentials at `0600` inside `/opt/data`, and is protected by both `.gitignore` and `approvals.deny`.
- OpenCode sets `"share": "disabled"` (no session sharing links); read-only subagents (`@reviewer`, `@explore`) enforce strict read-only Git allowlists (blocking `--no-index`, `--output` and shell chaining), deny external directories, and block secret/OAuth/database/backup files; `@worker` cannot push or touch secrets; primary agents require approval for normal pushes and deny force/mirror pushes.
- No `*-contributor*` training-opt-in models are configured. **Zero contributor is not automatic zero retention:** OpenCode retains limited request metadata for up to 30 days, and third-party model retention/ZDR terms depend on the active provider agreement on OpenCode Go. Always verify current retention badges in the OpenCode Console before handling confidential code.

## Future scope

VPS migration, Tailscale and a private PWA are not part of this setup. Do not follow Step 3 until a dedicated migration plan has been tested.
