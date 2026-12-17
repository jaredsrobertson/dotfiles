#!/usr/bin/env bash
# =============================================================================
# setup-agent.sh — local AI stack, same script on desktop and laptop (NVIDIA):
#   Ollama (CUDA) sized to the detected GPU, agent venv (+ voice libs),
#   Claude Code, Open WebUI (browser) and Alpaca (GTK) chat front ends.
#
#   ~/.config/scripts/setup-agent.sh [flags]
#
# Over SSH, run it inside tmux so a dropped link can't kill it half-way:
#   ssh desktop -t 'tmux new -A -s agent-setup ~/.config/scripts/setup-agent.sh'
#
# Downloads NO models (LLM, voice, embedding). Pull your own:
#   ollama pull <name>; then set [llm].model in ~/.config/agent/local.toml
#   agent --fetch-voice      (voice models, when you want voice)
#
# Non-interactive: one sudo password at the start (skipped if cached or with
# --no-sudo), then no prompts. Idempotent: every step checks first; re-run
# after a dotfiles pull or a GPU change. Log: ~/.local/state/agent/setup.log
#
# Flags:
#   --no-voice        skip voice Python deps (portaudio, whisper, piper, oww)
#   --no-webui        skip Open WebUI
#   --no-alpaca       skip Alpaca (and flatpak)
#   --upgrade-ui      upgrade Open WebUI + Alpaca to their latest versions
#   --enable-voice    enable + start the agent-voice user service
#   --no-sudo         skip root steps (packages, ollama drop-in, services)
#   --no-check        skip the final `agent --check`
#
# Root changes (what sudo is for):
#   pacman -S --needed: ollama-cuda uv tailscale openssh curl bubblewrap [flatpak] [portaudio]
#   /etc/systemd/system/ollama.service.d/override.conf  (generated per GPU)
#   systemctl enable --now ollama tailscaled
# =============================================================================
set -uo pipefail   # NOT -e: each step reports its own failure, the rest go on.

CFG_DIR="$HOME/.config/agent"
DATA="$HOME/.local/share/agent"
VENV="$DATA/venv"
STATE="$HOME/.local/state/agent"
PYVER="3.11"                  # openWakeWord -> tflite-runtime: no wheels past 3.11
WEBUI_DIR="$HOME/.local/share/open-webui"
WEBUI_PY="3.12"               # open-webui: >=3.11,<3.13
ALPACA_ID="com.jeffser.Alpaca"
OVERRIDE_DST="/etc/systemd/system/ollama.service.d/override.conf"

VOICE=true; WEBUI=true; ALPACA=true; UPGRADE_UI=false
ENABLE_VOICE=false; SUDO=true; CHECK=true
for arg in "$@"; do
    case "$arg" in
        --no-voice)     VOICE=false ;;
        --no-webui)     WEBUI=false ;;
        --no-alpaca)    ALPACA=false ;;
        --upgrade-ui)   UPGRADE_UI=true ;;
        --enable-voice) ENABLE_VOICE=true ;;
        --no-sudo)      SUDO=false ;;
        --no-check)     CHECK=false ;;
        -h|--help)      sed -n '2,32p' "$0"; exit 0 ;;
        *)              echo "Unknown argument: $arg" >&2; exit 2 ;;
    esac
done

mkdir -p "$STATE/backups" "$DATA"
exec > >(tee -a "$STATE/setup.log") 2>&1
printf '\n##### setup-agent %s #####\n' "$(date -Is)"

say()     { printf '  %s\n' "$*"; }
section() { printf '\n=== %s ===\n' "$*"; }
warn()    { printf '  ! %s\n' "$*" >&2; WARNED+=("$*"); }
die()     { printf '\nError: %s\n' "$*" >&2; exit 1; }
WARNED=()
webui_ver() { "$WEBUI_DIR/venv/bin/python" -c 'import importlib.metadata as m; print(m.version("open-webui"))' 2>/dev/null; }

# =============================================================================
# 0. Preconditions + hardware
# =============================================================================
section "Machine"
[[ $EUID -ne 0 ]] || die "run as your user, not root (sudo is used per step)"
command -v pacman &>/dev/null || die "pacman not found — this targets CachyOS/Arch"
[[ -f "$CFG_DIR/config.toml" ]] || die "$CFG_DIR/config.toml missing — pull dotfiles first"
[[ -z "${TMUX:-}" && -n "${SSH_CONNECTION:-}" ]] \
    && warn "over SSH without tmux: a dropped link kills the run (re-run is safe, but use tmux)"

