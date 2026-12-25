# Personal AI Ecosystem

A self-hosted personal AI assistant built on [Hermes Agent](https://github.com/NousResearch/hermes-agent) and [Vectorize Hindsight](https://github.com/vectorize-io/hindsight) backed by PostgreSQL 18 (`pgvector`). It runs 24/7 in Docker on a Windows/macOS machine or a Linux VPS, keeps all local models on CPU (leaving any desktop GPU free), and stays off the public internet behind Tailscale HTTPS so you can use it from a desktop browser or the official Hermes iOS and Android apps.

This repository holds only Compose definitions, example templates, helper scripts, and documentation. Real `.env` files, secrets, local configs, and runtime data are gitignored and stay on your machine.

---

## Architecture

Three containers run on an isolated Docker bridge (`hermes_net`, `172.30.91.0/24`). Host ports bind strictly to `127.0.0.1`, and PostgreSQL exposes no host port at all.

```text
Browser / Mobile App (iOS & Android)
          │  HTTPS over Tailscale (WireGuard)
          ▼
   Tailscale Serve (host)
    ├── :443  ──► 127.0.0.1:9120  hermes-gateway  (Web/Mobile UI, tools, cron, Whisper STT)
    └── :9999 ──► 127.0.0.1:9999  hindsight       (Control Plane & Knowledge Graph UI)
                                      │
          ┌───────────────────────────┴───────────────────────────────┐
          │ hermes_net (172.30.91.0/24, internal Docker bridge)       │
          │                                                           │
          │  hermes-gateway ──► hindsight (:8888) ──► hindsight-db    │
          │                      (CPU embed/rerank)    (PG18+pgvector)│
          └───────────────────────────────────────────────────────────┘
```

| Container | Pinned Version | Role | Host Ports (Loopback) | Typical RAM |
| :--- | :--- | :--- | :--- | :---: |
| **`hermes-gateway`** | Hermes Agent `v1.1.1` | Assistant runtime, Web & Mobile gateway, cron scheduler, tools, local `faster-whisper` STT | `127.0.0.1:9120` | `~0.6–1.0 GiB` |
| **`hindsight`** | Hindsight `v1.4.1` (MIT) | Long-term memory API, hybrid retrieval, nightly Mental Models & Pages, Control Plane UI, local CPU embeddings & ONNX INT8 reranker | `127.0.0.1:8888` (API)<br>`127.0.0.1:9999` (UI) | `~3.0 GiB` |
| **`hindsight-db`** | PostgreSQL `18.7` + `pgvector` | Storage for documents, facts, observations, entities, Mental Models, Pages, and audit logs | *Internal only* | `~65–100 MiB` |

Total steady-state memory usage is roughly **3.7–4.0 GiB** with **0 GPU memory**.

### Design Choices

- **One memory system (no split-brain):** Hermes's built-in flat-file memory (`MEMORY.md` and `USER.md`) is disabled (`memory_enabled: false`, `user_profile_enabled: false`) so all long-term memory lives in Hindsight. `SOUL.md` stays short—persona, communication style, and a few core rules—and is locked read-only to the agent (`approvals.deny` and `approvals.tools` block both shell and file-tool edits, so only you can change it via `push-hermes-config` or Settings). Full chat transcripts stay searchable inside Hermes's SQLite database (`state.db`) via `session_search` whenever you need verbatim quotes.
- **How Hindsight manages memory over time:**
  1. **Capture (`auto_retain`):** Every 3 chat turns, the Hermes plugin sends the conversation asynchronously to Hindsight (`retain_async: true`, disabled on cron runs). Before storing anything, Hindsight's built-in regex `memory_defense` redacts secrets, API keys, and card numbers at 0 LLM tokens (`prompt_injection: block` is also declared in the template for custom/cloud defense extensions; in self-hosted OSS mode it is a no-op, and injection risk is mitigated by excluding tool outputs from `auto_retain` alongside Hermes's `approvals`/`security` rules). The `retain` model extracts atomic `world` (user/fact) and `experience` (assistant/lesson) entries plus canonical entities. Because tool outputs are excluded automatically, `SOUL.md` instructs Hermes to call `hindsight_retain` immediately on explicit remember requests, corrections, durable decisions/plan changes, or shared personal documents (such as a CV or contract).
  2. **Consolidation:** Immediately after retention, a background pass merges duplicates into `observation` nodes and resolves contradictions by keeping dated history while marking the newer fact as current.
  3. **Nightly Mental Model & Pages:** Three living dossiers are built strictly from observations: a compact `user-profile` Mental Model (injected once at session start so provider prompt caching stays warm) and two topic Pages (*Vita Quotidiana, Salute e Routine* and *Progetti, Carriera, Idee e Lezioni*—rename or translate them to fit your language). They update incrementally (`delta`) every night (`02:00 / 02:10 / 02:20 UTC`, skipped when no new memories arrived) and run a full anti-drift rebuild on Sundays (`03:30 / 03:40 / 03:50 UTC`). Note that Hindsight always evaluates refresh crons in UTC.
  4. **Zero-LLM retrieval:** Before every turn, Hindsight runs 4-way local CPU retrieval (dense vectors + PostgreSQL BM25 + entity graph + temporal date parsing) followed by a local ONNX INT8 reranker (`~1.1–1.6 s` end-to-end, 0 LLM tokens). When Hermes needs more context beyond the pre-turn recall, `SOUL.md` sets a clear escalation order: Pages first (`hindsight_search_pages` / `hindsight_read_page`, 0 LLM), then `hindsight_recall` (0 LLM) for specific facts, `hindsight_reflect` only for deeper cross-cutting synthesis, and `session_search` strictly for verbatim quotes.
  5. **Clean cron isolation:** Scheduled jobs run with `recall_cron: false` and `retain_cron: false`. If you deliver scheduled digests into `Bot Chat` so mobile push alerts still fire, you can add that chat ID under `"chats"` in `hermes/hindsight-plugin.json` to skip recall and retention on automated deliveries.
