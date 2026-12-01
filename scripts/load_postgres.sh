#!/usr/bin/env bash
# Load one generated dataset into Postgres, build the indexes and the rollup,
# and print the timings and sizes.
#   scripts/load_postgres.sh <data-dir> [--partitioned]
# Connection: PGHOST PGPORT PGUSER PGDATABASE PGSSLMODE; the password only in ~/.pgpass
# (mode 600) or the file PGPASSFILE names. Set PGSSLMODE=require when the server offers TLS.
set -euo pipefail
DIR=${1:?data dir}
PART=${2:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
psql_() { psql -X --no-password -v ON_ERROR_STOP=1 -q "$@"; }
now() { python3 -c 'import time;print(time.time())'; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }

version=$(psql_ -At -c 'SHOW server_version')   # stops here (set -e) if the connection fails
echo "server: $version"
if [ "$PART" = "--partitioned" ]; then
  psql_ -f "$ROOT/schema/postgres/tables_partitioned.sql"
else
  psql_ -f "$ROOT/schema/postgres/tables.sql"
fi

t=$(now)
gzip -dc "$DIR/users.csv.gz" | psql_ -c "\copy users FROM STDIN WITH (FORMAT csv)"
echo "load users: $(since "$t") s"

t=$(now)
for f in "$DIR"/events_*.csv.gz; do
  gzip -dc "$f" | psql_ -c "SET timezone='UTC'" -c "\copy events FROM STDIN WITH (FORMAT csv)"
done
echo "load events: $(since "$t") s"

t=$(now); psql_ -f "$ROOT/schema/postgres/indexes.sql"; echo "indexes + vacuum analyze: $(since "$t") s"
t=$(now); psql_ -f "$ROOT/schema/postgres/rollup.sql";  echo "rollup create: $(since "$t") s"
t=$(now); psql_ -c "REFRESH MATERIALIZED VIEW daily_rollup"; echo "rollup refresh: $(since "$t") s"

psql_ -c "
SELECT 'events table (no indexes)' AS what, pg_size_pretty(sum(pg_table_size(c.oid))) AS size
FROM pg_class c WHERE c.relname ~ '^events(_\d{4}_\d{2})?$' AND c.relkind IN ('r','p')
UNION ALL
SELECT 'events indexes', pg_size_pretty(sum(pg_indexes_size(c.oid)))
FROM pg_class c WHERE c.relname ~ '^events(_\d{4}_\d{2})?$' AND c.relkind IN ('r','p')
UNION ALL
SELECT 'users (with index)', pg_size_pretty(pg_total_relation_size('users'))
UNION ALL
SELECT 'daily_rollup', pg_size_pretty(pg_total_relation_size('daily_rollup'))
UNION ALL
SELECT 'events rows', (SELECT count(*) FROM events)::text;"
