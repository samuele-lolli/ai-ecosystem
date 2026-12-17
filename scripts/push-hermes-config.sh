#!/usr/bin/env bash
# ==============================================================================
# Carica hermes/config.yaml e hermes/SOUL.md nel container e riavvia (Linux/VPS).
# Da rilanciare ogni volta che modifichi uno dei due file.
# (Le modifiche a hermes/.env richiedono invece: docker compose up -d)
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
  docker cp "$HERMES_DIR/$f" "$CONTAINER:/opt/data/$f"
  docker exec "$CONTAINER" chown hermes:hermes "/opt/data/$f"
  docker exec "$CONTAINER" chmod 600 "/opt/data/$f"
  echo "[OK] Caricato $f"
done

docker exec -u hermes "$CONTAINER" mkdir -p /opt/data/workspace

docker restart "$CONTAINER" >/dev/null
echo "[OK] Hermes riavviato"