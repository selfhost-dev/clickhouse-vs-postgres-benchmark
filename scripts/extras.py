"""Extra measurements for "Where Postgres still wins". Run after a full load.

    python scripts/extras.py --size 10m

1. ClickHouse mutations: what system.mutations shows for the q8a updates.
2. Lightweight updates: the patch parts system.parts shows on events_lwu.
3. Inserts: 1,000 rows sent one INSERT at a time, and the same 1,000 rows in one
   INSERT, in both databases. For ClickHouse, the active parts after each.
4. uniq accuracy: uniq vs uniqExact for each day of query 2.

Writes results/<size>/extras.txt. Same connection variables as run_queries.py.
"""
import argparse
import os
import time
from pathlib import Path

import clickhouse_connect
import psycopg

ROOT = Path(__file__).resolve().parent.parent
N = 1000
ROW = (
    "{id}, '2026-11-30 12:00:00', 1000, 'page_view', 'US', 'desktop', 100, NULL,"
    " '{{\"page\":\"/p/1\",\"ab\":\"A\"}}'"
)


def ch_client():
    return clickhouse_connect.get_client(
        host=os.environ["CH_HOST"], port=int(os.environ.get("CH_PORT", "8123")),
        username=os.environ.get("CH_USER", "default"), password=os.environ.get("CH_PASSWORD", ""),
        database=os.environ.get("CH_DATABASE", "default"),
        secure=os.environ.get("CH_SECURE", "0") == "1")


def table(rows, header) -> str:
    lines = [" | ".join(header)] + [" | ".join(str(c) for c in r) for r in rows]
    return "\n".join(lines)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", required=True)
    args = ap.parse_args()
    ch = ch_client()
    out = []

    # 1. Mutations
    r = ch.query(
        "SELECT mutation_id, command, create_time, is_done, parts_to_do, latest_fail_reason "
        "FROM system.mutations WHERE database = currentDatabase() AND table = 'events' "
        "ORDER BY create_time DESC LIMIT 6")
    out.append("## system.mutations (events, latest 6)\n" + table(r.result_rows, r.column_names))

    # 2. Patch parts from lightweight updates
    r = ch.query(
        "SELECT partition_id, name, rows, active FROM system.parts "
        "WHERE database = currentDatabase() AND table = 'events_lwu' AND partition_id LIKE 'patch-%' "
        "ORDER BY modification_time DESC LIMIT 10")
    out.append("## patch parts on events_lwu\n" + table(r.result_rows, r.column_names))

    # 3. Inserts, ClickHouse
    ch.command("DROP TABLE IF EXISTS insert_test")
    ch.command("CREATE TABLE insert_test AS events ENGINE = MergeTree "
               "PARTITION BY toYYYYMM(ts) ORDER BY (event_type, ts)")
    parts_sql = ("SELECT count() FROM system.parts WHERE database = currentDatabase() "
                 "AND table = 'insert_test' AND active")
    peak = 0
    elapsed = 0.0
    for i in range(N):
        t0 = time.perf_counter()
        ch.command(f"INSERT INTO insert_test VALUES ({ROW.format(id=900_000_000 + i)})")
        elapsed += time.perf_counter() - t0
        if i % 50 == 49:  # sample outside the timed part: background merges shrink it again
            peak = max(peak, ch.query(parts_sql).result_rows[0][0])
    single = elapsed
    parts_single = f"{ch.query(parts_sql).result_rows[0][0]} (peak while inserting: {peak})"
    ch.command("TRUNCATE TABLE insert_test")
    values = ", ".join(f"({ROW.format(id=900_000_000 + i)})" for i in range(N))
    t0 = time.perf_counter()
    ch.command(f"INSERT INTO insert_test VALUES {values}")
    batch = time.perf_counter() - t0
    parts_batch = ch.query(parts_sql).result_rows[0][0]
    ch.command("DROP TABLE insert_test")
    out.append(
        f"## ClickHouse inserts, {N} rows (separate table)\n"
        f"one row per INSERT: {single:.2f} s, active parts right after: {parts_single}\n"
        f"one INSERT of {N} rows: {batch:.3f} s, active parts right after: {parts_batch}")

    # 3. Inserts, Postgres (same rows, then removed)
    with psycopg.connect(autocommit=True) as pg, pg.cursor() as cur:
        cur.execute("SET timezone = 'UTC'")
        t0 = time.perf_counter()
        for i in range(N):
            cur.execute(f"INSERT INTO events VALUES ({ROW.format(id=900_000_000 + i)})")
        single_pg = time.perf_counter() - t0
        cur.execute("DELETE FROM events WHERE event_id >= 900000000")
        t0 = time.perf_counter()
        cur.execute(f"INSERT INTO events VALUES {values}")
        batch_pg = time.perf_counter() - t0
        cur.execute("DELETE FROM events WHERE event_id >= 900000000")
    out.append(
        f"## Postgres inserts, {N} rows (into events, then deleted)\n"
        f"one row per INSERT (autocommit): {single_pg:.2f} s\n"
        f"one INSERT of {N} rows: {batch_pg:.3f} s")

    # 4. uniq accuracy
    r = ch.query(
        "SELECT toStartOfDay(ts) AS day, uniqExact(user_id) AS exact, uniq(user_id) AS approx, "
        "round(100 * (approx - exact) / exact, 3) AS error_pct FROM events "
        "WHERE ts >= toDateTime('2026-11-01 00:00:00', 'UTC') AND ts < toDateTime('2026-12-01 00:00:00', 'UTC') "
        "GROUP BY day ORDER BY day")
    errs = [abs(row[3]) for row in r.result_rows]
    out.append(
        "## uniq vs uniqExact, daily active users, last 30 days\n"
        f"max |error| {max(errs):.3f}%, mean |error| {sum(errs) / len(errs):.3f}%\n"
        + table(r.result_rows, r.column_names))

    path = ROOT / "results" / args.size / "extras.txt"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n\n".join(out) + "\n")
    print(path.read_text())


if __name__ == "__main__":
    main()