- **Local Git versioning for persona & skills (`memory-rewind`):** Tracks changes to `SOUL.md` and `skills/` in a local bare Git repo inside the container (0 LLM calls, 0 network). Inspect or roll back changes in chat with `/memory-history` or via `hermes memory-rewind`.

### Model Routing

Cloud inference is routed through [OpenCode Go](https://opencode.ai) ($10/mo), using fast models for chat and ingestion and reserving stronger reasoning models for low-frequency background synthesis. Embeddings, reranking, and voice transcription run locally on CPU.

| Workload | Primary Model / Engine | Failover / Notes |
| :--- | :--- | :--- |
| Daily chat, native images, auxiliaries, standard crons | `opencode-go/deepseek-v4.1-flash` (`low`) | Fallback: `opencode-go/glm-5.3-flash` (EU & US, 0-day ZDR). Approval classifier runs with thinking off. |
| Hindsight `retain` (fact extraction) | `opencode-go/deepseek-v4.1-flash` (`low`) | Native Hindsight failover → `glm-5.3-flash` |
| Hindsight `consolidation` (dedup & observations) | `opencode-go/glm-5.3` (`high`) | Native failover → `deepseek-v4.1-flash` |
| Hindsight `reflect` & Mental Model / Page refreshes | `opencode-go/kimi-k3.1-pro` (`high`) | Native failover → `glm-5.3` |
| Local embeddings & reranking (IT + EN, CPU) | `jinaai/jina-embeddings-v5-text-small-retrieval` + `onnx-community/bge-reranker-v2-m3-ONNX` (`model_int8.onnx`) | 0 API tokens. Jina v5 is CC-BY-NC-4.0 (swap to `Qwen/Qwen3-Embedding-0.6B` for Apache 2.0). |
| Voice input (STT) & voice chat output (TTS) | Local `faster-whisper` (`turbo`, CPU `int8`, VAD, 5 min idle unload) + Edge TTS | 0 API tokens |
| Web search & extraction | Tavily | 1,000 searches/month free tier |

To keep token usage predictable, background chat reviews, composer prompt suggestions, curator LLM consolidation, and automatic plugin updates are turned off in `config.example.yaml`. Mid-conversation proactive pruning is also disabled so provider prompt caches stay warm, while context compaction kicks in at 120k tokens or after 1 hour idle.

---

## Repository Layout

```text
ai-ecosystem/
├── README.md
├── .gitignore / .gitattributes
├── hermes/
│   ├── docker-compose.yml             # Digest-pinned Hermes v1.1.1, Hindsight v1.4.1, Postgres 18 (pgvector)
│   ├── hermes.env.example             # Hermes secrets template          -> hermes/hermes.env
│   ├── hindsight.env.example          # Hindsight & Postgres template    -> hermes/hindsight.env
│   ├── config.example.yaml            # Hermes configuration template    -> hermes/config.yaml
│   ├── SOUL.example.md                # Assistant persona template       -> hermes/SOUL.md
│   ├── hindsight-plugin.example.json  # Hindsight plugin config template -> hermes/hindsight-plugin.json
│   ├── hindsight-bank-template.json   # Bank manifest (user-profile Mental Model, 3 directives, memory defense)
│   └── hindsight-pages.json           # 2 Hindsight Pages (applied via scripts/hindsight-setup-pages.py)
└── scripts/
    ├── init-hermes.ps1 / .sh          # Copy templates to local gitignored files (never overwrites)
    ├── push-hermes-config.ps1 / .sh   # Atomically push config.yaml, SOUL.md, hindsight-plugin.json & restart
    ├── backup-ecosystem.ps1 / .sh     # Backup Hermes zip + portable Hindsight bank JSON + pg_dump
    ├── hindsight-setup-pages.py       # Idempotent create/update script for hindsight-pages.json
    └── weekly_skill_review_monitor.py # Optional 0-token gate script for weekly skill review cron
```

---

## Prerequisites

- **Git**
- **Docker:**
  - *Windows / macOS:* **Docker Desktop** with **8–12 GiB** VM RAM allocated (*Settings → Resources*; steady state is ~3.7–4.0 GiB, and 10–12 GiB gives comfortable headroom for local Whisper transcriptions).
  - *Linux / VPS:* **Docker Engine** with the **Compose plugin** (`docker compose version`).
- **[OpenCode Go](https://opencode.ai)** account and API key.
- **[Tavily](https://app.tavily.com)** API key (free tier covers 1,000 searches/month).
- **[Tailscale](https://tailscale.com)** account (free personal plan) installed on your host machine and phone.

Tested with Hermes Agent **1.1.1**, Hindsight **1.4.1**, PostgreSQL **18.7** (`pgvector`), and Docker Compose **5.8.1**. All images are pinned by SHA-256 digest in `hermes/docker-compose.yml`.

### Windows First-Time Setup

Run PowerShell as Administrator, then reboot before starting Docker Desktop:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
wsl --install --no-distribution
```

After rebooting and launching Docker Desktop, confirm both tools work:

```powershell
git --version
docker info --format "Docker Engine: {{.ServerVersion}}"
```

---

## Setup From Scratch

### 1. Configure OpenCode Go

In the OpenCode Console:
1. Activate the Go plan and set up billing.
2. Turn off **Use balance / Extra Usage** if you want a strict monthly spending cap.
3. Turn off **Allow paid endpoints that train on request data**.
4. Check **Regions / privacy** for the models you plan to use (DeepSeek endpoints may require Global routing; GLM-5.3, GLM-5.3-Flash, and Kimi K3.1 Pro support EU & US with 0-day ZDR).
5. Create an API key and keep it handy for Step 4.

### 2. Clone the Repo and Generate Local Templates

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

`init-hermes` creates five local gitignored files without overwriting existing ones, and locks down permissions on both `.env` files (`icacls` on Windows, `chmod 600` on Linux/macOS):
- `hermes/hermes.env`
- `hermes/hindsight.env`
- `hermes/config.yaml`
- `hermes/SOUL.md`
- `hermes/hindsight-plugin.json`

### 3. Customize Persona, Bank Name, and Language

1. **`hermes/SOUL.md`:** Replace `{{NOME}}` with your name (and adapt tone or language if you don't chat in Italian).
2. **`hermes/hindsight-plugin.json`:**
   - Set `"bank_id"` (default `"personal"`, e.g. `"alex-personal"`). Remember this value for Step 6.
   - Set `"retain_user_prefix"` to your first name (keeps a single clean entity for you in the graph) and update `"retain_context"` to match.
   - *(Optional, after pairing)* If you use `deliver: bot-chat` crons, add `"chats": {"desktop/<bot_chat_session_id>": {"auto_recall": false, "auto_retain": false}}` so automated summaries still send push notifications without hitting Hindsight.
3. **Timezone & language (if not `Europe/Rome` / Italian):**
   - **Timezone:** update `TZ` in `hermes/hermes.env` and `hermes/hindsight.env`, `HINDSIGHT_API_DEFAULT_TIMEZONE` in `hermes/hindsight.env`, `default_timezone` in `hermes/hindsight-bank-template.json`, and `timezone` in `hermes/config.yaml`.
   - **Language:** update `stt.language` (`"en"` or `""` for auto-detect) and `tts.edge.voice` in `hermes/config.yaml`. Also translate the `user-profile` `source_query` and directives in `hermes/hindsight-bank-template.json`, plus the Page titles and `source_query` entries in `hermes/hindsight-pages.json`, so your Mental Model and Pages are generated in your preferred language.
   - **Commercial use:** `jinaai/jina-embeddings-v5-text-small-retrieval` is licensed CC-BY-NC-4.0. For commercial use, change `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL` in `hermes/hindsight.env` to `Qwen/Qwen3-Embedding-0.6B` (Apache 2.0).

### 4. Fill API Keys and Generate Internal Secrets

First, open both `.env` files (no quotes around values—Docker Compose loads them with `format: raw`):
- In `hermes/hermes.env`, replace:
  - `INSERISCI_QUI_LA_TUA_CHIAVE_OPENCODE_GO` (`OPENCODE_GO_API_KEY`)
  - `INSERISCI_QUI_LA_TUA_CHIAVE_TAVILY` (`TAVILY_API_KEY`)
- In `hermes/hindsight.env`, replace **all 5 occurrences** of `INSERISCI_LA_TUA_OPENCODE_GO_API_KEY` (`HINDSIGHT_API_LLM_API_KEY` and the four `*_LLM_1_API_KEY` failover keys) with your OpenCode Go key.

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
Write-Host "[OK] Postgres and Hindsight secrets generated and synced." -ForegroundColor Green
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

At this point, no `INSERISCI_` placeholders should remain in `hermes/hindsight.env`, and only the two dashboard auth placeholders (`HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` and `HERMES_DASHBOARD_BASIC_AUTH_SECRET`) should remain in `hermes/hermes.env`.

### 5. Start the Stack and Set Web/Mobile App Credentials

Start all three containers. On the first boot, Hindsight downloads ~2 GB of local embedding and ONNX INT8 reranker weights into the persistent `hindsight_hf_cache` volume (~1–2 minutes). `hermes-gateway` starts cleanly even before the dashboard password hash is set.

**Windows PowerShell:**
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
```

**Linux / macOS:**
```bash
cd ~/ai-ecosystem/hermes
docker compose up -d
```

Now hash your login password with Hermes's `scrypt` helper and generate a 32-byte signing secret (no plaintext password is written to disk):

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
$lines = [IO.File]::ReadAllLines($envFile) | ForEach-Object {
  if ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_USERNAME=') { "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=$user" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=') { "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=$hash" }
  elseif ($_ -match '^HERMES_DASHBOARD_BASIC_AUTH_SECRET=') { "HERMES_DASHBOARD_BASIC_AUTH_SECRET=$secret" }
  else { $_ }
}
[IO.File]::WriteAllText($envFile, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
Write-Host "[OK] Dashboard credentials written to hermes\hermes.env." -ForegroundColor Green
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

### 6. Import the Hindsight Bank Template and Create Pages

Wait until `docker ps` shows `hindsight` as `(healthy)`, then return to the **repository root** and import `hermes/hindsight-bank-template.json` (change `"personal"` below if you chose a different `bank_id` in Step 3):

**Windows PowerShell:**
```powershell
cd $HOME\ai-ecosystem
$BankId = "personal"  # match bank_id in hermes\hindsight-plugin.json

docker cp hermes\hindsight-bank-template.json hindsight:/tmp/bank-template.json
@'
import os, sys, urllib.request
bank = sys.argv[1]
key = os.environ["HINDSIGHT_API_TENANT_API_KEY"]
req = urllib.request.Request(
    f"http://127.0.0.1:8888/v1/default/banks/{bank}/import",
    data=open("/tmp/bank-template.json", "rb").read(),
    headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
    method="POST",
)
print(urllib.request.urlopen(req, timeout=60).read().decode())
'@ | docker exec -i hindsight python3 - $BankId
docker exec -u root hindsight rm -f /tmp/bank-template.json
```

**Linux / macOS:**
```bash
cd ~/ai-ecosystem
BANK_ID="personal"  # match bank_id in hermes/hindsight-plugin.json

docker cp hermes/hindsight-bank-template.json hindsight:/tmp/bank-template.json
docker exec -i hindsight python3 - "$BANK_ID" <<'PY'
import os, sys, urllib.request
bank = sys.argv[1]
key = os.environ["HINDSIGHT_API_TENANT_API_KEY"]
req = urllib.request.Request(
    f"http://127.0.0.1:8888/v1/default/banks/{bank}/import",
    data=open("/tmp/bank-template.json", "rb").read(),
    headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
    method="POST",
)
print(urllib.request.urlopen(req, timeout=60).read().decode())
PY
docker exec -u root hindsight rm -f /tmp/bank-template.json
```

Next, create the two Hindsight Pages from the repository root (the script is idempotent—re-running it updates existing Pages in place):

```bash
docker cp hermes/hindsight-pages.json hindsight:/tmp/hindsight-pages.json
docker cp scripts/hindsight-setup-pages.py hindsight:/tmp/hindsight-setup-pages.py
docker exec hindsight python /tmp/hindsight-setup-pages.py personal   # replace with your bank_id
docker exec -u root hindsight rm -f /tmp/hindsight-pages.json /tmp/hindsight-setup-pages.py
```

The bank template configures the `user-profile` Mental Model, 3 directives, and `memory_defense`; `hindsight-setup-pages.py` creates the two Pages that back the zero-LLM `hindsight_*_page*` tools.

### 7. Install Plugins and Push Configuration

`hermes-mobile-app-connector` is already included by default on Hermes `v1.1.1`. Install the `hindsight` memory provider (Vectorize) and `memory-rewind` plugins, push your local config files, recreate `gateway` so it picks up the dashboard credentials written to `hermes.env` in Step 5 (`docker restart` does not reload `env_file`), and take an initial `memory-rewind` snapshot:

**Windows PowerShell:**
```powershell
cd $HOME\ai-ecosystem
docker exec -u hermes hermes-gateway hermes plugins install hindsight --yes-deps --enable
docker exec -u hermes hermes-gateway hermes plugins install memory-rewind --yes-deps --enable
.\scripts\push-hermes-config.ps1
cd $HOME\ai-ecosystem\hermes
docker compose up -d gateway
cd $HOME\ai-ecosystem
docker exec -u hermes hermes-gateway hermes memory-rewind snapshot -m "Initial baseline"
```

**Linux / macOS:**
```bash
cd ~/ai-ecosystem
docker exec -u hermes hermes-gateway hermes plugins install hindsight --yes-deps --enable
docker exec -u hermes hermes-gateway hermes plugins install memory-rewind --yes-deps --enable
./scripts/push-hermes-config.sh
(cd hermes && docker compose up -d gateway)
docker exec -u hermes hermes-gateway hermes memory-rewind snapshot -m "Initial baseline"
```

### 8. Configure Tailscale Serve (Private HTTPS)

1. Install [Tailscale](https://tailscale.com/download) on your computer/VPS and your phone, signed into the same account. On a headless Linux server, run `sudo tailscale up` first.
2. In the [Tailscale Admin Console](https://login.tailscale.com/admin/dns), enable **MagicDNS** and **HTTPS Certificates**.
3. Publish both loopback ports privately to your tailnet over TLS (prefix with `sudo` on Linux if your user is not configured as a Tailscale operator):
   ```bash
   tailscale serve --bg 9120
   tailscale serve --bg --https=9999 http://127.0.0.1:9999
   tailscale serve status
   ```
4. Copy your `https://<your-host>.<your-tailnet>.ts.net` URL into `webapp.public_url` inside `hermes/config.yaml`, then re-run `.\scripts\push-hermes-config.ps1` (or `./scripts/push-hermes-config.sh`) from the repository root.

### 9. Connect Clients and Verify

- **Hermes Web App (Desktop):** Open `https://<your-host>.<your-tailnet>.ts.net` (or `http://127.0.0.1:9120` locally) and sign in with the credentials from Step 5.
- **Hermes Mobile App (iOS / Android):** Turn on Tailscale on your phone, tap **Connect to self-hosted**, enter `https://<your-host>.<your-tailnet>.ts.net`, sign in, and enable push notifications under **Settings → Notifications**.
- **Third-Party Integrations (Google Calendar, Notion, Slack, etc.):** Connect them from **Web App → Connect**.
- **Hindsight Knowledge Graph & Control Plane UI:** Open `https://<your-host>.<your-tailnet>.ts.net:9999` (or `http://127.0.0.1:9999`) and sign in with `HINDSIGHT_CP_ACCESS_KEY` from `hermes/hindsight.env`.

Run this health & security check (note that `hermes fallback check --live` sends one tiny test call to verify your fallback model):

**Windows PowerShell:**
```powershell
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway hermes memory status
docker exec -u hermes hermes-gateway hermes fallback check --live

# All 3 HTTP auth gates must return 401 when unauthenticated:
curl.exe -s -o NUL -w "Hermes :9120 -> %{http_code}`n" http://127.0.0.1:9120/api/sessions
curl.exe -s -o NUL -w "Hindsight API :8888 -> %{http_code}`n" http://127.0.0.1:8888/v1/default/banks
curl.exe -s -o NUL -w "Hindsight UI :9999 -> %{http_code}`n" http://127.0.0.1:9999/api/banks
```

**Linux / macOS:**
```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
docker exec -u hermes hermes-gateway hermes doctor
docker exec -u hermes hermes-gateway hermes memory status
docker exec -u hermes hermes-gateway hermes fallback check --live

# All 3 HTTP auth gates must return 401 when unauthenticated:
curl -s -o /dev/null -w "Hermes :9120 -> %{http_code}\n" http://127.0.0.1:9120/api/sessions
curl -s -o /dev/null -w "Hindsight API :8888 -> %{http_code}\n" http://127.0.0.1:8888/v1/default/banks
curl -s -o /dev/null -w "Hindsight UI :9999 -> %{http_code}\n" http://127.0.0.1:9999/api/banks
```

---

## Optional Add-Ons

### Weekly Skill Review Cron (0 Tokens When Idle)

`scripts/weekly_skill_review_monitor.py` prints a deterministic digest of recent user sessions (excluding `Bot Chat` and cron runs), tool errors, and unpinned agent-managed skills. When nothing changed since the prior Sunday, `--monitor-script` skips the LLM call completely at 0 tokens; otherwise it runs a silent `local` review on `kimi-k3.1-pro` (`--timezone` set to your timezone):

**Windows PowerShell (from repo root):**
```powershell
docker exec -u hermes hermes-gateway mkdir -p /opt/data/scripts
docker cp scripts\weekly_skill_review_monitor.py hermes-gateway:/opt/data/scripts/weekly_skill_review_monitor.py
docker exec hermes-gateway chown hermes:hermes /opt/data/scripts/weekly_skill_review_monitor.py
docker exec hermes-gateway chmod 700 /opt/data/scripts/weekly_skill_review_monitor.py
docker exec -u hermes hermes-gateway hermes cron create "30 0 * * 0" `
  "Review only newly added sessions and recurring tool errors from the monitor diff. Never modify pinned skills, SOUL.md, or .env files. Apply concise, reversible improvements to agent-managed skills only for real recurring patterns (>=2 occurrences or explicit user correction); otherwise report no changes needed." `
  --name "Weekly Skill Self-Improvement Review" `
  --monitor-script weekly_skill_review_monitor.py `
  --provider opencode-go --model kimi-k3.1-pro --reasoning-effort high `
  --timezone Europe/Rome --deliver local --catch-up off --grace-minutes 60
```

**Linux / macOS (from repo root):**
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

Protect any personal skill from automatic curation with `docker exec -u hermes hermes-gateway hermes curator pin <skill-name>` (or `curator lock <skill-name>` to block all agent edits to it).

### GitHub CLI Inside the Container

Hermes works inside `/opt/data/workspace`, separate from your host repo. To give it `gh` and `git` access inside the persistent volume (`/opt/data/bin` is already on `PATH`):

```bash
docker exec -u hermes hermes-gateway python -c "import json,os,platform,shutil,tarfile,tempfile,urllib.request as u; a='arm64' if platform.machine() in ('aarch64','arm64') else 'amd64'; v=json.load(u.urlopen('https://api.github.com/repos/cli/cli/releases/latest'))['tag_name'].lstrip('v'); d=tempfile.mkdtemp(); t=os.path.join(d,'gh.tgz'); u.urlretrieve(f'https://github.com/cli/cli/releases/download/v{v}/gh_{v}_linux_{a}.tar.gz',t); tarfile.open(t).extractall(d,filter='data'); os.makedirs('/opt/data/bin',exist_ok=True); dst='/opt/data/bin/gh'; shutil.move(os.path.join(d,f'gh_{v}_linux_{a}','bin','gh'),dst); os.chmod(dst,0o755); shutil.rmtree(d); print('Installed gh',v)"
docker exec -it -u hermes hermes-gateway gh auth login
docker exec -u hermes hermes-gateway git config --global user.name "Your Name"
docker exec -u hermes hermes-gateway git config --global user.email "you@example.com"
docker exec -u hermes hermes-gateway git clone https://github.com/<user>/<repo>.git /opt/data/workspace/<repo>
```

---

## Backup, Restore & Upgrades

All persistent state lives in three named Docker volumes:
- `hermes_data` — config, `SOUL.md`, `state.db`, skills, cron jobs, `memory-rewind` Git history, and connected app state.
- `hindsight_pgdata` — PostgreSQL 18 memory database.
- `hindsight_hf_cache` — cached Hugging Face embedding and reranker weights (re-downloadable).

### Full Backup

`backup-ecosystem` auto-detects `bank_id` from `hermes/hindsight-plugin.json` and writes three timestamped files into `$HOME/hermes-backups` (outside Git, restricted to your user via `icacls` / `chmod 700/600`):

1. `hermes-backup-<stamp>.zip` — hot WAL-safe Hermes snapshot.
2. `hindsight-bank-<bank>-<stamp>.zip` — portable JSON archive of your Hindsight bank (documents, facts, observations, Mental Models, Pages, directives, and bank config—without embedding vectors, so it can be re-imported onto any future embedding model).
3. `hindsight-pg-<stamp>.dump` — full PostgreSQL 18 custom-format dump for fast disaster recovery.

> **Important:** Backup archives contain tokens and personal data—never commit or share them. They do **not** include `hermes/hermes.env` or `hermes/hindsight.env`; keep encrypted copies of both `.env` files in a password manager.

**Windows PowerShell:**
```powershell
.\scripts\backup-ecosystem.ps1
```

**Linux / macOS:**
```bash
./scripts/backup-ecosystem.sh
```

### Restore Procedures

**Restore Hermes (`hermes-backup-*.zip`):**

*Windows PowerShell:*
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose stop gateway
$img = (Select-String -Path .\docker-compose.yml -Pattern '^\s*image:\s*(nousresearch/hermes-agent\S+)' | Select-Object -First 1).Matches[0].Groups[1].Value
docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME\hermes-backups:/backups:ro" $img import --force /backups/<hermes-backup>.zip
docker run --rm --entrypoint sh -v hermes_data:/opt/data $img -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
docker compose up -d gateway
```

*Linux / macOS:*
```bash
(cd ~/ai-ecosystem/hermes && docker compose stop gateway)
IMAGE=$(awk '/^[[:space:]]*image:[[:space:]]*nousresearch\/hermes-agent/{print $2; exit}' ~/ai-ecosystem/hermes/docker-compose.yml)
docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME/hermes-backups:/backups:ro" "$IMAGE" import --force /backups/<hermes-backup>.zip
docker run --rm --entrypoint sh -v hermes_data:/opt/data "$IMAGE" -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
(cd ~/ai-ecosystem/hermes && docker compose up -d gateway)
```

**Restore a Hindsight bank from portable JSON (`hindsight-bank-*.zip`):**

The target bank must not exist yet; Hindsight re-embeds facts with whatever embedding model is currently configured and restores documents, observations, Mental Models, Pages, directives, and bank config.

```bash
docker cp "$HOME/hermes-backups/<hindsight-bank>.zip" hindsight:/tmp/import.zip
docker exec hindsight hindsight-admin import-bank --archive /tmp/import.zip --target-bank personal
docker exec -u root hindsight rm -f /tmp/import.zip
```

**Full PostgreSQL disaster-recovery restore (`hindsight-pg-*.dump`):**

*Windows PowerShell (uses `docker cp` to avoid PowerShell 5.1 binary pipe corruption):*
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose stop hindsight
docker cp "$HOME\hermes-backups\<hindsight-pg>.dump" hindsight-db:/tmp/restore.dump
docker exec hindsight-db sh -c 'pg_restore -U ${POSTGRES_USER:-hindsight} -d ${POSTGRES_DB:-hindsight} --clean --if-exists --no-owner /tmp/restore.dump'
docker exec hindsight-db rm -f /tmp/restore.dump
docker compose up -d hindsight
```

*Linux / macOS:*
```bash
(cd ~/ai-ecosystem/hermes && docker compose stop hindsight)
docker exec -i hindsight-db sh -c 'pg_restore -U "${POSTGRES_USER:-hindsight}" -d "${POSTGRES_DB:-hindsight}" --clean --if-exists --no-owner' < "$HOME/hermes-backups/<hindsight-pg>.dump"
(cd ~/ai-ecosystem/hermes && docker compose up -d hindsight)
```

### Upgrading Models or Container Images

- **Swap the local embedding model without losing memories or re-running LLM extraction:**
  1. Re-embed in the background while the running server keeps serving the old vectors:
     ```bash
     docker exec -e HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL=<new-model> hindsight hindsight-admin reembed
     ```
  2. Update `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL` in `hermes/hindsight.env` and recreate `hindsight` from `hermes/` (`docker compose up -d hindsight`).
  3. Clear the Postgres write guard once restarted:
     ```bash
     docker exec hindsight hindsight-admin reembed --finish
     ```
- **Upgrade container images:** Pull the new tagged release, verify its version, update the `@sha256:...` digest in `hermes/docker-compose.yml`, and run `docker compose up -d` inside `hermes/`.
- **Clean desktop shutdowns:** Before powering off a PC running Docker Desktop, run `docker compose stop` inside `hermes/` so Hindsight drains background workers cleanly within its 75-second grace period.

---

## Security Model

- **No public ports:** Docker binds only to `127.0.0.1` (`9120`, `8888`, `9999`), and `hindsight-db` has no host ports. Remote access goes strictly through Tailscale (WireGuard + HTTPS).
- **Fail-closed auth everywhere:** Hermes uses constant-time `scrypt` password verification, `HttpOnly`/`Secure` HMAC-SHA256 cookies, and `trusted_proxies` restricted to the Docker bridge gateway (`172.30.91.1`). Hindsight requires a Bearer token (`ApiKeyTenantExtension`) on `:8888` and `HINDSIGHT_CP_ACCESS_KEY` on `:9999`.
- **Secret isolation:** `.gitignore` blocks all `.env` files, real configs, tokens, databases, logs, and backup archives. Docker Compose loads `.env` files with `format: raw` so `$` characters in `scrypt` hashes are never interpolated. `push-hermes-config` stages files atomically with `0600` permissions before moving them into place and rotates pre-push backups.
- **Container & tool hardening:** All images are digest-pinned with `no-new-privileges:true`, `cap_drop: [ALL]` (0 capabilities on `hindsight`; only minimal startup capabilities on `hermes-gateway` and `hindsight-db`), `pids_limit`, explicit `stop_grace_period` (`75s` on Hindsight so workers drain cleanly), and `10m × 3` log rotation. At the application layer, Hindsight's built-in OSS `memory_defense` redacts secrets, keys, and card numbers via regex at 0 LLM tokens (`prompt_injection: block` is pre-declared in the bank template for custom/cloud defense extensions, while self-hosted injection risk is mitigated by excluding tool outputs from `auto_retain`), and `approvals.deny`, `approvals.tools`, and `security` in `config.yaml` keep `SOUL.md` read-only to the agent and block secret-file reads, environment dumps, force pushes, and piped shell installs.
