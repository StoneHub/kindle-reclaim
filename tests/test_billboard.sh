#!/bin/sh
# Runs the Kindle scripts on a computer, with stand-ins for the Kindle's commands.
# Each case gets its own fake Kindle, so on a Mac they all run at once. On Linux
# stop-poller.sh finds pollers wherever they are, so there they take turns.
# Usage: sh tests/test_billboard.sh [billboard-dir [case-number]]
set -u

REPO="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
SRC="${1:-$REPO/billboard}"
ALL="$(cd "$(mktemp -d)" && pwd)"

new_kindle() {
  mkdir -p "$WORK/k" "$WORK/bin" "$WORK/tmp"
  cp "$SRC"/*.sh "$SRC/config.env.example" "$WORK/k/"
  chmod +x "$WORK/k/"*.sh
  : >"$WORK/draws.log"
  # The "server" is the file $WORK/card; the "screen" is $WORK/screen.
  cat >"$WORK/bin/curl" <<'S'
#!/bin/sh
echo fetch >>"$WORK/fetches.log"
[ ! -f "$WORK/fail-fetch" ] || exit 7
while [ "$#" -gt 0 ]; do [ "$1" = "-o" ] && out="$2"; shift; done
cp "$WORK/card" "$out"
S
  cat >"$WORK/bin/fbink" <<'S'
#!/bin/sh
[ ! -f "$WORK/fail-draw" ] || exit 1
for a in "$@"; do case "$a" in file=*) f="${a#file=}"; f="${f%%,*}";; esac; done
cp "$f" "$WORK/screen"
echo draw >>"$WORK/draws.log"
S
  printf '#!/bin/sh\nexit 0\n' >"$WORK/bin/lipc-set-prop"
  chmod +x "$WORK/bin/"*
  cat >"$WORK/k/config.env" <<S
: "\${BILLBOARD_URL:=http://host.invalid/current.png}"
: "\${INTERVAL_SECONDS:=1}"
: "\${USE_SUSPEND:=0}"
S
  [ "${OLD_CONFIG:-0}" = 1 ] || sed -n '/STATE_DIR:=/,$p' "$SRC/config.env.example" |
    sed "s#/mnt/us/billboard#$WORK/k#" >>"$WORK/k/config.env"
}

k() { script="$1"; shift; PATH="$WORK/bin:$PATH" TMPDIR="$WORK/tmp" "$WORK/k/$script" "$@"; }
stop_all() { pkill -f "$WORK/k/poll-url.sh" 2>/dev/null; sleep 0.2; pkill -9 -f "$WORK/k/poll-url.sh" 2>/dev/null; }
screen() { cat "$WORK/screen" 2>/dev/null; }
# Counts loops: BusyBox can show a poller's sleep as a second poll-url.sh.
pollers() {
  count=0
  all=" $(pgrep -f "$WORK/k/poll-url.sh" | tr '\n' ' ')"
  for pid in $all; do
    if [ -d /proc/self ]; then parent="$(awk '/^PPid/{print $2}' "/proc/$pid/status")"
    else parent="$(ps -o ppid= -p "$pid" | tr -d ' ')"; fi
    case "$all" in *" $parent "*) ;; *) count=$((count + 1)) ;; esac
  done
  echo "$count"
}
check() { # name, actual, expected
  if [ "$2" = "$3" ]; then echo "ok    $1"
  else echo "FAIL  $1 (got '$2', want '$3')"; touch "$ALL/failed"; fi
}
case_1() {
  new_kindle
  echo A >"$WORK/card"; k show-url.sh >/dev/null 2>&1
  echo B >"$WORK/card"; touch "$WORK/fail-draw"; k show-url.sh >/dev/null 2>&1
  rm "$WORK/fail-draw"; k show-url.sh >/dev/null 2>&1
  check "a card whose drawing failed is drawn on the next fetch" "$(screen)" B
}

case_2() {
  new_kindle
  echo A >"$WORK/card"; k show-url.sh >/dev/null 2>&1; k show-url.sh >/dev/null 2>&1
  check "an unchanged card is not redrawn" "$(wc -l <"$WORK/draws.log" | tr -d ' ')" 1
  echo HOME >"$WORK/screen"; k render-once.sh >/dev/null 2>&1
  check "Render Current Once draws over the Kindle's own screen" "$(screen)" A
}

case_3() {
  new_kindle
  sed 's/SECONDS:=1/SECONDS:=3/' "$WORK/k/config.env" >"$WORK/c"; mv "$WORK/c" "$WORK/k/config.env"
  echo A >"$WORK/card"; k show-url.sh >/dev/null 2>&1
  echo HOME >"$WORK/screen"; k restart-poller.sh >/dev/null 2>&1; sleep 0.5
  check "Restart Poller draws over the Kindle's own screen" "$(screen)" A
  echo HOME >"$WORK/screen"; sleep 2.5
  check "the second poll covers a home screen drawn as KUAL closes" "$(screen)" A
  echo B >"$WORK/card"; sleep 3
  check "the running poller shows a new card" "$(screen)" B
  sleep 3; check "the poller settles without redrawing" "$(wc -l <"$WORK/draws.log" | tr -d ' ')" 4
  k stop-poller.sh >/dev/null 2>&1
  check "Stop Poller stops it" "$(pollers)" 0
}

case_4() {
  OLD_CONFIG=1 new_kindle
  echo A >"$WORK/card"; k restart-poller.sh >/dev/null 2>&1; sleep 0.5
  check "the poller starts with a config.env that lacks the newer values" "$(pollers)/$(screen)" 1/A
  check "status works with that config.env" "$(k status.sh 2>/dev/null | head -1)" state=running
}

case_5() {
  new_kindle
  echo A >"$WORK/card"; k start-poller.sh >/dev/null 2>&1; rm -f "$WORK/k/state/poller.pid"
  k restart-poller.sh >/dev/null 2>&1; sleep 0.5
  check "restart replaces a poller that left no pid file" "$(pollers)" 1
}

case_6() {
  new_kindle
  echo A >"$WORK/card"; mkdir -p "$WORK/k/state"; echo "$$" >"$WORK/k/state/poller.pid"
  k start-poller.sh >/dev/null 2>&1; sleep 0.5
  check "a pid reused by another program after a reboot doesn't block the start" "$(pollers)" 1
}

case_7() {
  new_kindle
  echo A >"$WORK/card"; touch "$WORK/fail-fetch"; k show-url.sh >/dev/null 2>&1
  check "a failed fetch is recorded" "$(cut -c1-12 "$WORK/k/state/last_result" 2>/dev/null)" "fetch failed"
}

case_8() {
  new_kindle
  echo A >"$WORK/card"; mkdir "$WORK/power" # a directory: writing to it fails, like a refused suspend
  sed "s#/sys/class/rtc/rtc0/wakealarm#$WORK/alarm#; s#/sys/power/state#$WORK/power#; s#-ge 60#-ge 1#" \
    "$SRC/poll-url.sh" >"$WORK/k/poll-url.sh"
  : >"$WORK/alarm"
  sed -i.bak 's/USE_SUSPEND:=0/USE_SUSPEND:=1/' "$WORK/k/config.env"
  k start-poller.sh >/dev/null 2>&1; sleep 1.5
  check "the poller survives a refused suspend" "$(pollers)" 1
}

trap 'for WORK in "$ALL"/*/; do WORK="${WORK%/}"; stop_all; done; rm -rf "$ALL"' EXIT
trap 'exit 1' INT TERM

for n in ${2:-$(seq 1 8)}; do
  (
    trap - EXIT
    WORK="$ALL/$n"
    export WORK
    mkdir "$WORK"
    "case_$n"
    stop_all
  ) >"$ALL/$n.out" 2>&1 &
  [ ! -d /proc/self ] || wait
done
wait
cat "$ALL"/*.out

echo
if [ -f "$ALL/failed" ]; then echo "some checks failed"; exit 1; fi
echo "all passed"
