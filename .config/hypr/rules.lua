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

-- Scratch terminals (scripts/scratch-term.sh). Matched by kitty --class, so
-- a title change from fish or tmux never breaks them. Placed on their special
-- workspace by the rule, not by a move after launch (a move targets the
-- *active* window and could grab another one).
hl.window_rule({
    name      = "dropdown-term",
    match     = { class = "^(dropdown)$" },
    workspace = "special:dropdown silent",
    float     = true,
    size      = { 1800, 700 },
    center    = true,
    animation = "slidevert",
})

hl.window_rule({
    name      = "agent-term",
    match     = { class = "^(agent)$" },
    workspace = "special:agent silent",
    float     = true,
    size      = { 1900, 1170 },
    center    = true,
})

-- AI browser panel — lives on its own special workspace
-- "silent" is still a space-separated token inside the workspace string; it is
-- parsed at window-map time, independent of config format.
hl.window_rule({
    name      = "ai-browser",
    match     = { class = "^(ai-browser)$" },
    workspace = "special:ai silent",
    float     = true,
    size      = { 1900, 1170 },
})

-- Music panel as a real window (window button in the panel): starts floating
-- at the overlay's size; tile it or move it to any workspace like any window.
hl.window_rule({
    name   = "music-window",
    match  = { title = "^(Music - Quickshell)$" },
    float  = true,
    size   = { 1200, 800 },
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
