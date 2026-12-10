#!/bin/bash

CURRENT=$(powerprofilesctl get 2>/dev/null)

case "$CURRENT" in
    power-saver) NEXT="balanced" ;;
    balanced)    NEXT="performance" ;;
    performance) NEXT="power-saver" ;;
    *)           NEXT="balanced" ;;
esac

powerprofilesctl set "$NEXT"
pkill -RTMIN+10 waybar || true
