#!/bin/sh
# Copy the billboard scripts and KUAL menu to the Kindle, from a Mac or Linux.
#
#   tools/deploy-kindle-billboard.sh [--url URL] [target]
#
# target: an ssh login (default root@192.168.15.244, the USBNetwork address), or
# the folder where the Kindle is mounted as a USB drive, such as /Volumes/Kindle.
# --url:  change only BILLBOARD_URL in the Kindle's config.env.
#
# First saves the Kindle's scripts, config.env, state and logs in
# artifacts/kindle-backup/. Stops the poller and doesn't start it again.
set -eu

REPO="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
URL=""
if [ "${1:-}" = "--url" ]; then
  URL="$2"
  shift 2
fi
TARGET="${1:-root@192.168.15.244}"
case "$URL" in *[\|\&\\\"\$\`\'\ ]*) echo "unsupported character in URL" >&2; exit 2 ;; esac

BACKUP="$REPO/artifacts/kindle-backup/$(date '+%Y%m%d-%H%M%S')"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export COPYFILE_DISABLE=1

if [ -d "$TARGET" ]; then
  ROOT="$TARGET"
  on_kindle() { sh -c "$1"; }
else
  ROOT=/mnt/us
  # USBNetwork accepts any password over USB. Its ssh server is old.
  printf '#!/bin/sh\nprintf "%%s\\n" "${KINDLE_PASSWORD:-x}"\n' >"$TMP/askpass"
  chmod +x "$TMP/askpass"
  export SSH_ASKPASS="$TMP/askpass" SSH_ASKPASS_REQUIRE=force
  on_kindle() {
    ssh -o ConnectTimeout=10 -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
      -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa \
      -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 \
      "$TARGET" "$1"
  }
fi

on_kindle "mkdir -p '$ROOT/billboard' '$ROOT/extensions/kindle-billboard/bin'" </dev/null

echo "== backup: $BACKUP"
mkdir -p "$BACKUP"
on_kindle "cd '$ROOT' && tar cf - billboard extensions/kindle-billboard" </dev/null >"$TMP/backup.tar"
tar xf "$TMP/backup.tar" -C "$BACKUP"
[ -d "$BACKUP/billboard" ] && [ -d "$BACKUP/extensions/kindle-billboard" ]

echo "== scripts that differ from this repo"
diff -rq "$REPO/billboard" "$BACKUP/billboard" || true

echo "== config.env (kept)"
if [ -f "$BACKUP/billboard/config.env" ]; then
  cat "$BACKUP/billboard/config.env"
  for name in $(sed -n 's/^: "${\([A-Z_]*\):=.*/\1/p' "$REPO/billboard/config.env.example"); do
    grep -q "$name" "$BACKUP/billboard/config.env" || echo "not set, so the default applies: $name"
  done
else
  echo "none on the Kindle; it will use config.env.example"
fi

if [ ! -d "$TARGET" ]; then
  echo "== status before"
  on_kindle "sh $ROOT/billboard/status.sh" </dev/null 2>&1 | tee "$BACKUP/status-before.txt" || true
fi

echo "== copy"
# Stop the poller before replacing the script it is running from.
(cd "$REPO" && tar cf - billboard kual/kindle-billboard) >"$TMP/new.tar"
if [ ! -d "$TARGET" ]; then
  on_kindle "rm -rf /tmp/billboard-new && mkdir /tmp/billboard-new && tar xf - -C /tmp/billboard-new && sh /tmp/billboard-new/billboard/stop-poller.sh; rm -rf /tmp/billboard-new" <"$TMP/new.tar"
fi
on_kindle "set -e
cd '$ROOT'
rm -rf .billboard-new; mkdir .billboard-new; tar xf - -C .billboard-new
cp .billboard-new/billboard/* billboard/
cp -r .billboard-new/kual/kindle-billboard/* extensions/kindle-billboard/
rm -rf .billboard-new
chmod +x billboard/*.sh extensions/kindle-billboard/bin/*.sh" <"$TMP/new.tar"

if [ -n "$URL" ]; then
  on_kindle "set -e
cd '$ROOT/billboard'
[ -f config.env ] || cp config.env.example config.env
grep -v BILLBOARD_URL config.env >config.env.new || true
echo ': \"\${BILLBOARD_URL:=$URL}\"' >>config.env.new
mv config.env.new config.env" </dev/null
fi

for file in "$REPO"/billboard/*; do
  on_kindle "cat '$ROOT/billboard/${file##*/}'" </dev/null | cmp - "$file"
done
echo "copied and checked"

if [ -d "$TARGET" ]; then
  echo "== last log lines"
  tail -n 30 "$BACKUP/billboard/logs/poller.log" 2>/dev/null || echo "no log"
  sync
  echo "Eject the Kindle, then choose Restart Poller in KUAL."
else
  echo "== status after"
  on_kindle "$ROOT/billboard/status.sh" </dev/null
  echo "== last log lines"
  tail -n 30 "$BACKUP/billboard/logs/poller.log" 2>/dev/null || echo "no log"
  echo "Next: ssh in and run $ROOT/billboard/render-once.sh, then start-poller.sh"
fi
