#!/usr/bin/env bash
# Run the whole benchmark on the client: for each size, load both databases,
# then run the query set on each. Postgres also runs queries 1-6 with jit = on
# at 10M and 100M rows (the JIT section).
#   scripts/run_all.sh [sizes...]     default: 1m 10m 100m
# Needs the connection variables of load_postgres.sh and load_clickhouse.sh,
# data made by generate.py in out/<size>, and PY pointing at a Python with the
# packages in run_queries.py (default: python3).
set -euo pipefail
cd "$(dirname "$0")/.."
PY=${PY:-python3}
SIZES=${*:-1m 10m 100m}
# results/ is published: it gets only the scripts' own output (stdout). Errors and
# warnings (stderr) can name hosts, so they go to logs/, which git ignores.
mkdir -p logs
for size in $SIZES; do
  mkdir -p "results/$size"
  part=""; [ "$size" = "100m" ] && part="--partitioned"
  echo "== $size: load Postgres"
  scripts/load_postgres.sh "out/$size" $part 2>>"logs/$size.log" | tee "results/$size/postgres_load.txt"
  echo "== $size: load ClickHouse"
  scripts/load_clickhouse.sh "out/$size" 2>>"logs/$size.log" | tee "results/$size/clickhouse_load.txt"
  echo "== $size: Postgres queries (server default jit)"
  $PY scripts/run_queries.py --engine pg --size "$size" 2>>"logs/$size.log" | tee "results/$size/postgres_queries.txt"
  if [ "$size" != "1m" ]; then
    echo "== $size: Postgres queries 1-6 with jit = on"
    $PY scripts/run_queries.py --engine pg --size "$size" --jit on --only q1,q2,q3,q4,q5,q6 \
      2>>"logs/$size.log" | tee "results/$size/postgres_queries_jit_on.txt"
  fi
  echo "== $size: ClickHouse queries"
  $PY scripts/run_queries.py --engine ch --size "$size" 2>>"logs/$size.log" | tee "results/$size/clickhouse_queries.txt"
done
echo "ALL DONE"
