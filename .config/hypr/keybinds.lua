-- =============================================================================
-- keybinds.lua — Keybindings
--
-- Key strings are '+'-separated and whitespace-trimmed: "SUPER + SHIFT + left".
-- hyprlang bind flags become an options table (third arg):
--     bind   -> {}
--     binde  -> { repeating = true }
--     bindl  -> { locked = true }
--     bindel -> { locked = true, repeating = true }
--     bindm  -> { mouse = true }
-- The source enforces: mouse is exclusive with repeating/release/locked, and
-- release/long_press are incompatible with repeating.
--
-- Every bind carries a `desc`, stored in bind metadata and exposed through
-- `hyprctl binds -j`. That is a real data source — KeybindsOverlay can read it
-- instead of regex-scraping this file via parse-keybinds.py.
-- =============================================================================

local MOD  = "SUPER"
local HOME = os.getenv("HOME")
local S    = HOME .. "/.config/scripts/"
local BIN  = HOME .. "/.local/bin/"

-- Shorthand: quickshell IPC toggles, of which there are seven.
local function qsToggle(method)
    return hl.dsp.exec_cmd("quickshell ipc call shell " .. method)
end

-- =========================
-- Launch
-- =========================
hl.bind(MOD .. " + Q",         hl.dsp.exec_cmd("kitty"),                              { desc = "Terminal" })
hl.bind(MOD .. " + C",         hl.dsp.window.close(),                                 { desc = "Close window" })
hl.bind(MOD .. " + E",         hl.dsp.exec_cmd("dolphin"),                            { desc = "File manager" })
hl.bind(MOD .. " + SHIFT + E", hl.dsp.exec_cmd("kitty -e yazi"),                      { desc = "File manager (yazi)" })
hl.bind(MOD .. " + B",         hl.dsp.exec_cmd("MOZ_APP_REMOTINGNAME=zen-default zen-browser"), { desc = "Browser" })
hl.bind(MOD .. " + M",         qsToggle("toggleMusic"),                               { desc = "Music panel" })
hl.bind(MOD .. " + SPACE",     qsToggle("toggleLauncher"),                            { desc = "Launcher" })
hl.bind(MOD .. " + V",         hl.dsp.window.float({ action = "toggle" }),            { desc = "Toggle floating" })
hl.bind(MOD .. " + F",         hl.dsp.window.fullscreen(),                            { desc = "Fullscreen" })
hl.bind(MOD .. " + P",         hl.dsp.window.pseudo(),                                { desc = "Pseudotile" })
hl.bind(MOD .. " + J",         hl.dsp.layout("togglesplit"),                          { desc = "Toggle split" })

-- =========================
-- Focus / move (arrow keys)
-- =========================
local DIRECTIONS = {
    { key = "left",  dir = "left" },
    { key = "right", dir = "right" },
    { key = "up",    dir = "up" },
    { key = "down",  dir = "down" },
}

for _, d in ipairs(DIRECTIONS) do
    hl.bind(MOD .. " + " .. d.key,
        hl.dsp.focus({ direction = d.dir }),
        { desc = "Focus " .. d.dir })

    hl.bind(MOD .. " + SHIFT + " .. d.key,
        hl.dsp.window.swap({ direction = d.dir }),
        { desc = "Swap window " .. d.dir })

    hl.bind(MOD .. " + SHIFT + CTRL + " .. d.key,
        hl.dsp.window.move({ into_group = d.dir }),
        { desc = "Move into group " .. d.dir })
end

-- =========================
-- Resize submap
--
-- NOTE: hl.define_submap accepts an optional reset-submap string as the second
-- argument, which auto-exits after ANY bind in the submap fires. That is wrong
-- here — resize binds repeat — so escape/Return are bound explicitly instead.
-- =========================
hl.bind(MOD .. " + R", hl.dsp.submap("resize"), { desc = "Resize mode" })

hl.define_submap("resize", function()
    hl.bind("left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }), { repeating = true })
    hl.bind("right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }), { repeating = true })
    hl.bind("up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), { repeating = true })
    hl.bind("down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), { repeating = true })

    hl.bind("escape", hl.dsp.submap("reset"), { desc = "Exit resize mode" })
    hl.bind("Return", hl.dsp.submap("reset"), { desc = "Exit resize mode" })
end)

-- =========================
-- Workspaces
--
-- 20 hyprlang lines collapse to one loop. i % 10 maps workspace 10 to key 0.
-- =========================
for i = 1, 10 do
    local key = i % 10

    hl.bind(MOD .. " + " .. key,
        hl.dsp.focus({ workspace = i }),
        { desc = "Workspace " .. i })

    hl.bind(MOD .. " + SHIFT + " .. key,
        hl.dsp.window.move({ workspace = i }),
        { desc = "Move to workspace " .. i })
end

-- Scroll through workspaces
hl.bind(MOD .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { desc = "Next workspace" })
hl.bind(MOD .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }), { desc = "Previous workspace" })

-- Scratchpad
hl.bind(MOD .. " + S",         hl.dsp.workspace.toggle_special("magic"),          { desc = "Scratchpad" })
hl.bind(MOD .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }), { desc = "Move to scratchpad" })
hl.bind(MOD .. " + D",         hl.dsp.exec_cmd(S .. "empty-workspace.sh"),        { desc = "Next empty workspace" })

