-- =============================================================================
-- Hyprland Configuration — Lua
--
-- Entry point. Hyprland >= 0.57 is Lua-only (hyprlang support removed).
--
-- package.path is set by Hyprland to:
--     <configdir>/?.lua ; <configdir>/?/init.lua ; <system paths>
-- and every require()'d file is registered with the inotify config watcher,
-- so editing any module below triggers a reload. reload() also clears
-- package.loaded for non-stdlib modules, so requires re-execute each time.
--
-- Host detection is RUNTIME (hw.lua). hosts/*.lua hold per-machine GPU,
-- monitor and input settings.
-- =============================================================================

-- Laptop = DMI chassis type, battery fallback (hw.lua). Desktop = everything else.
local HOST = require("hw").isLaptop() and "laptop" or "desktop"

-- Order matters: palette must resolve before appearance uses it.
require("env")
require("session")       -- uwsm detection; keybinds/autostart use .app()
require("appearance")
require("transparency")  -- after appearance: overrides its opacity/blur base
require("hosts." .. HOST)
require("keybinds")
require("rules")
require("power").apply()    -- last: Low Power overrides blur, Gaming adds rules
require("autostart")
