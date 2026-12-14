-- =============================================================================
-- env.lua — Environment variables
--
-- hl.env(name, value)          sets the var
-- hl.env(name, value, true)    ALSO pushes it to systemd --user and the dbus
--                              activation environment (replaces a manual
--                              `systemctl --user import-environment` exec).
--
-- hl.env is reload-safe: on a non-first-launch it compares against getenv()
-- and no-ops if unchanged, so reloads don't re-spawn the dbus helper.
-- =============================================================================

-- --- Nvidia ---
-- LIBVA_DRIVER_NAME / __GLX_VENDOR_LIBRARY_NAME intentionally unset: libva and
-- glvnd pick the driver of the GPU in use (Intel in Hybrid, NVIDIA otherwise).
-- NVD_BACKEND is read only by nvidia-vaapi-driver; harmless elsewhere.
-- The laptop's GPU pick (AQ_DRM_DEVICES) lives in hosts/laptop.lua.
hl.env("NVD_BACKEND", "direct")

-- --- Cursor ---
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- --- Wayland / Toolkit ---
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("SDL_VIDEODRIVER", "wayland")
hl.env("CLUTTER_BACKEND", "wayland")

-- --- Session ---
-- XDG_CURRENT_DESKTOP is exported to systemd/dbus here (third arg), which is
-- half of what autostart.lua's dbus-update-activation-environment call did.
-- That exec is kept for WAYLAND_DISPLAY, which Hyprland sets itself and
-- therefore isn't declared here.
hl.env("XDG_CURRENT_DESKTOP", "Hyprland", true)
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

hl.env("QS_NO_RELOAD_POPUP", "1")
