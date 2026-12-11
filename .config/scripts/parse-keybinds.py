#!/usr/bin/env python3
"""
parse-keybinds.py — keybind list for KeybindsOverlay (SUPER+/).

Source of truth is the live compositor: `hyprctl binds -j`. keybinds.lua tags
each listed bind with  desc = "Section|Label"  or  "Section|Label|Shown combo".
Binds without a desc (and submap binds) are not listed. Order = file order.

Output (tab-separated):
  section\tName
  keybind\tLabel\tSuper + Key
"""
import json
import subprocess
import sys

# modmask bits (xkb): Shift=1, Ctrl=4, Alt=8, Super=64
MODS = ((64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Shift"))

KEY_NAMES = {
    "mouse:272": "LMB",
    "mouse:273": "RMB",
    "grave": "`",
    "slash": "/",
    "bracketleft": "[",
    "bracketright": "]",
    "backspace": "Backspace",
    "escape": "Esc",
    "space": "Space",
    "tab": "Tab",
    "print": "Print",
}


def pretty_key(key: str) -> str:
    name = KEY_NAMES.get(key.lower())
    if name:
        return name
    return key.upper() if len(key) == 1 else key.capitalize()


def main() -> int:
    try:
        raw = subprocess.run(
            ["hyprctl", "binds", "-j"], capture_output=True, text=True, timeout=3
        ).stdout
        binds = json.loads(raw)
    except (OSError, subprocess.SubprocessError, ValueError) as e:
        print(f"parse-keybinds: {e}", file=sys.stderr)
        return 1

    current = None
    for b in binds:
        desc = b.get("description") or ""
        if not desc or b.get("submap"):
            continue
        parts = [p.strip() for p in desc.split("|")]
        if len(parts) == 1:
            sec, label, shown = "Other", parts[0], ""
        else:
            sec, label, shown = parts[0], parts[1], (parts[2] if len(parts) > 2 else "")

        if not shown:
            key = b.get("key") or (f"code:{b['keycode']}" if b.get("keycode") else "?")
            mods = [name for bit, name in MODS if b.get("modmask", 0) & bit]
            shown = " + ".join(mods + [pretty_key(key)])

        if sec != current:
            current = sec
            print(f"section\t{sec}")
        print(f"keybind\t{label}\t{shown}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
