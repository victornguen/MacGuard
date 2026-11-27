#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
APP="dist/MacGuard.app/Contents/MacOS/MacGuard"
[[ -x "$APP" ]]

TMP="$(mktemp -d /tmp/macguard-integration.XXXXXX)"
APP_PID=''
CLIENT_PID=''
LISTENER_PID=''
HISTORY=''
STAGE=startup
cleanup() {
    status=$?
    if [[ "$status" -ne 0 ]]; then
        printf 'integration failed during %s (exit %s)\n' "$STAGE" "$status" >&2
        [[ -z "$HISTORY" || ! -f "$HISTORY" ]] || grep -F 'nc' "$HISTORY" | tail -n 20 >&2
        cat "$TMP/app.log" "$TMP/listener.log" "$TMP/client.log" >&2 2>/dev/null || true
    fi
    [[ -z "$CLIENT_PID" ]] || kill "$CLIENT_PID" 2>/dev/null || true
    [[ -z "$LISTENER_PID" ]] || kill "$LISTENER_PID" 2>/dev/null || true
    [[ -z "$APP_PID" ]] || kill "$APP_PID" 2>/dev/null || true
    if [[ "$status" -ne 0 ]]; then
        printf 'preserved test directory: %s\n' "$TMP" >&2
    else
        rm -rf "$TMP"
    fi
}
trap cleanup EXIT

PORT=$((55000 + $$ % 5000))
while lsof -nP -iTCP:"$PORT" >/dev/null 2>&1; do
    PORT=$((PORT + 1))
done

/usr/bin/env MACGUARD_HISTORY_DIR="$TMP/history" "$APP" > "$TMP/app.log" 2>&1 &
APP_PID=$!
sleep 3
kill -0 "$APP_PID"

( exec /usr/bin/nc -l 127.0.0.1 "$PORT" < <(sleep 30) ) > "$TMP/listener.log" 2>&1 &
LISTENER_PID=$!
sleep 1
( exec /usr/bin/nc 127.0.0.1 "$PORT" < <(sleep 20) ) > "$TMP/client.log" 2>&1 &
CLIENT_PID=$!
HISTORY="$TMP/history/connections.jsonl"
STAGE=open-event

has_event() {
    /usr/bin/awk \
        -v kind="\"$1\"" \
        -v port="\"port\":$PORT" \
        'index($0, kind) && index($0, "\"processName\":\"nc\"") && index($0, port) { found=1 }
         END { exit found ? 0 : 1 }' \
        "$HISTORY"
}

found_open=0
for _ in {1..30}; do
    if [[ -f "$HISTORY" ]] && has_event opened; then
        found_open=1
        break
    fi
    sleep 1
done
[[ "$found_open" -eq 1 ]] || { cat "$TMP/app.log" >&2; exit 1; }
grep -F '\/usr\/bin\/nc' "$HISTORY" >/dev/null

STAGE=close-event
kill "$CLIENT_PID" 2>/dev/null || true
CLIENT_PID=''
wait "$LISTENER_PID" 2>/dev/null || true
LISTENER_PID=''

found_close=0
for _ in {1..30}; do
    if has_event closed; then
        found_close=1
        break
    fi
    sleep 1
done
[[ "$found_close" -eq 1 ]] || { cat "$TMP/app.log" >&2; exit 1; }

STAGE=permissions
[[ "$(stat -f '%Lp' "$TMP/history")" == 700 ]]
[[ "$(stat -f '%Lp' "$HISTORY")" == 600 ]]
STAGE=restart
old_app="$APP_PID"
kill "$old_app"
wait "$old_app" 2>/dev/null || true
APP_PID=''

/usr/bin/env MACGUARD_HISTORY_DIR="$TMP/history" "$APP" > "$TMP/app-restarted.log" 2>&1 &
APP_PID=$!
sleep 3
kill -0 "$APP_PID"
has_event closed

printf 'local connection integration passed\n'
