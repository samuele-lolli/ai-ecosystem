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

copy_if_missing "hermes.env.example" "hermes.env"
chmod 600 "$HERMES_DIR/hermes.env"
copy_if_missing "hindsight.env.example" "hindsight.env"
chmod 600 "$HERMES_DIR/hindsight.env"
copy_if_missing "config.example.yaml" "config.yaml"
copy_if_missing "SOUL.example.md" "SOUL.md"
copy_if_missing "hindsight-plugin.example.json" "hindsight-plugin.json"

echo
echo "Prossimo passo: compila hermes/hermes.env e hermes/hindsight.env, personalizza hermes/hindsight-plugin.json e sostituisci {{NOME}} in hermes/SOUL.md"
