#!/usr/bin/env bash
# ==============================================================================
# Ripristina un backup fatto con backup-ecosystem, comprese le versioni dei container.
#
#   ./scripts/restore-ecosystem.sh                          elenca i backup disponibili
#   ./scripts/restore-ecosystem.sh 20261230-0140            ripristina tutto
#   ./scripts/restore-ecosystem.sh 20261230-0140 hermes     solo una parte (hermes | hindsight)
#
# ATTENZIONE: chat e ricordi successivi al backup vengono persi.
# Variabili opzionali: OUT_DIR=<cartella backup>, YES=1 (nessuna conferma)
# ==============================================================================
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE="$REPO/hermes/docker-compose.yml"
OUT_DIR="${OUT_DIR:-$HOME/hermes-backups}"
STAMP="${1:-}"
COMPONENT="${2:-all}"

if [[ -z "$STAMP" ]]; then
  echo "Backup disponibili in $OUT_DIR:"
  ls -1 "$OUT_DIR" | sed -nE 's/^hermes-backup-(.*)\.zip$/  \1/p' | sort -r
  echo "Per ripristinarne uno: ./scripts/restore-ecosystem.sh <data>"
  exit 0
fi
case "$COMPONENT" in all|hermes|hindsight) ;; *) echo "Componente non valido: $COMPONENT" >&2; exit 1 ;; esac

ZIP="$OUT_DIR/hermes-backup-$STAMP.zip"
DUMP="$OUT_DIR/hindsight-pg-$STAMP.dump"
OLD="$OUT_DIR/docker-compose-$STAMP.yml"
[[ "$COMPONENT" == hindsight || -f "$ZIP" ]] || { echo "Manca $ZIP" >&2; exit 1; }
[[ "$COMPONENT" == hermes || -f "$DUMP" ]] || { echo "Manca $DUMP" >&2; exit 1; }

if [[ "${YES:-}" != 1 ]]; then
  echo "Sto per sostituire i dati attuali ($COMPONENT) con il backup $STAMP."
  echo "Chat e ricordi successivi a quel momento andranno persi."
  read -r -p "Scrivi SI per continuare: " a
  [[ "$a" == SI ]] || { echo "Annullato."; exit 0; }
fi

# Rimette le versioni dei container registrate con il backup, solo per la parte richiesta.
put_back() { # <regex estesa>: copia dal vecchio compose il testo che corrisponde
  local was
  was="$(grep -oE "$1" "$OLD" | head -1)" || return 0
  sed -E "s#$1#$was#" "$COMPOSE" > "$COMPOSE.tmp"
  cat "$COMPOSE.tmp" > "$COMPOSE"
  rm -f "$COMPOSE.tmp"
}
if [[ -f "$OLD" ]]; then
  if [[ "$COMPONENT" != hindsight ]]; then
    put_back 'nousresearch/hermes-agent@sha256:[0-9a-f]{64}'
    put_back '\(Hermes v[0-9.]+\)'
  fi
  if [[ "$COMPONENT" != hermes ]]; then
    put_back 'ghcr.io/vectorize-io/hindsight@sha256:[0-9a-f]{64}'
    put_back 'Hindsight v[0-9.]+ \(API'
  fi
else
  echo "[NOTA] Backup senza versioni registrate: uso quelle attuali."
fi

cd "$REPO/hermes"
# Crea container e volumi se mancano (computer nuovo), senza avviare l'assistente.
docker compose stop gateway hindsight
docker compose up -d hindsight-db
docker compose create gateway hindsight

if [[ "$COMPONENT" != hindsight ]]; then
  echo "Ripristino Hermes..."
  IMG="$(docker inspect --format '{{.Config.Image}}' hermes-gateway)"
  VOL="$(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/opt/data"}}{{.Name}}{{end}}{{end}}' hermes-gateway)"
  # Il file passa da stdin: il backup resta leggibile solo dal suo proprietario.
  docker run --rm -i -u 10000:10000 --entrypoint sh -e HOME=/opt/data -v "$VOL:/opt/data" "$IMG" \
    -c 'cat > /tmp/restore.zip && /opt/hermes/bin/hermes import --force /tmp/restore.zip' < "$ZIP"
  docker run --rm --entrypoint sh -v "$VOL:/opt/data" "$IMG" -c 'chmod +x /opt/data/bin/* 2>/dev/null || true'
fi
if [[ "$COMPONENT" != hermes ]]; then
  echo "Ripristino memoria..."
  # Database ricreato da zero: niente resti di uno schema piu' recente.
  docker exec -i hindsight-db sh -c 'set -e; umask 077; cat > /tmp/restore.dump; U=$POSTGRES_USER; D=$POSTGRES_DB; until pg_isready -q -U $U -d postgres; do sleep 1; done; dropdb -U $U --force --if-exists $D; createdb -U $U $D; pg_restore -U $U -d $D --no-owner --exit-on-error /tmp/restore.dump; rm -f /tmp/restore.dump' < "$DUMP"
fi
docker compose up -d
if [[ "$COMPONENT" != hindsight ]]; then
  # Il backup non contiene le librerie dei plugin: su un volume nuovo vanno reinstallate.
  MEM="$(docker exec -u hermes hermes-gateway hermes memory status || true)"
  if grep -q "dependencies missing" <<<"$MEM"; then
    echo "Reinstallo le librerie dei plugin..."
    docker exec -u hermes hermes-gateway hermes pm repair
    docker restart -t 60 hermes-gateway >/dev/null
  fi
fi
echo "[OK] Ripristinato il backup $STAMP ($COMPONENT). Controlla con 'docker ps' che tutto torni healthy."
