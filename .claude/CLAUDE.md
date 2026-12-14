# User memory (all projects)

## Me
Jared. Self-taught dev: Python, JS/TS, React, Firebase, Linux. Terse replies: no filler, fragments fine, exact technical terms. Decide before coding; ask when a choice is mine. YAGNI. Challenge my assumptions.

## Machine
- CachyOS (Arch), Hyprland 0.57 (Lua config only, no hyprlang), QuickShell 0.3.x, kitty, uwsm session.
- Laptop: Lenovo Legion Pro 5 (i7-13700HX, RTX 4070 Laptop, Hybrid GPU). Desktop: 9800X3D + RTX 3080 Ti. Same dotfiles, host detected at runtime.
- My interactive shell is **fish**: commands for me to paste must be fish-compatible. No heredocs in fish; multi-line bash → I copy it and run `wl-paste | bash`. Quote file names with parentheses.
- In fish, `grep`/`cat`/`du`/`top` are abbreviations for rg/bat/dust/btop (interactive only; scripts get the real tools).
- No `sudo` from you (denied). Give me the root command and say what it changes.

## Dotfiles
- Bare repo: `git --git-dir=$HOME/.dotfiles --work-tree=$HOME` (fish function `dotfiles`). Public on GitHub (jaredsrobertson/dotfiles): never commit secrets, tokens, Wi-Fi UUIDs.
- Untracked files are hidden (`status.showUntrackedFiles no`): add new files explicitly.
- Layout: `.config/hypr/*.lua` (hosts/ per machine), `.config/quickshell/` (shell.qml, globals/, components/), `.config/scripts/`, `.local/bin/theme-switch`, `.config/system/` (root helpers, installed by bootstrap.sh to /usr/local/bin), `bootstrap.sh`.
- Theme: `theme-switch` writes generated files (ignored): hypr/theme/colors.lua, kitty current-theme.conf, resolved-colors.json (QuickShell `globals/Theme.qml` reads it live). Edit the generator, not the output.
- Hyprland reloads on any edit to a required .lua file. Check with `hyprctl configerrors`.
- QuickShell reloads on save. Runs as user unit `quickshell` (`systemctl --user restart quickshell`, logs `journalctl --user -u quickshell`). QML in subdirectories must import globals with the right number of `../`.
- Session daemons are user units started by `hypr/autostart.lua` (quickshell, quickshell-overview, cliphist@text/@image, easyeffects, cachy-update-tray, hypridle, hyprpolkitagent, awww-daemon, kdeconnect-clipboard-bridge). Notifications: QuickShell server `globals/Notifs.qml` (no mako). GUI apps launch through `uwsm app --` when `DOTFILES_UWSM=1` (hypr/session.lua).
- Project notes for this setup live in the claude.ai project "cachy-hyprland-dotfiles".

## Testing instructions for me
State preconditions up front (battery/AC, apps to close, mode/brightness), what a test script changes, and how it restores state.
