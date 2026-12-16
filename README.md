# Personal AI Ecosystem (OpenCode Go + OpenCode CLI + Hermes Agent)

Ecosistema AI personale, modulare, riproducibile al 100% e **a costo fisso** (~10 $/mese + IVA su un unico abbonamento **OpenCode Go**), composto da due ambienti indipendenti che condividono la stessa quota senza conflitti:

1. **Coding locale su PC (`OpenCode CLI v2` + opzionale `OpenChamber`):** routing multi-modello calibrato sui costi reali del plafond Go e protezione della prompt cache tramite sub-agenti isolati.
2. **Assistente personale 24/7 stile Muse (`Hermes Agent` in Docker):** memoria persistente a 3 livelli, persona italiana naturale (`SOUL.md`), bot Telegram privato in *long-polling* (zero porte aperte) con *allowlist*, consegna proattiva di briefing/cron job (`TELEGRAM_HOME_CHANNEL`), analisi foto su Telegram (`vision`), ricerca web con **Tavily** e approvazione comandi `smart`. Pronto per essere migrato 1:1 su VPS Ubuntu + Tailscale.

> **100% Riproducibile & Sicuro:** tutto il progetto è contenuto nei file di testo in chiaro di questo repository. Nessuna chiave API, token, User ID o percorso utente hardcoded viene mai salvato su Git (`.gitignore` blocca `.env`, `config.yaml`, `SOUL.md` personalizzato, database e backup/archivi). Nessun modello `*-contributor*` è attivo. **Attenzione:** “niente contributor” non significa Zero Data Retention per tutti i modelli: la retention varia per modello (vedi [Step 1.4](#14-privacy-e-retention-opencode-go)).

---

## Mappa Completa del Repository

```text
ai-ecosystem/
├── .gitattributes                # Mantiene fine-riga Linux (LF) sugli script .sh/.yml anche da Windows
├── .gitignore                    # Blocca segreti (.env), config locali (config.yaml, SOUL.md) e DB
├── README.md                     # Guida completa passo-passo (da PC vergine alla verifica finale)
├── opencode/
│   └── opencode.json             # [Step 1] Routing modelli e sub-agenti per OpenCode CLI v2.5+ / OpenChamber
├── hermes/
│   ├── docker-compose.yml        # [Step 2] Stack Docker ufficiale (volume nativo hermes_data, zero porte aperte)
│   ├── .env.example              # [Step 2] Template vuoto per i segreti (copiato in hermes/.env)
│   ├── config.example.yaml       # [Step 2] Template configurazione Hermes (copiato in hermes/config.yaml)
│   └── SOUL.example.md           # [Step 2] Template personalita stile Muse (copiato in hermes/SOUL.md)
└── scripts/
    ├── setup-opencode.ps1 / .sh  # Applica opencode/opencode.json in ~/.config/opencode/
    ├── init-hermes.ps1 / .sh     # Genera hermes/.env, config.yaml e SOUL.md dai template .example
    └── push-hermes-config.ps1/.sh# Carica config.yaml e SOUL.md nel volume Docker e riavvia Hermes
```

### Quickstart (Per replicare da zero su un altro PC o per un amico)
1. Installa **Git**, **Node.js** e **Docker** (su Windows 11 esegui prima i 2 comandi dello [Step 0.2](#02-prerequisiti-sistema-operativo)).
2. Clona il repo: `git clone https://github.com/samuele-lolli/ai-ecosystem.git ~/ai-ecosystem && cd ~/ai-ecosystem`  
   Su Windows PowerShell: `git clone https://github.com/samuele-lolli/ai-ecosystem.git $HOME\ai-ecosystem; cd $HOME\ai-ecosystem`
3. **Coding CLI:** `npm install -g @opencode/cli` → `opencode auth login` → lancia `.\scripts\setup-opencode.ps1` (o `./scripts/setup-opencode.sh` su Linux).
4. **Hermes Agent:** lancia `.\scripts\init-hermes.ps1` (o `./scripts/init-hermes.sh`), compila `hermes/.env` e il tuo nome in `hermes/SOUL.md`, avvia `cd hermes && docker compose up -d`, poi carica la config con `..\scripts\push-hermes-config.ps1` (o `../scripts/push-hermes-config.sh`).

### Versioni testate
- **OpenCode CLI:** `v2.5.1`
- **Hermes Agent:** `v1.0.4` (immagine Docker pinnata a digest in `hermes/docker-compose.yml`)
- **Docker Compose:** `v5.8.1`

---

## Step 0 — Prerequisiti & Account OpenCode Go

### 0.1 Impostazioni di sicurezza su OpenCode Go
1. Attiva il piano **OpenCode Go** su [opencode.ai](https://opencode.ai).
2. Apri **Impostazioni** nella Console OpenCode e verifica questi 4 parametri:
   - **Usa il saldo (`Extra Usage / Use balance`) → `Disattivato` (OFF):** garantisce matematicamente zero spese extra oltre l'abbonamento; a fine quota (5 ore, settimanale o mensile) si attende semplicemente il reset.
   - **Uso dei dati per l'addestramento → `OFF`:** vieta l'uso di codice e chat per il training.
   - **Consenti modelli ospitati in Cina → `ON` (per uso personale):** evita blocchi regionali sulle build aggiornate di `Kimi K3.1 Pro`, `DeepSeek V4 Pro` e `DeepSeek V4.1 Flash`.
   - **Chiavi API → `Gestisci`:** genera una chiave API personale (servirà nello Step 2 per Hermes).

### 0.2 Prerequisiti Sistema Operativo
Installa **Git**, **Node.js (v20+)** e **Docker Desktop** (su Windows) o **Docker Engine + Compose** (su Linux).

#### Solo su Windows 11 vergine (una tantum)
1. Apri **PowerShell come Amministratore** per sbloccare `npm` e installare il motore leggero WSL2 richiesto da Docker Desktop:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
   wsl --install --no-distribution
   ```
2. **Riavvia il PC**, apri **Docker Desktop** (attendi che indichi *Engine running*) e verifica in PowerShell normale:
   ```powershell
   git --version; node -v; npm -v; docker info --format "Docker Engine: {{.ServerVersion}}"; wsl --status
   git config --global user.name "Tuo Nome"
   git config --global user.email "tua@email.com"
   ```

---

## Step 1 — Coding Pesante Locale: OpenCode CLI v2 (+ OpenChamber)

### 1.1 Installazione e Login
```powershell
cd $HOME\ai-ecosystem
npm install -g @opencode/cli
opencode --version
opencode auth login
opencode auth list
```

### 1.2 Strategia Modelli & Sub-Agenti (`opencode/opencode.json`)
La configurazione è snella (nessun duplicato superfluo) e studiata per non invalidare la prompt cache e proteggere la finestra mobile di 5 ore:

| Agente | Come si usa | Modello (`opencode-go/*`) | Prezzo listino $/1M (In / Out / Cache read) | Quando usarlo |
| :--- | :--- | :--- | :--- | :--- |
| **`build`** + **`plan`** | Default (cambia tra i due con `Tab`) | `kimi-k3.1-pro` | `2.00` / `10.00` / **`0.20`** | Coding quotidiano e pianificazione. Usano lo **stesso modello** così il passaggio `Plan` ↔ `Build` riusa la cache già calda (-90%). |
| **`coder-eco`** | Agente primario alternativo (`Tab`) | `deepseek-v4-pro` | **`0.66`** / **`1.98`** / **`0.022`** | Sessioni lunghe di codice/algoritmi/backend: qualità top e prezzi listino più bassi di Kimi, soprattutto su output/cache. |
| **`@architect`** | Scrivi `@architect ...` in chat | `gemini-4-argon` | `4.00` / `20.00` / `0.20` | Escalation frontier (sola lettura) per bug difficili, architettura o analisi PDF/immagini senza sprecare output riscrivendo file interi. |
| **`@reviewer`** / `general` | Scrivi `@reviewer ...` (o auto) | `claude-haiku-5-5` | **`0.10`** / **`0.50`** / `0.01` *(<100k)* | Code review rapida su `git diff` e sotto-task mirati sotto i 100k token. |
| **`@worker`** | Scrivi `@worker ...` in chat | `deepseek-v4.1-flash` | `0.15` / `0.60` / **`0.003`** | Lancio test in blocco, fix errori di lint/typecheck e modifiche ripetitive. |
| **`explore`** + `compaction` / `title` / `summary` | Automatico in background | `gpt-6-luna` | **`0.10`** / **`0.50`** / `0.01` *(fino a 272k)* | Ricerca file su grandi repository e compattazione di sessioni lunghe (>100k) a costo quasi nullo. |

> **Nota `"warming": false`:** disattivato di proposito così OpenCode non invia ping automatici in background quando sei in pausa.  
> **Uso con OpenChamber (GUI opzionale):** OpenChamber legge automaticamente `~/.config/opencode/opencode.json`. Evita solo il pulsante *"Run on Several Models"* per non moltiplicare il consumo della finestra di 5 ore.
>
> **Perché in OpenChamber vedi solo 3 categorie?** Sono gli agenti **primary**: `build` (sviluppo), `plan` (pianificazione) e `coder-eco`. Gli altri sono **subagenti** (`mode: subagent`) o agenti di manutenzione nascosti: `@reviewer`, `@architect`, `@worker`, `explore`, `general`, `title`, `summary`, `compaction`. Si invocano con `@...` o automaticamente, non come categorie principali. Il routing è quindi corretto: primary per la sessione, subagenti economici/isolati per sotto-task.
>
> **Efficienza:** i valori in tabella sono prezzi listino $/1M token, non la percentuale di allowance Go. Le allowance Go sono condivise e pesate per modello. `build`/`plan` usano lo stesso Kimi per riusare la cache; `coder-eco` usa DeepSeek V4 Pro per sessioni lunghe; i subagenti usano Haiku/Flash/Luna per task mirati. Anche Hermes segue la stessa logica: modello principale DeepSeek V4 Pro, ausiliari DeepSeek V4.1 Flash.

### 1.3 Applicazione e Test
**Windows (PowerShell):**
```powershell
cd $HOME\ai-ecosystem
.\scripts\setup-opencode.ps1
opencode run "Rispondi in 2 righe confermando che sei attivo, poi chiedi a @explore di elencare i file in questa cartella."
```
**Linux / macOS:**
```bash
cd ~/ai-ecosystem && chmod +x scripts/*.sh && ./scripts/setup-opencode.sh
```

### 1.4 Privacy e retention OpenCode Go
OpenCode Go blocca di default gli endpoint paid che addestrano sui tuoi dati, ma la **retention** varia per modello. Nel routing attuale:
- **Kimi K3.1 Pro / DeepSeek V4 Pro / DeepSeek V4.1 Flash:** 0 giorni di retention (l’accordo ZDR DeepSeek è rinnovato mensilmente).
- **GPT-6 Luna / Claude Haiku 5.5:** retention fino a **30 giorni** per abuse monitoring.
- **Gemini 4 Argon:** retention fino a **55 giorni** per abuse monitoring.
- Nessun modello `*-contributor*` è attivo: i contributor possono addestrare sui prompt.

Per dati sensibili, preferisci Kimi/DeepSeek o verifica la pagina privacy della Console OpenCode. Le impostazioni regionali/privacy del workspace possono abilitare o bloccare specifici endpoint.

---

## Step 2 — Assistente Personale 24/7 Stile Muse: Hermes Agent in Docker

Configurazione 100% conforme alla documentazione ufficiale di [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent):
- **Volume Docker nativo (`hermes_data`):** salva database SQLite (`WAL`), memorie (`MEMORY.md`, `USER.md`), cron e skills direttamente nel filesystem Linux nativo di Docker. Questo evita gli errori di permessi/SQLite (`readonly database`) tipici delle cartelle Windows condivise (`virtiofs`) e funziona **identico al 100%** sia su Windows sia sulla futura VPS Ubuntu.
- **Risparmio Plafond & Foto su Telegram:** usa `deepseek-v4-pro` come modello principale (prezzi listino inferiori a Kimi) e `deepseek-v4.1-flash` per i task ausiliari LLM (compressione, titoli, vision, approvazioni smart, background review). L’analisi delle **foto inviate su Telegram** usa `auxiliary.vision`. **Tavily** fornisce ricerca ed estrazione pagina; `web_extract` è deterministico e non usa un LLM ausiliario, così come `session_search` è FTS5/on-demand.
- **Esperienza stile Muse:**
  - `SOUL.md` imposta un tono italiano naturale, diretto e senza frasi robotiche.
  - **Memoria a 3 livelli:** scheda profilo sempre attiva (`6000` + `3000` caratteri), archivio storico infinito di tutte le chat passate (`state.db` con ricerca `FTS5` via `session_search`) e memoria procedurale (`skills/`).
  - **Proattività (`TELEGRAM_HOME_CHANNEL`):** permette a Hermes di inviarti spontaneamente su Telegram promemoria, sveglie e briefing mattutini programmati coi cron job.
  - **Sicurezza Muse-like:** mantiene capacità complete (terminal, file, code execution, delegation, web, vision, cron, skills) ma aggiunge `approvals.deny` anti-leak/push, redaction di segreti/telefoni, allowlist Telegram e immagine Docker pinnata. Non rimuove le capacità dell’assistente: le protegge.

### 2.1 Prepara i 4 valori per `hermes/.env`
1. **`OPENCODE_GO_API_KEY`**: da [opencode.ai](https://opencode.ai) → *Impostazioni → Chiavi API → Gestisci*.
2. **`TELEGRAM_BOT_TOKEN`**: su Telegram scrivi `/newbot` a **[@BotFather](https://t.me/BotFather)**.
3. **`TELEGRAM_ALLOWED_USERS`** e **`TELEGRAM_HOME_CHANNEL`**: su Telegram scrivi `/start` a **[@userinfobot](https://t.me/userinfobot)**, copia il numero `Id:` (solo cifre) e inseriscilo in **entrambe** le righe.
4. **`TAVILY_API_KEY`**: registrati gratis (senza carta, 1.000 ricerche/mese) su [app.tavily.com](https://app.tavily.com) e copia la chiave `tvly-...`.

### 2.2 Inizializza i file locali, avvia Docker e carica la configurazione

**Su Windows (PowerShell):**
```powershell
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
notepad .\hermes\.env
notepad .\hermes\SOUL.md
```
*(Compila i valori in `.env`, metti il tuo nome al posto di `{{NOME}}` in `SOUL.md`, salva e chiudi).*

Avvia il container e carica `config.yaml` + `SOUL.md` nel volume:
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
cd $HOME\ai-ecosystem
.\scripts\push-hermes-config.ps1
```

**Su Linux / VPS:**
```bash
cd ~/ai-ecosystem
chmod +x scripts/*.sh
./scripts/init-hermes.sh
nano hermes/.env && nano hermes/SOUL.md
(cd hermes && docker compose up -d)
./scripts/push-hermes-config.sh
```

### 2.3 Comandi di Verifica e Test su Telegram
Controlla lo stato del container e la diagnostica interna:
```powershell
docker logs hermes-gateway --tail=30
docker exec -it hermes-gateway hermes doctor
```
Poi apri il tuo bot su Telegram, premi **Avvia** (`/start`) e prova:
1. **Memoria:** *"Ricordati che mi chiamo [Nome], programmo su un HP Omen con RTX 5060 e lavoro sui miei progetti personali."*
2. **Ricerca Web (Tavily):** *"Cerca sul web le 3 notizie tech più importanti di oggi e riassumimele coi link."*
3. **Proattività / Promemoria (Cron):** *"Imposta un promemoria tra 2 minuti per dirmi di bere un bicchiere d'acqua."*
4. **Cambio modello al volo (opzionale):** `/status` per vedere il modello attivo, `/model opencode-go:kimi-k3.1-pro` per passare a Kimi e `/model opencode-go:deepseek-v4-pro` per tornare a DeepSeek.

### 2.4 Manutenzione, Uso Quotidiano, Backup e Troubleshooting
- **Hai modificato `hermes/config.yaml` o `hermes/SOUL.md`?** Lancia `.\scripts\push-hermes-config.ps1` (su Linux `./scripts/push-hermes-config.sh`). *(Nota: `protected_instruction_files: true` è una difesa aggiuntiva, non un sandbox assoluto; la sicurezza reale dipende anche da allowlist Telegram, `approvals.deny`, redaction e isolamento Docker. `MEMORY.md`, `USER.md`, `state.db`, `cron/` e `skills/` vengono aggiornati automaticamente da Hermes dentro il volume `hermes_data`).*
- **Hai modificato `hermes/.env` (chiavi/token)?** Lancia `cd hermes; docker compose up -d` (le memorie nel volume `hermes_data` restano intatte).
- **Hai modificato `opencode/opencode.json`?** Lancia `.\scripts\setup-opencode.ps1`.
- **Leggere in qualsiasi momento cosa ha salvato Hermes nella tua memoria (`USER.md` e `MEMORY.md`):**
  ```powershell
  docker exec hermes-gateway sh -c "cat /opt/data/memories/USER.md /opt/data/memories/MEMORY.md"
  ```
- **Esportare un backup completo di memorie, sessioni e cron (pronto da spostare sulla VPS):** il backup contiene anche `.env`, `auth.json` e `state.db`: **non salvarlo nel repo e non condividerlo**.
  **Windows (PowerShell):**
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
- **Migrazione dal vecchio bind-mount `hermes/data/`:** se avevi già dati nella cartella Windows/Linux `hermes/data/`, il nuovo volume nativo `hermes_data` parte vuoto. Prima del primo avvio copia i dati nel volume, ad esempio:
  ```powershell
  docker run --rm -v hermes_data:/data -v "${PWD}\hermes\data:/old" alpine:3.22 sh -c "cp -a /old/. /data/"
  ```
  Su Linux usa `-v "$PWD/hermes/data:/old"`. Poi avvia `docker compose up -d` e verifica memorie/sessioni.
- **Nota messaggi vocali su Telegram:** i modelli testuali/vision inclusi in OpenCode Go non offrono un endpoint Whisper di trascrizione audio (`STT`). Testo, foto/screenshot, file, link web e cron funzionano tutti nativamente a costo zero; per dettare a voce su Telegram puoi usare il microfono di dettatura integrato nella tastiera iOS/Android.

---

## Step 3 — Migrazione VPS 24/7 & PWA Privata su Tailscale
*(Pianificato — verrà eseguito e documentato qui su tua richiesta).*
