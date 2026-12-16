-- =============================================================================
-- hw.lua — hardware probes from sysfs (pure Lua, no process spawns at parse)
--
-- Shared by hyprland.lua (host pick), hosts/*.lua (GPU pick) and the SDDM
-- greeter config (bootstrap.sh installs a copy next to it).
--
--   hw.readLine(path)          first line of a file, or nil
--   hw.isLaptop()              DMI chassis type, battery probe fallback
--   hw.cards()                 { intel = n, nvidia = n, amd = n } -> /dev/dri/cardN
--   hw.renders()               same for render nodes   -> /dev/dri/renderDN
--   hw.card(n)                 "/dev/dri/card" .. n
--   hw.externalConnected(n)    any HDMI/DP connector on cardN connected
--
-- Card numbers shuffle between boots (no early KMS), so they are looked up on
-- every launch. AQ_DRM_DEVICES must use /dev/dri/cardN: it splits on ':', so
-- /dev/dri/by-path names break.
-- =============================================================================

local M = {}

function M.readLine(path)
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

function M.isLaptop()
    local chassis = tonumber(M.readLine("/sys/class/dmi/id/chassis_type") or "")
    if chassis and PORTABLE_CHASSIS[chassis] then
        return true
    end

    -- Fallback: system battery. Lua has no readdir, so probe known names.
    -- (Peripheral batteries — mice, controllers — use other names.)
    for _, name in ipairs({ "BAT0", "BAT1", "BAT2", "BATT", "battery" }) do
        if M.readLine("/sys/class/power_supply/" .. name .. "/type") then
            return true
        end
    end

    return false
end

local VENDORS = { ["0x8086"] = "intel", ["0x10de"] = "nvidia", ["0x1002"] = "amd" }

-- First node number of each vendor among /sys/class/drm/<prefix><n>
local function scan(prefix, first)
    local found = {}
    for n = first, first + 15 do
        local vendor = VENDORS[M.readLine("/sys/class/drm/" .. prefix .. n .. "/device/vendor") or ""]
        if vendor and not found[vendor] then
            found[vendor] = n
        end
    end
    return found
end

function M.cards()   return scan("card", 0) end
function M.renders() return scan("renderD", 128) end
function M.card(n)   return "/dev/dri/card" .. n end

local EXTERNAL = { "HDMI-A-1", "HDMI-A-2", "DP-1", "DP-2", "DP-3", "DP-4" }

function M.externalConnected(card)
    for _, conn in ipairs(EXTERNAL) do
        if M.readLine("/sys/class/drm/card" .. card .. "-" .. conn .. "/status") == "connected" then
            return true
        end
    end
    return false
end

return M
