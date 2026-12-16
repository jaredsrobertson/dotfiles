-- =============================================================================
-- keybinds.lua — Keybindings
--
-- Key strings are '+'-separated: "SUPER + SHIFT + left".
-- hyprlang bind flags map to the options table:
--     binde  -> { repeating = true }      bindl -> { locked = true }
--     bindel -> { locked = true, repeating = true }      bindm -> { mouse = true }
--
-- This file is also the data source for the SUPER+/ overlay
-- (parse-keybinds.py reads `hyprctl binds -j`). Use the local bind() helper:
--
--     section("Windows")
--     bind(keys, dispatcher, "Label")                 -- listed under Windows
--     bind(keys, dispatcher, "Label", opts)           -- with bind flags
--     bind(keys, dispatcher, "Label", opts, "Shown")  -- override displayed combo
--     bind(keys, dispatcher)                          -- bound, not listed
--
-- Overlay order = order in this file. Loops (arrows, 1-0) list one row for the
-- whole group via the "Shown" override and leave the rest unlisted.
-- =============================================================================

local MOD  = "SUPER"
local HOME = os.getenv("HOME")
local S    = HOME .. "/.config/scripts/"
local BIN  = HOME .. "/.local/bin/"

local SECTION = "Other"
local function section(name) SECTION = name end

local function bind(keys, dispatcher, label, opts, shown)
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    if label then
        o.desc = SECTION .. "|" .. label .. (shown and ("|" .. shown) or "")
    end
    return hl.bind(keys, dispatcher, o)
end

local function exec(cmd) return hl.dsp.exec_cmd(cmd) end
-- GUI apps get their own unit under uwsm (session.lua); scripts/IPC stay plain
local app = require("session").app
local function run(cmd) return exec(app(cmd)) end
-- QuickShell actions: Hyprland global shortcuts (shell.qml GlobalShortcut,
-- appid "shell"). In-process — no `quickshell ipc` client per key press.
local function qs(name) return hl.dsp.global("shell:" .. name) end

local DIRECTIONS = { "left", "right", "up", "down" }

-- =============================================================================
section("Apps")
-- =============================================================================
bind(MOD .. " + Q",         run("kitty"),                                         "Terminal")
-- Scratchpads: first toggle launches the app (rules.lua workspace.created)
bind(MOD .. " + grave",     hl.dsp.workspace.toggle_special("dropdown"),          "Dropdown terminal")
bind(MOD .. " + Z",         hl.dsp.workspace.toggle_special("tmux"),              "Tmux")
bind(MOD .. " + E",         run("dolphin"),                                       "File manager")
bind(MOD .. " + SHIFT + E", run("kitty -e yazi"),                                 "Terminal file manager")
bind(MOD .. " + B",         run("env MOZ_APP_REMOTINGNAME=zen-default zen-browser"), "Browser")
bind(MOD .. " + A",         hl.dsp.workspace.toggle_special("ai"),                "AI browser")
bind(MOD .. " + SHIFT + A", exec(BIN .. "agent --ptt"),                         "Voice agent: talk (push-to-talk)")
bind(MOD .. " + M",         qs("music"),                                          "Music panel")
bind(MOD .. " + SHIFT + M", hl.dsp.workspace.toggle_special("music"),             "Spotify app")

-- =============================================================================
section("Shell")
-- =============================================================================
bind(MOD .. " + SPACE",     qs("launcher"),         "Launcher")
bind(MOD .. " + Escape",    qs("launcherCommands"), "Command palette")
bind(MOD .. " + O",         qs("menu"),             "Control center")
bind(MOD .. " + SHIFT + V", qs("clipboard"),        "Clipboard history")
bind(MOD .. " + slash",     qs("keybinds"),         "Keybind help")
bind(MOD .. " + SHIFT + O", qs("barPosition"),      "Flip bar position")

-- =============================================================================
section("Windows")
-- =============================================================================
bind(MOD .. " + C", hl.dsp.window.close(),                      "Close window")
bind(MOD .. " + F", hl.dsp.window.fullscreen(),                 "Fullscreen")
bind(MOD .. " + V", hl.dsp.window.float({ action = "toggle" }), "Toggle floating")
bind(MOD .. " + P", hl.dsp.window.pseudo(),                     "Pseudotile")
bind(MOD .. " + J", hl.dsp.layout("togglesplit"),               "Toggle split")
bind("ALT + Tab",   hl.dsp.focus({ last = true }),               "Last window")

for i, dir in ipairs(DIRECTIONS) do
    bind(MOD .. " + " .. dir, hl.dsp.focus({ direction = dir }),
        i == 1 and "Focus window" or nil, nil, "Super + Arrows")
end
for i, dir in ipairs(DIRECTIONS) do
    bind(MOD .. " + SHIFT + " .. dir, hl.dsp.window.swap({ direction = dir }),
        i == 1 and "Swap window" or nil, nil, "Super + Shift + Arrows")
end

-- Resize submap. hl.define_submap's optional auto-reset would exit after the
-- first resize step (binds repeat), so Escape/Return exit explicitly.
bind(MOD .. " + R", hl.dsp.submap("resize"), "Resize mode (Arrows, Esc exits)")

