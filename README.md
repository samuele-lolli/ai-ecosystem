# Personal AI Ecosystem

A private, 24/7, self-hosted personal AI assistant built on **Hermes Agent** and **Vectorize Hindsight** (PostgreSQL 18 + `pgvector`) in Docker—accessible privately from desktop browsers and the official **iOS / Android app** via Tailscale HTTPS, with local CPU embeddings/reranking, an interactive knowledge graph UI, and Git-versioned skills.

This repository contains only templates, scripts, and documentation. **Secrets, passwords, personal configs, and user data stay local and are never committed to Git.**

---

## Architecture & How It Works

The stack runs 3 isolated containers on a deterministic internal Docker bridge (`hermes_net`, `172.30.91.0/24`) with **loopback-only host ports** (zero exposure to LAN or the public internet) and **zero GPU usage** (all local models run on CPU so a desktop GPU remains completely free):

| Container | Pinned Image | Role | Loopback Ports | Steady-State RAM |
| :--- | :--- | :--- | :--- | :---: |
| **`hermes-gateway`** | Hermes Agent `v1.1.1` | Assistant runtime, Web App, Mobile App gateway, cron scheduler, tools, local STT (`faster-whisper`) | `127.0.0.1:9120` | `~535–750 MiB` |
| **`hindsight`** | Vectorize Hindsight `v1.4.1` (MIT) | Long-term memory engine, 4-way hybrid retrieval, nightly Mental Models & Pages, Constellation Graph UI (`:9999`), local CPU embeddings & ONNX INT8 reranker | `127.0.0.1:8888` (API)<br>`127.0.0.1:9999` (UI) | `~2.4 GiB` |
| **`hindsight-db`** | PostgreSQL `18.7` + `pgvector` | Persistent storage for facts, observations, entities, Mental Models, Pages, and audit logs | *Internal only* | `~98 MiB` |

Total steady-state footprint is **`~3.0 GiB`** (no GPU memory used).

### Memory & Self-Improvement Design

