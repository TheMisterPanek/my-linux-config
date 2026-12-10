if test -f /usr/share/cachyos-fish-config/cachyos-config.fish
    source /usr/share/cachyos-fish-config/cachyos-config.fish
end

# overwrite greeting
# potentially disabling fastfetch
#function fish_greeting
#    # smth smth
#end

fish_add_path --global "$HOME/.local/bin"

if test -d /var/lib/ollama
    set -gx OLLAMA_MODELS /var/lib/ollama
end
