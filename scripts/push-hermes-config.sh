#!/usr/bin/env bash
# ==============================================================================
# Carica hermes/config.yaml e hermes/SOUL.md nel container e riavvia (Linux/VPS).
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

for f in config.yaml SOUL.md; do
  docker exec -u hermes "$CONTAINER" sh -c "if [ -f '/opt/data/$f' ]; then cp '/opt/data/$f' '/opt/data/backups/pre-push-$STAMP-$f' && chmod 600 '/opt/data/backups/pre-push-$STAMP-$f'; fi"
  docker cp "$HERMES_DIR/$f" "$CONTAINER:/opt/data/$f"
  docker exec "$CONTAINER" chown hermes:hermes "/opt/data/$f"
  docker exec "$CONTAINER" chmod 600 "/opt/data/$f"
  echo "[OK] Caricato $f"
done

if [[ -f "$HERMES_DIR/hindsight-plugin.json" ]]; then
  docker exec -u hermes "$CONTAINER" mkdir -p /opt/data/hindsight
  docker exec -u hermes "$CONTAINER" sh -c "if [ -f '/opt/data/hindsight/config.json' ]; then cp '/opt/data/hindsight/config.json' '/opt/data/backups/pre-push-$STAMP-hindsight-config.json' && chmod 600 '/opt/data/backups/pre-push-$STAMP-hindsight-config.json'; fi"
  docker cp "$HERMES_DIR/hindsight-plugin.json" "$CONTAINER:/opt/data/hindsight/config.json"
  docker exec "$CONTAINER" chown hermes:hermes /opt/data/hindsight/config.json
  docker exec "$CONTAINER" chmod 600 /opt/data/hindsight/config.json
  echo "[OK] Caricato hindsight/config.json"
fi

docker restart "$CONTAINER" >/dev/null
echo "[OK] Hermes riavviato"
