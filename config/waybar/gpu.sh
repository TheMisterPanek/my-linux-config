#!/bin/bash
GPU_BUSY=$(cat /sys/class/drm/card1/device/gpu_busy_percent)
VRAM_USED=$(( $(cat /sys/class/drm/card1/device/mem_info_vram_used) / 1024 / 1024 ))
VRAM_TOTAL=$(( $(cat /sys/class/drm/card1/device/mem_info_vram_total) / 1024 / 1024 ))
TEMP=$(( $(cat /sys/class/hwmon/hwmon6/temp1_input) / 1000 ))

echo "󰢮 ${GPU_BUSY}% ${VRAM_USED}/${VRAM_TOTAL}MB ${TEMP}°C"
