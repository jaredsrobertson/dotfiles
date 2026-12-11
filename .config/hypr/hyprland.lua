-- =============================================================================
-- Hyprland Configuration — Lua
--
-- Entry point. Hyprland resolves hyprland.lua BEFORE hyprland.conf, so this
-- file taking over is automatic. Rollback = rename this to hyprland.lua.bak.
--
-- package.path is set by Hyprland to:
--     <configdir>/?.lua ; <configdir>/?/init.lua ; <system paths>
-- and every require()'d file is registered with the inotify config watcher,
-- so editing any module below triggers a reload. reload() also clears
-- package.loaded for non-stdlib modules, so requires re-execute each time.
--
-- Host detection is now RUNTIME (see below). hosts/*.lua are plain data
-- modules. The old host.conf symlink and host-detect.sh are obsolete.
-- =============================================================================

local function readLine(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local line = f:read("*l")
    f:close()
    return line
end

-- SMBIOS chassis types that mean "portable". 8 Portable, 9 Laptop,
-- 10 Notebook, 11 Hand Held, 14 Sub Notebook, 30 Tablet, 31 Convertible,
-- 32 Detachable.
local PORTABLE_CHASSIS = {
    [8] = true, [9] = true, [10] = true, [11] = true,
    [14] = true, [30] = true, [31] = true, [32] = true,
}

local function isLaptop()
    local chassis = tonumber(readLine("/sys/class/dmi/id/chassis_type") or "")
    if chassis and PORTABLE_CHASSIS[chassis] then
        return true
    end

    -- Fallback: battery presence. Lua has no readdir, so probe known names.
    for _, name in ipairs({ "BAT0", "BAT1", "BAT2", "BATT", "battery" }) do
        if readLine("/sys/class/power_supply/" .. name .. "/type") then
            return true
        end
    end

    return false
end

local HOST = isLaptop() and "laptop" or "desktop"

-- Order matters: palette must resolve before appearance uses it.
require("env")
require("appearance")
require("hosts." .. HOST)
require("keybinds")
require("rules")
require("autostart")
