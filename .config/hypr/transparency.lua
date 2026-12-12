-- =============================================================================
-- transparency.lua — window transparency presets (solid / blur / glass)
--
-- Single source of truth for the three global modes. Two entry points:
--
--   1. Config load (require from hyprland.lua, after appearance): applies the
--      mode persisted in ~/.local/state/quickshell/transparency-mode, so every
--      reload (theme switch, config edit, login) comes back in the right mode.
--      No post-reload re-apply, no sleep, no opaque flash.
--
--   2. Runtime (scripts/transparency-toggle.sh):
--        hyprctl eval 'require("transparency").apply("blur")'
--      The script writes the state file first, so a reload at any point
--      lands on the same mode.
--
-- Per-window overrides (SUPER+SHIFT+G) stay in the script: they are
-- session-scoped window props, not config.
-- =============================================================================

local M = {}

M.PRESETS = {
    solid = {
        active_opacity   = 1.0,
        inactive_opacity = 1.0,
        blur = { enabled = false },
    },
    blur = {
        active_opacity   = 0.97,
        inactive_opacity = 0.90,
        blur = { enabled = true, xray = true, passes = 2 },
    },
    glass = {
        active_opacity   = 0.95,
        inactive_opacity = 0.85,
        blur = { enabled = false, xray = false, passes = 1 },
    },
}

local STATE_FILE = (os.getenv("HOME") or "") .. "/.local/state/quickshell/transparency-mode"

function M.current()
    local f = io.open(STATE_FILE, "r")
    if not f then return "solid" end
    local mode = (f:read("*l") or ""):match("^%s*(%a+)")
    f:close()
    return M.PRESETS[mode] and mode or "solid"
end

function M.apply(mode)
    if not M.PRESETS[mode] then mode = "solid" end
    hl.config({ decoration = M.PRESETS[mode] })
end

M.apply(M.current())

return M
