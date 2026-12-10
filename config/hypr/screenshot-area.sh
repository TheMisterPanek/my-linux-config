#!/usr/bin/env bash
set -euo pipefail

SRC="${HOME}/.config/hypr/freeze-shot.c"
BIN="${HOME}/.local/bin/freeze-shot"

if [ ! -x "$BIN" ] || [ "$SRC" -nt "$BIN" ]; then
    mkdir -p "$(dirname "$BIN")"
    # shellcheck disable=SC2046
    gcc -O2 -Wall -Wextra "$SRC" -o "$BIN" $(pkg-config --cflags --libs gtk+-3.0 gtk-layer-shell-0) -lm
fi

tmp=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/screenshot-XXXXXX.png")
trap 'rm -f "$tmp"' EXIT

if "$BIN" > "$tmp" && [ -s "$tmp" ]; then
    wl-copy --type image/png < "$tmp"
fi