- **Pure `SOUL.md` + Single-Brain Hindsight Memory:** Hermes's built-in flat-file memory stores are disabled (`memory_enabled: false`, `user_profile_enabled: false`), removing the built-in `memory` tool so there is no split-brain or tool competition. `SOUL.md` stays lean (persona, tone, and operational rules only — explicitly guiding Hermes to query 0-LLM `hindsight_search_pages` / `hindsight_read_page` before falling back to `hindsight_reflect`, in tandem with the plugin's automatic `_PAGE_GUIDANCE`), while **Hindsight** is the sole living memory backend:
  - **`session_context` (`user-profile` Mental Model):** injected automatically at session start (frozen in the system prompt for warm prompt caching).
  - **`auto_recall` (0 LLM tokens):** before every chat turn, Hindsight runs 4-way local CPU retrieval (dense vector `jina-v5` `~150–230 ms` + PostgreSQL BM25 with native IDF/stopword filtering `HINDSIGHT_API_TEXT_SEARCH_EXTENSION_NATIVE_MAX_TERM_DOC_FREQ=0.20` via `pg_stats` + entity graph + temporal `text2date` + `onnx-community/bge-reranker-v2-m3-ONNX` INT8 `~1.1–1.2 s` end-to-end recall, `5.5s` timeout safely under Hermes's `8.0s` prefetch limit) over `recall_types: "observation"` (official v2.0.0 default — eliminates raw duplicates and `context` noise; `recall_max_tokens: 1024`), injecting only memories above the calibrated dead-floor threshold `reranker >= 0.00008` (`logit ≈ -9.43`: 100% recall on first-person/paraphrased IT+EN queries while cutting the `0.000017–0.000050` dead tail).
  - **`auto_retain`:** captures conversation turns asynchronously in the background every 3 turns (never slowing chat, and disabled on scheduled cron jobs). If you deliver cron reports to `Bot Chat`, exclude that session in `hermes/hindsight-plugin.json` via `"chats": {"desktop/<bot_chat_session_id>": {"auto_recall": false, "auto_retain": false}}` so push notifications keep working with zero reranker calls and zero memory pollution.
  - **Nightly `delta` Mental Model & Pages:** `hindsight-bank-template.json` bootstraps the `user-profile` Mental Model (injected as `session_context`), while `hindsight-pages.json` + `scripts/hindsight-setup-pages.py` create 2 **Pages** (*Vita Quotidiana, Salute e Routine*, *Progetti, Carriera, Idee e Lezioni*) readable at 0 LLM via `hindsight_search_pages` / `hindsight_read_page` / `hindsight_list_pages` (the bank-template v1 format cannot declare Pages). All 3 dossiers refresh incrementally once per night (`02:00 / 02:10 / 02:20 UTC`, only if new memories exist, 6-hour min interval, `refresh_after_consolidation: false`) plus a Sunday anti-drift `full` rebuild (`03:30 / 03:40 / 03:50 UTC`). Hindsight evaluates `refresh_cron` **always in UTC**, regardless of `default_timezone`.
  - **Memory defense:** `sensitive_data: redact` (regex scrubbing of API keys, tokens, private keys, cards — personal topics like health or finances are kept) and `prompt_injection: block` (drops injected instructions coming from web pages or tool outputs before they become memories).
  - **Verbatim Chat Archive:** full searchable session transcripts live in `/opt/data/state.db` (`sessions.auto_prune: false`), queried via `session_search` only when exact wording is needed.
- **Reversible Skill Versioning (`memory-rewind`):** an independent Hermes plugin that keeps an automatic local bare Git repository of `SOUL.md` and `skills/` (**0 LLM calls, 0 network**), inspectable in chat via `/memory-history` or via CLI (`hermes memory-rewind`).
- **Optional Weekly Skill Review Cron:** a deterministic 0-token Python monitor script (`scripts/weekly_skill_review_monitor.py`) excludes `Bot Chat` and pinned/cron skill counters, suppressing the LLM completely during idle weeks and waking `kimi-k3.1-pro` (0-day ZDR, EU & US; 0–4 runs/month) only when new sessions or recurring tool failures appear—never modifying pinned skills.

### Model Routing (OpenCode Go + Local CPU)

Everyday inference routes through [OpenCode Go](https://opencode.ai) (\$10/mo), reserving higher-reasoning models strictly for low-frequency background synthesis (with native Hindsight `v1.4.1` LLM failover via `HINDSIGHT_API_*_LLM_STRATEGY={"mode":"failover"}`) while keeping embeddings, reranking, and voice transcription 100% local on CPU:

| Function | Model / Engine | Effort / Notes |
| :--- | :--- | :--- |
| Daily chat, native images (`image_input_mode: native`), auxiliaries (`approval` runs with native thinking OFF via `smart.py` — 0 reasoning tokens, 4 tokens total, 4× faster), and standard crons | `opencode-go/deepseek-v4.1-flash` | `low` *(approval: OFF)*, prompt cache discount 97–98% |
| Automatic fallback on 5xx/timeout | `opencode-go/glm-5.3-flash` | 0-day ZDR, EU & US, native vision |
| Hindsight `retain` (fact extraction) | `opencode-go/deepseek-v4.1-flash` → failover `glm-5.3-flash` | `low`, async every 3 turns, native failover |
| Hindsight `consolidation` (dedup & Observations) | `opencode-go/glm-5.3` → failover `deepseek-v4.1-flash` | `high`, 0-day ZDR, EU & US, native failover |
| Hindsight `reflect` & nightly `delta` Mental Models / Pages | `opencode-go/kimi-k3.1-pro` → failover `glm-5.3` | `high` (never `max`), 0-day ZDR, EU & US, native failover |
| Local multilingual embeddings & reranker (IT + EN, 100% CPU) | `jinaai/jina-embeddings-v5-text-small-retrieval` (`local` CPU, 1024-dim, 32k ctx) + `onnx-community/bge-reranker-v2-m3-ONNX` (`onnx/model_int8.onnx`, ONNX Runtime AVX2 INT8) | 0 API tokens; `~150–230 ms` embed + `~1.1–1.2 s` end-to-end recall (`5.5s` timeout, `MAX_CANDIDATES=60`, `MID=50`, `HIGH=100`, BM25 IDF `<= 0.20`); CC-BY-NC-4.0 on Jina v5 (swap to `Qwen/Qwen3-Embedding-0.6B` for Apache 2.0) |
| Voice notes (STT) & chained voice chat TTS | Local `faster-whisper` (`turbo`, CPU `int8`, VAD, 5 min idle unload) + Edge TTS | 0 API tokens |
| Web search & page extraction | Tavily | 1,000 searches/month free |
| Optional weekly skill review cron | `opencode-go/kimi-k3.1-pro` | `--reasoning-effort high` configured *(in Hermes `v1.1.1`, `OpenCodeGoProfile` uses server default `max`, but gated by 0-token `--monitor-script` it runs 0–4×/month)*; 0-day ZDR (EU & US), `$60/mo` cap, silent `local` delivery |

**Built-in cost & noise guardrails:** `auxiliary.background_review.enabled: false`, `auxiliary.approval` with native thinking OFF (`0` reasoning tokens via `smart.py`), `curator.consolidate: false`, `display.prompt_suggestions: false`, `plugins.auto_apply: false` (keeps daily plugin auto-updates off), `goals.max_turns: 40`, `memory.nudge_interval: 0`, `skills.creation_nudge_interval: 0`, `compression.proactive_prune_tokens: 0` (preserves warm prompt cache; `compression.prepare_ahead` runs near 120k), `recall_types: "observation"`, `recall_max_tokens: 1024`, `HINDSIGHT_API_TEXT_SEARCH_EXTENSION_NATIVE_MAX_TERM_DOC_FREQ=0.20`, `retain_cron: false`, `recall_cron: false`, `refresh_after_consolidation: false`, `approvals.tools` secret-path denials, and 30-day Hindsight LLM trace logging (`HINDSIGHT_API_LLM_TRACE_RETENTION_DAYS=30`).

---

## Repository Structure

```text
ai-ecosystem/
├── README.md
├── .gitignore / .gitattributes
├── hermes/
│   ├── docker-compose.yml             # Pinned Hermes v1.1.1 + Hindsight v1.4.1 + Postgres 18 (pgvector)
│   ├── hermes.env.example             # Hermes secrets template -> hermes/hermes.env
│   ├── hindsight.env.example          # Hindsight + Postgres env template -> hermes/hindsight.env
│   ├── hindsight-bank-template.json   # Bank manifest (user-profile Mental Model, 3 Directives, memory defense)
│   ├── hindsight-pages.json           # 2 Hindsight Pages (created by scripts/hindsight-setup-pages.py)
│   ├── hindsight-plugin.example.json  # Hermes Hindsight plugin template -> hermes/hindsight-plugin.json
│   ├── config.example.yaml            # Hermes configuration template -> hermes/config.yaml
│   └── SOUL.example.md                # Assistant persona template -> hermes/SOUL.md
└── scripts/
    ├── init-hermes.ps1 / .sh          # Copy templates to local gitignored files (never overwrites)
    ├── push-hermes-config.ps1 / .sh   # Atomic staging of config.yaml, SOUL.md & hindsight-plugin.json + restart
    ├── backup-ecosystem.ps1 / .sh     # Full 40-year backup: Hermes zip + portable Hindsight JSON + pg_dump
    ├── hindsight-setup-pages.py       # Idempotent creation/update of the Pages in hindsight-pages.json
    └── weekly_skill_review_monitor.py # Optional 0-token deterministic monitor for weekly skill review cron
```

---

## Requirements

- **Git**
- **Docker Desktop** (Windows/macOS — allocate **8–12 GiB** VM RAM in *Settings → Resources*; steady-state footprint is **`~3.0 GiB`**, `10–12 GiB` recommended for comfortable headroom with local Whisper transcriptions) or **Docker Engine + Compose plugin** (Linux/VPS)
- An **[OpenCode Go](https://opencode.ai)** subscription and API key
- A **[Tavily](https://app.tavily.com)** API key (free tier: 1,000 searches/month)
- A **[Tailscale](https://tailscale.com)** account (free personal tier) on your computer and phone

Tested versions: Hermes Agent **1.1.1**, Hindsight **1.4.1**, PostgreSQL **18.7** (`pgvector`), Docker Compose **5.8.1**. All container images are pinned by immutable SHA-256 digest in `hermes/docker-compose.yml`.

### Windows First-Time Prerequisites

Run PowerShell as Administrator, then reboot:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
wsl --install --no-distribution
```

Start Docker Desktop and verify:

```powershell
git --version
docker info --format "Docker Engine: {{.ServerVersion}}"
```

---

## Step-by-Step Setup From Scratch

### 1. Configure OpenCode Go

In the OpenCode Console:
1. Subscribe to Go and configure billing.
2. Disable **Use balance / Extra Usage** if you want a strict ceiling at your included monthly quota.
3. Disable **Allow paid endpoints that train on request data**.
4. Configure **Regions / privacy** to allow your chosen models (DeepSeek may require Global; GLM-5.3 / GLM-5.3-Flash / Kimi K3.1 Pro support EU & US with 0-day ZDR).
5. Generate an API key.

### 2. Clone & Initialize Local Templates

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

This creates five gitignored local files (never overwriting existing ones) and restricts permissions on both `.env` files:
- `hermes/hermes.env`
- `hermes/hindsight.env`
- `hermes/config.yaml`
- `hermes/SOUL.md`
- `hermes/hindsight-plugin.json`

### 3. Customize Your Persona, Language & Bank Name

1. Edit `hermes/SOUL.md`: replace `{{NOME}}` with your name (and adapt language/tone if not Italian).
2. Edit `hermes/hindsight-plugin.json`:
   - Set `"bank_id"` (default `"personal"`, e.g. `"alex-personal"`).
   - Set `"retain_user_prefix"` to your first name (keeps one clean entity node for you in the graph) and update `"retain_context"`.
   - *(Optional, recommended if you use `deliver: bot-chat` crons)* Add `"chats": {"desktop/<bot_chat_session_id>": {"auto_recall": false, "auto_retain": false}}` once `Bot Chat` is created, so scheduled cron deliveries keep triggering push notifications without hitting Hindsight.
3. If you are outside `Europe/Rome` or speak a language other than Italian, update `TZ` in `hermes/hermes.env` and `hermes/hindsight.env`, `HINDSIGHT_API_DEFAULT_TIMEZONE` in `hermes/hindsight.env`, `default_timezone` in `hermes/hindsight-bank-template.json`, and `timezone` / `stt.language` / `tts.edge.voice` in `hermes/config.yaml`.

*(Commercial use note: `jinaai/jina-embeddings-v5-text-small-retrieval` is licensed CC-BY-NC-4.0 for personal/non-commercial use. For commercial deployments, replace `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL` in `hermes/hindsight.env` with `Qwen/Qwen3-Embedding-0.6B` under Apache 2.0.)*

### 4. Populate `hermes/hindsight.env` and `hermes/hermes.env`

First fill `OPENCODE_GO_API_KEY` and `TAVILY_API_KEY` in `hermes/hermes.env`, and `HINDSIGHT_API_LLM_API_KEY` (same OpenCode Go key) in `hermes/hindsight.env`.

Next, generate strong random secrets for PostgreSQL, the Hindsight API key (shared between `hindsight.env` and `hermes.env`), and the Hindsight Control Plane UI access key:

**Windows PowerShell:**
```powershell
function New-HexSecret {
    $b = New-Object byte[] 24
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    -join ($b | ForEach-Object { $_.ToString('x2') })
}
$pgPass = New-HexSecret
$hsApi  = New-HexSecret
$hsUi   = New-HexSecret

$hsEnv = "$HOME\ai-ecosystem\hermes\hindsight.env"
$hsTxt = [IO.File]::ReadAllText($hsEnv)
$hsTxt = $hsTxt.Replace('INSERISCI_PASSWORD_POSTGRES_HEX_32', $pgPass)
$hsTxt = $hsTxt.Replace('INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32', $hsApi)
$hsTxt = $hsTxt.Replace('INSERISCI_CHIAVE_UI_CONTROL_PLANE_HEX_32', $hsUi)
[IO.File]::WriteAllText($hsEnv, $hsTxt, (New-Object Text.UTF8Encoding $false))

$hmEnv = "$HOME\ai-ecosystem\hermes\hermes.env"
$hmTxt = [IO.File]::ReadAllText($hmEnv).Replace('INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32', $hsApi)
[IO.File]::WriteAllText($hmEnv, $hmTxt, (New-Object Text.UTF8Encoding $false))
$pgPass = $hsApi = $hsUi = $null
Write-Host "[OK] Hindsight & Postgres secrets generated and synced." -ForegroundColor Green
```

**Linux / macOS:**
```bash
PG_PASS=$(openssl rand -hex 24)
HS_API=$(openssl rand -hex 24)
HS_UI=$(openssl rand -hex 24)
PG_PASS="$PG_PASS" HS_API="$HS_API" HS_UI="$HS_UI" python3 - <<'PY'
import os, pathlib
hs = pathlib.Path.home() / "ai-ecosystem/hermes/hindsight.env"
t = hs.read_text(encoding="utf-8")
t = t.replace("INSERISCI_PASSWORD_POSTGRES_HEX_32", os.environ["PG_PASS"])
t = t.replace("INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32", os.environ["HS_API"])
t = t.replace("INSERISCI_CHIAVE_UI_CONTROL_PLANE_HEX_32", os.environ["HS_UI"])
hs.write_text(t, encoding="utf-8")

hm = pathlib.Path.home() / "ai-ecosystem/hermes/hermes.env"
hm.write_text(hm.read_text(encoding="utf-8").replace("INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32", os.environ["HS_API"]), encoding="utf-8")
PY
unset PG_PASS HS_API HS_UI
```

### 5. Start the Stack & Generate Hermes Web App Credentials (`scrypt`)

Start the 3 containers (first boot downloads ~2 GB of local embedding + ONNX INT8 reranker weights into the persistent `hindsight_hf_cache` volume, taking ~1–2 minutes):

```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
```

Now generate your Hermes Web App / Mobile App login (`scrypt` password hash + 32-byte signing secret — no plaintext password stored on disk):

**Windows PowerShell:**
```powershell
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

**Linux / macOS:**
```bash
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
out = [f"{l.split('=',1)[0]}={updates[l.split('=',1)[0]]}" if l.split('=',1)[0] in updates else l for l in p.read_text(encoding="utf-8").splitlines()]
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
chmod 600 "$ENV_FILE"
```

### 6. Import the Hindsight Bank Template

Wait until `docker ps` shows `hindsight` as `(healthy)`, then import `hermes/hindsight-bank-template.json` into your chosen bank (replace `personal` with your `bank_id` from `hindsight-plugin.json`):

```bash
docker cp hermes/hindsight-bank-template.json hindsight:/tmp/bank-template.json
docker exec hindsight python3 -c '
import os, urllib.request
bank = "personal"  # match bank_id in hermes/hindsight-plugin.json
key = os.environ["HINDSIGHT_API_TENANT_API_KEY"]
req = urllib.request.Request(
    f"http://127.0.0.1:8888/v1/default/banks/{bank}/import",
    data=open("/tmp/bank-template.json", "rb").read(),
    headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
    method="POST",
)
print(urllib.request.urlopen(req, timeout=60).read().decode())
'
docker exec -u root hindsight rm -f /tmp/bank-template.json
```

Then create the 2 Pages (idempotent: re-running it only realigns query, size and schedule):

```bash
docker cp hermes/hindsight-pages.json hindsight:/tmp/hindsight-pages.json
docker cp scripts/hindsight-setup-pages.py hindsight:/tmp/hindsight-setup-pages.py
docker exec hindsight python /tmp/hindsight-setup-pages.py personal   # your bank_id
docker exec -u root hindsight rm -f /tmp/hindsight-pages.json /tmp/hindsight-setup-pages.py
```

*(The template creates the `user-profile` Mental Model, 3 directives and memory defense; the script adds the 2 Pages that unlock the 0-LLM `hindsight_*_page*` tools. All schedules are UTC: delta `02:00 / 02:10 / 02:20`, Sunday full `03:30 / 03:40 / 03:50`.)*

### 7. Install Hermes Plugins & Push Configuration

Install the official `hindsight` memory provider and `memory-rewind` Git versioning plugin, push your local config files, and recreate `gateway` so it loads the updated `hermes.env`:

**Windows PowerShell:**
```powershell
docker exec -u hermes hermes-gateway hermes plugins install hindsight --yes-deps --enable
docker exec -u hermes hermes-gateway hermes plugins install memory-rewind --yes-deps --enable
cd $HOME\ai-ecosystem
.\scripts\push-hermes-config.ps1
cd $HOME\ai-ecosystem\hermes
docker compose up -d gateway
docker exec -u hermes hermes-gateway hermes memory-rewind snapshot -m "Initial baseline"
```

**Linux / macOS:**
```bash
docker exec -u hermes hermes-gateway hermes plugins install hindsight --yes-deps --enable
docker exec -u hermes hermes-gateway hermes plugins install memory-rewind --yes-deps --enable
cd ~/ai-ecosystem
./scripts/push-hermes-config.sh
(cd hermes && docker compose up -d gateway)
docker exec -u hermes hermes-gateway hermes memory-rewind snapshot -m "Initial baseline"
```

### 8. Configure Tailscale Serve (Private HTTPS for PC & Phone)

1. Install **[Tailscale](https://tailscale.com/download)** on your computer and smartphone, signed into the same account.
2. In the [Tailscale Admin Console](https://login.tailscale.com/admin/dns), enable **MagicDNS** and **HTTPS Certificates**.
3. Publish both loopback ports privately to your tailnet over TLS:
   ```bash
   tailscale serve --bg 9120
   tailscale serve --bg --https=9999 http://127.0.0.1:9999
   tailscale serve status
   ```
4. Copy your `https://<host>.<tailnet>.ts.net` URL into `webapp.public_url` inside `hermes/config.yaml`, then re-run `scripts/push-hermes-config.ps1` (or `.sh`).

### 9. Connect Clients & Verify

- **Hermes Web App (Desktop):** open `https://<host>.<tailnet>.ts.net` (or `http://127.0.0.1:9120`) and sign in with your Hermes username & password.
- **Official Hermes Mobile App (iOS / Android):** enable Tailscale on your phone, tap **Connect to self-hosted**, enter `https://<host>.<tailnet>.ts.net`, sign in, and enable push alerts under **Settings → Notifications**.
- **Third-Party Apps (Google Calendar, Notion, Slack, etc.):** connect in 1 click inside **Web App → Connect**.
- **Hindsight Constellation Graph & Control Plane UI (PC & Android):** open `https://<host>.<tailnet>.ts.net:9999` (or `http://127.0.0.1:9999`) and enter the value of `HINDSIGHT_CP_ACCESS_KEY` from `hermes/hindsight.env`.

Run the verification checklist:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway hermes memory status
docker exec -u hermes hermes-gateway hermes fallback check --live
# All 3 HTTP auth gates must fail closed with HTTP 401:
curl -s -o /dev/null -w "Hermes :9120 -> %{http_code}\n" http://127.0.0.1:9120/api/sessions
curl -s -o /dev/null -w "Hindsight API :8888 -> %{http_code}\n" http://127.0.0.1:8888/v1/default/banks
curl -s -o /dev/null -w "Hindsight UI :9999 -> %{http_code}\n" http://127.0.0.1:9999/api/banks
```

*(On Windows PowerShell, use `curl.exe` and `-o NUL`.)*

---

## Optional Add-Ons

### Weekly Self-Improvement Skill Review Cron (0 Tokens When Idle)

Deploy the deterministic pre-gate monitor script and schedule a weekly Sunday `00:30` review on `kimi-k3.1-pro` (`--reasoning-effort high` configured, 0-day ZDR EU & US, `$60/mo` cap; 0–4 runs/month gated by the monitor) with silent `local` delivery:

```bash
docker exec -u hermes hermes-gateway mkdir -p /opt/data/scripts
docker cp scripts/weekly_skill_review_monitor.py hermes-gateway:/opt/data/scripts/weekly_skill_review_monitor.py
docker exec hermes-gateway chown hermes:hermes /opt/data/scripts/weekly_skill_review_monitor.py
docker exec hermes-gateway chmod 700 /opt/data/scripts/weekly_skill_review_monitor.py
docker exec -u hermes hermes-gateway hermes cron create "30 0 * * 0" \
  "Review only newly added sessions and recurring tool errors from the monitor diff. Never modify pinned skills, SOUL.md, or .env files. Apply concise, reversible improvements to agent-managed skills only for real recurring patterns (>=2 occurrences or explicit user correction); otherwise report no changes needed." \
  --name "Weekly Skill Self-Improvement Review" \
  --monitor-script weekly_skill_review_monitor.py \
  --provider opencode-go --model kimi-k3.1-pro --reasoning-effort high \
  --timezone Europe/Rome --deliver local --catch-up off --grace-minutes 60
```

Protect any personal skills from automatic edits with `docker exec -u hermes hermes-gateway hermes curator pin <skill-name>`.

### GitHub Workflow Inside the Container

Hermes operates inside `/opt/data/workspace`, isolated from your host checkout. Install `gh` once into the persistent `/opt/data/bin` volume, authenticate, and clone repos as `hermes`:

```bash
docker exec -u hermes hermes-gateway python -c "import json,os,platform,shutil,tarfile,tempfile,urllib.request as u; a='arm64' if platform.machine() in ('aarch64','arm64') else 'amd64'; v=json.load(u.urlopen('https://api.github.com/repos/cli/cli/releases/latest'))['tag_name'].lstrip('v'); d=tempfile.mkdtemp(); t=os.path.join(d,'gh.tgz'); u.urlretrieve(f'https://github.com/cli/cli/releases/download/v{v}/gh_{v}_linux_{a}.tar.gz',t); tarfile.open(t).extractall(d,filter='data'); os.makedirs('/opt/data/bin',exist_ok=True); dst='/opt/data/bin/gh'; shutil.move(os.path.join(d,f'gh_{v}_linux_{a}','bin','gh'),dst); os.chmod(dst,0o755); shutil.rmtree(d); print('Installed gh',v)"
docker exec -it -u hermes hermes-gateway gh auth login
docker exec -u hermes hermes-gateway git config --global user.name "Your Name"
docker exec -u hermes hermes-gateway git config --global user.email "you@example.com"
docker exec -u hermes hermes-gateway git clone https://github.com/<user>/<repo>.git /opt/data/workspace/<repo>
```

---

## Backup, Restore & Future-Proofing (40-Year Longevity)

All state lives inside three named Docker volumes: `hermes_data` (config, `SOUL.md`, `state.db`, skills, cron, `memory-rewind` Git history, connected apps), `hindsight_pgdata` (PostgreSQL 18 knowledge graph & memories), and `hindsight_hf_cache` (re-downloadable local embedding/reranker weights).

### Full Ecosystem Backup

Saves three archives into `$HOME/hermes-backups` with hardened permissions (`700/600` on Linux/macOS, Windows `icacls`), container pre-checks, guaranteed temporary-file cleanup (`trap`/`try-finally`), and direct `pg_dump` streaming on Linux (outside Git — **contains credentials, never commit or share**):
1. **Hermes hot WAL-safe snapshot** (`hermes-backup-*.zip`)
2. **Hindsight portable JSON export** (`hindsight-bank-<id>-*.zip` — human-readable JSON including documents, facts, observations, Mental Models, **Pages**, directives, and config without embedding vectors; re-importable onto any future embedding model)
3. **PostgreSQL 18 full custom-format dump** (`hindsight-pg-*.dump` — disaster recovery)

> **Important:** `backup-ecosystem` does **not** include `hermes/hermes.env` or `hermes/hindsight.env`. Keep encrypted copies of both `.env` files in a password manager for true disaster recovery.

**Windows PowerShell:**
```powershell
.\scripts\backup-ecosystem.ps1
```

**Linux / macOS:**
```bash
./scripts/backup-ecosystem.sh
```

### Restore & Future Embedding Upgrades

- **Restore Hermes onto a fresh/stopped host:**

  *Linux / macOS (Bash):*
  ```bash
  (cd hermes && docker compose stop gateway)
  IMAGE=$(awk '/^[[:space:]]*image:[[:space:]]*nousresearch\/hermes-agent/{print $2; exit}' hermes/docker-compose.yml)
  docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME/hermes-backups:/backups:ro" "$IMAGE" import --force /backups/<hermes-backup>.zip
  docker run --rm --entrypoint sh -v hermes_data:/opt/data "$IMAGE" -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
  (cd hermes && docker compose up -d gateway)
  ```

  *Windows (PowerShell):*
  ```powershell
  cd $HOME\ai-ecosystem\hermes; docker compose stop gateway
  $img = (Select-String -Path .\docker-compose.yml -Pattern '^\s*image:\s*(nousresearch/hermes-agent\S+)' | Select-Object -First 1).Matches[0].Groups[1].Value
  docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME\hermes-backups:/backups:ro" $img import --force /backups/<hermes-backup>.zip
  docker run --rm --entrypoint sh -v hermes_data:/opt/data $img -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
  docker compose up -d gateway
  ```

- **Restore Hindsight bank from portable JSON archive (target bank must not exist yet — restores documents, facts, observations, Mental Models, Pages, directives & config):**
  ```bash
  docker cp "$HOME/hermes-backups/<hindsight-bank>.zip" hindsight:/tmp/import.zip
  docker exec hindsight hindsight-admin import-bank --archive /tmp/import.zip --target-bank personal
  docker exec -u root hindsight rm -f /tmp/import.zip
  ```

- **Full PostgreSQL 18 disaster-recovery restore (`hindsight-pg-*.dump`):**

  *Linux / macOS (Bash):*
  ```bash
  (cd hermes && docker compose stop hindsight)
  docker exec -i hindsight-db sh -c 'pg_restore -U "${POSTGRES_USER:-hindsight}" -d "${POSTGRES_DB:-hindsight}" --clean --if-exists --no-owner' < "$HOME/hermes-backups/<hindsight-pg>.dump"
  (cd hermes && docker compose up -d hindsight)
  ```

  *Windows (PowerShell — uses `docker cp` to avoid PS 5.1 binary pipe corruption):*
  ```powershell
  cd $HOME\ai-ecosystem\hermes; docker compose stop hindsight
  docker cp "$HOME\hermes-backups\<hindsight-pg>.dump" hindsight-db:/tmp/restore.dump
  docker exec hindsight-db sh -c 'pg_restore -U "${POSTGRES_USER:-hindsight}" -d "${POSTGRES_DB:-hindsight}" --clean --if-exists --no-owner /tmp/restore.dump'
  docker exec hindsight-db rm -f /tmp/restore.dump
  docker compose up -d hindsight
  ```

- **Upgrade to a newer local embedding model in future years (zero data loss, zero LLM re-extraction):**
  1. Run `reembed` with the new model while the server keeps serving the old vectors: `docker exec -e HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL=<new-model> hindsight hindsight-admin reembed`
  2. Update `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL` in `hermes/hindsight.env` and recreate the container (`cd hermes && docker compose up -d hindsight`).
  3. Remove the Postgres write guard once restarted: `docker exec hindsight hindsight-admin reembed --finish`.

---

## Security & Privacy Model

- **Zero public ports:** Docker binds `127.0.0.1` only (`9120`, `8888`, `9999`), and `hindsight-db` exposes no host ports at all. Remote access is tailnet-only over WireGuard + HTTPS via Tailscale Serve.
- **Fail-closed authentication on every surface:** Hermes enforces constant-time `scrypt` + HMAC-SHA256 `HttpOnly`/`Secure` cookies + `native_pkce` for mobile (`dashboard.trusted_proxies` restricted strictly to `172.30.91.1`); Hindsight enforces `ApiKeyTenantExtension` Bearer tokens on `:8888` and `HINDSIGHT_CP_ACCESS_KEY` `Secure; HttpOnly` cookies on `:9999`.
- **Secrets isolated from Git & operational scripts:** `.gitignore` excludes `*.env`, live configs, `auth.json`, databases, logs, dumps, and backup archives; `.env` files load via Docker Compose `format: raw` to preserve `$` characters in `scrypt` hashes; `scripts/push-hermes-config.{ps1,sh}` use atomic staging (preventing temporary permissive file races and rotating `pre-push-*` backups), and `scripts/backup-ecosystem.{ps1,sh}` enforce restrictive `700/600` / `icacls` permissions.
- **Container & runtime guardrails:** digest-pinned images, `cap_drop: [ALL]` (0 capabilities on non-root UID 1000 `hindsight`; only 5 minimal startup capabilities `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETUID`, `SETGID` on `hermes-gateway` and `hindsight-db`), non-root `hermes` runtime user (`10000:10000`), `no-new-privileges:true`, `pids_limit`, explicit `stop_grace_period` (75s on Hindsight for graceful worker flush), log rotation (`10m × 3`), Hindsight `memory_defense` regex secret redaction, extended `approvals.deny` (blocking shell exfiltration, force pushes, and piped shell installs), and **`approvals.tools`** blocking `read_file`, `search_files`, and `execute_code` on secret/credential paths (`.env`, `hosts.yml`, `nous_auth.json`, `auth.json`, `hermes-mobile-push`, `hindsight/config.json`, `backups/config/*`).
