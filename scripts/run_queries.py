# /// script
# requires-python = ">=3.11"
# dependencies = ["psycopg[binary]>=3.2", "clickhouse-connect>=0.8"]
# ///
"""Run the query set against one database and append every timing to a CSV.

    uv run scripts/run_queries.py --engine pg --size 10m [--jit on|off] [--only q1,q2]
    uv run scripts/run_queries.py --engine ch --size 10m

Each query runs once as the "first" run (run 0), then --runs more times (runs 1..N).
Report the median of runs 1..N; report run 0 separately. A query stops at 60 s and
is recorded as "timeout"; after a timeout its other runs are skipped.

Connection settings come from the environment (no passwords in this repo):
    Postgres:   PGHOST PGPORT PGUSER PGDATABASE, password in ~/.pgpass (mode 600) or PGPASSFILE
    ClickHouse: CH_HOST CH_PORT (8123) CH_USER CH_PASSWORD CH_DATABASE CH_SECURE (0/1)
"""
import argparse
import csv
import os
import re
import sys
import statistics
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TIMEOUT_S = 60
UPDATE_ID = 500000
UPDATE_VALUES = ["tv", "tablet"]  # alternate, so every update really changes the row
FIELDS = ["at", "engine", "server_version", "size", "query", "run", "seconds",
          "status", "jit", "rows_returned", "ch_memory_bytes", "ch_read_rows", "note"]


def load_queries(engine: str, only: set[str] | None) -> list[tuple[str, str]]:
    folder = ROOT / "queries" / ("postgres" if engine == "pg" else "clickhouse")
    out = []
    for path in sorted(folder.glob("q*.sql")):
        name = path.stem
        if only and name not in only:
            continue
        out.append((name, path.read_text()))
    return out


def redact(e: Exception) -> str:
    """Error text for the published CSV: the error class and a message with
    quoted strings, URLs, IP addresses and host names removed."""
    msg = str(e).replace("\n", " ")
    msg = re.sub(r"https?://\S+", "<url>", msg)
    msg = re.sub(r'"[^"]*"|\'[^\']*\'', "<redacted>", msg)
    msg = re.sub(r"\b\d{1,3}(\.\d{1,3}){3}\b", "<ip>", msg)
    msg = re.sub(r"\b(?:[a-z0-9-]+\.){2,}[a-z]{2,}\b", "<host>", msg, flags=re.I)
    return f"{type(e).__name__}: {msg}"[:200]


SETTING_NAME = re.compile(r"[a-z][a-z0-9_.]*")


def strip_comments(sql: str) -> str:
    lines = [l for l in sql.splitlines() if not l.strip().startswith("--")]
    return "\n".join(lines).strip().rstrip(";")


# ---------------------------------------------------------------- Postgres
class Pg:
    def __init__(self, jit: str | None, pg_set: list[str] | None = None):
        import psycopg
        self.psycopg = psycopg
        self.conn = psycopg.connect(autocommit=True)
        with self.conn.cursor() as cur:
            cur.execute(f"SET statement_timeout = '{TIMEOUT_S}s'")
            if jit:
                cur.execute(f"SET jit = {jit}")
            for item in pg_set or []:  # e.g. enable_eager_aggregate=off
                name, value = item.split("=", 1)
                if not SETTING_NAME.fullmatch(name):
                    raise SystemExit(f"--pg-set: not a setting name: {name!r}")
                cur.execute("SELECT set_config(%s, %s, false)", (name, value))
            cur.execute("SHOW jit")
            self.jit = cur.fetchone()[0]
            cur.execute("SHOW server_version")
            self.version = cur.fetchone()[0]

    def run(self, name: str, sql: str, run: int):
        val = UPDATE_VALUES[run % 2]
        sql = strip_comments(sql).replace("{val}", val)
        t0 = time.perf_counter()
        try:
            with self.conn.cursor() as cur:
                cur.execute(sql)
                rows = len(cur.fetchall()) if cur.description else cur.rowcount
            return time.perf_counter() - t0, "ok", rows, None, None, ""
        except self.psycopg.errors.QueryCanceled:
            return time.perf_counter() - t0, "timeout", None, None, None, ""
        except Exception as e:  # record it and carry on with the next query
            return time.perf_counter() - t0, "error", None, None, None, redact(e)


