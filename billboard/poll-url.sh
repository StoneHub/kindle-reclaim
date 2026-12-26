#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/common.sh"

URL="${BILLBOARD_URL:-${1:-}}"
SLEEP_PID=""

# Draw the first two times even if the card is unchanged: the Kindle's home
# screen can paint over the first one while KUAL is closing.
FORCED_DRAWS=2

acquire_lock() {
  if mkdir "$LOCK_DIR" 2>/dev/null; then
    return 0
  fi

  old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [ "$old_pid" != "$$" ] && is_poller "$old_pid"; then
    log "poller already running as pid $old_pid"
    exit 0
  fi

  rm -rf "$LOCK_DIR"
  mkdir "$LOCK_DIR"
}

find_wakealarm() {
  for path in \
    /sys/class/rtc/rtc0/wakealarm \
    /sys/class/rtc/rtc1/wakealarm \
    /sys/class/rtc/rtc2/wakealarm
  do
    if [ -w "$path" ]; then
      echo "$path"
      return 0
    fi
  done

  return 1
}

# Fails if the Kindle refused to suspend or woke at once.
suspend_for() {
  alarm="$(find_wakealarm)" || return 1
  echo 0 >"$alarm" || true
  echo "+$1" >"$alarm" || return 1
  suspended_at="$(date +%s)"
  echo mem >/sys/power/state || return 1
  [ "$(($(date +%s) - suspended_at))" -ge 10 ]
}

# Sleeping in the background lets a stop signal through straight away.
nap() {
  sleep "$1" &
  SLEEP_PID=$!
  wait "$SLEEP_PID" || true
  SLEEP_PID=""
}

sleep_or_suspend() {
  if [ "$USE_SUSPEND" = "1" ] && [ "$1" -ge 60 ]; then
    if suspend_for "$1"; then
      return 0
    fi
    log "could not suspend; staying awake until the next poll"
  fi

  nap "$1"
}

show_card() {
  force=0
  [ "$FORCED_DRAWS" -le 0 ] || force=1
  if FORCE_RENDER="$force" BILLBOARD_URL="$URL" "$SCRIPT_DIR/show-url.sh"; then
    FORCED_DRAWS=$((FORCED_DRAWS - force))
    return 0
  fi
  return 1
}

cleanup() {
  [ -z "$SLEEP_PID" ] || kill "$SLEEP_PID" 2>/dev/null || true
  lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1 || true
  rm -f "$PID_FILE"
  rm -rf "$LOCK_DIR"
}

[ -n "$URL" ] || {
  echo "usage: BILLBOARD_URL=<image-url> $0 [image-url]" >&2
  exit 2
}

mkdir -p "$STATE_DIR" "$LOG_DIR"
acquire_lock
trap cleanup EXIT
trap 'exit 0' INT TERM HUP
echo "$$" >"$PID_FILE"

lipc-set-prop com.lab126.powerd preventScreenSaver 1 >/dev/null 2>&1 || true
log "poller started for $URL (interval=${INTERVAL_SECONDS}s suspend=${USE_SUSPEND})"

while true; do
  if [ -f "$STOP_FLAG" ]; then
    log "stop flag found: $STOP_FLAG"
    exit 0
  fi

  # Wi-Fi takes a while to come back after a suspend, so keep trying for a
  # minute instead of waiting for the next poll.
  woke_at="$(date +%s)"
  until show_card; do
    if [ "$(($(date +%s) - woke_at))" -ge 60 ]; then
      log "gave up on $URL until the next poll"
      break
    fi
    nap 5
  done

  sleep_or_suspend "$INTERVAL_SECONDS"
done
