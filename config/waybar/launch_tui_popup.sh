#!/usr/bin/env bash
# Universal Waybar/Hyprland floating TUI popup launcher.
# Usage: launch_tui_popup.sh <name> <width_c> <height_c> <command> [args...]

if [ "$#" -lt 4 ]; then
    echo "Usage: $0 <name> <width_c> <height_c> <command> [args...]" >&2
    exit 1
fi

name="$1"
width_c="$2"
height_c="$3"
shift 3

stamp="${XDG_RUNTIME_DIR:-/tmp}/hypr-tui-popup-closed"
if [ -f "$stamp" ]; then
    closed_at=$(stat -c %.Y "$stamp" 2>/dev/null || echo 0)
    now_ns=$(date +%s.%N)
    if awk -v c="$closed_at" -v n="$now_ns" 'BEGIN { exit !((n - c) < 0.35) }'; then
        exit 0
    fi
fi

target_title="tui-popup-$name"

# Toggle off if this exact popup is already open
if pkill -f "kitty --title $target_title" 2>/dev/null; then
    exit 0
fi

# Close any other open TUI popup before launching the new one
pkill -f "kitty --title tui-popup-" 2>/dev/null || true
pkill -f "kitty --title power-menu" 2>/dev/null || true

wal_overrides=()
if [ -f "$HOME/.cache/wal/colors.sh" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.cache/wal/colors.sh"
    [ -n "${background:-}" ] && wal_overrides+=(-o "background=$background")
    [ -n "${foreground:-}" ] && wal_overrides+=(-o "foreground=$foreground")
fi

kitty --title "$target_title" \
    "${wal_overrides[@]}" \
    --override window_padding_width=4 \
    --override background_opacity=0.94 \
    --override confirm_os_window_close=0 \
    --override initial_window_width="$width_c" \
    --override initial_window_height="$height_c" \
    --override remember_window_size=no \
    "$@" &
sleep 0.15 && hyprctl dispatch "hl.dsp.focus({ window = \"title:$target_title\" })"
