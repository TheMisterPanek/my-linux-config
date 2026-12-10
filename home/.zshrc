[ -f /usr/share/cachyos-zsh-config/cachyos-config.zsh ] && source /usr/share/cachyos-zsh-config/cachyos-config.zsh

typeset -U path
path=("$HOME/.local/bin" $path)
