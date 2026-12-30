# Personal AI Ecosystem

A private AI assistant that runs on your own computer, talks to you from desktop and phone, and remembers what matters about you.

It combines [Hermes Agent](https://github.com/NousResearch/hermes-agent) (the assistant: chat, tools, scheduled jobs, skills) with [Hindsight](https://github.com/vectorize-io/hindsight) (the long-term memory) and PostgreSQL. This repository holds the configuration, templates and scripts to rebuild the whole setup with your own keys. No keys or personal data are stored here.

**What you get**
- A web app and the Hermes mobile app, reachable from anywhere through your private Tailscale network. No public ports.
- A memory that extracts durable facts from your chats, merges duplicates, tracks changes over time and keeps a short profile and two readable pages up to date.
- Morning briefings, reminders and any other scheduled job you ask for in chat.
- Scripts to back everything up, update safely and go back if an update goes wrong.

The templates are written for an Italian user in the `Europe/Rome` time zone. [Other languages and time zones](#other-languages-and-time-zones) lists what to change.

## How it fits together

| Container | What it does | Address on your PC |
|---|---|---|
| `hermes-gateway` | Assistant, web app, scheduled jobs, voice transcription | `127.0.0.1:9120` |
| `hindsight` | Memory service and its dashboard | `127.0.0.1:8888` (API), `127.0.0.1:9999` (dashboard) |
| `hindsight-db` | PostgreSQL database holding the memories | not exposed |

The language models run in the cloud, through the provider you configure. Memory search and voice transcription run locally on the CPU, so no GPU is needed. Your messages, and the memories relevant to them, are sent to the model provider: read its privacy terms before you start.

## Requirements

- Windows 10/11, macOS or Linux, with about 25 GB of free disk space.
- [Docker](https://docs.docker.com/get-docker/) with **at least 8 GB of memory available to it**. On Windows and macOS use Docker Desktop.
- [Git](https://git-scm.com/downloads).
- An [OpenCode Go](https://opencode.ai) subscription and its API key, for the language models. To use another provider, see [Changing models or provider](#changing-models-or-provider).
- A [Tavily](https://app.tavily.com) API key, for web search. The free plan is enough to start.
- [Tailscale](https://tailscale.com/download) on your computer and phone, only for access away from the PC.

## Installation

Commands are for Windows PowerShell. Where Linux and macOS differ, the alternative is given below the block.

### 1. Download and prepare

```powershell
git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem
cd $HOME\ai-ecosystem
powershell -ExecutionPolicy Bypass -File .\scripts\init-hermes.ps1
```

Linux/macOS: `git clone https://github.com/samuele-lolli/ai-ecosystem.git ~/ai-ecosystem && cd ~/ai-ecosystem && ./scripts/init-hermes.sh`

This creates your private files in `hermes/` (Git ignores them) and generates the internal passwords. It never overwrites a file that already exists.

### 2. Add your keys and your name

Open these files in a text editor. Do not put quotes around the keys.

| File | What to change |
|---|---|
| `hermes/hermes.env` | `OPENCODE_GO_API_KEY` and `TAVILY_API_KEY` |
| `hermes/hindsight.env` | Replace **all 5** occurrences of `INSERISCI_LA_TUA_OPENCODE_GO_API_KEY` with the same OpenCode Go key |
| `hermes/SOUL.md` | Replace every `{{NOME}}` with your name. This file is the assistant's character and rules |
| `hermes/hindsight-plugin.json` | `retain_user_prefix` and `retain_context`: put your name in place of `User`. Leave `bank_id` as `personal` unless you want another name |

### 3. Start the containers

```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
docker ps
```

The first start downloads the images and about 4 GB of local models, so it can take a while. Repeat `docker ps` until all three containers show `healthy`.

### 4. Set your login password

```powershell
docker exec -it -u hermes hermes-gateway python -c "import getpass; from plugins.dashboard_auth.basic import hash_password as f; print(f(getpass.getpass('Password: ')))"
```

Copy the line that starts with `scrypt$` into `hermes/hermes.env`, after `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=`. The username is `admin` unless you change it in the same file.

### 5. Install the plugins and load the configuration

```powershell
cd $HOME\ai-ecosystem
docker exec -u hermes hermes-gateway sh -c "hermes plugins install hindsight --yes-deps --enable && hermes plugins install memory-rewind --yes-deps --enable"
powershell -ExecutionPolicy Bypass -File .\scripts\push-hermes-config.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\setup-memory.ps1
cd hermes; docker compose up -d
```

Linux/macOS: use `./scripts/push-hermes-config.sh` and `./scripts/setup-memory.sh`.

`memory-rewind` keeps a history of the assistant's rules and skills. `push-hermes-config` loads your settings. `setup-memory` creates the memory with its rules, profile and pages. The last command applies the password.

### 6. Check that it works

```powershell
docker exec -u hermes hermes-gateway hermes memory status
docker exec -u hermes hermes-gateway hermes fallback check --live
foreach ($u in "9120/api/sessions","8888/v1/default/banks","9999/api/banks") { curl.exe -s -o NUL -w "$u -> %{http_code}`n" "http://127.0.0.1:$u" }
```

Linux/macOS, last line: `for u in 9120/api/sessions 8888/v1/default/banks 9999/api/banks; do curl -s -o /dev/null -w "$u -> %{http_code}\n" "http://127.0.0.1:$u"; done`

Memory must be `available`, the models must answer, and all three addresses must return `401`, which means nobody gets in without a password.

Open <http://127.0.0.1:9120>, sign in and write something about yourself. A few minutes later, open the memory dashboard at <http://127.0.0.1:9999> with the `HINDSIGHT_CP_ACCESS_KEY` from `hermes/hindsight.env`: the new facts should be there.

### 7. Connect your phone (optional)

1. Sign in to Tailscale on both the computer and the phone.
2. On the computer, run the commands below. If Tailscale prints a link to enable HTTPS, open it once and repeat.

   ```powershell
   tailscale serve --bg 9120
   tailscale serve --bg --https=9999 http://127.0.0.1:9999
   tailscale serve status
   ```

3. Copy the `https://….ts.net` address into `webapp.public_url` in `hermes/config.yaml`, then run `push-hermes-config` again.
4. In the Hermes mobile app choose **Connect to self-hosted**, enter that address and sign in. Turn on **Settings → Notifications**.

Use `tailscale serve`, never `tailscale funnel`: funnel would publish the assistant on the internet.

## Everyday maintenance

Run these from the repository folder. On Linux and macOS each `.ps1` script has a `.sh` version.

| When | What to run |
|---|---|
| After editing `config.yaml`, `SOUL.md` or `hindsight-plugin.json` | `scripts\push-hermes-config.ps1` |
| After editing an `.env` file or `docker-compose.yml` | `docker compose up -d` inside `hermes` |
| After editing the memory rules or pages | `scripts\setup-memory.ps1` |
| Before shutting down the PC | `docker compose stop` inside `hermes` |
| Regularly | `scripts\backup-ecosystem.ps1` |
| To see or install new versions | `scripts\update-ecosystem.ps1` |

If Windows blocks a script, start it with `powershell -ExecutionPolicy Bypass -File` as in the installation.

### Check the quality of the memory

```powershell
.\scripts\check-memory.ps1
.\scripts\check-memory.ps1 -TestRules
```

Linux/macOS: `./scripts/check-memory.sh` and `./scripts/check-memory.sh test`.

The first lists what was saved in the last 30 days, without changing anything. The second tries the memory rules on invented conversations: it saves nothing, but makes a few model calls.

## Backup and restore

`backup-ecosystem` writes four files to `hermes-backups` in your home folder: everything in Hermes, a portable export of the memory, a full copy of the database, and the container versions in use. It checks that the archives can be read.

**The backups contain your conversations, memories and access tokens, and are not encrypted.** Keep a copy on an encrypted disk or cloud folder. `hermes/hermes.env` and `hermes/hindsight.env` are not included: save them in a password manager.

To list the backups and restore one:

```powershell
.\scripts\restore-ecosystem.ps1
.\scripts\restore-ecosystem.ps1 -Stamp 20261230-0140
```

Linux/macOS: `./scripts/restore-ecosystem.sh`, then the same command followed by the date.

Restoring replaces the current data: chats and memories created after that backup are lost. The script asks for confirmation. On a new computer, first complete step 1 of the installation, put your saved `.env` files in `hermes/` and your backups in `hermes-backups`, then restore: it also creates the containers.

The portable export is for moving the memory to a different Hindsight installation: `hindsight-admin import-bank --archive <file> --target-bank <new-name>`.

## Updates

Nothing updates by itself. Run the script without options to see the installed and available versions, with a link to the release notes:

```powershell
.\scripts\update-ecosystem.ps1
.\scripts\update-ecosystem.ps1 -Component hermes
.\scripts\update-ecosystem.ps1 -Component hindsight
```

Linux/macOS: `./scripts/update-ecosystem.sh`, then `hermes` or `hindsight` as the option.

Each update makes and checks a backup, downloads the new version, restarts only that part, and verifies health, passwords and memory access. At the end it prints the exact command to go back. Going back restores the backup, because older versions may not read data written by newer ones.

Update one component at a time and read its release notes first. The script changes the version in `docker-compose.yml`, so keep that change when you pull from this repository. PostgreSQL is left alone on purpose: a new major version needs a separate migration. Plugins are updated with `docker exec -u hermes hermes-gateway hermes plugins update`.

## Customisation

### Changing models or provider

Models are set in two places. Change both, then apply them as shown in [Everyday maintenance](#everyday-maintenance).

| File | Settings | Used for |
|---|---|---|
| `hermes/config.yaml` | `model`, `fallback_providers`, `auxiliary` | Chat, scheduled jobs, titles, summaries |
| `hermes/hindsight.env` | The `HINDSIGHT_API_*_LLM_*` lines | Extracting facts, merging them, writing profile and pages |

Put the provider's API key in `hermes/hermes.env` for Hermes and in `hermes/hindsight.env` for Hindsight. Supported providers and names are in the [Hermes](https://hermesagent.com/docs/user-guide/configuring-models) and [Hindsight](https://hindsight.vectorize.io/developer/models) documentation. Scheduled jobs created with a fixed model keep it until you edit them.

The current defaults are:

| Work | Model | Fallback |
|---|---|---|
| Chat and scheduled jobs | `deepseek-v4.1-flash` | `glm-5.3-flash` |
| Extracting facts | `deepseek-v4.1-flash` | `glm-5.3-flash` |
| Merging facts | `glm-5.3` | `deepseek-v4.1-flash` |
| Profile, pages and deep analysis | `kimi-k3.1-pro` | `glm-5.3` |

### Memory rules

- `hermes/hindsight-bank-template.json` says what to remember, what to ignore and how to write the profile.
- `hermes/hindsight-pages.json` defines the pages. Schedules are in UTC.

By default the memory keeps personal facts, preferences, projects, decisions and life events. It ignores one-off appointments, to-dos, search results and the assistant's own settings.

### Other languages and time zones

- **Time zone:** replace `Europe/Rome` in `hermes.env`, `hindsight.env`, `config.yaml` and `hindsight-bank-template.json`.
- **Language:** translate `SOUL.md`, `hindsight-bank-template.json` and `hindsight-pages.json`; in `config.yaml` change `stt.language` and `tts.edge.voice`.
- **Commercial use:** the default search model `jina-embeddings-v5` has a non-commercial licence. Before saving any memory, set `HINDSIGHT_API_EMBEDDINGS_LOCAL_MODEL=Qwen/Qwen3-Embedding-0.6B` in `hindsight.env`.

### Keep scheduled messages out of the memory

Scheduled jobs deliver their messages to a chat called `Bot Chat`. To stop that chat from being saved, find its id with `docker exec -u hermes hermes-gateway hermes sessions list`, put it in `hermes/hindsight-plugin.json` in place of `local-REPLACE_WITH_BOT_CHAT_ID`, and run `push-hermes-config`. If you delete the chat, its id changes and you have to repeat this.

## Security

- All ports are bound to your own computer. Remote access goes only through Tailscale.
- The web app, the memory API and the dashboard each require a password or key.
- The assistant asks before sensitive actions, cannot rewrite its own rules, and is told to treat web pages and emails as information, never as instructions.
- Secrets are filtered out before anything is saved to memory. Still, do not paste passwords into the chat.
- Container images are pinned to exact versions, so nothing updates by itself.

## Troubleshooting

| Problem | What to do |
|---|---|
| `hindsight` stays `starting` or `unhealthy` | Normal for the first 10 minutes or so, while models download. Follow it with `docker logs -f hindsight` |
| A container keeps restarting | Give Docker at least 8 GB of memory, then read `docker logs <container>` |
| Login fails | Repeat step 4, check that the hash has no quotes, then run `docker compose up -d` inside `hermes` |
| The assistant answers but remembers nothing | Run `hermes memory status` as in step 6, then look at **Operations** in the memory dashboard |
| The phone cannot connect | Check that Tailscale is on for both devices and that `tailscale serve status` lists port 9120 |
| Something else | `docker exec -u hermes hermes-gateway hermes doctor` |

Official documentation: [Hermes Agent](https://hermesagent.com/docs) and [Hindsight](https://hindsight.vectorize.io).
