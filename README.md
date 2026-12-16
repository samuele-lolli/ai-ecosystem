# Personal AI Ecosystem (OpenCode Go + OpenCode CLI + Hermes Agent)

Architettura AI personale, modulare, riproducibile e **a costo fisso** (~10 $/mese + IVA su singolo abbonamento **OpenCode Go**), progettata per unire:
1. **Ambiente di coding pesante in locale** tramite **OpenCode CLI v2** (con strategia multi-modello calibrata su benchmark e costi plafond reali, e protezione della prompt cache tramite sub-agenti).
2. **Assistente personale 24/7** tramite **Hermes Agent** in Docker (memoria persistente a 3 livelli stile Muse, bot Telegram privato in *long-polling* con *allowlist*, approvazione comandi, cron job e ricerca web via **Tavily**), testabile in locale e migrabile 1:1 su una VPS Ubuntu protetta da **Tailscale**.

> **Garanzia 100% Riproducibilità & Zero "Magia Nascosta":** l'intero progetto è composto da soli **9 file di testo in chiaro** versionati in questo repository Git. Non esiste alcuna modifica nascosta sul sistema: chiunque cloni questa cartella su un PC vergine (Windows o Linux) ed esegua in ordine i comandi di questo `README.md` ottiene esattamente lo stesso identico ecosistema funzionante. Nessun segreto, token o percorso utente hardcoded è presente nei file tracciati.

---

## Mappa Completa dei File del Repository (9 file totali)

```text
ai-ecosystem/
├── .gitignore                 # 1. Blocca segreti (.env), config locali e database/memorie (hermes/data/)
├── README.md                  # 2. Questa guida completa passo-passo (da zero alla messa in produzione)
├── opencode/
│   └── opencode.json          # 3. [Step 1] Routing modelli, sub-agenti e protezione cache (warming: false)
├── hermes/
│   ├── docker-compose.yml     # 4. [Step 2] Stack Docker ufficiale NousResearch/hermes-agent (zero porte aperte)
│   ├── .env.example           # 5. [Step 2] Template vuoto per le 4 chiavi segrete
│   ├── config.example.yaml    # 6. [Step 2] Configurazione ufficiale Hermes (modelli, memoria a 3 livelli, prune, sicurezza)
│   └── data/                  #    [NON su Git - creata dallo script] Contiene .env, config.yaml, memorie e state.db
└── scripts/
    ├── setup-opencode.ps1     # 7. Copia opencode/opencode.json in ~/.config/opencode/ (Windows PowerShell)
    ├── setup-opencode.sh      # 8. Copia opencode/opencode.json in ~/.config/opencode/ (Linux / macOS / WSL2)
    ├── init-hermes.ps1        # 9a. Inizializza hermes/data/ dai template .example (Windows PowerShell)
    └── init-hermes.sh         # 9b. Inizializza hermes/data/ dai template .example (Linux / macOS / VPS)
```

