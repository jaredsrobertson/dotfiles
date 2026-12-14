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

# Everything below is for interactive shells only
status is-interactive; or return

# --- Abbreviations ---
# abbr, not alias: expands on Space/Enter so the real command is visible and
# lands in history; pasted or scripted commands keep the real tools
# (grep stays grep, cat stays cat).
abbr -a cat  bat
abbr -a grep rg
abbr -a du   dust
abbr -a top  btop
abbr -a ll   'eza -la --icons --group-directories-first'
abbr -a lt   'eza -la --icons --tree --level=2'

# Quick config access
abbr -a hyprconf  'micro ~/.config/hypr/hyprland.lua'
abbr -a kittyconf 'micro ~/.config/kitty/kitty.conf'
abbr -a fishconf  'micro ~/.config/fish/config.fish'
abbr -a theme     '~/.local/bin/theme-switch'

# Dotfiles bare repo (function: works in scripts and pipes too)
function dotfiles --wraps git
    git --git-dir=$HOME/.dotfiles --work-tree=$HOME $argv
end

# Power — no wall broadcast on the console during shutdown
alias reboot='systemctl reboot --no-wall'
alias poweroff='systemctl poweroff --no-wall'

# --- tmux: attach to (or create) a session named after this directory ---
#   t          session "<dir name>"
#   t name     session "name"
function t
    set -l name (string replace -a . _ -- (basename $PWD))
    test -n "$argv[1]"; and set name $argv[1]
    tmux new-session -A -s $name
end

# --- Yazi wrapper (cd into directory on exit) ---
function y
    set tmp (mktemp -t "yazi-cwd.XXXXXX")
    yazi $argv --cwd-file="$tmp"
    if set cwd (command cat -- "$tmp"); and [ -n "$cwd" ]; and [ "$cwd" != "$PWD" ]
        cd -- "$cwd"
    end
    rm -f -- "$tmp"
end

# --- Tools ---
zoxide init fish | source
command -q direnv; and direnv hook fish | source
command -q atuin; and atuin init fish --disable-up-arrow | source

# --- Greeting ---
# Inside tmux the image logo can't be drawn: use fastfetch's text Tux.
function fish_greeting
    if set -q TMUX
        fastfetch --logo linux --logo-type builtin
    else
        fastfetch
    end
end
