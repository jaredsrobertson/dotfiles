#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh — Universal dotfiles install / update (one command, both cases)
#
#   curl -fsSL https://raw.githubusercontent.com/jaredsrobertson/dotfiles/main/bootstrap.sh | bash
#   bash bootstrap.sh [git@github.com:jaredsrobertson/dotfiles.git]
#
# Detects the situation and does the right thing:
#   * No ~/.dotfiles            -> FRESH: clone bare, checkout, install packages,
#                                  full setup.
#   * ~/.dotfiles present       -> UPDATE: pull --ff-only, skip packages, setup.
#
# In both cases the idempotent setup steps run (greeter sudoers
# rule, theme seed, user services, QS reload) — they check-then-act, so re-runs
# are safe and no-op what's already correct.
#
# Flags:
#   --no-packages     skip package install even on a fresh machine
#   --with-packages   force package install even on an update
#   --update          force update-mode (pull) even if detection is ambiguous
#   --with-sddm       place SDDM system files (sudo) without prompting
#   --no-sddm         skip SDDM placement
#
# SAFETY: refuses to pull if the dotfiles worktree has uncommitted changes.
# Commit or stash them yourself first — this script never touches your edits.
# =============================================================================
set -uo pipefail   # NOT -e: handles its own failures, must keep going.

REPO_DEFAULT="git@github.com:jaredsrobertson/dotfiles.git"
GIT_DIR="$HOME/.dotfiles"
WORKTREE="$HOME"
BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

DO_PACKAGES="auto"     # auto: yes on fresh, no on update
DO_SDDM="prompt"
FORCE_UPDATE=false
REPO=""

for arg in "$@"; do
    case "$arg" in
        --no-packages)   DO_PACKAGES=false ;;
        --with-packages) DO_PACKAGES=true ;;
        --update)        FORCE_UPDATE=true ;;
        --with-sddm)     DO_SDDM=true ;;
        --no-sddm)       DO_SDDM=false ;;
        -*)              echo "Unknown flag: $arg" >&2; exit 2 ;;
        *)               REPO="$arg" ;;
    esac
done
REPO="${REPO:-$REPO_DEFAULT}"

dotfiles() { git --git-dir="$GIT_DIR" --work-tree="$WORKTREE" "$@"; }
say()     { printf '  %s\n' "$*"; }
section() { printf '\n=== %s ===\n' "$*"; }
warn()    { printf '  ! %s\n' "$*" >&2; }
die()     { printf '\nError: %s\n' "$*" >&2; exit 1; }

# =============================================================================
# 0. Determine mode: FRESH vs UPDATE
# =============================================================================
MODE="fresh"
if [[ -d "$GIT_DIR" ]] || $FORCE_UPDATE; then
    MODE="update"
fi
section "Mode: $MODE"
say "repo: $REPO"

# Resolve package default now that we know the mode
if [[ "$DO_PACKAGES" == "auto" ]]; then
    if [[ "$MODE" == "fresh" ]]; then DO_PACKAGES=true; else DO_PACKAGES=false; fi
fi

# =============================================================================
# 1. Repository: clone (fresh) or pull (update, dirty-refusing)
# =============================================================================
section "Repository"
if [[ "$MODE" == "update" ]]; then
    [[ -d "$GIT_DIR" ]] || die "update-mode but $GIT_DIR missing — run without --update for a fresh clone"

    # SAFETY: refuse to pull over uncommitted local changes.
    dotfiles config status.showUntrackedFiles no
    if ! dotfiles diff --quiet 2>/dev/null || ! dotfiles diff --cached --quiet 2>/dev/null; then
        echo
        warn "Dotfiles worktree has uncommitted changes:"
        dotfiles status --short 2>/dev/null | sed 's/^/      /' >&2
        die "Commit or stash your changes, then re-run. This script will not overwrite local edits."
    fi
    say "worktree clean — pulling"
    dotfiles pull --ff-only || die "pull failed (diverged history?) — resolve manually, then re-run"
    say "up to date"
