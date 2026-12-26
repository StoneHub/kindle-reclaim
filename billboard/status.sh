#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/common.sh"

pids="$(cat "$PID_FILE" 2>/dev/null || true)"
is_poller "$pids" || pids="$(poller_pids | tr '\n' ' ')"
if [ -n "$pids" ]; then
  echo "state=running"
else
  echo "state=stopped"
fi

echo "pid=${pids% }"
echo "url=$BILLBOARD_URL"
echo "interval=$INTERVAL_SECONDS"
echo "suspend=$USE_SUSPEND"
echo "render_on_change=$RENDER_ON_CHANGE"
echo "log=$LOG_FILE"
echo "last_result=$(cat "$LAST_RESULT_FILE" 2>/dev/null || true)"
echo "last_success=$(cat "$LAST_SUCCESS_FILE" 2>/dev/null || true)"
