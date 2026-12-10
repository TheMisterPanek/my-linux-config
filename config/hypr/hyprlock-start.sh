#!/bin/bash
# Не запускаем второй экземпляр, если экран уже заблокирован
pgrep -x hyprlock >/dev/null 2>&1 && exit 0

SCREENSHOT=$(mktemp /tmp/hyprlock-screenshot-XXXXXX.png)
TMPCONF=$(mktemp /tmp/hyprlock-XXXXXX.conf)
trap 'rm -f "$SCREENSHOT" "$TMPCONF"' EXIT

# Прогреваем fprintd в фоне параллельно со скриншотом и запуском hyprlock
busctl call net.reactivated.Fprint /net/reactivated/Fprint/Manager \
    net.reactivated.Fprint.Manager GetDefaultDevice >/dev/null 2>&1 &

if grim "$SCREENSHOT"; then
    sed "s|path = screenshot|path = $SCREENSHOT|" "$HOME/.config/hypr/hyprlock.conf" > "$TMPCONF"
    hyprlock --no-fade-in --config "$TMPCONF"
else
    hyprlock --no-fade-in
fi