hl.define_submap("resize", function()
    hl.bind("left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }), { repeating = true })
    hl.bind("right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }), { repeating = true })
    hl.bind("up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), { repeating = true })
    hl.bind("down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), { repeating = true })
    hl.bind("escape", hl.dsp.submap("reset"))
    hl.bind("Return", hl.dsp.submap("reset"))
end)

-- One overlay row for both mouse binds
bind(MOD .. " + mouse:272", hl.dsp.window.drag(),   "Drag / resize window", { mouse = true }, "Super + LMB / RMB")
bind(MOD .. " + mouse:273", hl.dsp.window.resize(), nil,                    { mouse = true })

-- =============================================================================
section("Groups")
-- =============================================================================
bind(MOD .. " + I", hl.dsp.group.toggle(), "Toggle group")

for i, dir in ipairs(DIRECTIONS) do
    bind(MOD .. " + SHIFT + CTRL + " .. dir, hl.dsp.window.move({ into_group = dir }),
        i == 1 and "Move into group" or nil, nil, "Super + Ctrl + Shift + Arrows")
end

bind(MOD .. " + SHIFT + I",    hl.dsp.window.move({ out_of_group = true }), "Move out of group")
bind(MOD .. " + bracketright", hl.dsp.group.next(), "Next / previous in group", nil, "Super + [ / ]")
bind(MOD .. " + bracketleft",  hl.dsp.group.prev())

-- =============================================================================
section("Workspaces")
-- =============================================================================
-- i % 10 maps workspace 10 to key 0. Two loops so each label's row stays
-- next to its own group in the overlay.
for i = 1, 10 do
    bind(MOD .. " + " .. (i % 10), hl.dsp.focus({ workspace = i }),
        i == 1 and "Switch to workspace" or nil, nil, "Super + 1-0")
end
for i = 1, 10 do
    bind(MOD .. " + SHIFT + " .. (i % 10), hl.dsp.window.move({ workspace = i }),
        i == 1 and "Move window to workspace" or nil, nil, "Super + Shift + 1-0")
end

bind(MOD .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), "Next / previous workspace", nil, "Super + Scroll")
bind(MOD .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))
bind(MOD .. " + D",          exec(S .. "empty-workspace.sh"),                    "Next empty workspace")
bind(MOD .. " + TAB",        exec("quickshell ipc -c overview call overview toggle"),    "Overview")
bind(MOD .. " + S",          hl.dsp.workspace.toggle_special("magic"),           "Scratchpad")
bind(MOD .. " + SHIFT + S",  hl.dsp.window.move({ workspace = "special:magic" }), "Move to scratchpad")

-- =============================================================================
section("Appearance")
-- =============================================================================
bind(MOD .. " + T",         exec(BIN .. "theme-switch next"),            "Next theme")
bind(MOD .. " + SHIFT + T", qs("themes"),                          "Theme picker")
bind(MOD .. " + W",         exec(S .. "wallpaper-toggle.sh"),            "Toggle wallpaper mode")
bind(MOD .. " + G",         exec(S .. "transparency-toggle.sh global"),  "Cycle transparency (all)")
bind(MOD .. " + SHIFT + G", exec(S .. "transparency-toggle.sh window"),  "Cycle transparency (window)")

-- =============================================================================
section("Capture")
-- =============================================================================
bind("Print",               exec(S .. "screenshot.sh region"),    "Screenshot region")
bind(MOD .. " + Print",     exec(S .. "screenshot.sh screen"),    "Screenshot screen")
bind(MOD .. " + SHIFT + R", exec(S .. "screen-record.sh region"), "Record region (toggle)")
bind(MOD .. " + CTRL + R",  exec(S .. "screen-record.sh screen"), "Record screen (toggle)")
bind(MOD .. " + SHIFT + Print", exec(S .. "ocr.sh"),              "Copy text from region (OCR)")
bind(MOD .. " + SHIFT + C", exec("hyprpicker -a"),                "Pick color")

-- =============================================================================
section("Session")
-- =============================================================================
bind(MOD .. " + backspace", exec("loginctl lock-session"), "Lock")
-- Under uwsm the session must be stopped through uwsm (a bare compositor exit
-- leaves the session units behind); otherwise fall back to the dispatcher.
bind(MOD .. " + SHIFT + Q",
    exec([[sh -c 'uwsm check is-active >/dev/null 2>&1 && exec uwsm stop; hyprctl dispatch "hl.dsp.exit()"']]),
    "Exit Hyprland")

-- =============================================================================
-- Media keys — bound, not listed in the overlay (labelled on the keyboard)
-- =============================================================================
local OSD_REPEAT = { locked = true, repeating = true }
local OSD_ONCE   = { locked = true }

-- Volume: wpctl only; the OSD follows PipeWire (components/osd/Osd.qml).
-- Brightness: brightness.sh up/down also feeds the OSD.
local SINK = "@DEFAULT_AUDIO_SINK@"
bind("XF86AudioRaiseVolume",  exec("wpctl set-volume -l 1.0 " .. SINK .. " 5%+"), nil, OSD_REPEAT)
bind("XF86AudioLowerVolume",  exec("wpctl set-volume " .. SINK .. " 5%-"),        nil, OSD_REPEAT)
bind("XF86AudioMute",         exec("wpctl set-mute " .. SINK .. " toggle"),       nil, OSD_ONCE)
bind("XF86AudioMicMute",      exec("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), nil, OSD_ONCE)
bind("XF86MonBrightnessUp",   exec(S .. "brightness.sh up"),   nil, OSD_REPEAT)
bind("XF86MonBrightnessDown", exec(S .. "brightness.sh down"), nil, OSD_REPEAT)

-- Through the music daemon (via QuickShell): it knows which player is active
-- (YouTube/mpv, Spotify on this computer or on another Connect device)
bind("XF86AudioPlay",  qs("mediaToggle"), nil, OSD_ONCE)
bind("XF86AudioPause", qs("mediaToggle"), nil, OSD_ONCE)
bind("XF86AudioNext",  qs("mediaNext"),   nil, OSD_ONCE)
bind("XF86AudioPrev",  qs("mediaPrev"),   nil, OSD_ONCE)
