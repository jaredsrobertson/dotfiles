-- =============================================================================
-- autostart.lua — startup processes
--
-- CRITICAL: everything here MUST live inside hl.on("hyprland.start", ...).
--
-- There is no exec-once in Lua. A bare top-level hl.exec_cmd() runs on EVERY
-- config parse, which includes every `hyprctl reload` — and theme-switch calls
-- reload on every theme change. Outside this handler you would spawn a second
-- QuickShell crash-loop, a second hypridle, and duplicate cliphist watchers
-- each time you pressed SUPER+T.
--
-- hyprland.start fires once off the compositor start bus. Handlers registered
-- on a later reload never fire, which is exactly exec-once semantics.
--
-- Long bracket strings ([==[ ... ]==]) are used for the shell one-liners so the
-- embedded quotes and $ need no escaping. Commands run under /bin/sh -c.
-- =============================================================================

local HOME = os.getenv("HOME")
local S    = HOME .. "/.config/scripts/"
local BIN  = HOME .. "/.local/bin/"

hl.on("hyprland.start", function()
    -- Login lock (autologin setups): FIRST, before anything else is on screen.
    -- No-op unless scripts/setup-autologin.sh enabled it on this machine.
    hl.exec_cmd(S .. "login-lock.sh")

    -- Session / portal setup (must run first — services need WAYLAND_DISPLAY).
    -- XDG_CURRENT_DESKTOP is already exported by env.lua's hl.env(..., true);
    -- WAYLAND_DISPLAY is set by Hyprland itself, so it still needs this.
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")

    -- Ensure persistent state directory exists
    hl.exec_cmd("mkdir -p " .. HOME .. "/.local/state/quickshell")

    -- Wallpaper daemon (systemd handles restart)
    hl.exec_cmd("systemctl --user start awww-daemon")

    -- Apply current theme (sets wallpaper, generates configs, reads persisted
    -- wallpaper mode). Note the guard now checks for theme/colors.LUA — the
    -- hyprlang colors.conf is no longer what the config reads.
    hl.exec_cmd([==[bash -c '[ -f ~/.local/state/quickshell/theme-wallpaper.png ] && [ -f ~/.config/hypr/theme/colors.lua ] || ~/.local/bin/theme-switch "$(cat ~/.config/themes/.current 2>/dev/null || echo tokyo-night)"' &>/dev/null]==])

    -- Status bar (restart on crash, min 5s between restarts).
    -- Copies staged Theme.qml before each launch so QS always boots with the
    -- latest theme. SIGTERM/SIGINT trap ensures clean exit during shutdown
    -- (prevents a respawn fight with systemd).
    hl.exec_cmd([==[bash -c 'RUNNING=true; trap "RUNNING=false; pkill -x quickshell 2>/dev/null; exit 0" SIGTERM SIGINT SIGHUP; while $RUNNING; do [ -f ~/.local/state/quickshell/Theme.qml.staged ] && cp ~/.local/state/quickshell/Theme.qml.staged ~/.config/quickshell/globals/Theme.qml; S=$(date +%s); quickshell 2>/dev/null; $RUNNING || exit 0; E=$(($(date +%s) - S)); [ $E -lt 5 ] && sleep $((5 - E)); done' &>/dev/null]==])

    -- Notifications + history logger (systemd handles restart)
    hl.exec_cmd("systemctl --user start mako")
    hl.exec_cmd("systemctl --user start notification-logger")

    -- Restore transparency mode from persistent state. Delayed so Hyprland is
    -- fully initialized before the hyprctl eval calls land.
    hl.exec_cmd("bash -c 'sleep 2 && " .. S .. "transparency-toggle.sh apply' &>/dev/null")

    -- Idle management. systemd-cat sends hypridle + hyprlock output to the
    -- journal (journalctl --user -t hypridle) instead of /dev/null.
    hl.exec_cmd("systemd-cat -t hypridle hypridle")

    -- Clipboard history
    hl.exec_cmd("wl-paste --type text --watch cliphist store &>/dev/null")
    hl.exec_cmd("wl-paste --type image --watch cliphist store &>/dev/null")

    -- Authentication agent
    hl.exec_cmd("hyprpolkitagent &>/dev/null")

    -- Music server (systemd handles restart + credentials merge)
    hl.exec_cmd("systemctl --user start mopidy")

    -- Speaker DSP in the background, no window. Presets and per-device
    -- autoload live in ~/.local/share/easyeffects.
    hl.exec_cmd("easyeffects --service-mode --hide-window &>/dev/null")

    -- Session windows
    hl.exec_cmd("kitty --title boot-terminal")
    hl.exec_cmd("qs -c overview")

    hl.exec_cmd("solaar --window=hide &>/dev/null")

    -- Update tray applet (bar's pinned update icon). It exits for good if no
    -- StatusNotifierWatcher is on the bus yet — which is why the stock XDG
    -- autostart entry fails at login — so wait (max 10s) for QuickShell (the
    -- tray host/watcher) to claim the name first.
    hl.exec_cmd([==[sh -c 'for i in $(seq 100); do busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1 && break; sleep 0.1; done; for c in cachy-update arch-update; do command -v "$c" >/dev/null 2>&1 && exec "$c" --tray; done' >/dev/null 2>&1]==])
end)
