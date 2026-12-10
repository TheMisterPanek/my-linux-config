#!/usr/bin/env bash
# Reports active video-to-gif.sh conversions to waybar (custom/gif-convert module).

STATE_DIR="$HOME/.cache/video-to-gif"
ICON="" # nf-fa-film

shopt -s nullglob
jobs=("$STATE_DIR"/*.job)
shopt -u nullglob

count=${#jobs[@]}

if [ "$count" -eq 0 ]; then
    echo '{"text":""}'
    exit 0
fi

names=()
for f in "${jobs[@]}"; do
    names+=("$(sed -n 1p "$f")")
done

if [ "$count" -eq 1 ]; then
    label="${names[0]}"
    [ ${#label} -gt 30 ] && label="${label:0:29}…"
    text="$ICON $label"
else
    text="$ICON ${count} файлов"
fi

tooltip=$(printf '%s\n' "${names[@]}")
tooltip="Конвертация в GIF (${count}):
${tooltip}

Клик — отменить"

jq -n --arg text "$text" --arg tooltip "$tooltip" \
    '{text: $text, tooltip: $tooltip, class: "active"}'
