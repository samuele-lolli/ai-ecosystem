#!/usr/bin/env bash
# ==============================================================================
# Applica al banco Hindsight le regole di memoria e le Pages del repository.
# Si puo' rilanciare quando vuoi: aggiorna le regole, non tocca i ricordi.
# Uso: ./scripts/setup-memory.sh [bank_id]
# ==============================================================================
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BANK_ID="${1:-}"
if [[ -z "$BANK_ID" && -f "$REPO/hermes/hindsight-plugin.json" ]]; then
  BANK_ID="$(sed -n 's/^ *"bank_id": *"\([^"]*\)".*/\1/p' "$REPO/hermes/hindsight-plugin.json" | head -1)"
fi
BANK_ID="${BANK_ID:-personal}"

HEALTH="$(docker inspect --format '{{.State.Health.Status}}' hindsight)"
[[ "$HEALTH" == "healthy" ]] || { echo "Il container hindsight non e' pronto (stato: $HEALTH)." >&2; exit 1; }

cleanup() {
  docker exec -u root hindsight sh -c 'rm -f /tmp/hindsight-bank-template.json /tmp/hindsight-pages.json /tmp/hindsight-import-bank.py /tmp/hindsight-setup-pages.py' >/dev/null 2>&1 || true
}
trap cleanup EXIT

for f in hermes/hindsight-bank-template.json hermes/hindsight-pages.json scripts/hindsight-import-bank.py scripts/hindsight-setup-pages.py; do
  docker cp "$REPO/$f" "hindsight:/tmp/$(basename "$f")" >/dev/null
done
for s in hindsight-import-bank.py hindsight-setup-pages.py; do
  docker exec -e PYTHONIOENCODING=utf-8 hindsight sh -c 'exec python "/tmp/$0" "$1"' "$s" "$BANK_ID"
done
echo "[OK] Memoria '$BANK_ID' allineata al repository"
