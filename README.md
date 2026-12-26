# Personal AI Ecosystem

Self-hosted AI assistant on [Hermes Agent](https://github.com/NousResearch/hermes-agent), [Vectorize Hindsight](https://github.com/vectorize-io/hindsight), and PostgreSQL 18 (`pgvector`). Runs in Docker on Windows, macOS, or Linux—only templates and scripts live here; secrets stay gitignored.

## 1. What This Is

- **24/7 desktop & mobile:** Web UI and Hermes iOS/Android apps over Tailscale HTTPS, zero public ports.
- **Self-organizing memory:** Hindsight extracts facts/decisions, resolves contradictions, and updates dossiers nightly.
- **100% CPU (0 GPU):** Embeddings, reranking, and Whisper voice run on CPU, leaving any GPU free.
- **Git-versioned persona & skills:** `memory-rewind` snapshots let you roll back edits (`/memory-history`).

## 2. How It Fits Together

Three digest-pinned containers on an isolated network, loopback `127.0.0.1` only (`~3.7–4.0 GiB` RAM, `0 GPU`):

| Container | Version | Role | Ports | RAM |
|---|---|---|---|---|
| **`hermes-gateway`** | Hermes `v1.1.1` | Runtime, Web/Mobile UI, tools, crons, Whisper | `127.0.0.1:9120` | `~0.8 GiB` |
| **`hindsight`** | Hindsight `v1.4.1` (MIT) | Memory API, CPU search/rerank, Control Plane | `127.0.0.1:8888`, `:9999` | `~3.0 GiB` |
| **`hindsight-db`** | PostgreSQL `18.7` + `pgvector` | Memory database | *Internal* | `~80 MiB` |

**How memory works** *(flat-file memory is off; Hindsight is the sole source of truth)*:
1. **Pinned profile:** Compact `user-profile` loads once per session (warm cache); `SOUL.md` is short and read-only.
2. **Auto recall:** Before each reply, Hindsight strips attachment/voice wrappers (`MEDIA:`, `[voice message...]`), runs 4-way CPU search (semantic, BM25, graph, temporal) with `0` LLM tokens, filters off-topic noise via a light `reranker` floor (`0.0002`) without cutting any arm, and injects context (`session_search` covers raw logs).
3. **Background saving:** Every 3 turns, chats save async in `custom` extraction mode (`retain_chunk_size: 7000`) with anti-noise system-prompt rules (excluding one-off calendar/todo/recap/lookup/tool-log noise), secrets are stripped, and duplicates/contradictions merge ("remember this" or docs save immediately).
4. **Nightly dossiers:** Mon–Sat `delta` updates and Sunday `full` rebuilds share the `03:00 / 03:10 / 03:20 UTC` slots (avoiding Sunday 6h cooldown overlap), keeping `user-profile` and 2 Pages readable at `0` LLM tokens; crons skip `auto_recall`/`auto_retain` (no automatic writes, while briefs can read Pages on demand).

## 3. Setup From Scratch

**Prerequisites:** Git, Docker (`8–12 GiB` Desktop RAM or Engine+Compose), [OpenCode Go](https://opencode.ai) key (disable *Extra Usage* & training), [Tavily](https://app.tavily.com) key (`1,000`/mo free), [Tailscale](https://tailscale.com) on host + phone.
*(New Windows PC: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force` & `wsl --install --no-distribution` as Admin, reboot.)*

### Step 1 — Clone & create local configs

```powershell
git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
```
*(Linux/macOS: `~/ai-ecosystem`, `chmod +x scripts/*.sh && ./scripts/init-hermes.sh`.)* Creates 5 gitignored configs in `hermes/` with locked `.env` permissions.

### Step 2 — Set name, bank & language

- **`hermes/SOUL.md`:** Replace `{{NOME}}`.
- **`hermes/hindsight-plugin.json`:** Set `bank_id` (default `"personal"`), `retain_user_prefix`, `retain_context`.

<details>
<summary>Non-Italian / non-Europe/Rome (or commercial use)</summary>

- **Timezone:** Replace `Europe/Rome` in `hermes.env`, `hindsight.env` (`TZ`, `HINDSIGHT_API_DEFAULT_TIMEZONE`), `hindsight-bank-template.json`, `config.yaml`.
- **Language:** Edit `stt.language` (`"en"`/`""`), `tts.edge.voice` (`config.yaml`), `SOUL.md`, `hindsight-bank-template.json`, `hindsight-pages.json`.
- **Commercial:** Set `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL=Qwen/Qwen3-Embedding-0.6B` (Apache 2.0; `jina-v5` is CC-BY-NC-4.0) in `hindsight.env`.
- **`Bot Chat` crons:** Add `"chats":{"desktop/<id>":{"auto_recall":false,"auto_retain":false}}` in `hindsight-plugin.json` (re-update if `Bot Chat` is deleted, as its ID rotates).
</details>

### Step 3 — Fill API keys & secrets

Generate three 48-char hex keys *(bash: `for _ in 1 2 3; do openssl rand -hex 24; done`)*:
```powershell
1..3 | % { $b = New-Object byte[] 24; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); -join ($b | % { $_.ToString('x2') }) }
```
Edit both `.env` files (**no quotes**):
- **`hermes/hermes.env`:** `OPENCODE_GO_API_KEY`, `TAVILY_API_KEY`, `HINDSIGHT_API_KEY` (key #2).
- **`hermes/hindsight.env`:** **all 5** `INSERISCI_LA_TUA_OPENCODE_GO_API_KEY` lines, both `INSERISCI_PASSWORD_POSTGRES_HEX_32` (#1), both `INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32` (#2), `INSERISCI_CHIAVE_UI_CONTROL_PLANE_HEX_32` (#3).

### Step 4 — Start stack & set login

First boot downloads `~2 GB` of CPU models (`~1–2` min). Hash login password & generate signing secret (all OSes, no plaintext saved):
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
docker exec -it -u hermes hermes-gateway python -c "import base64,getpass,secrets; from plugins.dashboard_auth.basic import hash_password as f; print('HASH='+f(getpass.getpass('Password: '))); print('SECRET='+base64.b64encode(secrets.token_bytes(32)).decode())"
```
Paste `HASH` → `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` and `SECRET` → `..._SECRET` in `hermes/hermes.env` (no quotes; optionally edit `..._USERNAME`).

### Step 5 — Import memory bank & create Pages

Once `hindsight` is `(healthy)` in `docker ps`, **return to repo root** before `docker cp` (match `$Bank` to Step 2):
```powershell
cd $HOME\ai-ecosystem; $Bank = "personal"
docker cp hermes\hindsight-bank-template.json hindsight:/tmp/bank.json
@'
import os,sys,urllib.request as u
print(u.urlopen(u.Request(f"http://127.0.0.1:8888/v1/default/banks/{sys.argv[1]}/import",open("/tmp/bank.json","rb").read(),{"Authorization":"Bearer "+os.environ["HINDSIGHT_API_TENANT_API_KEY"],"Content-Type":"application/json"}),timeout=60).read().decode())
'@ | docker exec -i hindsight python3 - $Bank
docker cp hermes\hindsight-pages.json hindsight:/tmp/hindsight-pages.json
docker cp scripts\hindsight-setup-pages.py hindsight:/tmp/hindsight-setup-pages.py
docker exec hindsight python /tmp/hindsight-setup-pages.py $Bank
docker exec -u root hindsight rm -f /tmp/bank.json /tmp/hindsight-pages.json /tmp/hindsight-setup-pages.py
```
*(Linux/macOS: `cd ~/ai-ecosystem; BANK=personal`, use `docker exec -i hindsight python3 - "$BANK" <<'PY'` … `PY`, and `/` paths.)*

### Step 6 — Install plugins & push config

From repo root: install `hindsight` & `memory-rewind` (mobile connector is built in), push configs, recreate `gateway` (`docker restart` skips `.env`), snapshot:
```powershell
cd $HOME\ai-ecosystem
docker exec -u hermes hermes-gateway sh -c 'hermes plugins install hindsight --yes-deps --enable && hermes plugins install memory-rewind --yes-deps --enable'
.\scripts\push-hermes-config.ps1
cd $HOME\ai-ecosystem\hermes; docker compose up -d gateway
cd $HOME\ai-ecosystem; docker exec -u hermes hermes-gateway hermes memory-rewind snapshot -m "Initial baseline"
```
*(Linux/macOS: `./scripts/push-hermes-config.sh` and `(cd hermes && docker compose up -d gateway)`.)*

### Step 7 — Expose via Tailscale HTTPS

1. Enable **MagicDNS** & **HTTPS Certificates** in [Tailscale Admin](https://login.tailscale.com/admin/dns) (headless Linux: `sudo tailscale up`).
2. Publish both ports *(use `sudo` on Linux if needed)*:
   ```bash
   tailscale serve --bg 9120
   tailscale serve --bg --https=9999 http://127.0.0.1:9999
   tailscale serve status
   ```
3. Set `webapp.public_url` in `hermes/config.yaml` to `https://<host>.<tailnet>.ts.net` and re-run `push-hermes-config`.

### Step 8 — Connect & verify

- **Web App:** `https://<host>.<tailnet>.ts.net` (or `:9120` local), Step 4 login; link apps under **Connect**.
- **Mobile App:** Tailscale ON → **Connect to self-hosted** → URL → enable **Settings → Notifications**.
- **Hindsight UI:** `https://<host>.<tailnet>.ts.net:9999` (or `:9999` local) with `HINDSIGHT_CP_ACCESS_KEY`.

Check health, failover, and three `401` auth gates:
```powershell
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
docker exec -u hermes hermes-gateway sh -c 'hermes doctor; hermes memory status; hermes fallback check --live'
foreach ($u in @("9120/api/sessions","8888/v1/default/banks","9999/api/banks")) { curl.exe -s -o NUL -w "$u -> %{http_code}`n" "http://127.0.0.1:$u" }
```
*(Linux/macOS: `curl -s -o /dev/null -w "$u -> %{http_code}\n"` on the same 3 URLs.)*

## 4. Backup & Restore

Writes 3 archives to `$HOME/hermes-backups` (Hermes `.zip`, portable Hindsight JSON `.zip`, Postgres `.dump`):
```powershell
.\scripts\backup-ecosystem.ps1   # Linux/macOS: ./scripts/backup-ecosystem.sh
```
> **Save `.env` separately:** Backups hold secrets/data (never commit) and exclude `hermes.env` & `hindsight.env`—keep both in a password manager.

<details>
<summary>Full restore & maintenance</summary>

**Hermes (`hermes-backup-*.zip`):**
```powershell
cd $HOME\ai-ecosystem\hermes; docker compose stop gateway
$img = docker compose images -q gateway   # bash: img=$(...)
docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -v hermes_data:/opt/data -v "$HOME/hermes-backups:/backups:ro" $img import --force /backups/<hermes>.zip
docker run --rm --entrypoint sh -v hermes_data:/opt/data $img -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
docker compose up -d gateway
```
**Hindsight bank** *(new bank; auto re-embeds)*:
```bash
docker cp "$HOME/hermes-backups/<bank>.zip" hindsight:/tmp/import.zip
docker exec hindsight hindsight-admin import-bank --archive /tmp/import.zip --target-bank personal
docker exec -u root hindsight rm -f /tmp/import.zip
```
**PostgreSQL** *(PS 5.1 & bash safe)*:
```powershell
cd $HOME\ai-ecosystem\hermes; docker compose stop hindsight
docker cp "$HOME/hermes-backups/<pg>.dump" hindsight-db:/tmp/restore.dump
docker exec hindsight-db sh -c 'pg_restore -U ${POSTGRES_USER:-hindsight} -d ${POSTGRES_DB:-hindsight} --clean --if-exists --no-owner /tmp/restore.dump'
docker exec hindsight-db rm -f /tmp/restore.dump; docker compose up -d hindsight
```
**Maintenance:** `docker compose stop` in `hermes/` before shutdown (`75s` drain). Live re-embed: `hindsight-admin reembed` (`-e HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL=<model>`) → update `hindsight.env` → recreate `hindsight` → `reembed --finish`.
</details>

## 5. Customize & Optional Add-Ons

### Model Routing

Cloud LLMs on [OpenCode Go](https://opencode.ai) (`$10/mo`); embeddings, reranking, and voice on CPU:

| Workload | Primary | Fallback / Engine |
|---|---|---|
| Chat & crons / auxiliaries | `deepseek-v4.1-flash` (`high` chat / `low` aux & voice) | `glm-5.3-flash` |
| Memory extraction (`retain`) | `deepseek-v4.1-flash` (`low`) | `glm-5.3-flash` |
| Memory consolidation | `glm-5.3` (`high`) | `deepseek-v4.1-flash` |
| Reflection & nightly dossiers | `kimi-k3.1-pro` (`high`) | `glm-5.3` |
| Embeddings, rerank, voice, search | CPU (`jina-v5`, `bge-reranker-v2-m3` INT8, `faster-whisper`) | Edge TTS + Tavily (`1,000`/mo free) |

### Security Essentials

- **No public ports:** Loopback `127.0.0.1` (`9120`, `8888`, `9999`), Postgres internal, remote access via Tailscale HTTPS.
- **Auth everywhere:** `scrypt` + `HttpOnly`/`Secure` cookies on Hermes; Bearer (`:8888`) + access key (`:9999`) on Hindsight.
- **Secret isolation:** `.gitignore` blocks `.env`, configs, DBs, backups; raw `.env` loading; atomic `0600` config push.
- **Memory & persona defense:** In OSS, `memory_defense` redacts secrets/cards via regex (`0` LLM tokens; `prompt_injection: block` is an OSS no-op, mitigated by excluding tool outputs from auto-save); `SOUL.md` is read-only to shell/file tools, and `hermes config set`/`unset` requires human confirmation.
- **Hardened containers:** Digest-pinned images, dropped capabilities, non-escalating privileges, PID/RAM limits, rotating logs.

<details>
<summary>Optional: Weekly skill review cron (0 tokens when idle)</summary>

`scripts/weekly_skill_review_monitor.py` skips the LLM when idle. From repo root:
```bash
docker exec -u hermes hermes-gateway mkdir -p /opt/data/scripts
docker cp scripts/weekly_skill_review_monitor.py hermes-gateway:/opt/data/scripts/
docker exec hermes-gateway sh -c 'f=/opt/data/scripts/weekly_skill_review_monitor.py; chown hermes:hermes $f && chmod 700 $f'
docker exec -u hermes hermes-gateway hermes cron create "30 0 * * 0" "Review new sessions & recurring errors; never touch pinned skills (pinned: true in /opt/data/skills/.usage.json), SOUL.md, or .env; refine managed skills only for recurring patterns." --name "Weekly Skill Review" --monitor-script weekly_skill_review_monitor.py --provider opencode-go --model kimi-k3.1-pro --reasoning-effort high --timezone Europe/Rome --deliver local --catch-up off --grace-minutes 60
```
Pin personal skills: `hermes curator pin <skill>` inside `hermes-gateway`.
</details>

<details>
<summary>Optional: GitHub CLI (`gh`) & Git in container</summary>

```bash
docker exec -u hermes hermes-gateway sh -c 'case $(uname -m) in aarch64|arm64) a=arm64;; *) a=amd64;; esac; v=$(curl -fsSLI -o /dev/null -w %{url_effective} https://github.com/cli/cli/releases/latest | sed s@.*/v@@); mkdir -p /opt/data/bin && curl -fsSL https://github.com/cli/cli/releases/download/v${v}/gh_${v}_linux_${a}.tar.gz | tar -xz --strip-components=2 -C /opt/data/bin gh_${v}_linux_${a}/bin/gh'
docker exec -it -u hermes hermes-gateway gh auth login
docker exec -u hermes hermes-gateway sh -c 'git config --global user.name You && git config --global user.email you@example.com'
docker exec -u hermes hermes-gateway git clone https://github.com/<user>/<repo>.git /opt/data/workspace/<repo>
```
</details>
