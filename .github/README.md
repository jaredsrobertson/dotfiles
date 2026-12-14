# dotfiles

CachyOS + Hyprland (Lua config) + QuickShell, shared by two machines:

| Host | Hardware | Detected by |
|---|---|---|
| laptop | Lenovo Legion Pro 5, i7-13700HX, RTX 4070 Laptop (Hybrid/Discrete MUX) | DMI chassis / battery |
| desktop | 9800X3D, RTX 3080 Ti | everything else |

Host config: `.config/hypr/hosts/<host>.lua`, picked at runtime by `hyprland.lua`.

## Install / update

```sh
curl -fsSL https://raw.githubusercontent.com/jaredsrobertson/dotfiles/main/bootstrap.sh | bash
```

Bare repo in `~/.dotfiles`, work tree `~`. Fish: `dotfiles status`, `dotfiles add <file>` (untracked files are hidden; add explicitly).

Flags: `--no-packages`, `--with-packages`, `--update`, `--with-sddm`, `--no-sddm`. Re-running is safe; it refuses to pull over uncommitted changes.

## What needs sudo (bootstrap asks)

- SDDM theme + greeter config, `/usr/local/bin/update-greeter` + sudoers rule (theme colors on the login screen)
- Laptop: `/usr/local/bin/power-helper` + sudoers rule, `/etc/modprobe.d/legion-on-demand.conf`
- AdGuard DNS (NetworkManager + resolved drop-ins)

Root helpers are copied root-owned from `.config/system/`; nothing in `$HOME` runs as root.

## Per machine, once

- `~/.config/scripts/spotify-connect.py login` and `... reader`, sign in to `spotify-launcher` (music panel)
- `~/.config/scripts/setup-autologin.sh enable` (optional: autologin + hyprlock as login screen)
- `~/.config/git/local` for private git settings (untracked)
- `gh auth login` (git credentials)

## Layout

| Path | What |
|---|---|
| `.config/hypr/` | Hyprland Lua: env, appearance, transparency, power, keybinds, rules, autostart |
| `.config/systemd/user/` | Session daemons (QuickShell, clipboard, EasyEffects, …) started by autostart.lua |
| `.config/quickshell/` | Bar, control center, launcher, clipboard, keybinds, themes, music panel |
| `.config/scripts/` | Glue: power modes, idle, brightness, screenshots, music daemon |
| `.local/bin/theme-switch` | Theme engine: one JSON in `.config/themes/` → Hyprland, QuickShell, kitty, mako, hyprlock, SDDM, GTK, VSCodium |
| `.config/system/` | Root helpers (installed by bootstrap) |
| `.claude/` | Claude Code: user CLAUDE.md, settings (permissions, hooks), hooks |

Keybind help in session: `SUPER + /`.
