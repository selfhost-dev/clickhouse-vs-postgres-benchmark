# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2.0", "pyarrow>=17.0"]
# ///
"""Generate the product-analytics dataset: an `events` table and a `users` table.

The same seed gives the same rows on every machine. Load the same files into both
databases.

    uv run scripts/generate.py --rows 1000000 --out out/1m

Writes gzip CSV files (no header) of 1,000,000 events each, in time order:
    out/1m/events_0000.csv.gz ...   event_id,ts,user_id,event_type,country,device,duration_ms,revenue,properties
    out/1m/users.csv.gz              user_id,plan,country,created_at
"""
import argparse
import os
from datetime import datetime, timezone

import numpy as np
import pyarrow as pa
import pyarrow.csv as pacsv

SEED = 20261201
CHUNK = 1_000_000
END = int(datetime(2026, 12, 1, tzinfo=timezone.utc).timestamp())  # data ends here (exclusive)
DAYS = 90
START = END - DAYS * 86400

# 30 event types. Weights fall off like real product analytics: a few types make most rows.
EVENT_TYPES = [
    "page_view", "click", "scroll", "search", "add_to_cart", "remove_from_cart", "view_item",
    "login", "logout", "signup", "activate", "purchase", "share", "comment", "like",
    "follow", "unfollow", "upload", "download", "invite_sent", "invite_accepted",
    "settings_changed", "error", "notification_open", "email_open", "video_play",
    "video_complete", "subscription_start", "subscription_cancel", "refund",
]
EVENT_WEIGHTS = 1.0 / np.arange(1, len(EVENT_TYPES) + 1) ** 1.1
EVENT_WEIGHTS /= EVENT_WEIGHTS.sum()

COUNTRIES = ["US", "IN", "GB", "DE", "BR", "FR", "CA", "AU", "JP", "NL",
             "ES", "IT", "MX", "SG", "SE", "PL", "ID", "ZA", "KR", "AE"]
COUNTRY_WEIGHTS = 1.0 / np.arange(1, len(COUNTRIES) + 1) ** 0.9
COUNTRY_WEIGHTS /= COUNTRY_WEIGHTS.sum()

DEVICES = ["desktop", "mobile", "tablet", "tv"]
DEVICE_WEIGHTS = np.array([0.45, 0.45, 0.08, 0.02])

PLANS = ["free", "pro", "enterprise"]
PLAN_WEIGHTS = np.array([0.70, 0.25, 0.05])

PURCHASE = EVENT_TYPES.index("purchase")


def write_csv(table: pa.Table, path: str) -> None:
    opts = pacsv.WriteOptions(include_header=False, quoting_style="needed")
    with pa.CompressedOutputStream(path, "gzip") as out:
        pacsv.write_csv(table, out, write_options=opts)


def users(rng: np.random.Generator, n_users: int, out: str) -> None:
    created = rng.integers(START - 365 * 86400, END, n_users)
    table = pa.table({
        "user_id": pa.array(np.arange(1, n_users + 1, dtype=np.int64)),
        "plan": pa.array(np.array(PLANS)[rng.choice(len(PLANS), n_users, p=PLAN_WEIGHTS)]),
        "country": pa.array(np.array(COUNTRIES)[rng.choice(len(COUNTRIES), n_users, p=COUNTRY_WEIGHTS)]),
        "created_at": pa.array(created.astype("datetime64[s]")),
    })
    write_csv(table, os.path.join(out, "users.csv.gz"))


def events(rng: np.random.Generator, rows: int, n_users: int, out: str) -> None:
    # Some users are much more active than others (power-law activity).
    activity = rng.pareto(1.2, n_users) + 1.0
    user_p = activity / activity.sum()
    # Events arrive in time order: chunk k covers its own slice of the 90 days.
    n_chunks = (rows + CHUNK - 1) // CHUNK
    span = (END - START) / n_chunks
    event_names = np.array(EVENT_TYPES)
    for k in range(n_chunks):
        n = min(CHUNK, rows - k * CHUNK)
        lo = START + int(k * span)
        hi = START + int((k + 1) * span)
        ts = np.sort(rng.integers(lo, hi, n))
        etype = rng.choice(len(EVENT_TYPES), n, p=EVENT_WEIGHTS)
        revenue = np.round(rng.lognormal(3.5, 1.0, n), 2)
        revenue_mask = etype != PURCHASE  # mask = null: revenue only on purchases
        page = rng.integers(1, 500, n)
        ab = np.where(rng.random(n) < 0.5, "A", "B")
        properties = np.char.add(
            np.char.add(np.char.add('{"page":"/p/', page.astype(str)), '","ab":"'),
            np.char.add(ab, '"}'),
        )
        table = pa.table({
            "event_id": pa.array(np.arange(k * CHUNK + 1, k * CHUNK + n + 1, dtype=np.int64)),
            "ts": pa.array(ts.astype("datetime64[s]")),
            "user_id": pa.array(rng.choice(n_users, n, p=user_p).astype(np.int64) + 1),
            "event_type": pa.array(event_names[etype]),
            "country": pa.array(np.array(COUNTRIES)[rng.choice(len(COUNTRIES), n, p=COUNTRY_WEIGHTS)]),
            "device": pa.array(np.array(DEVICES)[rng.choice(len(DEVICES), n, p=DEVICE_WEIGHTS)]),
            "duration_ms": pa.array(rng.lognormal(6.0, 1.2, n).astype(np.int32)),
            "revenue": pa.array(revenue, mask=revenue_mask),
            "properties": pa.array(properties),
        })
        write_csv(table, os.path.join(out, f"events_{k:04d}.csv.gz"))
        print(f"chunk {k + 1}/{n_chunks}", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rows", type=int, required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    n_users = max(1, args.rows // 100)  # ~1% of the row count
    rng = np.random.default_rng(SEED)
    users(rng, n_users, args.out)
    events(rng, args.rows, n_users, args.out)


if __name__ == "__main__":
    main()
