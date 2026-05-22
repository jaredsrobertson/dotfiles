#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh — Universal dotfiles: fresh-machine setup
#
#   bash bootstrap.sh [git@github.com:jaredsrobertson/dotfiles.git]
#
# Brings a brand-new machine (e.g. the desktop, user `admin`) to a working
# state from the pushed repo. NO content mutation, NO username sed — the repo
# is host-aware; this only detects the host and wires per-user bits.
#
# Flags:
#   --no-packages   skip the package-install step
#   --with-sddm     place SDDM system files (sudo) without prompting
#   --no-sddm       skip SDDM placement
#
# Re-runnable. If the repo is already cloned it pulls instead of cloning.
# =============================================================================
set -uo pipefail   # deliberately NOT -e: this script handles failures itself
                   # and must keep going (one missing package shouldn't abort).

REPO_DEFAULT="git@github.com:jaredsrobertson/dotfiles.git"
GIT_DIR="$HOME/.dotfiles"
WORKTREE="$HOME"
BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

DO_PACKAGES=true
DO_SDDM="prompt"
REPO=""

for arg in "$@"; do
    case "$arg" in
        --no-packages) DO_PACKAGES=false ;;
        --with-sddm)   DO_SDDM=true ;;
        --no-sddm)     DO_SDDM=false ;;
        *)             REPO="$arg" ;;
    esac
done
REPO="${REPO:-$REPO_DEFAULT}"

dotfiles() { git --git-dir="$GIT_DIR" --work-tree="$WORKTREE" "$@"; }
say()     { printf '  %s\n' "$*"; }
section() { printf '\n=== %s ===\n' "$*"; }
warn()    { printf '  ! %s\n' "$*" >&2; }

# =============================================================================
# 1. Clone (or pull) the bare repo
# =============================================================================
section "Repository"
if [[ -d "$GIT_DIR" ]]; then
    say "Existing repo at $GIT_DIR — pulling"
    dotfiles pull --ff-only || warn "pull failed (resolve manually, then re-run)"
else
    say "Cloning $REPO -> $GIT_DIR (bare)"
    if ! git clone --bare "$REPO" "$GIT_DIR"; then
        echo "Error: clone failed. For the PRIVATE repo you must authenticate first" >&2
        echo "  (SSH key added to GitHub, or use an https PAT URL)." >&2
        exit 1
    fi
    dotfiles config status.showUntrackedFiles no

    # Checkout, backing up any pre-existing conflicting files
    mkdir -p "$BACKUP"
    if ! dotfiles checkout 2>/dev/null; then
        say "Backing up conflicting files -> $BACKUP"
        dotfiles checkout 2>&1 | grep -E '^\s+\.' | awk '{print $1}' | while read -r f; do
            [[ -z "$f" ]] && continue
            mkdir -p "$BACKUP/$(dirname "$f")"
            mv "$WORKTREE/$f" "$BACKUP/$f" 2>/dev/null || true
        done
        dotfiles checkout || { echo "Error: checkout still failing" >&2; exit 1; }
    fi
    say "Checked out into \$HOME"
fi

# Wire the bare-repo ignore + quiet status
dotfiles config core.excludesFile "$HOME/.config/git/ignore"
dotfiles config status.showUntrackedFiles no
say "core.excludesFile wired"

# =============================================================================
# 2. Packages  (resilient — never aborts; reports failures at the end)
# =============================================================================
# REVIEW THIS LIST before trusting it. Names occasionally differ between repo
# and AUR; this installs with --needed and continues past any single failure.
#
# NOT in this list (you must provide them yourself):
#   * awww-daemon  — your personal swww fork/rename (the systemd unit calls
#                    /usr/bin/awww-daemon). Build/install it separately.
#   * paru         — AUR helper; install it before running with packages.
#   * mopidy Spotify credentials -> ~/.config/mopidy/credentials.conf (gitignored)
PKGS=(
    # Hyprland ecosystem
    hyprland hyprlock hypridle hyprpolkitagent hyprcursor
    xdg-desktop-portal-hyprland
    # Shell / status bar (quickshell-git + the SUPER+TAB overview module)
    quickshell-git quickshell-overview-git
    # Terminal + CLI
    kitty fish micro fastfetch eza bat ripgrep btop zoxide jq yazi fd dust
    # Audio / music
    wireplumber pipewire pipewire-pulse pavucontrol
    mpv mpc
    mopidy mopidy-mpd mopidy-spotify mopidy-youtube
    # Notifications / clipboard / screenshots / recording
    mako cliphist wl-clipboard grim slurp satty gpu-screen-recorder
    # Network / bluetooth
    networkmanager nm-connection-editor bluez bluez-utils blueman kdeconnect
    # Power / brightness (ddcutil + i2c-tools for desktop DDC/CI)
    power-profiles-daemon brightnessctl ddcutil i2c-tools upower
    # Misc tooling
    inotify-tools
    # Theming
    papirus-icon-theme adw-gtk3 qt6ct kvantum
    # File manager
    dolphin
    # Python deps for the helper scripts
    python-pillow python-dbus python-gobject
    # Login manager
    sddm
)

