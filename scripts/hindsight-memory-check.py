"""Controllo in sola lettura della memoria Hindsight (nessuna chiamata LLM, nessuna scrittura).

Mostra: totali, voci nuove, fatti archiviati, resa di auto-retain, operazioni fallite o ferme,
stato di mental model e Pages, regole attive. Va eseguito DENTRO il container hindsight:

  docker cp scripts/hindsight-memory-check.py hindsight:/tmp/check.py
  docker exec -e PYTHONIOENCODING=utf-8 hindsight python /tmp/check.py <bank_id> [giorni]
"""
import asyncio
import os
import sys

import asyncpg

BANK = sys.argv[1] if len(sys.argv) > 1 else "personal"
DAYS = int(sys.argv[2]) if len(sys.argv) > 2 else 30

QUERIES = [
    ("Totali per tipo", "select fact_type, count(*) from memory_units where bank_id=$1 group by 1 order by 1", False),
    ("Fatti archiviati", "select count(*) from invalidated_memory_units where bank_id=$1", False),
    ("Fatti nuovi da rileggere",
     "select created_at::date, left(id::text,8), fact_type, text from memory_units "
     "where bank_id=$1 and fact_type<>'observation' and created_at > now()-make_interval(days=>$2) order by created_at", True),
    ("Osservazioni nuove o aggiornate",
     "select updated_at::date, left(id::text,8), proof_count, text from memory_units "
     "where bank_id=$1 and fact_type='observation' and updated_at > now()-make_interval(days=>$2) order by updated_at", True),
    ("Resa di auto-retain (estrazioni, a vuoto)",
     "select count(*), count(*) filter (where output::text like '%facts%[]%') from llm_requests "
     "where bank_id=$1 and scope='retain_extract_facts' and started_at > now()-make_interval(days=>$2)", True),
    ("Operazioni per stato",
     "select operation_type, status, count(*) from async_operations where bank_id=$1 "
     "and created_at > now()-make_interval(days=>$2) group by 1,2 order by 1,2", True),
    ("Errori dei modelli",
     "select scope, model, count(*) from llm_requests where bank_id=$1 and status<>'success' "
     "and started_at > now()-make_interval(days=>$2) group by 1,2", True),
    ("Mental model e Pages",
     "select name, last_refreshed_at::timestamp(0), last_full_refreshed_at::timestamp(0), "
     "last_refresh_failed_at::timestamp(0), length(content) from mental_models where bank_id=$1", False),
    ("Contenuto di mental model e Pages", "select name, content from mental_models where bank_id=$1", False),
]


async def main():
    con = await asyncpg.connect(os.environ["HINDSIGHT_API_DATABASE_URL"].replace("+asyncpg", ""))
    try:
        await con.execute("set default_transaction_read_only = on")
        for title, sql, windowed in QUERIES:
            print(f"\n=== {title}" + (f" (ultimi {DAYS} giorni)" if windowed else ""))
            rows = await con.fetch(sql, *([BANK, DAYS] if windowed else [BANK]))
            for r in rows:
                print(" | ".join("-" if v is None else str(v) for v in r))
            if not rows:
                print("(nessuna)")
    finally:
        await con.close()


asyncio.run(main())