-- =========================
-- Mouse
-- =========================
hl.bind(MOD .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true, desc = "Drag window" })
hl.bind(MOD .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, desc = "Resize window" })

-- =========================
-- Media / Hardware (OSD via QuickShell)
-- =========================
local OSD_REPEAT = { locked = true, repeating = true }
local OSD_ONCE   = { locked = true }

hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd(S .. "media_osd.sh vol_up"),      OSD_REPEAT)
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd(S .. "media_osd.sh vol_down"),    OSD_REPEAT)
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd(S .. "media_osd.sh vol_mute"),    OSD_REPEAT)
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd(S .. "media_osd.sh bright_up"),   OSD_REPEAT)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(S .. "media_osd.sh bright_down"), OSD_REPEAT)
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd(S .. "media_osd.sh mic_mute"),    OSD_ONCE)

-- Media playback — direct mpc for instant response (Spotify-focused)
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("mpc next"),   OSD_ONCE)
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("mpc toggle"), OSD_ONCE)
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("mpc toggle"), OSD_ONCE)
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("mpc prev"),   OSD_ONCE)

-- Caps Lock OSD
hl.bind("Caps_Lock", hl.dsp.exec_cmd(S .. "caps_osd.sh"), OSD_ONCE)

-- =========================
-- Screenshots (copy to clipboard + notification)
-- =========================
hl.bind("Print",             hl.dsp.exec_cmd(S .. "screenshot.sh region"), { desc = "Screenshot region" })
hl.bind(MOD .. " + Print",   hl.dsp.exec_cmd(S .. "screenshot.sh screen"), { desc = "Screenshot screen" })

-- =========================
-- Overlays / QuickShell controls
-- =========================
hl.bind(MOD .. " + SHIFT + V", qsToggle("toggleClipboard"),   { desc = "Clipboard history" })
hl.bind(MOD .. " + slash",     qsToggle("toggleKeybinds"),    { desc = "Keybind help" })
hl.bind(MOD .. " + SHIFT + T", qsToggle("toggleThemes"),      { desc = "Theme picker" })
hl.bind(MOD .. " + O",         qsToggle("toggleMenu"),        { desc = "Control center" })
hl.bind(MOD .. " + SHIFT + O", qsToggle("toggleBarPosition"), { desc = "Flip bar position" })
hl.bind(MOD .. " + Escape",    qsToggle("openLauncherCommands"), { desc = "Command palette" })

-- =========================
-- Theme + Wallpaper
-- =========================
hl.bind(MOD .. " + T", hl.dsp.exec_cmd(BIN .. "theme-switch next"),   { desc = "Next theme" })
hl.bind(MOD .. " + W", hl.dsp.exec_cmd(S .. "wallpaper-toggle.sh"),   { desc = "Toggle wallpaper mode" })

-- =========================
-- Transparency (window opacity + blur)
-- =========================
hl.bind(MOD .. " + G",         hl.dsp.exec_cmd(S .. "transparency-toggle.sh global"), { desc = "Cycle global transparency" })
hl.bind(MOD .. " + SHIFT + G", hl.dsp.exec_cmd(S .. "transparency-toggle.sh window"), { desc = "Cycle window transparency" })

-- =========================
-- Session
-- =========================
hl.bind(MOD .. " + backspace",  hl.dsp.exec_cmd("loginctl lock-session"), { desc = "Lock" })
hl.bind(MOD .. " + SHIFT + Q",  hl.dsp.exit(),               { desc = "Exit Hyprland" })

-- =========================
-- Screen recording (toggle)
-- =========================
hl.bind(MOD .. " + SHIFT + R", hl.dsp.exec_cmd(S .. "screen-record.sh region"), { desc = "Record region" })
hl.bind(MOD .. " + CTRL + R",  hl.dsp.exec_cmd(S .. "screen-record.sh screen"), { desc = "Record screen" })

-- =========================
-- Misc launchers
-- =========================
hl.bind(MOD .. " + TAB",   hl.dsp.exec_cmd("qs ipc -c overview call overview toggle"), { desc = "Overview" })
hl.bind(MOD .. " + grave", hl.dsp.exec_cmd(S .. "dropdown-term.sh"),                   { desc = "Dropdown terminal" })
hl.bind(MOD .. " + A",     hl.dsp.exec_cmd(S .. "ai-panel.sh"),                        { desc = "AI browser panel" })

-- =========================
-- Window grouping (tabbed containers)
-- =========================
hl.bind(MOD .. " + I",            hl.dsp.group.toggle(),                        { desc = "Toggle group" })
hl.bind(MOD .. " + SHIFT + I",    hl.dsp.window.move({ out_of_group = true }),  { desc = "Move out of group" })
hl.bind(MOD .. " + bracketright", hl.dsp.group.next(),                          { desc = "Next in group" })
hl.bind(MOD .. " + bracketleft",  hl.dsp.group.prev(),                          { desc = "Previous in group" })
