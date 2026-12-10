#!/usr/bin/env bash
# Idle-таймаут истёк: засыпаем, если не запущен ни один процесс из SUSPEND_BLOCKERS.
# Пока такой процесс жив (например, CLI AI-агента), откладываем suspend и перепроверяем раз в минуту.
# Скрипт убивается через on-resume в hypridle.conf, когда пользователь возвращается.
#
# SUSPEND_BLOCKERS — имена процессов (comm) через пробел; пустая строка отключает проверку.

BLOCKERS="${SUSPEND_BLOCKERS-claude agy codex codex-code-mode}"

exec 9>"${XDG_RUNTIME_DIR:-/tmp}/suspend-unless-busy.lock"
flock -n 9 || exit 0

blocker_running() {
    [ -n "$BLOCKERS" ] || return 1
    ps -eo comm=,args= | awk -v blockers="$BLOCKERS" '
        BEGIN { n = split(blockers, list, " "); for (i = 1; i <= n; i++) want[list[i]] = 1 }
        # codex app-server — фоновый сервер IDE, а не активная сессия
        $1 == "codex" && $0 ~ /app-server/ { next }
        ($1 in want) { found = 1 }
        END { exit !found }
    '
}

while blocker_running; do
    sleep 60
done

systemctl suspend
