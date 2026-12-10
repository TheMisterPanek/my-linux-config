if command -v flatpak >/dev/null
    for install_path in (set -q XDG_DATA_HOME[1]; and echo $XDG_DATA_HOME; or echo $HOME/.local/share)/flatpak /var/lib/flatpak
        set -l share_path $install_path/exports/share
        if not contains $share_path $XDG_DATA_DIRS
            set -x XDG_DATA_DIRS $share_path $XDG_DATA_DIRS
        end
    end
end
