#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="${HOME}/.config-backup-$(date +%Y%m%d_%H%M%S)"
INSTALL_PKGS=false
USE_SYMLINKS=false
DRY_RUN=false
ASSUME_YES=false

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --with-packages   Install pacman packages from packages.txt (and AUR if paru is available)
  --symlink         Symlink files from this repo into ~/.config and ~/.local instead of copying
  -n, --dry-run     Print what would be done without changing anything
  -y, --yes         Do not ask for confirmation before replacing existing files
  -h, --help        Show this help message
EOF
}

for arg in "$@"; do
    case "$arg" in
        --with-packages) INSTALL_PKGS=true ;;
        --symlink) USE_SYMLINKS=true ;;
        -n|--dry-run) DRY_RUN=true ;;
        -y|--yes) ASSUME_YES=true ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; usage; exit 1 ;;
    esac
done

# Run a command, or only print it in --dry-run mode.
run() {
    if [ "$DRY_RUN" = true ]; then
        printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}

if [ "$DRY_RUN" = false ] && [ "$ASSUME_YES" = false ]; then
    cat <<EOF
This will deploy the configuration from ${REPO_DIR} into ${HOME}.
Existing files that are replaced are moved to ${BACKUP_DIR}.
Run with --dry-run first to see exactly what changes.
EOF
    read -r -p "Continue? [y/N] " reply
    case "$reply" in
        [yY]|[yY][eE][sS]) ;;
        *) echo "Aborted."; exit 1 ;;
    esac
fi

backup_if_needed() {
    local target="$1"
    if [ -e "$target" ] || [ -L "$target" ]; then
        local rel="${target#"${HOME}/"}"
        local dest="${BACKUP_DIR}/${rel}"
        run mkdir -p "$(dirname "$dest")"
        run mv "$target" "$dest"
    fi
}

deploy_item() {
    local src="$1"
    local dst="$2"
    run mkdir -p "$(dirname "$dst")"
    backup_if_needed "$dst"
    if [ "$USE_SYMLINKS" = true ]; then
        run ln -s "$src" "$dst"
    else
        run cp -a "$src" "$dst"
    fi
}

if [ "$INSTALL_PKGS" = true ]; then
    echo "==> Installing official packages from packages.txt..."
    mapfile -t PKGS < <(grep -Ev '^\s*(#|$)' "${REPO_DIR}/packages.txt")
    if [ "${#PKGS[@]}" -gt 0 ]; then
        run sudo pacman -S --needed "${PKGS[@]}"
    fi

    if command -v paru >/dev/null 2>&1 && [ -f "${REPO_DIR}/aur-packages.txt" ]; then
        mapfile -t AUR_PKGS < <(grep -Ev '^\s*(#|$)' "${REPO_DIR}/aur-packages.txt")
        if [ "${#AUR_PKGS[@]}" -gt 0 ]; then
            echo "==> Installing AUR packages from aur-packages.txt..."
            run paru -S --needed "${AUR_PKGS[@]}"
        fi
    fi
fi

echo "==> Deploying ~/.config directories..."
for item in "${REPO_DIR}/config/"*; do
    name="$(basename "$item")"
    if [ "$name" = "systemd" ]; then
        continue
    fi
    deploy_item "$item" "${HOME}/.config/${name}"
done

if [ -d "${REPO_DIR}/config/systemd/user" ]; then
    echo "==> Deploying systemd user units..."
    run mkdir -p "${HOME}/.config/systemd/user"
    for unit in "${REPO_DIR}/config/systemd/user/"*; do
        deploy_item "$unit" "${HOME}/.config/systemd/user/$(basename "$unit")"
    done
fi

echo "==> Deploying ~/.local/bin scripts..."
run mkdir -p "${HOME}/.local/bin"
for binfile in "${REPO_DIR}/local/bin/"*; do
    run chmod +x "$binfile"
    deploy_item "$binfile" "${HOME}/.local/bin/$(basename "$binfile")"
done

run ln -sf "${HOME}/.config/hypr/screenshot-area.sh" "${HOME}/.local/bin/screenshot-area"
run ln -sf "${HOME}/.config/app-icons/app-icons" "${HOME}/.local/bin/app-icons"

# Waybar imports pywal colors relative to its style.css; point that at the wal cache.
run ln -sfn "${HOME}/.cache/wal/colors-waybar.css" "${HOME}/.config/waybar/colors-waybar.css"

if [ -d "${REPO_DIR}/local/share/kio/servicemenus" ]; then
    echo "==> Deploying Dolphin service menus..."
    run mkdir -p "${HOME}/.local/share/kio/servicemenus"
    for sm in "${REPO_DIR}/local/share/kio/servicemenus/"*; do
        deploy_item "$sm" "${HOME}/.local/share/kio/servicemenus/$(basename "$sm")"
    done
fi

echo "==> Deploying shell dotfiles..."
for hf in "${REPO_DIR}/home/".*; do
    base="$(basename "$hf")"
    [ "$base" = "." ] || [ "$base" = ".." ] && continue
    deploy_item "$hf" "${HOME}/${base}"
done

if command -v gcc >/dev/null 2>&1 && command -v pkg-config >/dev/null 2>&1; then
    if pkg-config --exists gtk+-3.0 gtk-layer-shell-0; then
        echo "==> Building freeze-shot..."
        # shellcheck disable=SC2046
        run gcc -O2 -Wall -Wextra "${HOME}/.config/hypr/freeze-shot.c" \
            -o "${HOME}/.local/bin/freeze-shot" \
            $(pkg-config --cflags --libs gtk+-3.0 gtk-layer-shell-0) -lm
    fi
fi

if command -v systemctl >/dev/null 2>&1; then
    echo "==> Enabling systemd user units..."
    run systemctl --user daemon-reload || true
    run systemctl --user enable sleep-lock.service hypridle.service wallpaper-fetch.timer 2>/dev/null || true
fi

if [ -d "$BACKUP_DIR" ]; then
    echo "==> Previous files backed up to: $BACKUP_DIR"
fi
echo "==> Done! Reload Hyprland or log in to start using the configuration."
