#!/usr/bin/env bash
# ==============================================================================
# Carica hermes/config.yaml, hermes/SOUL.md e hermes/hindsight-plugin.json
# nel container in modo atomico (chown + chmod 600 prima del mv) e riavvia.
# Pensato per il bootstrap iniziale (o cambi strutturali). Nell'uso quotidiano,
# gestisci impostazioni, app e memorie direttamente dalla Web App.
# (Le modifiche a hermes/hermes.env richiedono invece: docker compose up -d)
# ==============================================================================
set -euo pipefail

HERMES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hermes" && pwd)"
CONTAINER="hermes-gateway"

command -v docker >/dev/null 2>&1 || { echo "Docker non trovato nel PATH." >&2; exit 1; }

if [[ "$(docker inspect --format '{{.State.Running}}' "$CONTAINER" 2>/dev/null || true)" != "true" ]]; then
  echo "Il container $CONTAINER non e' avviato. Esegui prima: (cd hermes && docker compose up -d)" >&2
  exit 1
fi

for f in config.yaml SOUL.md; do
  [[ -f "$HERMES_DIR/$f" ]] || { echo "Manca hermes/$f - esegui prima scripts/init-hermes.sh" >&2; exit 1; }
done

STAMP="$(date +%Y%m%d-%H%M%S)"
docker exec -u hermes "$CONTAINER" mkdir -p /opt/data/backups /opt/data/workspace

push_atomic() {
  local src="$1" dst="$2" name="$3"
  local tmp="/opt/data/backups/.push-tmp-$STAMP-$name"
  docker exec -u hermes "$CONTAINER" sh -c "if [ -f '$dst' ]; then cp '$dst' '/opt/data/backups/pre-push-$STAMP-$name' && chmod 600 '/opt/data/backups/pre-push-$STAMP-$name'; fi"
  docker cp "$src" "$CONTAINER:$tmp"
  docker exec "$CONTAINER" sh -c "chown hermes:hermes '$tmp' && chmod 600 '$tmp' && mv -f '$tmp' '$dst'"
}

for f in config.yaml SOUL.md; do
  push_atomic "$HERMES_DIR/$f" "/opt/data/$f" "$f"
  echo "[OK] Caricato $f"
done

if [[ -f "$HERMES_DIR/hindsight-plugin.json" ]]; then
  docker exec -u hermes "$CONTAINER" mkdir -p /opt/data/hindsight
  push_atomic "$HERMES_DIR/hindsight-plugin.json" "/opt/data/hindsight/config.json" "hindsight-config.json"
  echo "[OK] Caricato hindsight/config.json"
else
  echo "[WARN] hermes/hindsight-plugin.json non trovato (saltato)" >&2
fi

docker exec -u hermes "$CONTAINER" sh -c 'ls -1t /opt/data/backups/pre-push-* 2>/dev/null | tail -n +16 | xargs -r rm -f' || true

docker restart -t 30 "$CONTAINER" >/dev/null
echo "[OK] Hermes riavviato"
