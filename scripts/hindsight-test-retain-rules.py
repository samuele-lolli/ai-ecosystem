"""Prova le regole di auto-retain su conversazioni inventate, SENZA salvare nulla (dry-run-extract).

Usa le regole attive nel banco. Costa una piccola chiamata LLM per esempio. DENTRO il container hindsight:

  docker cp scripts/hindsight-test-retain-rules.py hindsight:/tmp/rules.py
  docker exec -e PYTHONIOENCODING=utf-8 hindsight python /tmp/rules.py <bank_id>
"""
import json
import os
import sys
import urllib.request

BANK = sys.argv[1] if len(sys.argv) > 1 else "personal"
URL = f"http://127.0.0.1:8888/v1/default/banks/{BANK}/memories/dry-run-extract"
KEY = os.environ.get("HINDSIGHT_API_TENANT_API_KEY", "")

# (nome, deve produrre ricordi?, testo)
CASES = [
    ("evento di vita", True, "Utente: Ieri ho fatto un viaggio a Lisbona con mio fratello, il primo insieme dopo anni, e ci tengo a ricordarlo.\nAssistente: Che bello!"),
    ("colloquio", True, "Utente: Oggi ho fatto il colloquio con Acme come AI engineer, mi richiamano per il secondo step.\nAssistente: Ottimo."),
    ("abitudine", True, "Utente: Da un mese corro ogni martedì e giovedì mattina prima di colazione.\nAssistente: Ottima routine."),
    ("stile di risposta", True, "Utente: Quando mi spieghi qualcosa di tecnico parti sempre da un esempio concreto, imparo meglio.\nAssistente: Va bene."),
    ("impostazioni chat", False, "Utente: Bot Chat deve ricevere solo notifiche e cron, voglio un comando per resettarla e lì autoretain spento.\nAssistente: Fatto."),
    ("appuntamento ordinario", False, "Utente: Mettimi il dentista martedì alle 15 e ricordami di comprare il latte.\nAssistente: Fatto."),
    ("recap", False, "Utente: /recap\nAssistente: Cena il 31, rinnovo Netflix il 19. Nuova offerta: AI Engineer in Acme. Backup riuscito."),
    ("prova tecnica", False, "Utente: Prova tecnica dopo il riavvio: che titolo di studio ho?\nAssistente: Laurea magistrale in Informatica."),
]


def extract(text):
    body = json.dumps({"content": text, "context": "Conversazione privata tra l'utente e il suo assistente personale"}).encode()
    req = urllib.request.Request(URL, body, {"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=120)).get("facts") or []


failed = 0
for name, expected, text in CASES:
    facts = extract(text)
    ok = bool(facts) == expected
    failed += not ok
    print(f"[{'OK' if ok else 'DA RIVEDERE'}] {name}: {len(facts)} ricordi (attesi: {'almeno 1' if expected else '0'})")
    for f in facts:
        print("    -", str(f.get("text") or f.get("what") or f)[:200])
sys.exit(1 if failed else 0)
