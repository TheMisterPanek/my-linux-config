#!/usr/bin/env python3
"""Waybar custom network module with phone hotspot and WireGuard key icons."""

from __future__ import annotations

import json
import re
import subprocess
from pathlib import Path

import dbus

WIFI_ICONS = ("󰤯", "󰤟", "󰤢", "󰤨")
ICON_WIFI_OFF = "󰤭"
ICON_ETH = "󰈀"
ICON_PHONE = "󰄜"
ICON_KEY = "󰌆"

# Add hotspot SSIDs in lowercase here if you want a phone icon for them
PHONE_SSIDS: set[str] = set()


def get_wireguard_interfaces() -> list[str]:
    """Return active WireGuard interface names visible to ip(8)."""
    res = subprocess.run(
        ["ip", "-o", "link", "show", "type", "wireguard"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        return []
    ifaces: list[str] = []
    for line in res.stdout.splitlines():
        # Format: "42: wg0: <POINTOPOINT,NOARP,UP,LOWER_UP> ..."
        match = re.match(r"^\d+:\s+([^:@]+)[@:].*<([^>]*)>", line)
        if not match:
            continue
        name, flags = match.group(1), match.group(2).split(",")
        if "UP" in flags:
            ifaces.append(name)
    return ifaces


def get_ipv4_addresses() -> dict[str, str]:
    """Return mapping of interface name -> IPv4 address/CIDR or IP."""
    res = subprocess.run(
        ["ip", "-o", "-4", "addr", "show", "scope", "global"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        return {}
    addrs: dict[str, str] = {}
    for line in res.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[2] == "inet":
            iface = parts[1]
            addrs[iface] = parts[3].split("/", 1)[0]
    return addrs


def get_wireless_signal_pct(iface: str) -> int | None:
    """Read signal strength percentage (0-100) from /proc/net/wireless."""
    wireless = Path("/proc/net/wireless")
    if not wireless.exists():
        return None
    for line in wireless.read_text(encoding="utf-8").splitlines()[2:]:
        if ":" not in line:
            continue
        dev, rest = line.split(":", 1)
        if dev.strip() != iface:
            continue
        fields = rest.split()
        if len(fields) >= 3:
            try:
                dbm = float(fields[2].rstrip("."))
                # Map -90 dBm -> 0%, -30 dBm -> 100%
                pct = int(round(max(0.0, min(100.0, (dbm + 90.0) * (100.0 / 60.0)))))
                return pct
            except ValueError:
                pass
            try:
                link_q = float(fields[1].rstrip("."))
                return int(round(max(0.0, min(100.0, link_q * (100.0 / 70.0)))))
            except ValueError:
                pass
    return None


def get_iwd_connection() -> tuple[str | None, str | None]:
    """Return (iface_name, connected_ssid) from iwd over D-Bus."""
    try:
        bus = dbus.SystemBus()
        om = dbus.Interface(
            bus.get_object("net.connman.iwd", "/"),
            "org.freedesktop.DBus.ObjectManager",
        )
        objects = om.GetManagedObjects()
    except dbus.DBusException:
        return None, None

    for path, ifaces in objects.items():
        station = ifaces.get("net.connman.iwd.Station")
        if not station or str(station.get("State")) != "connected":
            continue
        net_path = str(station.get("ConnectedNetwork", ""))
        ssid = None
        if net_path in objects:
            raw = objects[net_path].get("net.connman.iwd.Network", {}).get("Name")
            if raw is not None:
                ssid = str(raw)
        # Device object is parent of Station path (/net/connman/iwd/<phy>/<idx>)
        dev_iface = ifaces.get("net.connman.iwd.Device", {})
        iface_name = str(dev_iface["Name"]) if "Name" in dev_iface else None
        if not iface_name:
            iface_name = path.rsplit("/", 1)[-1]
        return iface_name, ssid
    return None, None


def get_active_ethernet(addrs: dict[str, str]) -> str | None:
    """Return first wired interface name that is up with carrier."""
    net_dir = Path("/sys/class/net")
    if not net_dir.exists():
        return None
    for dev in sorted(net_dir.iterdir()):
        name = dev.name
        if not (name.startswith("en") or name.startswith("eth")):
            continue
        carrier = dev / "carrier"
        if carrier.exists() and carrier.read_text(encoding="utf-8").strip() == "1":
            if name in addrs:
                return name
    return None


def pick_wifi_icon(ssid: str | None, signal_pct: int | None) -> str:
    """Pick phone icon for hotspot SSIDs or signal-strength Wi-Fi icon."""
    if ssid and ssid.strip().lower() in PHONE_SSIDS:
        return ICON_PHONE
    pct = 100 if signal_pct is None else signal_pct
    idx = min(len(WIFI_ICONS) - 1, max(0, (pct * len(WIFI_ICONS)) // 101))
    return WIFI_ICONS[idx]


def format_status(
    wifi_iface: str | None,
    ssid: str | None,
    signal_pct: int | None,
    eth_iface: str | None,
    wg_ifaces: list[str],
    addrs: dict[str, str],
) -> dict[str, object]:
    """Build Waybar JSON payload from network & WireGuard state."""
    vpn_active = len(wg_ifaces) > 0
    key_suffix = f" {ICON_KEY}" if vpn_active else ""

    if wifi_iface and ssid is not None:
        icon = pick_wifi_icon(ssid, signal_pct)
        ip_str = addrs.get(wifi_iface, "no IP")
        sig_str = f"{signal_pct}%" if signal_pct is not None else "?%"
        tooltip_lines = [f"{ssid} ({sig_str})", f"{wifi_iface}: {ip_str}"]
        if vpn_active:
            wg_ips = ", ".join(
                f"{wg}: {addrs.get(wg, 'up')}" for wg in wg_ifaces
            )
            tooltip_lines.append(f"WireGuard: {wg_ips}")
        classes = ["wifi"]
        if ssid.strip().lower() in PHONE_SSIDS:
            classes.append("phone")
        if vpn_active:
            classes.append("vpn")
        return {
            "text": f"{icon}{key_suffix}",
            "class": classes,
            "tooltip": "\n".join(tooltip_lines),
        }

    if eth_iface:
        ip_str = addrs.get(eth_iface, "no IP")
        tooltip_lines = [f"{eth_iface}: {ip_str}"]
        if vpn_active:
            wg_ips = ", ".join(
                f"{wg}: {addrs.get(wg, 'up')}" for wg in wg_ifaces
            )
            tooltip_lines.append(f"WireGuard: {wg_ips}")
        classes = ["ethernet"] + (["vpn"] if vpn_active else [])
        return {
            "text": f"{ICON_ETH} {eth_iface}{key_suffix}",
            "class": classes,
            "tooltip": "\n".join(tooltip_lines),
        }

    return {
        "text": f"{ICON_WIFI_OFF} disconnected",
        "class": ["disconnected"],
        "tooltip": "Disconnected",
    }


def main() -> int:
    addrs = get_ipv4_addresses()
    wg_ifaces = get_wireguard_interfaces()
    wifi_iface, ssid = get_iwd_connection()
    signal_pct = get_wireless_signal_pct(wifi_iface) if wifi_iface else None
    eth_iface = None if wifi_iface else get_active_ethernet(addrs)
    payload = format_status(
        wifi_iface=wifi_iface,
        ssid=ssid,
        signal_pct=signal_pct,
        eth_iface=eth_iface,
        wg_ifaces=wg_ifaces,
        addrs=addrs,
    )
    print(json.dumps(payload, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
