#!/usr/bin/env python3
"""Interactive TUI power and WireGuard menu powered by Textual."""

from __future__ import annotations

import os
import subprocess

from local_settings import WG_UNIT, WG_UNITS, WG_WS_UNIT, set_charge_thresholds
from tui_theme import BaseMenuPopupApp, MenuItemSpec, load_wal_palette


def _active_wg_unit() -> str | None:
    for unit in WG_UNITS:
        if (
            subprocess.run(
                ["systemctl", "is-active", "--quiet", unit],
                check=False,
            ).returncode
            == 0
        ):
            return unit
    return None


def _wg_is_active() -> bool:
    return _active_wg_unit() is not None


def build_power_app(
    wg_active: bool, active_unit: str | None = None
) -> BaseMenuPopupApp:
    palette = load_wal_palette()
    if wg_active:
        mode = "WSS" if active_unit == WG_WS_UNIT else "ON"
        wg_badge = (f"● {mode}", "#9ece6a")
    else:
        wg_badge = ("○ OFF", palette.dim)
    items = [
        MenuItemSpec("suspend", "󰤄", "#7dcfff", "Suspend"),
        MenuItemSpec("reboot", "󰜉", "#e0af68", "Reboot"),
        MenuItemSpec("shutdown", "󰐥", "#f7768e", "Shutdown"),
        MenuItemSpec("charging", "󰂄", "#9ece6a", "Allow Charging"),
        MenuItemSpec("wireguard", "󰌆", "#7aa2f7", "WireGuard", wg_badge),
    ]
    return BaseMenuPopupApp(title="󰐥 Power", items=items, row_width=23)


def _execute_action(
    choice: str, wg_active: bool, active_unit: str | None = None
) -> None:
    if choice == "suspend":
        subprocess.run(["systemctl", "suspend"], check=False)
    elif choice == "reboot":
        subprocess.run(["systemctl", "reboot"], check=False)
    elif choice == "shutdown":
        subprocess.run(["systemctl", "poweroff"], check=False)
    elif choice == "charging":
        set_charge_thresholds(start=0, end=100)
    elif choice == "wireguard":
        if wg_active:
            target = active_unit or WG_UNIT
            subprocess.run(["sudo", "systemctl", "stop", target], check=False)
        else:
            subprocess.run(["sudo", "systemctl", "start", WG_UNIT], check=False)
        subprocess.run(["pkill", "-RTMIN+9", "waybar"], check=False)


def main() -> None:
    os.environ.setdefault("COLORTERM", "truecolor")
    active_unit = _active_wg_unit()
    wg_active = active_unit is not None
    choice = build_power_app(wg_active=wg_active, active_unit=active_unit).run()
    if choice:
        _execute_action(choice, wg_active=wg_active, active_unit=active_unit)


if __name__ == "__main__":
    main()
