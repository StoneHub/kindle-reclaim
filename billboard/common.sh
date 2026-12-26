# Shared by the billboard scripts. The caller sets SCRIPT_DIR, then sources this.
# Every value has a default here, so a config.env from an older version still works.

CONFIG_FILE="${CONFIG_FILE:-$SCRIPT_DIR/config.env}"
if [ -f "$CONFIG_FILE" ]; then
  . "$CONFIG_FILE"
fi

: "${BILLBOARD_URL:=}"
: "${INTERVAL_SECONDS:=300}"
: "${USE_SUSPEND:=1}"
: "${FETCH_TIMEOUT_SECONDS:=30}"
: "${FETCH_RETRIES:=2}"
: "${RENDER_ON_CHANGE:=1}"
: "${STATE_DIR:=$SCRIPT_DIR/state}"
: "${LOG_DIR:=$SCRIPT_DIR/logs}"
: "${STOP_FLAG:=$STATE_DIR/stop.flag}"
: "${PID_FILE:=$STATE_DIR/poller.pid}"
: "${LOCK_DIR:=$STATE_DIR/poller.lock}"
: "${LOG_FILE:=$LOG_DIR/poller.log}"
: "${LAST_RESULT_FILE:=$STATE_DIR/last_result}"
: "${LAST_SUCCESS_FILE:=$STATE_DIR/last_success}"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

# True only if the pid is a poller: after a reboot the saved pid can belong to
# some other program.
is_poller() {
  [ -n "${1:-}" ] || return 1
  if [ -d /proc/self ]; then
    script="$({ tr '\0' '\n' <"/proc/$1/cmdline"; } 2>/dev/null | sed -n 2p)"
  else
    script="$(ps -o args= -p "$1" 2>/dev/null | awk '{print $2}')"
  fi
  case "$script" in
    poll-url.sh|*/poll-url.sh) return 0 ;;
  esac
  return 1
}

# Every running poller, including one that left no pid file, and any subshells.
poller_pids() {
  if [ -d /proc/self ]; then
    for dir in /proc/[0-9]*; do
      if is_poller "${dir#/proc/}"; then
        echo "${dir#/proc/}"
      fi
    done
  else
    pgrep -f "$SCRIPT_DIR/poll-url.sh" || true
  fi
}
