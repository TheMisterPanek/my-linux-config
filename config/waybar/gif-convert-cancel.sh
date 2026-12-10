#!/usr/bin/env bash
# Cancels all in-progress video-to-gif.sh conversions (triggered by clicking the waybar module).

STATE_DIR="$HOME/.cache/video-to-gif"

shopt -s nullglob
for job_file in "$STATE_DIR"/*.job; do
    pid=$(sed -n 2p "$job_file")
    touch "${job_file}.cancelled"
    if [ -n "$pid" ]; then
        kill -TERM "$pid" 2>/dev/null
    fi
done
shopt -u nullglob

pkill -SIGRTMIN+8 waybar 2>/dev/null
exit 0
