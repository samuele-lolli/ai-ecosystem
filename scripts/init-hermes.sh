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

ENV_NUOVI=0
[[ -f "$HERMES_DIR/hermes.env" || -f "$HERMES_DIR/hindsight.env" ]] || ENV_NUOVI=1

copy_if_missing "hermes.env.example" "hermes.env"
chmod 600 "$HERMES_DIR/hermes.env"
copy_if_missing "hindsight.env.example" "hindsight.env"
chmod 600 "$HERMES_DIR/hindsight.env"
copy_if_missing "config.example.yaml" "config.yaml"
copy_if_missing "SOUL.example.md" "SOUL.md"
copy_if_missing "hindsight-plugin.example.json" "hindsight-plugin.json"

# Chiavi interne generate a caso, uguali nei due file dove devono coincidere.
if [[ "$ENV_NUOVI" == 1 ]]; then
  hex() { od -An -N24 -tx1 /dev/urandom | tr -d ' \n'; }
  PG="$(hex)"; API="$(hex)"; UI="$(hex)"
  SIGN="$(head -c 32 /dev/urandom | base64 | tr -d '\n')"
  for f in hermes.env hindsight.env; do
    tmp="$(mktemp "$HERMES_DIR/.init-XXXXXX")"
    chmod 600 "$tmp"
    sed -e "s|INSERISCI_PASSWORD_POSTGRES_HEX_32|$PG|g" \
        -e "s|INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32|$API|g" \
        -e "s|INSERISCI_CHIAVE_UI_CONTROL_PLANE_HEX_32|$UI|g" \
        -e "s|INSERISCI_QUI_SECRET_BASE64_32_BYTE|$SIGN|g" "$HERMES_DIR/$f" > "$tmp"
    mv "$tmp" "$HERMES_DIR/$f"
  done
  echo "[OK] Generate le chiavi interne (database, memoria, accessi)"
fi

echo
echo "Prossimo passo: inserisci le chiavi OpenCode Go e Tavily in hermes/hermes.env e hermes/hindsight.env, personalizza hermes/hindsight-plugin.json e sostituisci {{NOME}} in hermes/SOUL.md"
