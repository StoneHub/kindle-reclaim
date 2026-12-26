#!/bin/sh
# Draw the current card now, even if it is the one already drawn.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
FORCE_RENDER=1 exec "$SCRIPT_DIR/show-url.sh"