if $DO_PACKAGES; then
    section "Packages"
    if ! command -v paru &>/dev/null; then
        warn "paru not found — skipping package install. Install paru, then re-run with packages."
    else
        say "Installing ${#PKGS[@]} packages (resilient; review the list in this script)"
        FAILED=()
        for p in "${PKGS[@]}"; do
            if ! paru -S --needed --noconfirm "$p" &>/dev/null; then
                FAILED+=("$p")
            fi
        done
        if (( ${#FAILED[@]} )); then
            warn "These packages did not install (wrong name? AUR? already covered?):"
            printf '      %s\n' "${FAILED[@]}" >&2
            warn "Install/adjust them manually — bootstrap continues."
        else
            say "all packages installed"
        fi
    fi
else
    section "Packages"
    say "skipped (--no-packages)"
fi

# =============================================================================
# 3. Scripts executable
# =============================================================================
section "chmod scripts"
chmod +x "$HOME/.config/scripts/"*.sh 2>/dev/null || true
chmod +x "$HOME/.local/bin/theme-switch" 2>/dev/null || true
say "ok"

# =============================================================================
# 4. Host detection + per-user generated bits
# =============================================================================
section "Host detection"
if [[ -x "$HOME/.config/scripts/host-detect.sh" ]]; then
    HOST="$("$HOME/.config/scripts/host-detect.sh")"
    say "detected: $HOST  (host.conf -> hosts/$HOST.conf)"
else
    warn "host-detect.sh missing — host.conf symlink NOT set (Hyprland will error)"
fi

section "hyprlock background path"
[[ -x "$HOME/.config/scripts/hyprlock-bg.sh" ]] && "$HOME/.config/scripts/hyprlock-bg.sh" >/dev/null \
    && say "wrote hyprlock-bg.conf" || warn "hyprlock-bg.sh missing"

section "Brightness backend"
rm -f "$HOME/.local/state/quickshell/brightness-backend"
if [[ -x "$HOME/.config/scripts/brightness.sh" ]]; then
    if "$HOME/.config/scripts/brightness.sh" has >/dev/null 2>&1; then
        say "backlight present"
    else
        say "no backlight (controls will self-hide; set up ddcutil + i2c group for DDC/CI)"
    fi
fi

# =============================================================================
# 5. Seed theme config files for cold boot
# =============================================================================
# hyprland.conf sources the GENERATED theme/colors.conf and QuickShell needs
# globals/Theme.qml — both are gitignored, so a fresh checkout lacks them and
# would error on first launch. `theme-switch --seed` generates exactly those
# files (no wallpaper / no sudo / no IPC — safe outside a Wayland session).
# On first graphical login, autostart's theme-switch regenerates them properly
# (with wallpaper).
section "Seed theme config (cold boot)"
if [[ -x "$HOME/.local/bin/theme-switch" ]]; then
    "$HOME/.local/bin/theme-switch" --seed || warn "theme seed failed (run 'theme-switch <id> --seed' after login)"
else
    warn "theme-switch missing — Hyprland color source + Theme.qml will be absent on first boot"
fi

# =============================================================================
# 6. Overview module config seed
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
# 7. Enable user services
# =============================================================================
section "User services"
USER_SERVICES=(
    awww-daemon
    systray-monitor
    mako
    mopidy
    notification-logger
    kdeconnect-clipboard-bridge
)
systemctl --user daemon-reload 2>/dev/null || true
for svc in "${USER_SERVICES[@]}"; do
    if systemctl --user enable "$svc.service" &>/dev/null; then
        say "enabled $svc"
    else
        warn "could not enable $svc (unit missing or dep not installed)"
    fi
done
# Optional arch-update timer (provided by the arch-update package, if installed)
systemctl --user enable arch-update.timer &>/dev/null && say "enabled arch-update.timer" || true

# =============================================================================
# 8. SDDM system files (sudo)
# =============================================================================
place_sddm() {
    local THEME_DST="/usr/share/sddm/themes/hypr-greeter"
    local SRC="$HOME/.config/sddm-theme"
    [[ -d "$SRC" ]] || { warn "$SRC missing — skipping SDDM"; return; }

    sudo install -Dm644 "$SRC/10-hyprland.conf"      /etc/sddm.conf.d/10-hyprland.conf
    sudo install -dm755 "$THEME_DST"
    sudo install -m644  "$SRC/Main.qml"              "$THEME_DST/Main.qml"
    sudo install -m644  "$SRC/metadata.desktop"      "$THEME_DST/metadata.desktop"
    sudo install -Dm644 "$SRC/greeter-hyprland.conf" /var/lib/sddm/.config/hypr/hyprland.conf
    sudo chown -R sddm:sddm /var/lib/sddm/.config 2>/dev/null || true
    say "SDDM theme + drop-in + greeter config placed"
    say "(theme.conf colors are written by theme-switch via the passwordless"
    say " update-greeter.sh sudoers rule — set that up separately if you want"
    say " the login screen to follow your theme.)"
}

section "SDDM"
case "$DO_SDDM" in
    true)  place_sddm ;;
    false) say "skipped (--no-sddm)" ;;
    prompt)
        read -rp "  Place SDDM system files now (needs sudo)? [y/N] " ans
        if [[ "$ans" =~ ^[Yy]$ ]]; then place_sddm; else say "skipped"; fi
        ;;
esac

# =============================================================================
# Done
# =============================================================================
section "Bootstrap complete"
say "Drop Spotify creds:  ~/.config/mopidy/credentials.conf  (gitignored)"
say "Verify before logging into the Hyprland session:"
say "  ~/.config/scripts/host-detect.sh        # prints host"
say "  ls -l ~/.config/hypr/host.conf          # -> hosts/<host>.conf"
say "Then log in via SDDM (or 'Hyprland'/'start-hyprland'). After login:"
say "  hyprctl configerrors                    # expect clean"
say "  qs ipc -c overview call overview toggle  # SUPER+TAB overview"
say "If the desktop monitor differs from DP-3 2560x1440, edit"
say "  ~/.config/hypr/hosts/desktop.conf to match 'hyprctl monitors'."
