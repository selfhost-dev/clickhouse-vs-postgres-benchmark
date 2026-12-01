# ClickHouse vs Postgres benchmark

The data generator, schemas, queries, scripts and raw results behind the Selfhost.dev post
**"ClickHouse vs Postgres: Where Postgres Stops Being Enough, Measured at 1M, 10M and 100M Rows"**
(link: `<post-url>`).

Tested on 1 December 2026 with PostgreSQL 19.0 and ClickHouse 26.8.51.4, both managed by
Selfhost.dev, on AWS ap-south-1 (Mumbai).

## What was measured

- Eight dashboard and app queries, in both SQL dialects, at 1, 10 and 100 million rows
- Load time, size on disk and compression for each database
- Postgres 19 with `jit = off` (its default) and `jit = on`, at 10M and 100M rows
- A single-row update in both, and both kinds of ClickHouse update (mutation and lightweight `UPDATE`)
- 1,000 single-row inserts against one 1,000-row insert, in both
- How far ClickHouse's approximate `uniq` is from the exact count

## Setup

| Part | What we used |
|---|---|
| Postgres | Selfhost.dev managed PostgreSQL 19.0, m7i.large (2 vCPU, 8 GB), 100 GB gp3, ap-south-1b |
| ClickHouse | Selfhost.dev managed ClickHouse 26.8.51.4, m7i.large (2 vCPU, 8 GB), 100 GB gp3, `local` storage mode (data on the instance's disk, not S3), ap-south-1a |
| Client | c7i.xlarge (4 vCPU, 8 GB), Ubuntu 24.04, ap-south-1a |
| Postgres settings | Console defaults, except `work_mem` 64 MB (set in the console). `shared_buffers` 2 GB, `effective_cache_size` 6 GB, `max_parallel_workers_per_gather` 2, `random_page_cost` 1.1, `jit` off |
| ClickHouse settings | Defaults. The runner sets `max_execution_time = 60` and `use_query_cache = 0` |

The client is in the same zone as ClickHouse and in a different zone from Postgres.
Query `q0_ping` (`SELECT 1`) measures the round trip to each; subtract it from the fast queries.

## Data

`scripts/generate.py` (seed `20261201`) writes a product-analytics `events` table and a
`users` table as gzip CSV:

- `events`: `event_id`, `ts` (90 days, 2026-09-02 to 2026-11-30 UTC, in time order),
  `user_id` (about 1% of the row count as distinct users, power-law activity),
  `event_type` (30 values, skewed), `country` (20, skewed), `device` (4), `duration_ms`,
  `revenue` (only on `purchase` events, otherwise null) and a small `properties` JSON column
- `users`: `user_id`, `plan` (free / pro / enterprise), `country`, `created_at`

The same files are loaded into both databases.

## Tables

**Postgres** (`schema/postgres/`): plain tables at 1M and 10M rows; `events` partitioned by
month on `ts` at 100M rows. After the load: B-tree on `event_id`, B-tree on `(user_id, ts DESC)`,
BRIN on `ts`, then `VACUUM (ANALYZE)`. One materialized view, `daily_rollup` (events and
distinct users per day and event type).

**ClickHouse** (`schema/clickhouse/tables.sql`): MergeTree, `PARTITION BY toYYYYMM(ts)`,
`ORDER BY (event_type, ts)`, `LowCardinality` on the low-cardinality strings, a `bloom_filter`
skip index on `user_id`, `JSON` for `properties`. Inserted in batches of 1,000,000 rows.
`events_lwu` is a copy with `enable_block_number_column = 1` and
`enable_block_offset_column = 1`, used only by the lightweight update test.

## Queries

`queries/postgres/` and `queries/clickhouse/` hold the same questions. "Now" is fixed at
2026-12-01 00:00 UTC, the end of the data.

| Query | What it answers |
|---|---|
| q0_ping | Network round trip (`SELECT 1`) |
| q1 | Events per day, last 30 days (Postgres also reads it from the rollup: `q1_rollup`) |
| q2 | Daily active users, last 30 days, exact (`count(DISTINCT)` / `uniqExact`); `q2_uniq` is the approximate `uniq` |
| q3 | Top 10 event types, last 7 days |
| q4 | p95 `duration_ms` by country, last 30 days, exact (`percentile_cont` / `quantileExactInclusive`); `q4_quantile` is the approximate `quantile` |
| q5 | Funnel signup → activate → purchase, 30-day window (CTEs / `windowFunnel`) |
| q6 | Revenue per day and plan, joined to `users` |
| q7 | One user's last 50 events |
| q8 | Update one event's `device` (Postgres `UPDATE`; ClickHouse `q8a` mutation, `q8b` lightweight `UPDATE`) |
| q9_json | Events per A/B group, read from the JSON column |

Query 8 updates `device`, not `event_type`: ClickHouse refuses to update a column in the
sorting key (`Code: 420, CANNOT_UPDATE_COLUMN`).

Queries 1–7 and 9 return the same answers in both databases (checked on the 2M-row test set).

## Running it

On the client, with Python 3.11+ and the packages in `scripts/run_queries.py`
(`numpy`, `pyarrow`, `psycopg[binary]`, `clickhouse-connect`), `psql` and `curl`:

Put the connection settings in a file that only you can read (`chmod 600 ~/bench.env`),
not in your shell, so the password stays out of your shell history. The Postgres password
goes in `~/.pgpass` (`chmod 600`). With TLS (use this when your servers offer it):

```sh
# ~/bench.env
PGHOST=…  PGPORT=5432  PGUSER=…  PGDATABASE=…  PGSSLMODE=verify-full
CH_HOST=…  CH_PORT=8443  CH_SECURE=1  CH_USER=…  CH_PASSWORD=…
```

Without TLS (what our test servers offered; see below):

```sh
# ~/bench.env
PGHOST=…  PGPORT=5432  PGUSER=…  PGDATABASE=…  PGSSLMODE=disable
CH_HOST=…  CH_PORT=8123  CH_SECURE=0  CH_USER=…  CH_PASSWORD=…
```

Then:

```sh
set -a; . ~/bench.env; set +a
python scripts/generate.py --rows 10000000 --out out/10m
scripts/run_all.sh 10m          # load both, run every query (1 + 5 runs each)
python scripts/extras.py --size 10m
```

**Encrypt the connections when your servers allow it.** `PGSSLMODE=verify-full` also checks the
server's certificate (put its CA in `~/.postgresql/root.crt`); `require` only encrypts. For
ClickHouse, `CH_SECURE=1` uses HTTPS and checks the certificate. Without TLS, the password and
the data travel unencrypted, and the scripts print a warning. Our test used plaintext
connections: the Postgres server had `ssl = off`, and the ClickHouse server offered only HTTP on
port 8123. Only the client's IP address could reach the two databases, and all three machines
were in the same AWS region.

Each query runs once (run 0, the first run after the load) and then 5 more times. The results
use the median of runs 1–5. A query that runs longer than 60 seconds is stopped and recorded
as `timeout`. **Use databases nobody else uses**: the scripts drop and recreate the tables.

## Extra checks (`data/checks.csv`)

Separate runs after the main ones, all on Postgres, each marked in the `note` column. They do
not replace any number in `data/raw_numbers.csv`.

| `note` | What was tested |
|---|---|
| `eager_aggregate=on` / `eager_aggregate=off` | Query 6 at 100M rows with Postgres 19's `enable_eager_aggregate` on and off; the plans are in `results/100m/q6_explain_eager_*.txt` |
| `no BRIN on ts` | Queries 1–6 at 100M rows with the BRIN index on `ts` removed for this run only; it was made again right after. The main runs had it |
| `m7i.2xlarge, 2 workers per gather` / `m7i.2xlarge, 8 workers per gather` | Queries 1–6 at 100M rows after resizing Postgres to m7i.2xlarge (8 vCPU, 32 GB): first with the settings as they were, then with `max_parallel_workers_per_gather` = 8. This is why those rows are 2–31 times faster than the main 100M rows |
| `crossover size` | Queries 1–6 at 2M, 3M and 5M rows, Postgres only (`results/2m`, `results/3m`, `results/5m`), after Postgres was resized back to m7i.large, to find the size where each query passes 1 second |

## Layout

```
scripts/   generate.py, load_postgres.sh, load_clickhouse.sh, run_queries.py, run_all.sh, extras.py
schema/    table, index and rollup definitions for both databases
queries/   the query set, one file per query, per database
data/      raw_numbers.csv: every run of the main matrix, one row each; checks.csv: the extra checks
results/   load output, query medians and extras, per size (stdout only; errors go to logs/, not committed)
```

## License

MIT
