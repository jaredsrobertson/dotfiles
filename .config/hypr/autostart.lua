-- =============================================================================
-- autostart.lua — session start
--
-- Everything here lives inside hl.on("hyprland.start", ...): there is no
-- exec-once in Lua, and a bare hl.exec_cmd() runs on EVERY config parse
-- (every reload, including each theme switch).
--
-- Long-running daemons are systemd user units (~/.config/systemd/user, plus
-- the units hypridle and hyprpolkitagent ship): restart on failure, logs in
-- the journal (journalctl --user -u <unit>), stopped with the session
-- (PartOf=graphical-session.target). Started explicitly below, after the
-- environment import, so they see the same env as Hyprland's children, with
-- or without uwsm. (awww and the KDE Connect bridge are also enabled by
-- bootstrap; starting them again is a no-op.) Notifications are QuickShell's
-- own server (globals/Notifs.qml).
-- =============================================================================

local HOME = os.getenv("HOME")
local S    = HOME .. "/.config/scripts/"
local app  = require("session").app

local UNITS = table.concat({
    "quickshell", "quickshell-overview",
    "kdeconnect-clipboard-bridge",
    "hypridle", "hyprpolkitagent",
    "cliphist@text", "cliphist@image",
    "easyeffects", "cachy-update-tray",
}, " ")

hl.on("hyprland.start", function()
    -- Login lock (autologin setups): FIRST, before anything else is on screen.
    -- No-op unless scripts/setup-autologin.sh enabled it on this machine.
    hl.exec_cmd(S .. "login-lock.sh")

    -- One ordered chain:
    --   1. hand Hyprland's environment (WAYLAND_DISPLAY, QT_*, cursor, …) to
    --      systemd + dbus, so units see what Hyprland children see
    --   2. wallpaper daemon, then (first boot only) generate theme files —
    --      theme-switch paints the wallpaper, so awww must be up first
    --   3. start the other units
    hl.exec_cmd([==[sh -c '
        dbus-update-activation-environment --systemd --all
        systemctl --user start awww-daemon
        [ -f ~/.local/state/quickshell/theme-wallpaper.png ] && [ -f ~/.config/hypr/theme/colors.lua ] \
            || ~/.local/bin/theme-switch "$(cat ~/.config/themes/.current 2>/dev/null || echo tokyo-night)"
        systemctl --user start --no-block ]==] .. UNITS .. [==[
    ' >/dev/null 2>&1]==])

    -- Power mode: re-apply the saved mode's system side (ppd profile,
    -- nvidia-powerd, scx). The Hyprland side was already read with the config.
    hl.exec_cmd(S .. "power-mode.sh restore")

    -- Session window
    hl.exec_cmd(app("kitty --title boot-terminal"))
end)
