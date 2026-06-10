#!/usr/bin/env bash
# =============================================================================
# set-adguard-dns.sh — Make AdGuard the system-wide authoritative resolver.
#
# Stack: NetworkManager + systemd-resolved. Three layers must align or the
# per-link DHCP DNS shadows the global config (the trap this hit before):
#
#   1. NM hands DNS to resolved        -> /etc/NetworkManager/conf.d/dns-resolved.conf
#                                         [main] dns=systemd-resolved
#   2. resolved routes ALL domains to  -> /etc/systemd/resolved.conf.d/adguard.conf
#      the global AdGuard servers          DNS=...  Domains=~.  (the ~. is what
#                                           makes Global authoritative, not just
#                                           a fallback for link-less interfaces)
#   3. resolv.conf points at the stub  -> /etc/resolv.conf -> stub-resolv.conf
#      so glibc actually asks resolved
#
# Idempotent. Re-runnable. Needs sudo. VERIFIES before reporting success.
# The QuickShell DNS menu can still override per-connection on top of this.
# =============================================================================
set -uo pipefail

RESOLVED_DIR="/etc/systemd/resolved.conf.d"
RESOLVED_DROPIN="$RESOLVED_DIR/adguard.conf"
NM_DIR="/etc/NetworkManager/conf.d"
NM_DROPIN="$NM_DIR/dns-resolved.conf"
STUB="/run/systemd/resolve/stub-resolv.conf"
RESOLV="/etc/resolv.conf"

ADGUARD_PRIMARY="94.140.14.14"
ADGUARD_DNS="94.140.14.14 94.140.15.15"

say()  { printf '  %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
die()  { printf '\nError: %s\n' "$*" >&2; exit 1; }

# --- Preconditions ----------------------------------------------------------
systemctl is-active --quiet systemd-resolved \
    || die "systemd-resolved is not active — this script targets resolved."

# --- 1. NetworkManager -> hand DNS to resolved ------------------------------
say "Configuring NetworkManager to use systemd-resolved..."
sudo install -dm755 "$NM_DIR"
sudo tee "$NM_DROPIN" >/dev/null << 'EOF'
# Auto-installed by set-adguard-dns.sh
# NM registers per-link DNS WITH resolved instead of clobbering resolv.conf.
[main]
dns=systemd-resolved
EOF
sudo chmod 644 "$NM_DROPIN"

# --- 2. resolved -> AdGuard, authoritative for all domains ------------------
say "Writing resolved global AdGuard config (Domains=~. for authority)..."
sudo install -dm755 "$RESOLVED_DIR"
sudo tee "$RESOLVED_DROPIN" >/dev/null << EOF
# Auto-installed by set-adguard-dns.sh — system-wide authoritative resolver.
# Domains=~. routes ALL domain queries to these servers, overriding the
# per-link DHCP DNS that would otherwise shadow Global.
# FallbackDNS empty = AdGuard or nothing (no silent fallback to Google/CF).
# Per-connection overrides (QuickShell DNS menu) still win on their link.
[Resolve]
DNS=$ADGUARD_DNS
Domains=~.
FallbackDNS=
EOF
sudo chmod 644 "$RESOLVED_DROPIN"

# --- 3. resolv.conf -> resolved stub symlink --------------------------------
# A 'foreign' (regular file) resolv.conf means glibc bypasses resolved. Repoint
# it at the stub so resolution actually flows through resolved's routing.
if [[ -L "$RESOLV" && "$(readlink -f "$RESOLV")" == "$(readlink -f "$STUB" 2>/dev/null)" ]]; then
    say "resolv.conf already -> resolved stub"
else
    if [[ -e "$STUB" ]]; then
        say "Repointing resolv.conf -> $STUB"
        sudo ln -sf "$STUB" "$RESOLV"
    else
        warn "stub $STUB missing — resolved may not be fully started; skipping symlink"
    fi
fi

# --- Apply ------------------------------------------------------------------
say "Restarting systemd-resolved + NetworkManager..."
sudo systemctl restart systemd-resolved
sudo systemctl restart NetworkManager
sleep 2   # let NM re-establish links + re-register DNS with resolved

# =============================================================================
# VERIFY — do not report success unless AdGuard is genuinely in the path.
# =============================================================================
echo
say "=== Verification ==="
FAIL=0

# (a) Global DNS lists AdGuard
GLOBAL_DNS="$(resolvectl status 2>/dev/null | awk '/Global/{g=1} g&&/DNS Servers:/{print; exit}')"
if resolvectl status 2>/dev/null | grep -qE "Global" \
   && resolvectl dns 2>/dev/null | grep -q "$ADGUARD_PRIMARY"; then
    say "[ok]   resolvectl dns shows AdGuard ($ADGUARD_PRIMARY)"
else
    warn "[FAIL] AdGuard not present in resolvectl dns output"
    FAIL=1
fi

# (b) Domains=~. routing is active (Global has the catch-all route domain)
if resolvectl domain 2>/dev/null | grep -q '~\.'; then
    say "[ok]   Domains=~. routing active (Global is authoritative)"
else
    warn "[FAIL] ~. routing not active — per-link DNS may still shadow AdGuard"
    FAIL=1
fi

# (c) resolv.conf points at the stub
if [[ -L "$RESOLV" ]]; then
    say "[ok]   resolv.conf is a symlink -> $(readlink "$RESOLV")"
else
    warn "[warn] resolv.conf is not a symlink (mode 'foreign') — glibc may bypass resolved"
    # not fatal if NM dns=systemd-resolved is managing it, but flag it
fi

# (d) Live query routes through resolved (not a direct link DNS)
QOUT="$(resolvectl query example.com 2>&1)"
if echo "$QOUT" | grep -q 'example.com'; then
    say "[ok]   query resolves: $(echo "$QOUT" | grep -m1 'example.com' | awk '{print $2}')"
else
    warn "[FAIL] query for example.com failed"
    FAIL=1
fi

echo
if [[ "$FAIL" -eq 0 ]]; then
    say "SUCCESS — AdGuard is the system-wide authoritative resolver."
    say "Inspect anytime:  resolvectl status"
    exit 0
else
    warn "INCOMPLETE — one or more checks failed. AdGuard is NOT reliably in the path."
    warn "Inspect:  resolvectl status   /   resolvectl dns   /   resolvectl domain"
    warn "Do NOT treat this machine as AdGuard-protected until the FAILs clear."
    exit 1
fi
