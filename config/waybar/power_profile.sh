#!/bin/bash

BAT="/sys/class/power_supply/${WAYBAR_BATTERY:-$(basename "$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)")}"

PROFILE=$(powerprofilesctl get 2>/dev/null)
STATUS=$(cat "$BAT/status" 2>/dev/null)

case "$PROFILE" in
    power-saver) ICON="🍃" ;;
    balanced)    ICON="~" ;;
    performance) ICON="⚡" ;;
    *)           ICON="?" ;;
esac

if [ "$STATUS" = "Charging" ]; then
    echo "⚡${ICON}"
else
    echo "$ICON"
fi