### Quickstart (Per un amico che clona questo repository su un nuovo PC)
1. Installa **Git**, **Node.js** e **Docker** (su Windows esegui i 2 comandi dello [Step 0.2](#02-prerequisiti-software-del-sistema-operativo)).
2. Clona il repo: `git clone <URL_DEL_TUO_REPO> ~/ai-ecosystem && cd ~/ai-ecosystem`
3. **Coding CLI:** `npm install -g @opencode/cli` → `opencode auth login` → esegui `.\scripts\setup-opencode.ps1` (o `./scripts/setup-opencode.sh` su Linux).
4. **Assistente Hermes:** esegui `.\scripts\init-hermes.ps1` (o `./scripts/init-hermes.sh`), inserisci le tue 4 chiavi in `hermes/data/.env`, poi `cd hermes && docker compose up -d`. Fatto!

---

## Step 0 — Prerequisiti & Configurazione Account

### 0.1 Configurazione sicura dell'abbonamento OpenCode Go
1. Attiva l'abbonamento **OpenCode Go** su [opencode.ai](https://opencode.ai).
2. Apri la dashboard **Impostazioni** della Console OpenCode e verifica questi 4 parametri:
   - **Usa il saldo (`Extra Usage / Use balance`) → `Disattivato` (OFF):** garantisce matematicamente zero addebiti a consumo; al raggiungimento della soglia (5 ore, settimanale o mensile) le richieste si fermano fino al reset automatico.
   - **Uso dei dati per l'addestramento → `OFF`:** impedisce l'uso dei tuoi prompt e del tuo codice per il training dei modelli.
   - **Consenti modelli ospitati in Cina → `ON` consigliato per uso personale:** necessario per evitare blocchi regionali sulle build più recenti di `Kimi K3.1 Pro`, `DeepSeek V4 Pro` e `DeepSeek V4.1 Flash` (restando comunque con *addestramento OFF*).
   - **Chiavi API → `Gestisci`:** genera una chiave API personale (verrà inserita in `hermes/data/.env` nello Step 2).

### 0.2 Prerequisiti Software del Sistema Operativo
Assicurati di avere installati:
- **Git** (`2.40+`)
- **Node.js** (`v20+` / `v22+` / `v26+`) con `npm`
- **Docker**: **Docker Desktop** (su Windows 11 con backend WSL2) oppure **Docker Engine + Docker Compose plugin** (su Linux)

#### Preparazione specifica per Windows 11 (PowerShell)
Su Windows 11 pulito occorre abilitare l'esecuzione degli script CLI locali (`npm`) e il motore leggero **WSL2** richiesto da Docker Desktop:

1. Apri **PowerShell come Amministratore** ed esegui:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
   wsl --install --no-distribution
   ```
2. **Riavvia il PC**, avvia **Docker Desktop** (attendi *Engine running*) e verifica in PowerShell standard:
   ```powershell
   git --version; node -v; npm -v; docker info --format "Docker Engine: {{.ServerVersion}}"; wsl --status
   ```

---

## Step 1 — Coding Pesante Locale: OpenCode CLI v2 & Routing Modelli

### 1.1 Installazione di OpenCode CLI v2
```powershell
cd $HOME\ai-ecosystem
git init
npm install -g @opencode/cli
opencode --version
```
*(Nota: se hai clonato il repository con `git clone`, salta `git init`).*

### 1.2 Autenticazione sicura a OpenCode Go
```powershell
opencode auth login
opencode auth list
opencode models | Select-String "opencode-go/"
```

### 1.3 Architettura Modelli, Costi Plafond & Benchmark

La configurazione in [`opencode/opencode.json`](opencode/opencode.json) incrocia i **listini live di OpenCode Go** con i **benchmark agentici (Terminal-Bench, SWE-bench Verified, LiveCodeBench, DeepSWE)**:

| Ruolo / Agente | Modello (`opencode-go/*`) | Peso Plafond (In / Out / Cache Read per 1M) | Punti di forza (Benchmark) & Quando usarlo |
| :--- | :--- | :--- | :--- |
| **`build`** *(Default)* + **`plan`** | `kimi-k3.1-pro` | `2.00` / `10.00` / **`0.20`** (-90% in cache) | **#1 su Terminal-Bench (~66%)**, 1M contesto/output. Orchestratore primario quotidiano. `plan` usa lo **stesso modello** di `build` così premere `Tab` da Plan a Build **mantiene calda la prompt cache**. |
| **`coder-eco`** *(Primario alt. con `Tab`)* | `deepseek-v4-pro` | **`0.66`** / **`1.98`** / **`0.022`** | **~93.5% LiveCodeBench / Top SWE-bench**, ma pesa **3–5x meno di Kimi** (e 10x meno di Argon). Ideale per lunghe sessioni di refactoring o per risparmiare la finestra di 5h. |
| **`@architect`** *(Sub-agente Read-Only)* | `gemini-4-argon` | `4.00` / `20.00` / `0.20` | **Frontier Google** multimodale (codice + PDF/immagini). Bloccato in **sola lettura** (`edit: deny`): diagnostica bug ostici o disegna il piano chirurgico senza sprecare `20.00`/1M riscrivendo file interi. |
| **`@deep-logic`** *(Sub-agente)* | `deepseek-v4-pro` | `0.66` / `1.98` / `0.022` | Specialista algoritmi, concorrenza, matematica e ottimizzazione query SQL/backend complessi. |
| **`general`** + **`@reviewer`** *(Sub-agenti)* | `claude-haiku-5-5` | **`0.10`** / **`0.50`** / `0.01` *(sotto 100k)* | **Miglior modello leggero** per precisione tool-use e code review concisa su task e `git diff` **< 100k token** (oltre 100k il peso quintuplica a `0.50 / 2.50`). |
| **`explore`** + `compaction` / `title` / `summary` | `gpt-6-luna` | **`0.10`** / **`0.50`** / `0.01` *(piatto fino a 272k!)* | Istantaneo e **senza scalino a 100k token**: ideale per esplorare grandi repository (`explore`) e compattare sessioni da 150k–250k token (`compaction`). |
| **`@worker`** *(Sub-agente batch)* | `deepseek-v4.1-flash` | `0.15` / `0.60` / **`0.003`** | **~75% DeepSWE v1.1**, cache read quasi gratuita (`0.003`). Perfetto per lanciare suite di test, sistemare errori di lint/typecheck e migrazioni ripetitive. |

### 1.4 Applicazione della Configurazione e Verifica
**Windows (PowerShell):**
```powershell
cd $HOME\ai-ecosystem
.\scripts\setup-opencode.ps1
opencode debug agents | Select-String '"id"|opencode-go/'
opencode run "Rispondi in 2 righe confermando che sei attivo, poi chiedi al sub-agente @explore di elencare i file presenti in questa cartella."
```
**Linux / macOS / WSL2:**
```bash
cd ~/ai-ecosystem && chmod +x scripts/setup-opencode.sh && ./scripts/setup-opencode.sh
```

### 1.5 Troubleshooting Step 1
- **Errore `requires explicit opt-in` su Kimi/DeepSeek:** attiva **Consenti modelli ospitati in Cina** nelle *Impostazioni* di OpenCode Console.
- **Fine finestra di 5 ore in giornate estreme:** usa `/models` → `opencode-go/muse-ember-1.1-free` o `opencode-go/subq-savant-1.4-free` (peso `0.00` sul plafond).

---

## Step 2 — Assistente Personale: Hermes Agent in Docker + Telegram + Tavily

Configurazione 100% conforme alla documentazione ufficiale di [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent):
- **Zero conflitti con OpenCode CLI:** i due strumenti sono completamente isolati (OpenCode CLI vive sul sistema host, Hermes vive in Docker) e inviano ciascuno il proprio header `x-opencode-session` separato: le rispettive prompt cache sui server di OpenCode Go non interferiscono mai tra loro.
- **Ottimizzazione Plafond & Compressione 1M-Context:** Hermes usa **`deepseek-v4-pro`** (tool-calling nativo, 1/5 del peso di Kimi K3.1 Pro) come modello principale e **`deepseek-v4.1-flash`** per tutti i modelli ausiliari. Inoltre imposta `threshold_tokens: 120000` e `proactive_prune_tokens: 48000` per ripulire automaticamente i vecchi estratti web pesanti senza lasciar gonfiare la chat Telegram fino a 500k token.
- **Memoria Persistente a 3 Livelli (Stile Muse):**
  1. **Core Memory sempre attiva (`MEMORY.md` + `USER.md` in `hermes/data/memories/`):** iniettata in ogni messaggio (ampliata a `6000` + `3000` caratteri ≈ 3.200 token per ricordare stabilmente profilo, progetti e preferenze).
  2. **Archivio Storico Illimitato (`hermes/data/state.db` con indice `FTS5`):** salva *tutte* le conversazioni passate senza limite di caratteri; Hermes le interroga al bisogno col tool nativo `session_search`.
  3. **Memoria Procedurale (`hermes/data/skills/`):** salva procedure riutilizzabili apprese risolvendo task complessi.
- **Sicurezza Zero-Port & UX Telegram:** container non-root (`UID 10000`), nessuna porta aperta, allowlist rigida su `TELEGRAM_ALLOWED_USERS`, `approvals.mode: "smart"` (`cron_mode: "deny"`), indicatori live dei tool su Telegram con auto-pulizia (`cleanup_progress: true`).

### 2.1 Recupera le 4 credenziali necessarie
1. **`OPENCODE_GO_API_KEY`**: dalla dashboard [opencode.ai](https://opencode.ai) → *Impostazioni → Chiavi API → Gestisci*.
2. **`TELEGRAM_BOT_TOKEN`**: su Telegram scrivi `/newbot` a **[@BotFather](https://t.me/BotFather)** e copia l'HTTP API Token.
3. **`TELEGRAM_ALLOWED_USERS`**: su Telegram scrivi `/start` a **[@userinfobot](https://t.me/userinfobot)** e copia **solo il numero** alla voce **`Id:`** (es. `123456789`).
4. **`TAVILY_API_KEY`**: registrati gratis (senza carta, 1.000 ricerche/mese) su [app.tavily.com](https://app.tavily.com) e copia la chiave `tvly-...`.

### 2.2 Inizializza la cartella dati locale e compila `.env`
**Su Windows (PowerShell):**
```powershell
cd $HOME\ai-ecosystem
.\scripts\init-hermes.ps1
notepad .\hermes\data\.env
```
**Su Linux / macOS / VPS:**
```bash
cd ~/ai-ecosystem
chmod +x scripts/init-hermes.sh
./scripts/init-hermes.sh
nano hermes/data/.env
```
Incolla i 4 valori reali dentro `hermes/data/.env` (senza virgolette), salva e chiudi.

### 2.3 Avvio del Container Docker e Verifica (`hermes doctor`)
```powershell
cd $HOME\ai-ecosystem\hermes
docker compose up -d
docker compose ps
docker compose logs --tail=40
docker exec -it hermes-gateway hermes doctor
```

### 2.4 Test dal vivo su Telegram
Apri su Telegram la chat col tuo nuovo bot, premi **Avvia** (`/start`) e prova:
1. **Stato e Modello:** invia `/status` (puoi passare a Kimi in qualsiasi momento con `/model opencode-go/kimi-k3.1-pro` e tornare a DeepSeek con `/model opencode-go/deepseek-v4-pro`).
2. **Memoria a lungo termine:** scrivi *"Ricordati nella tua memoria che mi chiamo [Tuo Nome], programmo su un HP Omen con RTX 5060 e preferisco risposte tecniche concise in italiano."*
3. **Ricerca Web (Tavily):** scrivi *"Fai una ricerca web sulle ultime novità di oggi nel mondo AI e fammi un riassunto in 3 punti con le fonti."*

### 2.5 Troubleshooting Step 2
- **Il bot Telegram non risponde:** controlla `docker compose logs --tail=50`. Se vedi `Unauthorized user` verifica di aver inserito l'ID numerico (non lo `@username`) in `TELEGRAM_ALLOWED_USERS`, poi `docker compose restart`.
- **Applicare aggiornamenti di `config.example.yaml` a un `hermes/data/config.yaml` già creato:** copia nuovamente il file e riavvia il gateway (`Copy-Item .\hermes\config.example.yaml .\hermes\data\config.yaml -Force; cd .\hermes; docker compose restart`).
- **Aggiornare l'immagine di Hermes:** `cd hermes && docker compose pull && docker compose up -d`.

---

## Step 3 — Migrazione VPS 24/7 & PWA Privata su Tailscale
*(Pianificato — da eseguire solo su richiesta).*
