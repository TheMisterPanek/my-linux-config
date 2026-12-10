#!/usr/bin/env python3
"""Interactive TUI WireGuard and trusted Wi-Fi menu powered by Textual."""

from __future__ import annotations

import os
import subprocess

from local_settings import AUTOVPN_TRUSTED_FILE, WG_UNIT, WG_UNITS, WG_WS_UNIT
from tui_theme import BaseMenuPopupApp, MenuItemSpec, load_wal_palette

LOCAL_TRUSTED = AUTOVPN_TRUSTED_FILE
SYSTEM_TRUSTED = "/etc/wireguard/trusted-ssids.conf"


def _get_current_ssid() -> str | None:
    try:
        import dbus

        bus = dbus.SystemBus()
        mgr = dbus.Interface(
            bus.get_object("net.connman.iwd", "/"),
            "org.freedesktop.DBus.ObjectManager",
        )
        for _path, ifaces in mgr.GetManagedObjects().items():
            station = ifaces.get("net.connman.iwd.Station")
            if not station or station.get("State") != "connected":
                continue
            net_path = station.get("ConnectedNetwork")
            if net_path and net_path in mgr.GetManagedObjects():
                net_props = mgr.GetManagedObjects()[net_path].get("net.connman.iwd.Network", {})
                name = net_props.get("Name")
                if name:
                    return str(name)
    except Exception:
        pass
    return None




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


def _read_trusted_ssids() -> list[str]:
    if not LOCAL_TRUSTED.is_file():
        return []
    result: list[str] = []
    for raw in LOCAL_TRUSTED.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            result.append(line)
    return result


def _write_trusted_ssids(ssids: list[str]) -> None:
    content = "# Trusted Wi-Fi SSIDs (auto-VPN stays off on these networks)\n"
    if ssids:
        content += "\n".join(ssids) + "\n"
    LOCAL_TRUSTED.parent.mkdir(parents=True, exist_ok=True)
    LOCAL_TRUSTED.write_text(content, encoding="utf-8")


def _truncate(text: str, max_len: int) -> str:
    return text if len(text) <= max_len else text[: max_len - 1] + "…"


def build_network_app(
    ssid: str | None, trusted: list[str], wg_active: bool, active_unit: str | None = None
) -> BaseMenuPopupApp:
    palette = load_wal_palette()
    is_trusted = bool(ssid and ssid in trusted)
    if wg_active:
        mode = "WSS" if active_unit == WG_WS_UNIT else "ON"
        wg_badge = (f"● {mode}", "#9ece6a")
    else:
        wg_badge = ("○ OFF", palette.dim)

    items = [
        MenuItemSpec("wireguard", "󰌆", "#7aa2f7", "WireGuard VPN", wg_badge),
    ]
    if ssid:
        short_ssid = _truncate(ssid, 16)
        if is_trusted:
            items.append(MenuItemSpec("untrust", "󰒚", "#f7768e", f"Untrust {short_ssid}"))
        else:
            items.append(MenuItemSpec("trust", "󰒙", "#9ece6a", f"Trust {short_ssid}"))

    items.extend(
        [
            MenuItemSpec("impala", "󰖩", "#7dcfff", "Open Impala (Wi-Fi)"),
            MenuItemSpec("restart-autovpn", "󰑐", "#e0af68", "Restart Auto-VPN"),
        ]
    )

    if ssid:
        trust_label = "Trusted" if is_trusted else "Untrusted"
        subtitle = f"Wi-Fi: {_truncate(ssid, 18)} ({trust_label})"
    else:
        subtitle = "Wi-Fi: Disconnected"

    return BaseMenuPopupApp(
        title="󰤨 Network & VPN",
        items=items,
        subtitle=subtitle,
        row_width=32,
    )


def _execute_action(
    choice: str,
    ssid: str | None,
    trusted: list[str],
    wg_active: bool,
    active_unit: str | None = None,
) -> None:
    if choice == "wireguard":
        if wg_active:
            target = active_unit or WG_UNIT
            subprocess.run(["sudo", "systemctl", "stop", target], check=False)
        else:
            subprocess.run(["sudo", "systemctl", "start", WG_UNIT], check=False)
        subprocess.run(["pkill", "-RTMIN+9", "waybar"], check=False)
    elif choice == "trust" and ssid:
        if ssid not in trusted:
            trusted = [*trusted, ssid]
            _write_trusted_ssids(trusted)
        subprocess.run(
            ["sudo", "install", "-m", "644", str(LOCAL_TRUSTED), SYSTEM_TRUSTED],
            check=False,
        )
        subprocess.run(["sudo", "systemctl", "restart", "iwd-autovpn.service"], check=False)
        subprocess.run(["pkill", "-RTMIN+9", "waybar"], check=False)
    elif choice == "untrust" and ssid:
        trusted = [item for item in trusted if item != ssid]
        _write_trusted_ssids(trusted)
        subprocess.run(
            ["sudo", "install", "-m", "644", str(LOCAL_TRUSTED), SYSTEM_TRUSTED],
            check=False,
        )
        subprocess.run(["sudo", "systemctl", "restart", "iwd-autovpn.service"], check=False)
        subprocess.run(["pkill", "-RTMIN+9", "waybar"], check=False)
    elif choice == "impala":
        subprocess.Popen(["kitty", "--class", "impala", "impala"], start_new_session=True)
    elif choice == "restart-autovpn":
        subprocess.run(["sudo", "systemctl", "restart", "iwd-autovpn.service"], check=False)
        subprocess.run(["pkill", "-RTMIN+9", "waybar"], check=False)


def main() -> None:
    os.environ.setdefault("COLORTERM", "truecolor")
    ssid = _get_current_ssid()
    trusted = _read_trusted_ssids()
    active_unit = _active_wg_unit()
    wg_active = active_unit is not None
    choice = build_network_app(
        ssid=ssid, trusted=trusted, wg_active=wg_active, active_unit=active_unit
    ).run()
    if choice:
        _execute_action(
            choice,
            ssid=ssid,
            trusted=trusted,
            wg_active=wg_active,
            active_unit=active_unit,
        )


if __name__ == "__main__":
    main()
