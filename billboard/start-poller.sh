#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
CONFIG_FILE="${CONFIG_FILE:-$SCRIPT_DIR/config.env}"
[ -f "$CONFIG_FILE" ] || cp "$SCRIPT_DIR/config.env.example" "$CONFIG_FILE"
. "$SCRIPT_DIR/common.sh"

mkdir -p "$STATE_DIR" "$LOG_DIR"
rm -f "$STOP_FLAG"

running="$(poller_pids)"
if [ -n "$running" ]; then
  # shellcheck disable=SC2086
  echo "already running:" $running
  exit 0
fi
rm -f "$PID_FILE"

if [ -f "$LOG_FILE" ]; then
  log_size="$(wc -c <"$LOG_FILE" 2>/dev/null || echo 0)"
  if [ "$log_size" -gt 262144 ]; then
    mv "$LOG_FILE" "$LOG_FILE.1"
  fi
fi

nohup env CONFIG_FILE="$CONFIG_FILE" "$SCRIPT_DIR/poll-url.sh" >>"$LOG_FILE" 2>&1 &

i=0
while [ "$i" -lt 5 ]; do
  sleep 1
  new_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if is_poller "$new_pid"; then
    echo "started: $new_pid"
    exit 0
  fi
  i=$((i + 1))
done

echo "failed to start poller" >&2
tail -n 20 "$LOG_FILE" 2>/dev/null || true
exit 1
