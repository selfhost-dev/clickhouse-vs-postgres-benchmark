#!/usr/bin/env bash
# Load one generated dataset into ClickHouse over its HTTP interface (curl only)
# and print the timings and sizes.
#   scripts/load_clickhouse.sh <data-dir>
# Connection: CH_HOST CH_PORT (8123) CH_USER CH_PASSWORD CH_DATABASE CH_SECURE (0/1)
# Use CH_SECURE=1 (and the HTTPS port, usually 8443) whenever the server offers TLS.
set -euo pipefail
DIR=${1:?data dir}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCHEME=http; if [ "${CH_SECURE:-0}" = "1" ]; then SCHEME=https; fi
if [ "$SCHEME" = http ]; then echo "warning: plaintext HTTP; the password and data travel unencrypted" >&2; fi
URL="$SCHEME://$CH_HOST:${CH_PORT:-8123}/?database=${CH_DATABASE:-default}"
# The user and password go to curl in a config file only this user can read,
# so they are not in the URL or in curl's command line (the process list).
CURLCFG=$(mktemp)
trap 'rm -f "$CURLCFG"' EXIT INT TERM HUP
chmod 600 "$CURLCFG"
python3 - "$CURLCFG" <<'PYCFG'
import os, sys
for k in ("CH_USER", "CH_PASSWORD"):
    if any(c in os.environ.get(k, "") for c in "\r\n"):
        raise SystemExit(f"{k} contains a line break")
esc = lambda v: v.replace("\\", "\\\\").replace('"', '\\"')
with open(sys.argv[1], "w") as f:
    f.write(f'header = "X-ClickHouse-User: {esc(os.environ.get("CH_USER", "default"))}"\n')
    f.write(f'header = "X-ClickHouse-Key: {esc(os.environ.get("CH_PASSWORD", ""))}"\n')
PYCFG
AUTH=(--config "$CURLCFG")
ch() { curl -sS --fail-with-body "${AUTH[@]}" "$URL" --data-binary "$1"; }
ch_insert() {
  local q; q=$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1")
  curl -sS --fail-with-body "${AUTH[@]}" "$URL&query=$q" --data-binary @-
}
now() { python3 -c 'import time;print(time.time())'; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }

version=$(ch 'SELECT version()')   # stops here (set -e) if the connection or password is wrong
echo "server: $version"
# The HTTP interface takes one statement per request: split the schema on ';'.
python3 - "$ROOT/schema/clickhouse/tables.sql" <<'PY' | while IFS= read -r -d '' stmt; do ch "$stmt" >/dev/null; done
import sys
sql = "\n".join(l for l in open(sys.argv[1]) if not l.strip().startswith("--"))
for s in sql.split(";"):
    if s.strip():
        sys.stdout.write(s.strip() + "\0")
PY

t=$(now)
gzip -dc "$DIR/users.csv.gz" | ch_insert "INSERT INTO users FORMAT CSV"
echo "load users: $(since "$t") s"

# One INSERT per 1,000,000-row file: large batches, as ClickHouse expects.
t=$(now)
for f in "$DIR"/events_*.csv.gz; do
  gzip -dc "$f" | ch_insert "INSERT INTO events FORMAT CSV"
done
echo "load events: $(since "$t") s"

t=$(now)
ch "INSERT INTO events_lwu SELECT * FROM events"
echo "copy to events_lwu (update test only): $(since "$t") s"

ch "
SELECT table,
       sum(rows) AS rows,
       formatReadableSize(sum(data_compressed_bytes))   AS on_disk,
       formatReadableSize(sum(data_uncompressed_bytes)) AS uncompressed,
       round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 1) AS ratio,
       count() AS active_parts
FROM system.parts
WHERE active AND database = currentDatabase() AND table IN ('events', 'events_lwu', 'users')
GROUP BY table ORDER BY table
FORMAT PrettyCompactMonoBlock"