# Same rule as hypr/hw.lua: a battery means laptop.
if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then ROLE=laptop; else ROLE=desktop; fi
RAM_GIB=$(awk '/^MemTotal:/ {printf "%d", $2/1048576 + 0.5}' /proc/meminfo)

# NVIDIA only (both machines).
GPU_NAME=""; VRAM_MIB=0
if command -v nvidia-smi &>/dev/null \
    && IFS=, read -r GPU_NAME VRAM_MIB < <(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>/dev/null | head -1) \
    && [[ -n "$GPU_NAME" ]]; then
    GPU_NAME="${GPU_NAME# }"; VRAM_MIB="${VRAM_MIB// /}"
else
    die "nvidia-smi failed: no working NVIDIA driver (check: nvidia-smi; pacman -Q | grep nvidia)"
fi

# Ollama sizing from VRAM. KV cache is q8_0 with flash attention, so these
# context lengths leave most of the card for weights.
if   (( VRAM_MIB >= 11000 )); then CTX=32768
elif (( VRAM_MIB >=  7500 )); then CTX=16384
else                               CTX=8192
fi
# Laptop: unload sooner so the dGPU can power down on battery (hybrid mode).
if [[ $ROLE == laptop ]]; then KEEP_ALIVE=5m; else KEEP_ALIVE=30m; fi

say "role:   $ROLE"
say "GPU:    $GPU_NAME, $(( (VRAM_MIB + 512) / 1024 )) GiB VRAM"
say "RAM:    $RAM_GIB GiB (a model larger than VRAM spills into RAM: runs, but slower)"
say "Ollama: context $CTX, keep-alive $KEEP_ALIVE"

# =============================================================================
# 1. sudo: ask once, keep alive for the run
# =============================================================================
if $SUDO; then
    section "sudo"
    if sudo -n true 2>/dev/null; then
        say "cached"
    elif [[ -t 0 ]]; then
        sudo -v || die "sudo failed (or re-run with --no-sudo)"
    else
        warn "no TTY for the sudo password: root steps skipped (ssh -t, or run in tmux)"
        SUDO=false
    fi
    if $SUDO; then
        ( while kill -0 $$ 2>/dev/null; do sudo -n true; sleep 50; done ) &>/dev/null &
        KEEPALIVE=$!
        trap 'kill $KEEPALIVE 2>/dev/null' EXIT
    fi
fi

