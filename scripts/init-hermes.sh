#!/usr/bin/env bash
# ==============================================================================
# Prepara i file locali di Hermes (Linux / macOS / VPS).
# Non sovrascrive mai file esistenti.
# ==============================================================================
set -euo pipefail

HERMES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hermes" && pwd)"

copy_if_missing() {
  if [[ -f "$HERMES_DIR/$2" ]]; then
    echo "[SKIP] $2 esiste gia"
  else
    cp "$HERMES_DIR/$1" "$HERMES_DIR/$2"
    echo "[OK] Creato hermes/$2"
  fi
}

copy_if_missing ".env.example" ".env"
chmod 600 "$HERMES_DIR/.env"
copy_if_missing "config.example.yaml" "config.yaml"
copy_if_missing "SOUL.example.md" "SOUL.md"

echo
echo "Prossimo passo: compila hermes/.env e sostituisci {{NOME}} in hermes/SOUL.md"
