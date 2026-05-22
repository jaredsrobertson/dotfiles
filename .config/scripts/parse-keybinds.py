#!/usr/bin/env python3
"""
parse-keybinds.py — Parse keybinds.conf for KeybindsOverlay.
Outputs tab-separated lines:
  section\tSectionName
  keybind\tAction Name\tSuper + Key
"""
import re
import os

path = os.path.expanduser("~/.config/hypr/keybinds.conf")

# Friendly names for raw action strings (after stripping paths/ipc prefixes).
CLEAN = {
    "kitty": "Terminal",
    "dolphin": "File manager",
    "kitty -e yazi": "Yazi (file manager)",
    "zen-browser": "Browser",
    "toggleLauncher": "App launcher",
    "toggleKeybinds": "Keybinds reference",
    "toggleMenu": "Settings menu",
    "toggleBarPosition": "Toggle bar position",
    "toggleMusic": "Music",
    "toggleClipboard": "Clipboard history",
    "toggleThemes": "Theme picker",
    "openLauncherCommands": "Power menu",
    "theme-switch next": "Next theme",
    "wallpaper-toggle.sh": "Toggle wallpaper",
    "transparency-toggle.sh global": "Transparency (global)",
    "transparency-toggle.sh window": "Transparency (window)",
    "screenshot.sh region": "Screenshot region",
    "screenshot.sh screen": "Screenshot full",
    "screen-record.sh region": "Record region",
    "screen-record.sh screen": "Record screen",
    "media_osd.sh vol_up": "Volume up",
    "media_osd.sh vol_down": "Volume down",
    "media_osd.sh vol_mute": "Toggle mute",
    "media_osd.sh mic_mute": "Toggle mic mute",
    "media_osd.sh bright_up": "Brightness up",
    "media_osd.sh bright_down": "Brightness down",
    "caps_osd.sh": "Caps Lock indicator",
    "mpc next": "Next track",
    "mpc toggle": "Play / Pause",
    "mpc prev": "Previous track",
    "empty-workspace.sh": "Empty workspace",
    "dropdown-term.sh": "Dropdown terminal",
    "ai-panel.sh": "AI panel",
    "qs ipc -c overview call overview toggle": "Overview",
    "layoutmsg togglesplit": "Toggle split",
    "togglespecialworkspace magic": "Scratchpad",
    "movetoworkspace special:magic": "Move to scratchpad",
    "changegroupactive f": "Next in group",
    "changegroupactive b": "Prev in group",
    "hyprlock": "Lock screen",
    "Exit Hyprland": "Exit Hyprland",
}

DISPATCH = {
    "killactive": "Kill window",
    "togglefloating": "Toggle float",
    "fullscreen": "Fullscreen",
    "pseudo": "Pseudo tile",
    "togglesplit": "Toggle split",
    "togglegroup": "Toggle group",
    "moveoutofgroup": "Move out of group",
    "exit": "Exit Hyprland",
}

in_sub = False
prev_sep = False

for line in open(path):
    s = line.strip()

    if re.match(r"^#\s*=+$", s):
        prev_sep = True
        continue

    if prev_sep and s.startswith("#"):
        sec = s.lstrip("# ").strip()
        if sec:
            print(f"section\t{sec}")
        prev_sep = False
        continue

    prev_sep = False

    if "submap = resize" in s:
        in_sub = True
        continue
    if "submap = reset" in s:
        in_sub = False
        continue
    if in_sub:
        continue

    m = re.match(r"bind\w*\s*=\s*(.+)", s)
    if not m:
        continue

    parts = [x.strip() for x in m.group(1).split(",")]
    if len(parts) < 3:
        continue

    mod = (
        parts[0]
        .replace("$mod", "Super")
        .replace("SHIFT", "Shift")
        .replace("CTRL", "Ctrl")
        .replace("ALT", "Alt")
    )
    key = (
        parts[1]
        .replace("XF86Audio", "")
        .replace("XF86MonBrightness", "")
        .replace("Caps_Lock", "CapsLock")
    )
    disp = parts[2]
    args = parts[3].strip() if len(parts) > 3 else ""

    if disp == "exec":
        act = re.sub(r"~/\.?config/scripts/", "", args)
        act = re.sub(r"~/\S*/", "", act)
        act = act.replace("quickshell ipc call shell ", "")
        if act.startswith("bash -c '"):
            act = act[9:]
    elif disp in DISPATCH:
        act = DISPATCH[disp]
    elif "workspace" in disp:
        act = disp + " " + args
    elif "focus" in disp or "swap" in disp:
        act = disp + " " + args
    else:
        act = (disp + " " + args).strip()

    combo = (mod + " + " + key).strip(" +")
    act = CLEAN.get(act, act)
    print(f"keybind\t{act}\t{combo}")
