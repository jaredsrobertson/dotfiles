#!/usr/bin/env bash
# =============================================================================
# scratch-term.sh — toggle a kitty scratchpad on its own special workspace
#
#   scratch-term.sh <name> [command...]
#
# The window gets Wayland app_id <name> (kitty --class), so the shell or tmux
# changing the title never breaks matching. A window rule in rules.lua with
# class ^(<name>)$ places it on special:<name> silently; this script only
# launches it once and toggles the workspace.
#
#   dropdown  SUPER+grave  plain shell
#   tmux      SUPER+Z      tmux session "scratch" (persists; Claude Code etc.)
# =============================================================================

NAME="${1:?usage: scratch-term.sh <name> [command...]}"
shift

toggle() {
    hyprctl dispatch 'hl.dsp.workspace.toggle_special("'"$NAME"'")' >/dev/null
}

exists() {
    hyprctl clients -j | jq -e --arg c "$NAME" 'any(.[]; .class == $c)' >/dev/null 2>&1
}

if exists; then
    toggle
    exit 0
fi

# Own systemd unit under uwsm (DOTFILES_UWSM is set by hypr/session.lua).
# shellcheck disable=SC2086
${DOTFILES_UWSM:+uwsm app --} kitty --class "$NAME" "$@" &

# Reveal once mapped (cold kitty start can take a few hundred ms).
for _ in $(seq 1 25); do
    sleep 0.1
    if exists; then
        toggle
        exit 0
    fi
done

exit 1
