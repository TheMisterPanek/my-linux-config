#!/usr/bin/env bash
status=$(playerctl status 2>/dev/null)
[ "$status" = "Playing" ] || [ "$status" = "Paused" ] || exit 0

artist=$(playerctl metadata artist 2>/dev/null)
title=$(playerctl metadata title 2>/dev/null)
text="${artist:+$artist - }$title"

[ ${#text} -gt 45 ] && text="${text:0:44}…"

[ "$status" = "Playing" ] && icon="󰎈" || icon="󰏤"
echo "$icon  $text"
