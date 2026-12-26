#!/bin/sh
# Fetch the card and draw it. FORCE_RENDER=1 draws it even if it hasn't changed.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/common.sh"

URL="${1:-$BILLBOARD_URL}"
TMP_DIR="${TMPDIR:-/tmp}/kindle-billboard"
NEW_FILE="$TMP_DIR/new.$$.img"
CACHE_FILE="$TMP_DIR/current.img" # the card last drawn on the screen

record_result() {
  printf '%s at %s\n' "$1" "$(date '+%Y-%m-%d %H:%M:%S')" >"$LAST_RESULT_FILE"
}

fetch_image() {
  if command -v curl >/dev/null 2>&1; then
    curl \
      -fsSL \
      --connect-timeout "$FETCH_TIMEOUT_SECONDS" \
      --max-time "$FETCH_TIMEOUT_SECONDS" \
      --retry "$FETCH_RETRIES" \
      --retry-delay 2 \
      "$URL" \
      -o "$NEW_FILE"
    return
  fi

  if command -v wget >/dev/null 2>&1; then
    wget \
      -q \
      -T "$FETCH_TIMEOUT_SECONDS" \
      -t "$FETCH_RETRIES" \
      -O "$NEW_FILE" \
      "$URL"
    return
  fi

  echo "no supported fetcher found (curl/wget)" >&2
  return 1
}

render_image() {
  if command -v fbink >/dev/null 2>&1; then
    if fbink -q -f -g "file=$NEW_FILE,w=-1,h=-1,dither"; then
      return 0
    fi
    echo "fbink could not draw the card" >&2
  fi

  if [ -x /usr/sbin/eips ]; then
    /usr/sbin/eips -f -g "$NEW_FILE"
    return
  fi

  echo "no renderer worked (fbink/eips)" >&2
  return 1
}

files_match() {
  left="$1"
  right="$2"

  if [ ! -f "$left" ] || [ ! -f "$right" ]; then
    return 1
  fi

  if command -v cmp >/dev/null 2>&1; then
    cmp -s "$left" "$right"
    return
  fi

  if command -v cksum >/dev/null 2>&1; then
    [ "$(cksum <"$left")" = "$(cksum <"$right")" ]
    return
  fi

  return 1
}

[ -n "$URL" ] || {
  echo "usage: $0 <image-url>" >&2
  exit 2
}

case "$URL" in
  *.pdf|*.PDF)
    echo "PDF input is not rendered on-device; convert to PNG/JPEG server-side first." >&2
    exit 3
    ;;
esac

mkdir -p "$TMP_DIR" "$STATE_DIR"
trap 'rm -f "$NEW_FILE"' EXIT
lipc-set-prop com.lab126.powerd preventScreenSaver 1 >/dev/null 2>&1 || true

if ! fetch_image; then
  record_result "fetch failed"
  exit 4
fi

if [ "${FORCE_RENDER:-0}" != 1 ] && [ "$RENDER_ON_CHANGE" = 1 ] &&
  files_match "$NEW_FILE" "$CACHE_FILE"
then
  record_result "unchanged"
  exit 0
fi

if ! render_image; then
  # Forget the last card, so the next poll tries to draw again.
  rm -f "$CACHE_FILE"
  record_result "draw failed"
  exit 5
fi

mv -f "$NEW_FILE" "$CACHE_FILE"
record_result "rendered"
date '+%Y-%m-%d %H:%M:%S' >"$LAST_SUCCESS_FILE"
log "drew card $(cksum <"$CACHE_FILE")"