else
    if command -v git &>/dev/null; then :; else die "git not installed"; fi
    say "Cloning $REPO -> $GIT_DIR (bare)"
    if ! git clone --bare "$REPO" "$GIT_DIR"; then
        echo "Error: clone failed. The default URL is SSH: add your key to GitHub first," >&2
        echo "  or pass https://github.com/jaredsrobertson/dotfiles.git as the argument." >&2
        exit 1
    fi
    dotfiles config status.showUntrackedFiles no
    mkdir -p "$BACKUP"
    if ! dotfiles checkout 2>/dev/null; then
        say "Backing up conflicting files -> $BACKUP"
        dotfiles checkout 2>&1 | grep -E '^\s+\.' | awk '{print $1}' | while read -r f; do
            [[ -z "$f" ]] && continue
            mkdir -p "$BACKUP/$(dirname "$f")"
            mv "$WORKTREE/$f" "$BACKUP/$f" 2>/dev/null || true
        done
        dotfiles checkout || die "checkout still failing — resolve manually"
    fi
    say "Checked out into \$HOME"
fi

# Wire bare-repo ignore + quiet status (idempotent)
dotfiles config core.excludesFile "$HOME/.config/dotfiles/ignore"
dotfiles config status.showUntrackedFiles no
say "core.excludesFile wired"

# =============================================================================
# 2. Packages  (resilient — never aborts; reports failures at the end)
# =============================================================================
PKGS=(
    hyprland hyprlock hypridle hyprpolkitagent hyprcursor hyprpicker
    xdg-desktop-portal-hyprland uwsm
    quickshell-git quickshell-overview-git awww
    kitty fish micro fastfetch eza bat ripgrep btop zoxide jq yazi fd dust
    tmux atuin direnv git-delta github-cli
    wireplumber pipewire pipewire-pulse pavucontrol easyeffects
    mpv yt-dlp playerctl spotify-launcher cava
    libnotify cliphist wl-clipboard grim slurp satty gpu-screen-recorder
    tesseract tesseract-data-eng
    networkmanager nm-connection-editor bluez bluez-utils kdeconnect
    power-profiles-daemon brightnessctl ddcutil i2c-tools upower scx-scheds
    inotify-tools solaar
    papirus-icon-theme adw-gtk3 qt6ct kvantum
    dolphin zen-browser-bin vscodium
    python-pillow python-dbus python-gobject
    sddm
)

