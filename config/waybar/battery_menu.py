#!/usr/bin/env python3
"""Interactive TUI battery threshold and power profile menu powered by Textual."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

from local_settings import battery_dir, set_charge_thresholds
from tui_theme import BaseMenuPopupApp, MenuItemSpec

BAT_DIR = battery_dir()


def _read_int(path: Path, default: int = 0) -> int:
    try:
        return int(path.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        return default


def _read_str(path: Path, default: str = "") -> str:
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return default


def _get_power_profile() -> str:
    res = subprocess.run(["powerprofilesctl", "get"], capture_output=True, text=True, check=False)
    return res.stdout.strip() or "balanced"


def _read_battery_state() -> dict[str, object]:
    capacity = _read_int(BAT_DIR / "capacity", 0)
    status = _read_str(BAT_DIR / "status", "Unknown")
    power_uw = _read_int(BAT_DIR / "power_now", 0)
    energy_full = _read_int(BAT_DIR / "energy_full", 0)
    energy_design = _read_int(BAT_DIR / "energy_full_design", 0)
    cycles = _read_int(BAT_DIR / "cycle_count", 0)
    start_thresh = _read_int(BAT_DIR / "charge_control_start_threshold", 0)
    end_thresh = _read_int(BAT_DIR / "charge_control_end_threshold", 100)
    health = round(energy_full * 100 / energy_design) if energy_design > 0 else 100
    watts = power_uw / 1_000_000.0
    return {
        "capacity": capacity,
        "status": status,
        "watts": watts,
        "health": health,
        "cycles": cycles,
        "start_thresh": start_thresh,
        "end_thresh": end_thresh,
        "profile": _get_power_profile(),
    }


def build_battery_app(state: dict[str, object]) -> BaseMenuPopupApp:
    profile = str(state["profile"])
    start_t = int(state["start_thresh"])
    end_t = int(state["end_thresh"])

    active_badge = ("● ACTIVE", "#9ece6a")
    on_badge = ("● ON", "#9ece6a")

    items = [
        MenuItemSpec(
            "power-saver",
            "󰌪",
            "#9ece6a",
            "Power Saver",
            active_badge if profile == "power-saver" else None,
        ),
        MenuItemSpec(
            "balanced",
            "󰾅",
            "#7aa2f7",
            "Balanced",
            active_badge if profile == "balanced" else None,
        ),
        MenuItemSpec(
            "performance",
            "󰓅",
            "#f7768e",
            "Performance",
            active_badge if profile == "performance" else None,
        ),
        MenuItemSpec(
            "limit-80",
            "󰂄",
            "#e0af68",
            "Conservation (60-80%)",
            on_badge if (start_t == 60 and end_t == 80) else None,
        ),
        MenuItemSpec(
            "limit-100",
            "󱐋",
            "#7dcfff",
            "Full Charge (0-100%)",
            on_badge if (start_t == 0 and end_t == 100) else None,
        ),
    ]
    subtitle = (
        f"{state['capacity']}% · {state['status']} · {state['watts']:.1f}W"
        f" · {state['health']}% ({state['cycles']} cyc)"
    )
    return BaseMenuPopupApp(
        title="󰁹 Battery & Power",
        items=items,
        subtitle=subtitle[:42],
        row_width=32,
    )


def _execute_action(choice: str) -> None:
    if choice in {"power-saver", "balanced", "performance"}:
        subprocess.run(["powerprofilesctl", "set", choice], check=False)
    elif choice == "limit-80":
        set_charge_thresholds(start=60, end=80)
    elif choice == "limit-100":
        set_charge_thresholds(start=0, end=100)
    subprocess.run(["pkill", "-RTMIN+10", "waybar"], check=False)


def main() -> None:
    os.environ.setdefault("COLORTERM", "truecolor")
    state = _read_battery_state()
    choice = build_battery_app(state).run()
    if choice:
        _execute_action(choice)


if __name__ == "__main__":
    main()
