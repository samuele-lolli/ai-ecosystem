#!/usr/bin/env bash
# ==============================================================================
# Aggiorna Hermes o Hindsight in modo guidato: backup verificato, nuova versione,
# controlli finali e comando pronto per tornare indietro.
#
#   ./scripts/update-ecosystem.sh                      mostra versioni attuali e disponibili
#   ./scripts/update-ecosystem.sh hermes               aggiorna Hermes all'ultima stabile
#   ./scripts/update-ecosystem.sh hindsight [versione] aggiorna Hindsight
#
# Un componente per volta, dopo aver letto le note di rilascio.
# PostgreSQL non viene toccato: un cambio di versione maggiore richiede una migrazione a parte.
# Variabili opzionali: OUT_DIR=<cartella backup>, YES=1 (nessuna conferma)
# ==============================================================================
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE="$REPO/hermes/docker-compose.yml"
OUT_DIR="${OUT_DIR:-$HOME/hermes-backups}"

select_component() {
  case "$1" in
    hermes) GH=NousResearch/hermes-agent; IMAGE=nousresearch/hermes-agent; TAG=v; SERVICE=gateway; NAME=hermes-gateway; PRE='\(Hermes v'; POST='\)' ;;
    hindsight) GH=vectorize-io/hindsight; IMAGE=ghcr.io/vectorize-io/hindsight; TAG=; SERVICE=hindsight; NAME=hindsight; PRE='Hindsight v'; POST=' \(API' ;;
    *) echo "Componente non valido: $1 (usa hermes o hindsight)" >&2; exit 1 ;;
  esac
  CUR="$(grep -oE "$PRE[0-9.]+$POST" "$COMPOSE" | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
}
newest() { sort -t. -k1,1n -k2,2n -k3,3n | tail -1; }
# Hermes ha anche vecchi tag con la data (v2026.9.24): sono precedenti alla 1.0 e vanno ignorati.
latest() { git ls-remote --tags --refs "https://github.com/$GH.git" | sed -nE 's#.*refs/tags/v([0-9]{1,3}\.[0-9]+\.[0-9]+)$#\1#p' | newest; }
port() { docker port "$1" "$2" | head -1 | sed 's/.*://'; }

if [[ $# -eq 0 ]]; then
  for c in hermes hindsight; do
    select_component "$c"; NEW="$(latest)"
    if [[ "$NEW" != "$CUR" && "$(printf '%s\n' "$CUR" "$NEW" | newest)" == "$NEW" ]]; then
      echo "$c: installata $CUR, disponibile $NEW"
      echo "   novita':  https://github.com/$GH/releases/tag/v$NEW"
      echo "   comando:  ./scripts/update-ecosystem.sh $c"
    else echo "$c: $CUR, gia' aggiornato"; fi
  done
  exit 0
fi

C="$1"; select_component "$C"
NEW="${2:-$(latest)}"; NEW="${NEW#v}"
[[ "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Versione non valida: $NEW" >&2; exit 1; }
[[ "$NEW" != "$CUR" ]] || { echo "$C e' gia' alla versione $CUR."; exit 0; }
if [[ "$(printf '%s\n' "$CUR" "$NEW" | newest)" != "$NEW" ]]; then
  echo "$NEW e' piu' vecchia di $CUR. Per tornare indietro usa restore-ecosystem: i dati nuovi non sono leggibili dalle versioni vecchie." >&2; exit 1
fi
echo "Aggiornamento di $C: $CUR -> $NEW"
echo "Note di rilascio: https://github.com/$GH/releases/tag/v$NEW"
if [[ "${YES:-}" != 1 ]]; then
  read -r -p "Le hai lette e vuoi procedere? Scrivi SI: " a
  [[ "$a" == SI ]] || { echo "Annullato."; exit 0; }
fi

echo; echo "[1/4] Backup"
bash "$REPO/scripts/backup-ecosystem.sh" "" "$OUT_DIR"
STAMP="$(ls -1 "$OUT_DIR" | sed -nE 's/^docker-compose-(.*)\.yml$/\1/p' | sort | tail -1)"

echo; echo "[2/4] Scarico la versione $NEW"
docker pull "$IMAGE:$TAG$NEW" || { echo "Download non riuscito. Non e' stato cambiato nulla." >&2; exit 1; }
DIGEST="$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$IMAGE:$TAG$NEW" | grep -E "^$IMAGE@sha256:[0-9a-f]{64}$" | head -1)" ||
  { echo "Digest non trovato. Non e' stato cambiato nulla." >&2; exit 1; }

echo; echo "[3/4] Riavvio con la versione nuova"
sed -E "s#$IMAGE@sha256:[0-9a-f]{64}#$DIGEST#; s#($PRE)[0-9.]+($POST)#\1$NEW\2#" "$COMPOSE" > "$COMPOSE.tmp"
cat "$COMPOSE.tmp" > "$COMPOSE"; rm -f "$COMPOSE.tmp"
PROBLEMS=()
(cd "$REPO/hermes" && docker compose up -d "$SERVICE") || PROBLEMS+=("il container non e' partito")

echo; echo "[4/4] Controlli (possono volerci alcuni minuti)"
HEALTH=""
for _ in $(seq 1 180); do
  sleep 5
  HEALTH="$(docker inspect --format '{{.State.Health.Status}}' "$NAME" || true)"
  [[ "$HEALTH" == healthy ]] && break
done
[[ "$HEALTH" == healthy ]] || PROBLEMS+=("$NAME non e' healthy")
while read -r n p path; do
  code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$(port "$n" "$p")/$path" || true)"
  [[ "$code" == 401 ]] || PROBLEMS+=("$n:$p non risponde o non chiede la password")
done <<'EOF'
hermes-gateway 9120 api/sessions
hindsight 8888 v1/default/banks
hindsight 9999 api/banks
EOF
MEM="$(docker exec -u hermes hermes-gateway hermes memory status </dev/null || true)"
grep -qE 'Status: +available' <<<"$MEM" || PROBLEMS+=("Hermes non raggiunge la memoria")

BACK="./scripts/restore-ecosystem.sh $STAMP $C"
if [[ ${#PROBLEMS[@]} -gt 0 ]]; then
  echo; echo "[ATTENZIONE] Qualcosa non va:"
  printf '  - %s\n' "${PROBLEMS[@]}"
  echo "Per tornare alla versione $CUR:  $BACK"
  exit 1
fi
echo; echo "[OK] $C aggiornato a $NEW e funzionante."
echo "Ora prova una chat. Se qualcosa non ti convince, torni indietro con:  $BACK"
echo "I plugin si aggiornano a parte: docker exec -u hermes hermes-gateway hermes plugins check-updates"
