#!/bin/bash

BAT="/sys/class/power_supply/${WAYBAR_BATTERY:-$(basename "$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)")}"

CAPACITY=$(cat "$BAT/capacity" 2>/dev/null || echo 0)
STATUS=$(cat "$BAT/status" 2>/dev/null)
PROFILE=$(powerprofilesctl get 2>/dev/null)

TIME=$(upower -i "$(upower -e | grep -m1 BAT)" 2>/dev/null | grep -E "time to" | sed 's/.*time to[^:]*: *//' | xargs)

ICONS=("󰂎" "󰁺" "󰁻" "󰁼" "󰁽" "󰁾" "󰁿" "󰂀" "󰂁" "󰂂" "󰁹")
IDX=$(( CAPACITY * 10 / 100 ))
[ $IDX -gt 10 ] && IDX=10

if [ "$STATUS" = "Charging" ]; then
    TEXT="${ICONS[$IDX]}⚡"
elif [ "$STATUS" = "Full" ]; then
    TEXT="${ICONS[10]}⚡"
else
    TEXT="${ICONS[$IDX]}"
fi

case "$PROFILE" in
    power-saver) CLASS="power-saver"; PROFILE_LABEL="power-saver 🍃" ;;
    balanced)    CLASS="balanced";    PROFILE_LABEL="balanced ~" ;;
    performance) CLASS="performance"; PROFILE_LABEL="performance ⚡" ;;
    *)           CLASS="balanced";    PROFILE_LABEL="$PROFILE" ;;
esac

[ "$CAPACITY" -gt 80 ] && CLASS="high"
[ "$CAPACITY" -lt 40 ] && CLASS="warning"
[ "$CAPACITY" -lt 30 ] && CLASS="low"

TOOLTIP="${CAPACITY}%${TIME:+, $TIME} ($PROFILE_LABEL)"
echo "{\"text\": \"$TEXT\", \"class\": \"$CLASS\", \"tooltip\": \"$TOOLTIP\"}"
