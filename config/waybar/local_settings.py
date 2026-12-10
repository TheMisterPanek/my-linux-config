"""Machine-specific settings for the waybar popups, overridable via environment variables.

    WAYBAR_BATTERY        battery name in /sys/class/power_supply (default: first BAT*)
    WG_INTERFACE          WireGuard interface managed by wg-quick (default: wg0)
    AUTOVPN_TRUSTED_FILE  user-editable list of trusted SSIDs
                          (default: $XDG_CONFIG_HOME/autovpn/trusted-ssids.conf)
"""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

POWER_SUPPLY = Path("/sys/class/power_supply")


def battery_dir() -> Path:
    name = os.environ.get("WAYBAR_BATTERY")
    if name:
        return POWER_SUPPLY / name
    found = sorted(POWER_SUPPLY.glob("BAT*"))
    return found[0] if found else POWER_SUPPLY / "BAT0"


def set_charge_thresholds(start: int, end: int) -> None:
    """Write charge thresholds in an order that keeps start <= end at every step."""
    bat = battery_dir()
    writes = [("charge_control_start_threshold", start), ("charge_control_end_threshold", end)]
    current_end = _read_int(bat / "charge_control_end_threshold", 100)
    if start > current_end:
        writes.reverse()
    for attr, value in writes:
        result = subprocess.run(
            ["sudo", "tee", str(bat / attr)],
            input=f"{value}\n",
            text=True,
            stdout=subprocess.DEVNULL,
            check=False,
        )
        if result.returncode != 0:
            return


def _read_int(path: Path, default: int) -> int:
    try:
        return int(path.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        return default


WG_INTERFACE = os.environ.get("WG_INTERFACE", "wg0")
WG_UNIT = f"wg-quick@{WG_INTERFACE}.service"
WG_WS_UNIT = f"wg-quick@{WG_INTERFACE}-ws.service"
WG_UNITS = (WG_UNIT, WG_WS_UNIT)

_xdg_config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
AUTOVPN_TRUSTED_FILE = Path(
    os.environ.get("AUTOVPN_TRUSTED_FILE") or _xdg_config / "autovpn/trusted-ssids.conf"
).expanduser()
