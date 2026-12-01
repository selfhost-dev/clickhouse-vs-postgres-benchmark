#!/usr/bin/env bash
# Extra Postgres checks at 100M rows, run after run_all.sh 100m (the data must still be loaded).
#   1. Eager aggregation (Postgres 19): query 6 with enable_eager_aggregate on and off, plus EXPLAIN ANALYZE.
#   2. BRIN: queries 1-6 without the BRIN index on ts, then the index is made again.
# Writes data/checks.csv and results/100m/q6_explain_eager_*.txt
set -euo pipefail
cd "$(dirname "$0")/.."
PY=${PY:-python3}
OUT=data/checks.csv
mkdir -p results/100m

for v in on off; do
  $PY scripts/run_queries.py --engine pg --size 100m --only q6 --pg-set enable_eager_aggregate=$v \
      --note "eager_aggregate=$v" --out $OUT
  { echo "SET enable_eager_aggregate = $v;"; echo "SET timezone = 'UTC';"
    echo "EXPLAIN (ANALYZE, BUFFERS)"; grep -v '^--' queries/postgres/q6.sql; } \
    | psql -X -v ON_ERROR_STOP=1 > "results/100m/q6_explain_eager_$v.txt"
done

psql -X -v ON_ERROR_STOP=1 -c "DROP INDEX events_ts_brin"
$PY scripts/run_queries.py --engine pg --size 100m --only q1,q2,q3,q4,q5,q6 --note "no BRIN on ts" --out $OUT
t=$(python3 -c 'import time;print(time.time())')
psql -X -v ON_ERROR_STOP=1 -c "CREATE INDEX events_ts_brin ON events USING brin (ts)" -c "ANALYZE events"
echo "BRIN index made again in $(python3 -c "import time;print(round(time.time()-$t,1))") s"
echo CHECKS_100M_DONE
