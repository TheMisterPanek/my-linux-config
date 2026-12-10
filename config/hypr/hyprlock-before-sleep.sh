#!/usr/bin/env bash
set -u

# Сразу гасим подсветку, чтобы не было видно, как поверх рабочего стола появляется блокировка.
# Картинка продолжает рендериться (grim и onLockLocked работают), яркость вернёт monitors.sh on после пробуждения.
BRIGHTNESS_FILE="${XDG_RUNTIME_DIR:-/tmp}/brightness-before-sleep"
[ -f "$BRIGHTNESS_FILE" ] || brightnessctl get > "$BRIGHTNESS_FILE" 2>/dev/null
brightnessctl -q set 0

# Прогреваем fprintd сразу в фоне, чтобы к пробуждению демон уже был готов
busctl call net.reactivated.Fprint /net/reactivated/Fprint/Manager \
    net.reactivated.Fprint.Manager GetDefaultDevice >/dev/null 2>&1 &
WARMUP_PID=$!

# Если hyprlock уже запущен (например, по таймауту или вручную) — просто дожидаемся прогрева fprintd
if pgrep -x hyprlock >/dev/null 2>&1; then
    wait "$WARMUP_PID" 2>/dev/null || true
    exit 0
fi

LOCK_LOG=$(mktemp /tmp/hyprlock-ready-XXXXXX.log)

# Запускаем hyprlock полностью отвязанно от swayidle, чтобы он жил после выхода этого скрипта.
# Вывод дублируем в LOCK_LOG (для ожидания onLockLocked) и в systemd-cat (для journalctl -t hyprlock).
setsid -f bash -c 'exec stdbuf -oL -eL bash "$HOME/.config/hypr/hyprlock-start.sh" 2>&1 | tee "$1" | systemd-cat -t hyprlock' _ "$LOCK_LOG" </dev/null >/dev/null 2>&1

# Ждём, пока hyprlock реально заблокирует Wayland-сессию (ext_session_lock_v1 locked).
# Предохранитель: максимум ~3 секунды (logind InhibitDelayMaxSec по умолчанию 5с).
for _ in $(seq 1 150); do
    if grep -q "onLockLocked called" "$LOCK_LOG" 2>/dev/null; then
        break
    fi
    sleep 0.02
done

# Даём композитору немного времени отрисовать кадр блокировки до заморозки user.slice
sleep 0.1
wait "$WARMUP_PID" 2>/dev/null || true
rm -f "$LOCK_LOG"
