#!/usr/bin/env bash
# ==============================================================================
# Controlla la qualita' della memoria senza modificarla.
#   ./scripts/check-memory.sh            cosa e' stato salvato negli ultimi 30 giorni
#   ./scripts/check-memory.sh 90         periodo diverso
#   ./scripts/check-memory.sh test       prova le regole su chat inventate (alcune chiamate al modello)
# ==============================================================================
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BANK_ID="$(sed -nE 's/^ *"bank_id": *"([^"]+)".*/\1/p' "$DIR/../hermes/hindsight-plugin.json" | head -1)"
if [[ "${1:-}" == test ]]; then NAME=hindsight-test-retain-rules.py; ARGS=("$BANK_ID")
else NAME=hindsight-memory-check.py; ARGS=("$BANK_ID" "${1:-30}"); fi
docker cp "$DIR/$NAME" "hindsight:/tmp/$NAME" >/dev/null
trap 'docker exec -u root hindsight rm -f "/tmp/$NAME"' EXIT
docker exec -e PYTHONIOENCODING=utf-8 hindsight python "/tmp/$NAME" "${ARGS[@]}"
