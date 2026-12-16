#!/usr/bin/env bash
# ==============================================================================
# Script di installazione/sincronizzazione configurazione OpenCode CLI (Linux/macOS)
# Nessun percorso assoluto hardcoded: usa la posizione relativa dello script e $HOME
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_FILE="$REPO_ROOT/opencode/opencode.json"
TARGET_DIR="$HOME/.config/opencode"
TARGET_FILE="$TARGET_DIR/opencode.json"

if [[ ! -f "$SOURCE_FILE" ]]; then
  echo "[ERRORE] File sorgente non trovato: $SOURCE_FILE" >&2
  exit 1
fi

mkdir -p "$TARGET_DIR"

if [[ -f "$TARGET_FILE" ]]; then
  BACKUP_FILE="${TARGET_FILE}.$(date +%Y%m%d-%H%M%S).bak"
  cp "$TARGET_FILE" "$BACKUP_FILE"
  echo "[BACKUP] Configurazione precedente salvata in: $BACKUP_FILE"
fi

cp "$SOURCE_FILE" "$TARGET_FILE"
echo "[OK] Configurazione applicata in: $TARGET_FILE"

if command -v opencode >/dev/null 2>&1; then
  if opencode reload >/dev/null 2>&1; then
    echo "[OK] Servizio OpenCode ricaricato con successo."
  else
    echo "[WARN] opencode reload fallito. La config e' stata copiata; verra' letta al prossimo avvio."
  fi
else
  echo "[INFO] opencode non trovato nel PATH: config copiata, installa la CLI prima di usarla."
fi