# =============================================================================
# 2. Packages (official repos)
# =============================================================================
section "Packages"
PKGS=(ollama-cuda uv tailscale openssh curl bubblewrap)
$VOICE  && PKGS+=(portaudio)
$ALPACA && PKGS+=(flatpak)
mapfile -t MISSING < <(pacman -T "${PKGS[@]}" 2>/dev/null)
if (( ${#MISSING[@]} == 0 )); then
    say "all present: ${PKGS[*]}"
elif $SUDO; then
    say "installing: ${MISSING[*]}"
    sudo pacman -S --needed --noconfirm "${MISSING[@]}" || warn "pacman failed for: ${MISSING[*]}"
else
    warn "missing (no sudo): ${MISSING[*]} — sudo pacman -S --needed ${MISSING[*]}"
fi

# =============================================================================
# 3. Ollama service: generated drop-in + enable
# =============================================================================
section "Ollama service"
OVERRIDE_NEW="$STATE/ollama-override.conf"
cat > "$OVERRIDE_NEW" <<EOF
# Generated by ~/.config/scripts/setup-agent.sh for this machine ($ROLE,
# $GPU_NAME, $(( (VRAM_MIB + 512) / 1024 )) GiB). Re-run the script to regenerate.
[Service]
# Localhost only: agent, Open WebUI and Alpaca use 127.0.0.1; the other
# machine goes through SSH, never an exposed API.
Environment="OLLAMA_HOST=127.0.0.1:11434"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_CONTEXT_LENGTH=$CTX"
Environment="OLLAMA_KEEP_ALIVE=$KEEP_ALIVE"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
EOF
if $SUDO; then
    OLLAMA_CHANGED=false
    if sudo cmp -s "$OVERRIDE_NEW" "$OVERRIDE_DST"; then
        say "drop-in up to date"
    else
        sudo install -Dm644 -o root -g root "$OVERRIDE_NEW" "$OVERRIDE_DST" \
            && say "drop-in installed: $OVERRIDE_DST" || warn "drop-in install failed"
        sudo systemctl daemon-reload
        OLLAMA_CHANGED=true
    fi
    if ! systemctl is-enabled --quiet ollama 2>/dev/null; then
        sudo systemctl enable --now ollama && say "enabled + started ollama" || warn "could not enable ollama"
    elif $OLLAMA_CHANGED || ! systemctl is-active --quiet ollama; then
        sudo systemctl restart ollama && say "restarted ollama" || warn "could not restart ollama"
    else
        say "ollama enabled + running"
    fi
    if ! systemctl is-enabled --quiet tailscaled 2>/dev/null; then
        sudo systemctl enable --now tailscaled && say "enabled tailscaled" || warn "could not enable tailscaled"
    fi
else
    say "skipped (no sudo); generated drop-in left at $OVERRIDE_NEW"
fi

API="http://127.0.0.1:11434"
for _ in $(seq 1 30); do curl -fsS "$API/api/version" &>/dev/null && break; sleep 1; done
if curl -fsS "$API/api/version" &>/dev/null; then
    NMODELS=$(ollama list 2>/dev/null | tail -n +2 | grep -c .)
    say "API up: $(curl -fsS "$API/api/version"), $NMODELS model(s) pulled"
else
    warn "Ollama API not answering on $API (journalctl -u ollama -e)"
fi

# =============================================================================
# 4. Agent venv (uv-managed Python $PYVER, independent of system python)
# =============================================================================
section "Agent venv"
if ! command -v uv &>/dev/null; then
    warn "uv missing — skipped venv (sudo pacman -S uv)"
else
    if [[ -x "$VENV/bin/python" ]] && [[ "$("$VENV/bin/python" -c 'import sys;print("%d.%d"%sys.version_info[:2])')" == "$PYVER" ]]; then
        say "venv present ($PYVER)"
    else
        rm -rf "$VENV"
        uv venv --python "$PYVER" "$VENV" && say "created $VENV" || warn "uv venv failed"
    fi
    REQ="$CFG_DIR/requirements.txt"
    REQ_USE="$STATE/requirements.effective.txt"
    # --no-voice: only the lines above the "# --- voice" marker
    if $VOICE; then cp "$REQ" "$REQ_USE"; else sed '/^# --- voice/,$d' "$REQ" > "$REQ_USE"; fi
    STAMP="$STATE/requirements.sha256"
    if [[ -x "$VENV/bin/python" ]]; then
        if [[ "$(sha256sum < "$REQ_USE")" == "$(cat "$STAMP" 2>/dev/null)" ]]; then
            say "requirements unchanged"
        else
            say "installing requirements ($(grep -cvE '^\s*(#|$)' "$REQ_USE") packages)"
            if uv pip install --python "$VENV/bin/python" -r "$REQ_USE"; then
                sha256sum < "$REQ_USE" > "$STAMP"; say "ok"
            else
                warn "uv pip install failed — see log"
            fi
        fi
    fi
fi
chmod +x "$HOME/.local/bin/agent" "$CFG_DIR/agent.py" 2>/dev/null && say "agent launcher executable"

# Per-machine config, seeded once (untracked; never overwritten).
LOCAL="$CFG_DIR/local.toml"
if [[ -f "$LOCAL" ]]; then
    say "local.toml present"
else
    cat > "$LOCAL" <<EOF
# Per-machine agent overrides ($ROLE). Untracked; merged over config.toml.
[llm]
model = ""          # ollama pull <name>, then put the name here (agent --models)

[peer]
host = ""           # Tailscale name of the other machine, for remote_command
EOF
    say "seeded $LOCAL — set [llm].model and [peer].host"
fi

# =============================================================================
# 5. Claude Code (official native installer -> ~/.local/bin/claude, auto-updates)
# =============================================================================
section "Claude Code"
CLAUDE_BIN="$(command -v claude || true)"
[[ -z "$CLAUDE_BIN" && -x "$HOME/.local/bin/claude" ]] && CLAUDE_BIN="$HOME/.local/bin/claude"
if [[ -n "$CLAUDE_BIN" ]]; then
    say "present: $("$CLAUDE_BIN" --version 2>/dev/null | head -1)"
else
    say "installing (curl -fsSL https://claude.ai/install.sh | bash)"
    if curl -fsSL https://claude.ai/install.sh | bash; then
        say "installed — run 'claude' once to log in"
    else
        warn "Claude Code install failed"
    fi
fi

# =============================================================================
# 6. Open WebUI (own venv, user unit on 127.0.0.1:8080)
# =============================================================================
section "Open WebUI"
WV="$WEBUI_DIR/venv"
if ! $WEBUI; then
    say "skipped (--no-webui)"
elif ! command -v uv &>/dev/null; then
    warn "uv missing — skipped"
else
    if [[ ! -x "$WV/bin/open-webui" ]]; then
        say "installing into $WV (large: pulls torch; several minutes)"
        mkdir -p "$WEBUI_DIR/data"
        if { [[ -x "$WV/bin/python" ]] || uv venv --python "$WEBUI_PY" "$WV"; } \
            && uv pip install --python "$WV/bin/python" open-webui; then
            say "installed $(webui_ver)"
        else
            warn "Open WebUI install failed — see log"
        fi
    elif $UPGRADE_UI; then
        if uv pip install --python "$WV/bin/python" -U open-webui; then
            say "upgraded to $(webui_ver)"
            systemctl --user restart open-webui.service 2>/dev/null || true
        else
            warn "Open WebUI upgrade failed"
        fi
    else
        say "present $(webui_ver) (--upgrade-ui to update)"
    fi
    if [[ -x "$WV/bin/open-webui" ]]; then
        systemctl --user daemon-reload
        if systemctl --user is-enabled --quiet open-webui.service 2>/dev/null; then
            say "service enabled: http://127.0.0.1:8080"
        elif systemctl --user enable --now open-webui.service; then
            say "service enabled + started: http://127.0.0.1:8080 (first start takes ~1 min)"
        else
            warn "could not enable open-webui.service"
        fi
    fi
fi

# =============================================================================
# 7. Alpaca (Flathub, per-user install)
# =============================================================================
section "Alpaca"
if ! $ALPACA; then
    say "skipped (--no-alpaca)"
elif ! command -v flatpak &>/dev/null; then
    warn "flatpak missing — skipped (sudo pacman -S flatpak)"
else
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    if flatpak info --user "$ALPACA_ID" &>/dev/null; then
        if $UPGRADE_UI; then
            flatpak update --user -y --noninteractive "$ALPACA_ID" && say "updated" || warn "Alpaca update failed"
        else
            say "present (--upgrade-ui to update)"
        fi
    elif flatpak install --user -y --noninteractive flathub "$ALPACA_ID"; then
        say "installed — in Alpaca, add an Ollama instance at http://127.0.0.1:11434"
    else
        warn "Alpaca install failed"
    fi
fi

# =============================================================================
# 8. Link to the other machine, voice service
# =============================================================================
section "Peer link"
if command -v tailscale &>/dev/null && tailscale status &>/dev/null; then
    say "tailscale up"
else
    warn "tailscale not logged in: run 'sudo tailscale up' once (prints a login URL)"
fi
PEER="$(sed -nE '/^\[peer\]/,/^\[/ s/^host[[:space:]]*=[[:space:]]*"([^"]*)".*/\1/p' "$LOCAL" | head -1)"
if [[ -z "$PEER" ]]; then
    say "[peer].host not set in local.toml — remote_command off"
elif ssh -o BatchMode=yes -o ConnectTimeout=5 "$PEER" true 2>/dev/null; then
    say "ssh $PEER ok (key auth)"
else
    warn "ssh $PEER failed: ssh-copy-id $PEER (key auth needed)"
fi

section "Voice service"
systemctl --user daemon-reload 2>/dev/null || true
if $ENABLE_VOICE && $VOICE; then
    systemctl --user enable --now agent-voice.service && say "agent-voice enabled + started" \
        || warn "could not enable agent-voice"
elif systemctl --user is-enabled --quiet agent-voice.service 2>/dev/null; then
    say "agent-voice already enabled"
else
    say "not enabled (opt-in): agent --fetch-voice, try agent --voice, then --enable-voice"
fi

# =============================================================================
# 9. Health check
# =============================================================================
if $CHECK && [[ -x "$VENV/bin/python" ]]; then
    section "Check"
    "$HOME/.local/bin/agent" --check || warn "agent --check reported failures (above)"
fi

# =============================================================================
section "Done"
if (( ${#WARNED[@]} )); then
    say "Warnings:"
    printf '    - %s\n' "${WARNED[@]}"
fi
say "Models:  ollama pull <name>; set [llm].model in ~/.config/agent/local.toml"
say "Agent:   agent (tools) | agent --chat | agent --models | /model NAME in the REPL"
say "Web UI:  http://127.0.0.1:8080  (from the other machine: ssh -L 8080:127.0.0.1:8080 <host>)"
say "Alpaca:  app launcher, or flatpak run $ALPACA_ID"
say "Voice:   agent --fetch-voice, then agent --voice"
say "Logs:    $STATE/actions.jsonl   $STATE/setup.log"
