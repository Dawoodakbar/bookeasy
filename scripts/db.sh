#!/bin/bash
# Local development database. Needs no admin rights; data lives in backend/.pgdata.
set -euo pipefail
export LC_ALL=en_US.UTF-8 # PostgreSQL on macOS will not start without a locale
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${PG_BIN:-/opt/homebrew/opt/postgresql@18/bin}"
DATA="$ROOT/backend/.pgdata"
PORT="${PGPORT:-5433}"
URL="postgres://bookeasy@127.0.0.1:$PORT/bookeasy"

start() {
  [ -f "$DATA/PG_VERSION" ] || "$BIN/initdb" -D "$DATA" -U bookeasy -A trust -E UTF8 >/dev/null
  "$BIN/pg_ctl" -D "$DATA" status >/dev/null 2>&1 || "$BIN/pg_ctl" -D "$DATA" -w -t 30 -l "$DATA/server.log" \
    -o "-p $PORT -c listen_addresses=127.0.0.1 -c unix_socket_directories=''" start >/dev/null
  if ! "$BIN/psql" "$URL" -c 'SELECT 1' >/dev/null 2>&1; then
    "$BIN/createdb" -h 127.0.0.1 -p "$PORT" -U bookeasy bookeasy
  fi
  if [ -d "$ROOT/backend/node_modules" ]; then
    (cd "$ROOT/backend" && DATABASE_URL="$URL" npm run --silent migrate)
  else
    echo "Tables not set up yet. Run 'npm install' in backend/, then this command again."
  fi
  echo "Database ready: $URL"
}
stop() { "$BIN/pg_ctl" -D "$DATA" -m fast stop >/dev/null && echo "Database stopped"; }

case "${1:-}" in
  start) start ;;
  stop) stop ;;
  test) "$BIN/psql" "$URL" -q -v ON_ERROR_STOP=1 -f "$ROOT/backend/db/tests/no_overlap.sql" ;;
  reset) # Erases all local development data.
    "$BIN/psql" "$URL" -q -v ON_ERROR_STOP=1 -c 'DROP SCHEMA public CASCADE; CREATE SCHEMA public;'
    start ;;
  *) echo "Usage: scripts/db.sh start|stop|test|reset"; exit 1 ;;
esac
