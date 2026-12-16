#!/usr/bin/env bash
# ==============================================================================
# Inizializza la cartella dati locale di Hermes Agent (Linux / macOS / VPS)
# Copia i template .example in hermes/data/ senza mai sovrascrivere file esistenti
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
HERMES_DIR="$REPO_ROOT/hermes"
DATA_DIR="$HERMES_DIR/data"

mkdir -p "$DATA_DIR"

if [[ ! -f "$DATA_DIR/.env" ]]; then
  cp "$HERMES_DIR/.env.example" "$DATA_DIR/.env"
  chmod 600 "$DATA_DIR/.env"
  echo "[OK] Creato file segreti da compilare (permessi 600): $DATA_DIR/.env"
else
  echo "[SKIP] $DATA_DIR/.env esiste gia (non sovrascritto)."
fi

if [[ ! -f "$DATA_DIR/config.yaml" ]]; then
  cp "$HERMES_DIR/config.example.yaml" "$DATA_DIR/config.yaml"
  echo "[OK] Creata configurazione Hermes: $DATA_DIR/config.yaml"
else
  echo "[SKIP] $DATA_DIR/config.yaml esiste gia (non sovrascritto)."
fi
