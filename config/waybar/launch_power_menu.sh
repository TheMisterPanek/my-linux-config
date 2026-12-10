#!/usr/bin/env bash
# Suppress if triggered by the power button wake event (within 3s of resume)
if [ -f /tmp/hypr-last-wake ]; then
    last_wake=$(cat /tmp/hypr-last-wake)
    now=$(date +%s)
    if [ $((now - last_wake)) -lt 3 ]; then
        exit 0
    fi
fi

exec "$HOME/.config/waybar/launch_tui_popup.sh" power 36c 10c "$HOME/.config/waybar/power_menu.sh"
