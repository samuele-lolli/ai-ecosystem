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
- Read-only subagents cannot edit files or read secret files. `git push` requires approval in OpenCode.
- Model availability and prices are list values, not a guaranteed quota. Privacy/retention depends on the selected model and your OpenCode workspace settings.

### Hermes / Telegram

| Operation | Model / behavior |
|---|---|
| Main chat and coding decisions | `deepseek-v4-pro` on `opencode-go` |
| `delegate_task` subagents | Inherit `deepseek-v4-pro` |
| Compression, titles, vision, smart approval, background review | `deepseek-v4.1-flash` |
| Web search and extraction | Tavily; `web_extract` is deterministic, not an auxiliary LLM task |
| Historical session search | SQLite FTS5, on demand; no auxiliary LLM |
| Memory | `MEMORY.md`, `USER.md`, session history and procedural skills |

Telegram uses **outbound long polling**. No port is published by Compose. Only user IDs in `TELEGRAM_ALLOWED_USERS` can interact with the bot.

Telegram tools: `web`, `terminal`, `file`, `vision`, `skills`, `todo`, `cronjob`, `memory`, `session_search`, `clarify`, `delegation`, `code_execution`. Browser Chromium, TTS and image generation are not enabled in this preset. STT is configured for local voice transcription, but `faster-whisper` is not preinstalled in the tested image.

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
docker exec hermes-gateway hermes doctor
docker exec hermes-gateway gh auth status
```

On Telegram, press **Start** and test:

1. Memory: “Remember my name and the projects I work on.”
2. Web: “Find today's three most important technology stories and include links.”
3. Proactive delivery: “Set a reminder for two minutes from now.”
4. Model: `/status`; switch with `/model opencode-go:kimi-k3.1-pro` and return with `/model opencode-go:deepseek-v4-pro`.

### 2.4 Use Telegram to work on GitHub repositories

The main Telegram agent and delegated coding workers use `deepseek-v4-pro`. They operate **inside the Hermes container**, not on the host's repository.

To work on this repository from Telegram:

1. The container needs the repository. For example, clone it inside the persistent workspace:
   ```bash
   docker exec hermes-gateway git clone https://github.com/samuele-lolli/ai-ecosystem.git /opt/data/workspace/ai-ecosystem
   ```
   Replace this URL for other repositories. If `/opt/data/workspace/ai-ecosystem` already exists, do not clone over it.
2. Authenticate GitHub CLI once. Use `docker exec -it` for interactive flows:
   ```bash
   docker exec -it hermes-gateway gh auth login
   ```
3. Check the repository status from Telegram, then ask for an edit, commit and push.

The Compose configuration sets `HOME=/opt/data/home` and includes `/opt/data/bin` in `PATH`, so `gh` is available directly and its credentials survive container recreation. GitHub credentials are stored under the persistent Hermes home, not on the host. **Backups therefore contain those credentials as well.**

**Push policy:** normal pushes are allowed in attended Telegram sessions under the `smart` approval policy. Hermes does not necessarily display a separate approval prompt for a normal `git push`; force pushes and mirrors are denied, and cron/unattended operations remain restricted. Keep Telegram allowlists limited to yourself. For an explicit confirmation before every push, do the push manually or add that requirement to your local persona/instructions.

The supplied `hermes/config.example.yaml` and the `git push` deny rules were updated for this workflow. If you have an older local config, replace only those deny rules, then run `push-hermes-config`. Do not overwrite unrelated personal settings.

## Maintenance

- Changed `hermes/config.yaml` or `hermes/SOUL.md`? Run `.\scripts\push-hermes-config.ps1` (Linux: `./scripts/push-hermes-config.sh`).
- Changed `hermes/.env`? Run `(cd hermes && docker compose up -d)`; memories remain in `hermes_data`.
- Changed `opencode/opencode.json`? Run `.\scripts\setup-opencode.ps1`.
- Read saved memory (local data only; do not paste it publicly):
  ```powershell
  docker exec hermes-gateway sh -c "cat /opt/data/memories/USER.md /opt/data/memories/MEMORY.md"
  ```

## Backup and migration

**Backups contain `.env`, `auth.json`, `state.db`, memories and GitHub CLI credentials. Keep them private and outside the repository.**

**Windows:**

```powershell
$BackupDir = Join-Path $HOME "hermes-backups"
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
docker run --rm -v hermes_data:/data -v "${BackupDir}:/backup" alpine:3.22 tar czf /backup/hermes-backup.tar.gz -C /data .
```

**Linux / macOS:**

```bash
mkdir -p "$HOME/hermes-backups"
docker run --rm -v hermes_data:/data -v "$HOME/hermes-backups:/backup" alpine:3.22 tar czf /backup/hermes-backup.tar.gz -C /data .
```

The backup tar command is intentionally kept outside Git. For a full restore workflow, use Hermes' official `hermes backup -o my-agent.zip` and `hermes import my-agent.zip --keep-host` commands, also documented at [Backup & Transfer](https://hermes-agent.nousresearch.com/docs/user-guide/backup-and-transfer).

### Migrating from the old bind mount

Older Compose versions mounted the repository's `hermes/data/` directory into `/opt/data`. New installations use the native `hermes_data` volume and need no migration.

If the old directory already contains data, run this **once before starting the new Compose stack**, from the repository root:

**Windows:**

```powershell
docker run --rm -v hermes_data:/data -v "${PWD}\hermes\data:/old" alpine:3.22 alpine:3.22 sh -c "cp -a /old/. /data/"
```

**Linux / macOS:**

```bash
docker run --rm -v hermes_data:/data -v "$PWD/hermes/data:/old" alpine:3.22 sh -c "cp -a /old/. /data/"
```

Do not run this if the directory is absent or the volume contains newer data.

## Security and privacy

- `.env`, `config.yaml`, personalized `SOUL.md`, databases, logs and backup archives are excluded by `.gitignore`.
- Never paste credentials in Telegram or commit them. Use `gh auth login` for GitHub.
- `approvals.deny` blocks secret-printing patterns, dangerous shell download pipelines and force pushes. It is a guardrail, **not a complete sandbox**. Terminal and code execution are powerful capabilities.
- Docker uses a pinned image, a native volume, `no-new-privileges` and a PID limit. No host port is exposed.
- OpenCode read-only workers deny secret reads and file edits; normal pushes require approval.
- There are no `*-contributor*` models configured. **Zero contributor is not zero retention:** retention depends on model. At the time of this setup, Kimi/DeepSeek are documented with 0 days; GPT-6 Luna and Claude Haiku 5.5 with 30 days; Gemini 4 Argon with 55 days. Check the OpenCode privacy page before handling sensitive data.

## Future scope

VPS migration, Tailscale and a private PWA are not part of this setup. Do not follow Step 3 until a dedicated migration plan has been tested.
