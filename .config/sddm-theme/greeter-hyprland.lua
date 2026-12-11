-- =============================================================================
-- Hyprland config — SDDM greeter session (Lua, Hyprland >= 0.55)
-- Install to: /var/lib/sddm/.config/hypr/hyprland.lua
--
-- Replaces greeter-hyprland.conf. The hyprlang file is what triggers the
-- "config format deprecated" notice on the login screen, and hyprlang support
-- is gone entirely in Hyprland 0.57.
-- =============================================================================

-- Nvidia (RTX 4070 Laptop / RTX 3080 Ti)
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
hl.env("NVD_BACKEND", "direct")

-- GPU pin. Desktop card0 is the 9800X3D iGPU (no display). Must be the
-- /dev/dri/cardN form: AQ_DRM_DEVICES splits on ':' so by-path names break.
hl.env("AQ_DRM_DEVICES", "/dev/dri/card1")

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
