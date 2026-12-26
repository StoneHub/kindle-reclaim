#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/common.sh"

mkdir -p "$STATE_DIR" "$LOG_DIR"
touch "$STOP_FLAG"

for pid in $(poller_pids); do
  kill "$pid" 2>/dev/null || true
done

i=0
while [ "$i" -lt 10 ] && [ -n "$(poller_pids)" ]; do
  sleep 1
  i=$((i + 1))
done

for pid in $(poller_pids); do
  kill -9 "$pid" 2>/dev/null || true
done

lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1 || true
rm -f "$PID_FILE"
rm -rf "$LOCK_DIR"
rm -f "$STOP_FLAG"

echo "stopped"
