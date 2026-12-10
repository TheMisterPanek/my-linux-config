#!/usr/bin/env bash
# Включение/выключение мониторов: monitors.sh on|off
BRIGHTNESS_FILE="${XDG_RUNTIME_DIR:-/tmp}/brightness-before-sleep"

case "$1" in
    on)  hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'
         # Возвращаем яркость, погашенную в hyprlock-before-sleep.sh
         if [ -f "$BRIGHTNESS_FILE" ]; then
             brightnessctl -q set "$(cat "$BRIGHTNESS_FILE")"
             rm -f "$BRIGHTNESS_FILE"
         fi ;;
    off) hyprctl dispatch 'hl.dsp.dpms({ action = "off" })' ;;
esac
