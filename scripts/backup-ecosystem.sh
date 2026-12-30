#!/usr/bin/env bash
# ==============================================================================
# Backup completo ecosistema (Linux / macOS / VPS):
# Hermes hot zip + Hindsight export portabile + PostgreSQL 18 pg_dump
# NOTA: i file locali hermes/hermes.env e hermes/hindsight.env NON sono inclusi:
# conservali separatamente in un password manager / vault cifrato.
# ==============================================================================
set -euo pipefail
umask 077

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${2:-$HOME/hermes-backups}"
BANK_ID="${1:-}"

for c in hermes-gateway hindsight hindsight-db; do
  if [[ "$(docker inspect --format '{{.State.Running}}' "$c" 2>/dev/null || true)" != "true" ]]; then
    echo "Il container '$c' non e' in esecuzione. Avvia prima lo stack (cd hermes && docker compose up -d)." >&2
    exit 1
  fi
done

if [[ -z "$BANK_ID" && -f "$REPO_ROOT/hermes/hindsight-plugin.json" ]]; then
  BANK_ID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("bank_id",""))' "$REPO_ROOT/hermes/hindsight-plugin.json" 2>/dev/null || true)"
fi
BANK_ID="${BANK_ID:-personal}"

STAMP="$(date +%Y%m%d-%H%M)"
mkdir -p "$OUT_DIR"
chmod 700 "$OUT_DIR"

TMP_HERMES="/opt/data/backups/.hermes-backup-$STAMP.zip"
TMP_BANK="/tmp/.bank-export-$STAMP.zip"

cleanup() {
  docker exec -u hermes hermes-gateway rm -f "$TMP_HERMES" >/dev/null 2>&1 || true
  docker exec hindsight rm -f "$TMP_BANK" >/dev/null 2>&1 || true
}
trap cleanup EXIT

HERMES_ZIP="$OUT_DIR/hermes-backup-$STAMP.zip"
echo "[1/3] Backup Hermes -> $HERMES_ZIP"
docker exec -u hermes hermes-gateway hermes backup -o "$TMP_HERMES"
docker cp "hermes-gateway:$TMP_HERMES" "$HERMES_ZIP"
chmod 600 "$HERMES_ZIP"

BANK_ZIP="$OUT_DIR/hindsight-bank-$BANK_ID-$STAMP.zip"
echo "[2/3] Export portabile Hindsight ($BANK_ID) -> $BANK_ZIP"
docker exec hindsight hindsight-admin export-bank --bank "$BANK_ID" --output "$TMP_BANK"
docker cp "hindsight:$TMP_BANK" "$BANK_ZIP"
chmod 600 "$BANK_ZIP"

PG_DUMP="$OUT_DIR/hindsight-pg-$STAMP.dump"
echo "[3/3] pg_dump PostgreSQL 18 -> $PG_DUMP"
docker exec hindsight-db sh -c 'pg_dump -U "${POSTGRES_USER:-hindsight}" -Fc "${POSTGRES_DB:-hindsight}"' > "$PG_DUMP"
chmod 600 "$PG_DUMP"

# Verifica: gli archivi si aprono e il dump e' leggibile. Poi salva le versioni dei container.
for z in "$HERMES_ZIP" "$BANK_ZIP"; do
  docker exec -i hermes-gateway python -c 'import io,sys,zipfile; z=zipfile.ZipFile(io.BytesIO(sys.stdin.buffer.read())); sys.exit(0 if z.namelist() and z.testzip() is None else 1)' < "$z" ||
    { echo "Archivio non valido: $z" >&2; exit 1; }
done
docker exec -i hindsight-db pg_restore --list < "$PG_DUMP" >/dev/null || { echo "Il dump PostgreSQL non e' leggibile" >&2; exit 1; }
cp "$REPO_ROOT/hermes/docker-compose.yml" "$OUT_DIR/docker-compose-$STAMP.yml"
echo "[OK] Archivi verificati"

echo "[OK] Backup completo salvato in $OUT_DIR (permessi 700/600)"
echo "[NOTA] Conserva separatamente (es. password manager) hermes/hermes.env e hermes/hindsight.env."
