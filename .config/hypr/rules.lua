-- =============================================================================
-- rules.lua — Window rules
--
-- hyprlang 0.55's `match:class = ...` block syntax becomes a nested table:
--     match = { class = "...", title = "..." }
-- Effects sit at the top level of the same table alongside `name` / `match`.
--
-- Every hl.window_rule returns a handle with :set_enabled(bool), so rules can
-- be toggled at runtime from `hyprctl eval` if you ever want that.
-- =============================================================================

-- Suppress maximize requests from all apps
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

-- Fix XWayland drag issues
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- -----------------------------------------------------------------------------
-- Float utility windows
--
-- Collapsed from six near-identical blocks into one loop. Each still gets its
-- own rule object and its own name, so `hyprctl rules` output is unchanged.
-- -----------------------------------------------------------------------------
local FLOAT_BY_CLASS = {
    { name = "float-pavucontrol", class = "^(pavucontrol)$" },
    { name = "float-nm-editor",   class = "^(nm-connection-editor)$" },
    { name = "float-polkit",      class = "^(org.kde.polkit)$" },
}

for _, rule in ipairs(FLOAT_BY_CLASS) do
    hl.window_rule({
        name  = rule.name,
        match = { class = rule.class },
        float = true,
    })
end

hl.window_rule({
    name  = "float-dolphin-dialog",
    match = {
        class = "^(org.kde.dolphin)$",
        title = "^(Copy|Move|Delete|Rename|Properties|Progress)",
    },
    float = true,
})

hl.window_rule({
    name  = "float-pip",
    match = { title = "^(Picture-in-Picture)$" },
    float = true,
})

-- -----------------------------------------------------------------------------
-- Sized / positioned windows
--
-- `size` is an expression-vec2: either the string "1440 900" or the array
-- { 1440, 900 }. The array form is used here — no string parsing, and it
-- accepts expression strings per-axis if you ever need e.g. { "monitor_w-40", 900 }.
-- -----------------------------------------------------------------------------

-- Boot terminal — floating centered at 50% size
hl.window_rule({
    name   = "boot-terminal",
    match  = { title = "^(boot-terminal)$" },
    float  = true,
    size   = { 1440, 900 },
    center = true,
})

-- =============================================================================
-- Scratchpads — special workspaces toggled straight by the keybind
-- (hl.dsp.workspace.toggle_special, keybinds.lua). The first toggle creates
-- the workspace empty; the workspace.created hook below then launches its
-- app (once), so a toggle never runs a script or polls hyprctl. The rules
-- keep the windows there (matched by class: kitty --class / Zen remoting
-- name, so title changes never break them). Not "silent": the window opens
-- on the shown scratchpad and takes focus.
-- =============================================================================

local app = require("session").app

local SCRATCHPADS = {
    dropdown = { class = "dropdown",   cmd = "kitty --class dropdown" },
    tmux     = { class = "tmux",       cmd = "kitty --class tmux tmux new -As scratch" },
    ai       = { class = "ai-browser", cmd = "env MOZ_APP_REMOTINGNAME=ai-browser zen-browser -P AI https://claude.ai" },
}

hl.window_rule({
    name      = "dropdown-term",
    match     = { class = "^(dropdown)$" },
    workspace = "special:dropdown",
    float     = true,
    size      = { 1800, 700 },
    center    = true,
})

hl.window_rule({
    name      = "tmux-term",
    match     = { class = "^(tmux)$" },
    workspace = "special:tmux",
    float     = true,
    size      = { 1900, 1170 },
    center    = true,
})

hl.window_rule({
    name      = "ai-browser",
    match     = { class = "^(ai-browser)$" },
    workspace = "special:ai",
    float     = true,
    size      = { 1900, 1170 },
    center    = true,
})

-- workspace.created fires after setup (0.57); the window check keeps a
-- workspace created by a window moving onto it from launching a second app.
hl.on("workspace.created", function(ws)
    local name = ws and ws.name or ""
    local pad = SCRATCHPADS[name:match("^special:(.+)$") or ""]
    if not pad then return end
    for _, w in ipairs(hl.get_windows()) do
        if w.class == pad.class then return end
    end
    hl.exec_cmd(app(pad.cmd))
end)

-- Music panel as a real window (window button in the panel): starts floating
-- at the overlay's size; tile it or move it to any workspace like any window.
hl.window_rule({
    name   = "music-window",
    match  = { title = "^(Music - Quickshell)$" },
    float  = true,
    size   = { 1440, 900 },
    center = true,
})

-- Official Spotify client: audio engine for the music panel, kept out of sight.
-- SUPER+SHIFT+M shows it (needed for login and its settings).
hl.window_rule({
    name      = "spotify-hidden",
    match     = { class = "^(Spotify)$" },
    workspace = "special:music silent",
})

hl.window_rule({
    name   = "cachy-update-term",
    match  = { title = "^(cachy-update)$" },
    float  = true,
    size   = { 1000, 600 },
    center = true,
})

-- =============================================================================
-- Layer rules — QuickShell surfaces animate themselves (components/controls/
-- ShellPanel.qml); Hyprland's layer animation would play on top of it.
-- Namespaces: qs-bar, qs-menu, qs-overlay, qs-osd, qs-notif.
-- =============================================================================

hl.layer_rule({
    name    = "quickshell-no-anim",
    match   = { namespace = "^qs-" },
    no_anim = true,
})
