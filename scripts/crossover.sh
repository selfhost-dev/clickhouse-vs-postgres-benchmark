#!/usr/bin/env bash
# Postgres only: queries 1-6 at extra sizes between 1M and 10M rows, to find where each passes 1 second.
#   scripts/crossover.sh 2m:2000000 3m:3000000 5m:5000000
# Replaces whatever is loaded in Postgres. Writes data/checks.csv and results/<size>/.
set -euo pipefail
cd "$(dirname "$0")/.."
PY=${PY:-python3}
for item in "$@"; do
  size=${item%%:*}; rows=${item##*:}
  [ -d "out/$size" ] || $PY scripts/generate.py --rows "$rows" --out "out/$size" > /dev/null
  mkdir -p "results/$size"
  mkdir -p logs
  scripts/load_postgres.sh "out/$size" > "results/$size/postgres_load.txt" 2>>"logs/$size.log"
  $PY scripts/run_queries.py --engine pg --size "$size" --only q1,q2,q3,q4,q5,q6 \
      --note "crossover size" --out data/checks.csv | tee "results/$size/postgres_queries.txt"
done
echo CROSSOVER_DONE
