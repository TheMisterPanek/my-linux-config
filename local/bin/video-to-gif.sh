#!/usr/bin/env bash
set -e

MODE="standard"

if [[ "$1" == "--mode="* ]]; then
    MODE="${1#--mode=}"
    shift
fi

if [ "$#" -eq 0 ]; then
    echo "Usage: $0 [--mode=standard|hq|small|smooth] file1 [file2 ...]"
    exit 1
fi

STATE_DIR="$HOME/.cache/video-to-gif"
mkdir -p "$STATE_DIR"

notify() {
    local title="$1"
    local msg="$2"
    local icon="${3:-video-x-generic}"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "Video to GIF" -i "$icon" "$title" "$msg"
    fi
}

wake_waybar() {
    pkill -SIGRTMIN+8 waybar 2>/dev/null || true
}

job_file=""
cleanup() {
    if [ -n "$job_file" ]; then
        rm -f "$job_file" "${job_file}.cancelled"
    fi
    wake_waybar
}
trap cleanup EXIT

for input_file in "$@"; do
    if [ ! -f "$input_file" ]; then
        continue
    fi

    dir_name=$(dirname "$input_file")
    base_name=$(basename "$input_file")
    name_without_ext="${base_name%.*}"

    case "$MODE" in
        hq)
            suffix="_hq"
            vf_filter="[0:v] split [a][b];[a] palettegen=stats_mode=full [p];[b][p] paletteuse=dither=bayer:bayer_scale=3"
            mode_desc="Высокое качество"
            ;;
        small)
            suffix="_small"
            vf_filter="[0:v] fps=12,scale='min(iw,480)':-1:flags=lanczos,split [a][b];[a] palettegen=stats_mode=full:max_colors=128 [p];[b][p] paletteuse=dither=bayer:bayer_scale=4"
            mode_desc="Компактный (480p, 12 fps)"
            ;;
        smooth)
            suffix="_smooth"
            vf_filter="[0:v] fps=24,scale='min(iw,480)':-1:flags=lanczos,split [a][b];[a] palettegen=stats_mode=full:max_colors=96 [p];[b][p] paletteuse=dither=bayer:bayer_scale=5"
            mode_desc="Плавный (480p, 24 fps, сжатая картинка)"
            ;;
        standard|*)
            suffix=""
            vf_filter="[0:v] fps=15,scale='min(iw,720)':-1:flags=lanczos,split [a][b];[a] palettegen=stats_mode=full [p];[b][p] paletteuse=dither=bayer:bayer_scale=3"
            mode_desc="Оптимальный (720p, 15 fps)"
            ;;
    esac

    output_file="${dir_name}/${name_without_ext}${suffix}.gif"
    converting_file="${dir_name}/CONVERTING_${name_without_ext}${suffix}.gif"

    notify "Конвертация в GIF" "Файл: $base_name\nРежим: $mode_desc..." "view-refresh"

    job_file="$STATE_DIR/$$.job"
    echo "$base_name ($mode_desc)" > "$job_file"
    wake_waybar

    ffmpeg -y -i "$input_file" -filter_complex "$vf_filter" "$converting_file" >/dev/null 2>&1 &
    ffmpeg_pid=$!
    echo "$ffmpeg_pid" >> "$job_file"
    wake_waybar

    if wait "$ffmpeg_pid"; then
        ffmpeg_status=0
    else
        ffmpeg_status=$?
    fi

    cancelled=0
    if [ -f "${job_file}.cancelled" ]; then
        cancelled=1
        rm -f "${job_file}.cancelled"
    fi
    rm -f "$job_file"
    job_file=""
    wake_waybar

    if [ "$cancelled" -eq 1 ]; then
        rm -f "$converting_file"
        notify "Конвертация отменена" "Файл: $base_name" "dialog-information"
    elif [ "$ffmpeg_status" -eq 0 ] && [ -f "$converting_file" ]; then
        mv "$converting_file" "$output_file"
        gif_size=$(du -h "$output_file" | cut -f1)
        notify "Конвертация завершена!" "Создан: $(basename "$output_file") ($gif_size)" "image-gif"
    else
        rm -f "$converting_file"
        notify "Ошибка конвертации" "Не удалось сконвертировать $base_name" "dialog-error"
    fi
done
