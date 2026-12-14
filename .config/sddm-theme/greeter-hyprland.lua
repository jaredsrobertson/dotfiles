-- =============================================================================
-- Hyprland config — SDDM greeter session (Lua, Hyprland >= 0.55)
-- Install to: /var/lib/sddm/.config/hypr/hyprland.lua
--
-- Replaces greeter-hyprland.conf. The hyprlang file is what triggers the
-- "config format deprecated" notice on the login screen, and hyprlang support
-- is gone entirely in Hyprland 0.57.
-- =============================================================================

-- GPU pick (AQ_DRM_DEVICES), detected per boot from sysfs:
--   Intel iGPU + NVIDIA  -> "intel:nvidia"   laptop in Hybrid (panel on Intel)
--   NVIDIA only          -> "nvidia"         laptop in Discrete, desktop
-- Other vendors are ignored: the desktop's 9800X3D iGPU (AMD) has no display.
-- Card numbers are not stable across boots (no early KMS), so they are looked
-- up, not hardcoded. Must be /dev/dri/cardN: AQ_DRM_DEVICES splits on ':', so
-- by-path names break. Same logic as hypr/hosts/laptop.lua.
local function readLine(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local line = f:read("*l")
    f:close()
    return line
end

local intel, nvidia
for n = 0, 15 do
    local vendor = readLine("/sys/class/drm/card" .. n .. "/device/vendor")
    if vendor == "0x8086" and not intel then
        intel = "/dev/dri/card" .. n
    elseif vendor == "0x10de" and not nvidia then
        nvidia = "/dev/dri/card" .. n
    end
end

if intel and nvidia then
    hl.env("AQ_DRM_DEVICES", intel .. ":" .. nvidia)
elseif nvidia or intel then
    hl.env("AQ_DRM_DEVICES", nvidia or intel)
end

-- Wayland
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")

-- Wildcard: whatever panel the machine has
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

hl.config({
    general = {
        border_size   = 0,
        gaps_in       = 0,
        gaps_out      = 0,
        allow_tearing = false,
    },
    decoration = {
        rounding = 0,
        shadow   = { enabled = false },
        blur     = { enabled = false },
    },
    animations = { enabled = false },
    input = {
        kb_layout          = "us",
        numlock_by_default = true,
    },
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        mouse_move_enables_dpms  = true,
        key_press_enables_dpms   = true,
    },
})

-- No autostart: SDDM manages the greeter process.
