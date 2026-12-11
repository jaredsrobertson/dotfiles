-- =============================================================================
-- Host: desktop  "mainframe"  (AMD 9800X3D + Nvidia RTX 3080 Ti)
--
-- Selected at RUNTIME by hyprland.lua via chassis/battery detection.
-- No touchpad / gestures on desktop.
-- =============================================================================

-- Primary + any display. `preferred` reads each panel's best advertised mode
-- from EDID (resolution + refresh), so no hardcoded 144-vs-165 to drift.
-- Scale is a user preference, not hardware-detectable, so it stays explicit.
-- Add an explicit hl.monitor({ output = "<connector>", ... }) ABOVE this if
-- you attach a second display needing different settings.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = 1,
})