if $DO_PACKAGES; then
    section "Packages"
    if ! command -v paru &>/dev/null; then
        warn "paru not found — skipping packages. Install paru, then re-run with --with-packages."
    else
        say "Installing ${#PKGS[@]} packages (resilient; review the list in this script)"
        FAILED=()
        for p in "${PKGS[@]}"; do
            paru -S --needed --noconfirm "$p" &>/dev/null || FAILED+=("$p")
        done
        if (( ${#FAILED[@]} )); then
            warn "Did not install (wrong name? AUR? already covered?):"
            printf '      %s\n' "${FAILED[@]}" >&2
        else
            say "all packages installed"
        fi
    fi
else
    section "Packages"
    say "skipped ($([[ "$MODE" == update ]] && echo 'update mode — use --with-packages to force' || echo '--no-packages'))"
    # A pull can add packages to PKGS (another machine got them first).
    # pacman -T prints the ones not installed (provides count, e.g. -git).
    mapfile -t MISSING < <(pacman -T "${PKGS[@]}" 2>/dev/null)
    if (( ${#MISSING[@]} )); then
        warn "not installed: ${MISSING[*]}"
        warn "re-run with --with-packages (or: paru -S --needed ${MISSING[*]})"
    fi
fi

# =============================================================================
# 2b. Versions: the config is Lua-only (Hyprland >= 0.57)
# =============================================================================
section "Versions"
HYPR_MIN="0.57"
hypr_ver="$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
if [[ -z "$hypr_ver" ]]; then
    warn "could not read the Hyprland version (not installed?)"
elif [[ "$(printf '%s\n' "$HYPR_MIN" "$hypr_ver" | sort -V | head -1)" != "$HYPR_MIN" ]]; then
    warn "Hyprland $hypr_ver < $HYPR_MIN: this config will not load. Run 'paru -Syu' before the next login."
else
    say "Hyprland $hypr_ver"
fi

# =============================================================================
# 3. Scripts executable (idempotent)
# =============================================================================
section "chmod scripts"
chmod +x "$HOME/.config/scripts/"*.sh 2>/dev/null || true
chmod +x "$HOME/.local/bin/theme-switch" "$HOME/.claude/hooks/"*.sh 2>/dev/null || true
say "ok"

# =============================================================================
# 4. Host detection + per-user generated bits (idempotent)
# =============================================================================
section "Host detection"
say "runtime — hyprland.lua reads DMI chassis / battery at parse time, no symlink"

section "hyprlock background path"
[[ -x "$HOME/.config/scripts/hyprlock-bg.sh" ]] && "$HOME/.config/scripts/hyprlock-bg.sh" >/dev/null \
    && say "wrote hyprlock-bg.conf" || warn "hyprlock-bg.sh missing"

section "Brightness backend"
if [[ -x "$HOME/.config/scripts/brightness.sh" ]]; then
    if "$HOME/.config/scripts/brightness.sh" has >/dev/null 2>&1; then
        say "backlight present"
    else
        say "no backlight (controls self-hide; set up ddcutil + i2c group for DDC/CI)"
    fi
fi

# =============================================================================
# 5. Seed theme config files (cold-boot prep + resolved-colors sidecar)
# =============================================================================
section "Seed theme config"
if [[ -x "$HOME/.local/bin/theme-switch" ]]; then
    "$HOME/.local/bin/theme-switch" --seed && say "seeded theme config + resolved-colors.json" \
        || warn "theme seed failed (run 'theme-switch --seed' after review)"
else
    warn "theme-switch missing — color files absent on first boot (QuickShell uses its defaults)"
fi

# =============================================================================
# 6. Overview module config seed (idempotent)
# =============================================================================
section "Overview module config"
OV_USER="$HOME/.config/quickshell/overview/config.json"
OV_EXAMPLE="/etc/xdg/quickshell/overview/config.example.json"
if [[ -f "$OV_USER" ]]; then
    say "config.json already present"
elif [[ -f "$OV_EXAMPLE" ]]; then
    mkdir -p "$(dirname "$OV_USER")"
    cp "$OV_EXAMPLE" "$OV_USER"
    say "seeded from $OV_EXAMPLE"
else
    say "example config not found (install quickshell-overview-git first; harmless until then)"
fi

# =============================================================================
# 7. User services (idempotent)
# =============================================================================
section "User services"
# Enabled for graphical-session.target. The other session units
# (quickshell, cliphist@, easyeffects, …) are started by hypr/autostart.lua.
USER_SERVICES=(
    awww-daemon kdeconnect-clipboard-bridge
)
systemctl --user daemon-reload 2>/dev/null || true
for svc in "${USER_SERVICES[@]}"; do
    systemctl --user enable "$svc.service" &>/dev/null \
        && say "enabled $svc" || warn "could not enable $svc (unit missing or dep absent)"
done
# Cachy-Update's periodic check (the tray applet only reads its result).
systemctl --user enable arch-update.timer &>/dev/null && say "enabled arch-update.timer (Cachy-Update checks)" || true

# =============================================================================
# 7b. Leftovers from older layouts (idempotent; matters on a machine that
#     skipped some updates). Units are disabled; packages are only listed.
# =============================================================================
section "Leftovers"
STALE_UNITS=(mopidy mako systray-monitor notification-logger)
for u in "${STALE_UNITS[@]}"; do
    u="$u.service"
    if systemctl --user is-enabled --quiet "$u" 2>/dev/null || systemctl --user is-active --quiet "$u" 2>/dev/null; then
        systemctl --user disable --now "$u" &>/dev/null && say "disabled $u" || warn "could not disable $u"
    fi
done
# .wants links whose unit file a pull deleted (systemd warns on every reload)
while IFS= read -r link; do
    rm -f "$link" && say "removed dangling ${link#"$HOME"/}"
done < <(find "$HOME/.config/systemd/user" -xtype l 2>/dev/null)
systemctl --user daemon-reload 2>/dev/null || true

# Replaced: Mopidy stack (music daemon), mako (QuickShell notifications),
# blueman (BT page), EnvyControl (BIOS MUX + hw.lua), DMS leftovers.
STALE_PKGS=(mopidy mopidy-spotify mopidy-youtube mopidy-mpd mopidy-rmpc rmpc mako blueman envycontrol dsearch-bin dux-gop)
mapfile -t STALE_INSTALLED < <(pacman -Qq "${STALE_PKGS[@]}" 2>/dev/null)
if (( ${#STALE_INSTALLED[@]} )); then
    warn "no longer used: ${STALE_INSTALLED[*]}"
    warn "remove with: paru -Rns ${STALE_INSTALLED[*]}"
else
    say "none"
fi

# =============================================================================
# 8. SDDM system files + greeter sudoers rule (sudo)
# =============================================================================
# Everything place_sddm installs. The hash of these is stamped after a
# successful placement, so an update re-prompts only when one changed
# (/var/lib/sddm is not readable by the user, so no direct compare).
SDDM_SRC=(
    "$HOME/.config/sddm-theme/10-hyprland.conf"
    "$HOME/.config/sddm-theme/Main.qml"
    "$HOME/.config/sddm-theme/metadata.desktop"
    "$HOME/.config/sddm-theme/greeter-hyprland.lua"
    "$HOME/.config/hypr/hw.lua"
    "$HOME/.config/system/update-greeter"
)
SDDM_STAMP="$HOME/.local/state/dotfiles/sddm.sha256"
sddm_hash() { cat "${SDDM_SRC[@]}" 2>/dev/null | sha256sum | cut -d' ' -f1; }

place_sddm() {
    local THEME_DST="/usr/share/sddm/themes/hypr-greeter"
    local SRC="$HOME/.config/sddm-theme"
    [[ -d "$SRC" ]] || { warn "$SRC missing — skipping SDDM"; return; }

    sudo install -Dm644 "$SRC/10-hyprland.conf"      /etc/sddm.conf.d/10-hyprland.conf
    sudo install -dm755 "$THEME_DST"
    sudo install -m644  "$SRC/Main.qml"              "$THEME_DST/Main.qml"
    sudo install -m644  "$SRC/metadata.desktop"      "$THEME_DST/metadata.desktop"
    sudo install -Dm644 "$SRC/greeter-hyprland.lua"  /var/lib/sddm/.config/hypr/hyprland.lua
    sudo install -Dm644 "$HOME/.config/hypr/hw.lua"  /var/lib/sddm/.config/hypr/hw.lua
    sudo rm -f /var/lib/sddm/.config/hypr/hyprland.conf   # dead hyprlang leftover
    sudo chown -R sddm:sddm /var/lib/sddm/.config 2>/dev/null || true
    say "SDDM theme + drop-in + greeter config placed"

    # Passwordless rule so theme-switch can update greeter colors on switch.
    # Points at a root-owned copy: a rule for a file in $HOME would let any
    # process running as the user rewrite it and become root.
    # visudo -c -f validates ONLY this file; self-cleans if malformed so a bad
    # rule can never wedge sudo. Idempotent: re-running just re-validates.
    sudo install -Dm755 -o root -g root "$HOME/.config/system/update-greeter" /usr/local/bin/update-greeter
    echo "$USER ALL=(root) NOPASSWD: /usr/local/bin/update-greeter" \
        | sudo tee /etc/sudoers.d/theme-greeter >/dev/null
    sudo chmod 440 /etc/sudoers.d/theme-greeter
    if sudo visudo -c -f /etc/sudoers.d/theme-greeter >/dev/null 2>&1; then
        say "greeter sudoers rule installed ($USER)"
        mkdir -p "${SDDM_STAMP%/*}" && sddm_hash > "$SDDM_STAMP"
    else
        sudo rm -f /etc/sudoers.d/theme-greeter
        warn "greeter sudoers rule failed visudo — removed (greeter won't theme)"
    fi
}

section "SDDM"
case "$DO_SDDM" in
    true)  place_sddm ;;
    false) say "skipped (--no-sddm)" ;;
    prompt)
        # On update, skip when nothing placed has changed since the last run.
        if [[ "$MODE" == "update" && -f /usr/share/sddm/themes/hypr-greeter/Main.qml \
              && "$(cat "$SDDM_STAMP" 2>/dev/null)" == "$(sddm_hash)" ]] \
            && sudo -n -l /usr/local/bin/update-greeter &>/dev/null; then
            say "SDDM up to date — skipping; use --with-sddm to force"
        else
            read -rp "  Place SDDM system files now (needs sudo)? [y/N] " ans
            if [[ "$ans" =~ ^[Yy]$ ]]; then place_sddm; else say "skipped"; fi
        fi
        ;;
esac

# =============================================================================
# 8b. Power helper (laptops, sudo): root steps of power-mode.sh + GPU restart
# =============================================================================
place_power() {
    local SRC="$HOME/.config/system/power-helper"
    [[ -f "$SRC" ]] || { warn "$SRC missing — skipping"; return; }
    sudo install -Dm755 -o root -g root "$SRC" /usr/local/bin/power-helper
    # Passwordless for this one root-owned file. visudo -c validates only this
    # file; a bad rule is removed so it can never wedge sudo.
    echo "$USER ALL=(root) NOPASSWD: /usr/local/bin/power-helper" \
        | sudo tee /etc/sudoers.d/power-helper >/dev/null
    sudo chmod 440 /etc/sudoers.d/power-helper
    sudo install -Dm644 "$HOME/.config/system/legion-on-demand.conf" /etc/modprobe.d/legion-on-demand.conf
    if sudo visudo -c -f /etc/sudoers.d/power-helper >/dev/null 2>&1; then
        say "power-helper + sudoers rule installed ($USER)"
    else
        sudo rm -f /etc/sudoers.d/power-helper
        warn "power-helper sudoers rule failed visudo — removed (root power steps skipped)"
    fi
}

section "Power helper"
if ! compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
    say "no battery — skipped"
elif cmp -s "$HOME/.config/system/power-helper" /usr/local/bin/power-helper && [[ -f /etc/sudoers.d/power-helper && -f /etc/modprobe.d/legion-on-demand.conf ]]; then
    say "up to date"
else
    read -rp "  Install/update power-helper (needs sudo)? [y/N] " ans
    if [[ "$ans" =~ ^[Yy]$ ]]; then place_power; else say "skipped"; fi
fi

# =============================================================================
# 9. Reload running session (update only — fresh has no session yet)
# =============================================================================
if [[ "$MODE" == "update" ]]; then
    section "Reload session"
    if systemctl --user is-active --quiet quickshell; then
        systemctl --user restart quickshell && say "restarted quickshell" || true
    else
        say "quickshell unit not running — starts at next login"
    fi
    if pgrep -x Hyprland &>/dev/null || pgrep -x hyprland &>/dev/null; then
        hyprctl reload &>/dev/null && say "hyprctl reload" || true
    fi
fi

# =============================================================================
# Done
# =============================================================================
section "$([[ "$MODE" == fresh ]] && echo 'Bootstrap complete' || echo 'Update complete')"
if [[ "$MODE" == "fresh" ]]; then
    say "Music panel (per machine):  ~/.config/scripts/spotify-connect.py login && ~/.config/scripts/spotify-connect.py reader"
    say "Verify before first Hyprland login:"
    say "  hyprctl configerrors                    # expect clean"
    say "Then log in via SDDM. After login:  hyprctl configerrors  (expect clean)"
else
    say "Pulled + setup re-applied. If glyphs/theme changed, the QS restart above"
    say "should reflect it. Check:  dotfiles status   (expect clean)"
fi

section "AdGuard default DNS"
if [[ -x "$HOME/.config/scripts/set-adguard-dns.sh" ]]; then
    if grep -q '94.140.14.14' < <(resolvectl status 2>/dev/null); then
        say "AdGuard already set as global DNS"
    else
        "$HOME/.config/scripts/set-adguard-dns.sh" && say "AdGuard DNS configured" \
            || warn "AdGuard DNS setup failed — run set-adguard-dns.sh manually"
    fi
else
    warn "set-adguard-dns.sh missing"
fi
