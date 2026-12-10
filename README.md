# my-linux-config

Personal Arch / CachyOS + Hyprland desktop configuration, custom scripts, TUI popups, and utilities.

## Stack

- **Compositor:** Hyprland (configured via Lua in `config/hypr/hyprland.lua`)
- **Bar & Popups:** Waybar with custom Python/TUI popups (`battery_menu.py`, `clipboard_menu.py`, `network_menu.py`, `power_menu.py`)
- **Launcher & Notifications:** `fuzzel`, `mako`, `wob`
- **Terminal & Shell:** `kitty`, `fish` (plus `.bashrc` / `.zshrc`)
- **Editor & Tools:** `nvim` (LazyVim), `btop`, `lazygit`
- **Lock, Idle & Wallpaper:** `hyprlock`, `hypridle`, `swayidle` (`sleep-lock.service`), `hyprpaper`, `hyprsunset`
- **Screenshots & Recording:**
  - `config/hypr/freeze-shot.c` + `screenshot-area.sh` — freezes the screen using `grim` + `gtk-layer-shell`, lets you crop a region directly from the frozen frame without background motion, and copies PNG to `wl-copy`
  - `local/bin/record-screen` — area/screen recording with `wf-recorder` + `slurp`
  - `local/bin/video-to-gif.sh` + Dolphin KIO service menu — converts videos to GIF with Waybar progress status

## Keybindings (Highlights)

| Shortcut | Action |
|---|---|
| `Super + Return` / `Super + T` / `Ctrl + Alt + T` | Open `kitty` |
| `Super + Space` | Open `fuzzel` launcher |
| `Super + E` | Open `yazi` in `kitty` |
| `Super + V` | Clipboard history popup |
| `Super + Q` | Close active window |
| `Super + F` / `Super + Shift + F` | Maximized / fullscreen |
| `Super + Alt + L` | Lock screen (`hyprlock-start.sh`) |
| `Print` / `Shift + Print` / `Super + Shift + S` | Frozen-screen area screenshot (`screenshot-area.sh`) |
| `Ctrl + Print` | Fullscreen screenshot to clipboard (`grim - \| wl-copy`) |
| `Super + Shift + R` / `Super + Alt + R` | Record area / full screen (`record-screen`) |

## Installation

> Intended for Arch Linux / CachyOS. Existing files in `~/.config`, `~/.local/bin`, and `~` are automatically backed up to `~/.config-backup-<timestamp>` before replacement.

```bash
git clone https://github.com/TheMisterPanek/my-linux-config.git ~/my-linux-config
cd ~/my-linux-config
```

Preview what will be copied, backed up and enabled, without changing anything:

```bash
./install.sh --dry-run
```

Install configs + packages + build `freeze-shot`:

```bash
./install.sh --with-packages
```

Or deploy configs only (without running `pacman`):

```bash
./install.sh
```

The installer asks for confirmation before replacing files (`--yes` skips the prompt). Use `--symlink` if you want `~/.config/*` linked directly back to `~/my-linux-config` instead of copied.

## Adapting to your machine

Some parts assume specific hardware or services. Check these before your first login:

| What | Where | Default |
|---|---|---|
| Wallpaper monitor | env `HYPRPAPER_MONITOR` (`local/bin/hyprpaper-random`) | `eDP-1` |
| Battery | env `WAYBAR_BATTERY` | first `/sys/class/power_supply/BAT*` |
| WireGuard interface | env `WG_INTERFACE` | `wg0` (units `wg-quick@wg0.service`, `wg-quick@wg0-ws.service`) |
| Trusted Wi-Fi list for auto-VPN | env `AUTOVPN_TRUSTED_FILE` | `~/.config/autovpn/trusted-ssids.conf` |
| Processes that postpone idle suspend | env `SUSPEND_BLOCKERS` (`config/hypr/suspend-unless-busy.sh`) | `claude agy codex codex-code-mode` |
| Wallpapers | `local/bin/hyprpaper-random`, `wallpaper-fetch` | random images from wallhaven.cc in `~/Pictures/Wallpapers` |

Colors come from [pywal](https://github.com/dylanaraps/pywal); run `wal -i <image>` once so `~/.cache/wal/` exists before starting Waybar.

### Passwordless actions in the popups

The battery charge limit and WireGuard toggles in the Waybar popups call `sudo`. Without a sudoers rule they ask for your password in the popup. To allow only those exact commands, adapt [`docs/sudoers.example`](docs/sudoers.example) and install it with `sudo visudo -f /etc/sudoers.d/waybar-popups`.

## Repository Layout

- `config/` — files deployed to `~/.config/` (`hypr`, `waybar`, `fuzzel`, `kitty`, `mako`, `fish`, `nvim`, `btop`, `lazygit`, `app-icons`, `git`, `wal`, `systemd/user`)
- `local/bin/` — user scripts deployed to `~/.local/bin/`
- `local/share/kio/servicemenus/` — Dolphin right-click service menu
- `home/` — shell startup files (`.bashrc`, `.bash_profile`, `.zshrc`, `.zshenv`)
- `packages.txt` / `aur-packages.txt` — package dependencies
- `install.sh` — automated setup script
- `docs/` — optional system-level snippets (sudoers)

## Contributing

CI runs `shellcheck`, `ruff` and `gitleaks` on every push. To run the same checks before committing: `pip install pre-commit && pre-commit install`.

## License

[MIT](LICENSE), except `config/nvim/`, which is based on the [LazyVim starter](https://github.com/LazyVim/starter) and keeps its Apache-2.0 license (`config/nvim/LICENSE`).
