"""Crea (o allinea) le Hindsight Pages definite in hermes/hindsight-pages.json.

Idempotente: se esiste gia' una Page con lo stesso nome ne aggiorna query, max_tokens e trigger,
altrimenti la crea. Va eseguito DENTRO il container hindsight (usa HINDSIGHT_API_TENANT_API_KEY):

  docker cp hermes/hindsight-pages.json hindsight:/tmp/hindsight-pages.json
  docker cp scripts/hindsight-setup-pages.py hindsight:/tmp/hindsight-setup-pages.py
  docker exec hindsight python /tmp/hindsight-setup-pages.py <bank_id>
  docker exec -u root hindsight rm -f /tmp/hindsight-pages.json /tmp/hindsight-setup-pages.py
"""
import json
import os
import sys
import urllib.request

BANK = sys.argv[1] if len(sys.argv) > 1 else "personal"
SPEC = sys.argv[2] if len(sys.argv) > 2 else "/tmp/hindsight-pages.json"
BASE = f"http://127.0.0.1:8888/v1/default/banks/{BANK}"
KEY = os.environ.get("HINDSIGHT_API_TENANT_API_KEY", "")


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path,
        data=data,
        method=method,
        headers={"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"},
    )
    raw = urllib.request.urlopen(req, timeout=60).read()
    return json.loads(raw) if raw else {}


def main():
    with open(SPEC, encoding="utf-8") as f:
        pages = json.load(f)["pages"]
    existing = {n["name"]: n for n in call("GET", "/pages/tree").get("roots", []) if n.get("kind") == "page"}
    for p in pages:
        body = {k: p[k] for k in ("source_query", "tags", "max_tokens", "trigger")}
        if p["name"] in existing:
            call("PATCH", f"/pages/nodes/{existing[p['name']]['id']}", body)
            print(f"aggiornata: {p['name']}")
        else:
            call("POST", "/pages", {"name": p["name"], **body})
            print(f"creata:     {p['name']}")


if __name__ == "__main__":
    main()
