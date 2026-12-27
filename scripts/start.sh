#!/bin/bash
# Starts BookEasy on this computer: database, backend and app. Press Ctrl+C to stop.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

in_use() { lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; }
if in_use 3100 && in_use 8080; then
  echo "BookEasy already seems to be running. Open http://localhost:8080"
  exit 0
fi
for part in "3100 backend" "8080 app"; do
  if in_use "${part% *}"; then
    echo "Only one half of BookEasy can start: port ${part% *} (the ${part#* }) is already in use."
    echo "Stop the other window or Claude session that runs it, then try again."
    exit 1
  fi
done
[ -d "$ROOT/backend/node_modules" ] || { echo "First run 'npm install' in backend/."; exit 1; }
[ -f "$ROOT/backend/.env" ] || { echo "First create backend/.env, as explained in README.md."; exit 1; }
[ -f "$ROOT/app/build/web/index.html" ] || { echo "First run 'flutter build web' in app/."; exit 1; }

"$ROOT/scripts/db.sh" start
(cd "$ROOT/backend" && npm run --silent build)

cd "$ROOT/backend"
node dist/server.js &
BACKEND=$!
python3 "$ROOT/scripts/serve_app.py" >/dev/null 2>&1 &
APP=$!
trap 'kill $BACKEND $APP 2>/dev/null; echo; echo "BookEasy stopped."' EXIT
trap 'exit 0' INT TERM

echo "Open http://localhost:8080   (Ctrl+C stops BookEasy)"
while kill -0 $BACKEND 2>/dev/null && kill -0 $APP 2>/dev/null; do sleep 1; done
echo "BookEasy stopped unexpectedly. The reason is above."
exit 1
