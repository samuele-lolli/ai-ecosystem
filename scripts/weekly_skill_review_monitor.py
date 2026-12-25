#!/usr/bin/env python3
"""Deterministic 0-token pre-gate monitor for Hermes weekly skill review cron.

Prints a stable, timestamp-free digest of the latest qualifying user sessions,
recurring tool errors, and non-pinned agent-managed skill states. When the user
has no new qualifying sessions since the previous Sunday, stdout is byte-for-byte
identical (cron-driven pinned skill counters are excluded) and Hermes
`--monitor-script` suppresses the LLM call at 0 tokens.
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
import sys

DB_PATH = "/opt/data/state.db"
USAGE_PATH = "/opt/data/skills/.usage.json"
ERROR_RE = re.compile(
    r'("error"\s*:\s*(?!(?:null|false|""|\'\'|0)\b)|Traceback \(most recent call last\)|'
    r"exit code [1-9]|Command failed|Permission denied|FileNotFoundError|SyntaxError|"
    r"ModuleNotFoundError|denied by approval|timed out|HTTP [45]\d\d)",
    re.IGNORECASE,
)


def main() -> int:
    if not os.path.exists(DB_PATH):
        print("STATE_DB_MISSING")
        return 0

    conn = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row
    try:
        sessions = conn.execute(
            """
            SELECT id, source, COALESCE(title, display_name, '') AS label,
                   COALESCE(message_count, 0) AS msg_cnt,
                   COALESCE(tool_call_count, 0) AS tool_cnt
            FROM sessions
            WHERE LOWER(COALESCE(source, '')) NOT IN ('cron', 'cronjob')
              AND COALESCE(session_key, '') NOT LIKE 'cron:%'
              AND COALESCE(title, display_name, '') != 'Bot Chat'
              AND COALESCE(message_count, 0) >= 4
            ORDER BY started_at DESC, id DESC
            LIMIT 12
            """
        ).fetchall()

        lines: list[str] = ["=== RECENT QUALIFYING SESSIONS (MAX 12) ==="]
        session_ids: list[str] = []
        for s in sessions:
            sid = s["id"]
            session_ids.append(sid)
            label = " ".join(str(s["label"]).split())[:90]
            lines.append(
                f"- {sid} | src={s['source']} | msgs={s['msg_cnt']} | tools={s['tool_cnt']} | title={label}"
            )

        if session_ids:
            placeholders = ",".join("?" for _ in session_ids)
            tool_rows = conn.execute(
                f"""
                SELECT session_id, COALESCE(tool_name, 'unknown') AS tname, content
                FROM messages
                WHERE session_id IN ({placeholders})
                  AND role = 'tool'
                  AND content IS NOT NULL
                ORDER BY session_id ASC, id ASC
                """,
                session_ids,
            ).fetchall()

            err_counts: dict[tuple[str, str], int] = {}
            for r in tool_rows:
                txt = str(r["content"])
                sample = txt if len(txt) <= 3000 else (txt[:1000] + "\n" + txt[-2000:])
                if ERROR_RE.search(sample):
                    key = (str(r["session_id"]), str(r["tname"]))
                    err_counts[key] = err_counts.get(key, 0) + 1

            lines.append("=== TOOL ERROR SIGNATURES ===")
            if err_counts:
                for (sid, tname), cnt in sorted(err_counts.items()):
                    lines.append(f"- {sid} | tool={tname} | error_hits={cnt}")
            else:
                lines.append("- none")
    finally:
        conn.close()

    if os.path.exists(USAGE_PATH):
        try:
            with open(USAGE_PATH, encoding="utf-8") as f:
                usage = json.load(f)
            if isinstance(usage, dict):
                managed_lines: list[str] = []
                for name in sorted(usage.keys()):
                    entry = usage[name]
                    if not isinstance(entry, dict) or entry.get("pinned"):
                        continue
                    state = entry.get("state", "active")
                    patches = entry.get("patch_count", 0)
                    managed_lines.append(f"- {name} [managed,{state}] patches={patches}")
                lines.append("=== AGENT-MANAGED SKILLS ===")
                lines.extend(managed_lines if managed_lines else ["- none"])
        except Exception:
            lines.append("=== AGENT-MANAGED SKILLS ===\n- unreadable")

    sys.stdout.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
