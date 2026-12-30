"""Importa (o riallinea) il template del banco di memoria: regole, direttive e profilo.

Prima fa una prova a vuoto, poi applica. Idempotente e non tocca i ricordi salvati. Di norma lo
lancia scripts/setup-memory. Va eseguito DENTRO il container hindsight:

  python /tmp/hindsight-import-bank.py <bank_id> [/tmp/hindsight-bank-template.json]
"""
import json
import os
import sys
import urllib.error
import urllib.request

BANK = sys.argv[1] if len(sys.argv) > 1 else "personal"
SPEC = sys.argv[2] if len(sys.argv) > 2 else "/tmp/hindsight-bank-template.json"
URL = f"http://127.0.0.1:8888/v1/default/banks/{BANK}/import"
KEY = os.environ.get("HINDSIGHT_API_TENANT_API_KEY", "")

with open(SPEC, "rb") as f:
    body = f.read()


def post(url):
    req = urllib.request.Request(
        url, body, {"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"}, method="POST"
    )
    return json.load(urllib.request.urlopen(req, timeout=60))


try:
    post(URL + "?dry_run=true")
    r = post(URL)
except urllib.error.HTTPError as e:
    sys.exit(f"Import rifiutato ({e.code}): {e.read().decode(errors='replace')[:500]}")
print(f"banco '{BANK}': regole applicate, "
      f"direttive nuove {len(r['directives_created'])} / aggiornate {len(r['directives_updated'])}, "
      f"mental model nuovi {len(r['mental_models_created'])} / aggiornati {len(r['mental_models_updated'])}")
