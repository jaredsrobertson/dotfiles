# Fish Configuration

# CachyOS defaults — sourced first so user overrides below always win
if test -f /usr/share/cachyos-fish-config/cachyos-config.fish
    source /usr/share/cachyos-fish-config/cachyos-config.fish
end

# --- Editors ---
set -gx EDITOR micro
set -gx VISUAL "codium --wait"
set -gx TERMINAL kitty
set -gx BROWSER zen-browser

# --- Path ---
fish_add_path -g ~/.local/bin

# --- Aliases ---
alias ll='eza -la --icons --group-directories-first'
alias lt='eza -la --icons --tree --level=2'
alias cat='bat'
# WARNING: rg has different flags than grep. -E/-P won't work.
# Use /usr/bin/grep for grep-specific flags.
alias grep='rg'
alias du='dust'
alias top='btop'

# Dotfiles bare repo
alias dotfiles='git --git-dir=$HOME/.dotfiles --work-tree=$HOME'

# Quick config access
alias hyprconf='micro ~/.config/hypr/hyprland.lua'
alias kittyconf='micro ~/.config/kitty/kitty.conf'
alias fishconf='micro ~/.config/fish/config.fish'

# Theme
alias theme='~/.local/bin/theme-switch'

# Power — no wall broadcast on the console during shutdown
alias reboot='systemctl reboot --no-wall'
alias poweroff='systemctl poweroff --no-wall'

# --- Yazi wrapper (cd into directory on exit) ---
function y
    set tmp (mktemp -t "yazi-cwd.XXXXXX")
    yazi $argv --cwd-file="$tmp"
    if set cwd (cat -- "$tmp"); and [ -n "$cwd" ]; and [ "$cwd" != "$PWD" ]
        cd -- "$cwd"
    end
    rm -f -- "$tmp"
end

# --- Zoxide ---
zoxide init fish | source

# --- Greeting ---
function fish_greeting
    fastfetch
end