# ---------------------------------------------------------------- ClickHouse
class Ch:
    def __init__(self):
        import clickhouse_connect
        if os.environ.get("CH_SECURE", "0") != "1":
            print("warning: plaintext HTTP to ClickHouse; set CH_SECURE=1 when the server offers TLS",
                  file=sys.stderr)
        self.client = clickhouse_connect.get_client(
            host=os.environ["CH_HOST"],
            port=int(os.environ.get("CH_PORT", "8123")),
            username=os.environ.get("CH_USER", "default"),
            password=os.environ.get("CH_PASSWORD", ""),
            database=os.environ.get("CH_DATABASE", "default"),
            secure=os.environ.get("CH_SECURE", "0") == "1",
            send_receive_timeout=TIMEOUT_S + 30,
            settings={"max_execution_time": TIMEOUT_S, "use_query_cache": 0},
        )
        self.version = self.client.server_version
        self.jit = ""

    def stats(self, query_id: str):
        """Peak memory and rows read, from system.query_log (None if not readable)."""
        try:
            self.client.command("SYSTEM FLUSH LOGS")
            r = self.client.query(
                "SELECT memory_usage, read_rows FROM system.query_log "
                "WHERE query_id = %(q)s AND type = 'QueryFinish' LIMIT 1",
                parameters={"q": query_id})
            return tuple(r.result_rows[0]) if r.result_rows else (None, None)
        except Exception:
            return None, None

    def read_value(self, table: str):
        r = self.client.query(f"SELECT device FROM {table} WHERE event_id = {UPDATE_ID}")
        return r.result_rows[0][0] if r.result_rows else None

    def run(self, name: str, sql: str, run: int):
        val = UPDATE_VALUES[run % 2]
        sql = strip_comments(sql).replace("{val}", val)
        qid = str(uuid.uuid4())
        t0 = time.perf_counter()
        try:
            if name == "q8a":
                # The ALTER returns as soon as the mutation is queued. Time until a
                # SELECT sees the new value, polling every 50 ms, up to 60 s.
                self.client.command(sql, settings={"mutations_sync": 0, "query_id": qid})
                queued = time.perf_counter() - t0
                while self.read_value("events") != val:
                    if time.perf_counter() - t0 > TIMEOUT_S:
                        return time.perf_counter() - t0, "timeout", None, None, None, f"queued in {queued:.3f}s"
                    time.sleep(0.05)
                return time.perf_counter() - t0, "ok", 1, None, None, f"visible; ALTER returned in {queued:.3f}s"
            if name == "q8b":
                self.client.command(sql, settings={"query_id": qid})
                took = time.perf_counter() - t0
                seen = self.read_value("events_lwu")
                return took, "ok", 1, None, None, f"visible right after: {seen == val}"
            r = self.client.query(sql, settings={"query_id": qid})
            took = time.perf_counter() - t0
            mem, read = self.stats(qid)
            return took, "ok", len(r.result_rows), mem, read, ""
        except Exception as e:
            took = time.perf_counter() - t0
            msg = str(e)
            if "TIMEOUT_EXCEEDED" in msg or "Timeout exceeded" in msg:
                return took, "timeout", None, None, None, ""
            return took, "error", None, None, None, redact(e)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", choices=["pg", "ch"], required=True)
    ap.add_argument("--size", required=True, help="label, e.g. 1m, 10m, 100m")
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--jit", choices=["on", "off"], help="Postgres only; default: the server's setting")
    ap.add_argument("--pg-set", action="append", help="Postgres only: NAME=VALUE session setting, repeatable")
    ap.add_argument("--note", default="", help="written to the note column of every row (e.g. the variant tested)")
    ap.add_argument("--only", help="comma-separated query names, e.g. q1,q5")
    ap.add_argument("--out", default=str(ROOT / "data" / "raw_numbers.csv"))
    args = ap.parse_args()

    db = Pg(args.jit, args.pg_set) if args.engine == "pg" else Ch()
    only = set(args.only.split(",")) if args.only else None
    out = Path(args.out)
    new = not out.exists()
    with out.open("a", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS, lineterminator="\n")
        if new:
            w.writeheader()
        for name, sql in load_queries(args.engine, only):
            times = []
            for run in range(args.runs + 1):
                took, status, rows, mem, read, note = db.run(name, sql, run)
                w.writerow({
                    "at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
                    "engine": args.engine, "server_version": db.version, "size": args.size,
                    "query": name, "run": run, "seconds": f"{took:.4f}", "status": status,
                    "jit": db.jit, "rows_returned": rows, "ch_memory_bytes": mem,
                    "ch_read_rows": read, "note": "; ".join(x for x in (args.note, note) if x),
                })
                f.flush()
                if status != "ok":
                    break
                if run > 0:
                    times.append(took)
            median = f"{statistics.median(times) * 1000:.1f} ms" if times else status
            print(f"{args.engine} {args.size} {name:12s} median {median}", flush=True)


if __name__ == "__main__":
    main()
