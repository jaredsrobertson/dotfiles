#!/usr/bin/env bash
# =============================================================================
# setup-agent.sh — local AI "manager" agent: Ollama (CUDA) + model, Python venv
# with voice stack (faster-whisper, Piper, openWakeWord), launcher, checks.
#
#   ~/.config/scripts/setup-agent.sh [flags]
#
# Over SSH from the laptop, run it inside tmux so a dropped link can't kill a
# model download half-way:
#   ssh desktop -t 'tmux new -A -s agent-setup ~/.config/scripts/setup-agent.sh'
#
# Non-interactive: one sudo password at the start (skipped if sudo is cached
# or with --no-sudo), then no prompts. Idempotent: every step checks first,
# so re-running only does what's missing or changed. Log:
# ~/.local/state/agent/setup.log
#
# Flags:
#   --model NAME      pull NAME instead of config.toml [llm].model
#   --no-voice        skip voice deps, voice + wake word downloads
#   --no-sudo         skip root steps (packages, ollama drop-in, services)
#   --enable-voice    enable + start the agent-voice user service
#   --no-check        skip the final `agent --check`
#
# Root changes (what sudo is for):
#   pacman -S --needed: ollama-cuda uv portaudio tailscale openssh
#   /etc/systemd/system/ollama.service.d/override.conf  (from .config/system/)
#   systemctl enable --now ollama tailscaled
# =============================================================================
set -uo pipefail   # NOT -e: each step reports its own failure, the rest go on.

CFG_DIR="$HOME/.config/agent"
DATA="$HOME/.local/share/agent"
VENV="$DATA/venv"
STATE="$HOME/.local/state/agent"
PYVER="3.11"       # openWakeWord -> tflite-runtime: no wheels past 3.11
OVERRIDE_SRC="$HOME/.config/system/ollama-override.conf"
OVERRIDE_DST="/etc/systemd/system/ollama.service.d/override.conf"

MODEL=""
VOICE=true
SUDO=true
ENABLE_VOICE=false
CHECK=true
for arg in "$@"; do
    case "$arg" in
        --model=*)      MODEL="${arg#*=}" ;;
        --model)        MODEL="__next__" ;;
        --no-voice)     VOICE=false ;;
        --no-sudo)      SUDO=false ;;
        --enable-voice) ENABLE_VOICE=true ;;
        --no-check)     CHECK=false ;;
        -h|--help)      sed -n '2,30p' "$0"; exit 0 ;;
        *)  if [[ "$MODEL" == "__next__" ]]; then MODEL="$arg"
            else echo "Unknown argument: $arg" >&2; exit 2; fi ;;
    esac
done
[[ "$MODEL" == "__next__" ]] && { echo "--model needs a value" >&2; exit 2; }

mkdir -p "$STATE" "$DATA"
exec > >(tee -a "$STATE/setup.log") 2>&1
printf '\n##### setup-agent %s #####\n' "$(date -Is)"

say()     { printf '  %s\n' "$*"; }
section() { printf '\n=== %s ===\n' "$*"; }
warn()    { printf '  ! %s\n' "$*" >&2; WARNED+=("$*"); }
die()     { printf '\nError: %s\n' "$*" >&2; exit 1; }
WARNED=()

# =============================================================================
# 0. Preconditions
# =============================================================================
section "Preconditions"
[[ $EUID -ne 0 ]] || die "run as your user, not root (sudo is used per step)"
command -v pacman &>/dev/null || die "pacman not found — this targets CachyOS/Arch"
[[ -f "$CFG_DIR/config.toml" ]] || die "$CFG_DIR/config.toml missing — pull dotfiles first"
[[ -z "${TMUX:-}" && -n "${SSH_CONNECTION:-}" ]] \
    && warn "over SSH without tmux: a dropped link kills the run (re-run is safe, but use tmux)"

if [[ -z "$MODEL" ]]; then
    MODEL="$(sed -nE 's/^model[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$CFG_DIR/config.toml" | head -1)"
fi
[[ -n "$MODEL" ]] || die "no model in config.toml [llm].model"
say "model: $MODEL   voice: $VOICE   sudo: $SUDO"

if command -v nvidia-smi &>/dev/null && nvidia-smi &>/dev/null; then
    say "GPU: $(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader)"
else
    warn "nvidia-smi failed: no working NVIDIA driver — Ollama will fall back to CPU"
fi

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
# 2. Packages (official repos only: pacman, no AUR needed)
# =============================================================================
section "Packages"
PKGS=(ollama-cuda uv tailscale openssh curl)
$VOICE && PKGS+=(portaudio)
mapfile -t MISSING < <(pacman -T "${PKGS[@]}" 2>/dev/null)
if (( ${#MISSING[@]} == 0 )); then
    say "all present: ${PKGS[*]}"
elif $SUDO; then
    say "installing: ${MISSING[*]}"
    sudo pacman -S --needed --noconfirm "${MISSING[@]}" || warn "pacman failed for: ${MISSING[*]}"
else
    warn "missing (no sudo): ${MISSING[*]} — sudo pacman -S --needed ${MISSING[*]}"
fi
if pacman -Q ollama &>/dev/null && ! pacman -Q ollama-cuda &>/dev/null; then
    warn "plain 'ollama' installed without 'ollama-cuda': CPU only. sudo pacman -S ollama-cuda"
fi

# =============================================================================
# 3. Ollama service: drop-in + enable
# =============================================================================
section "Ollama service"
if $SUDO && [[ -f "$OVERRIDE_SRC" ]]; then
    if sudo cmp -s "$OVERRIDE_SRC" "$OVERRIDE_DST"; then
        say "drop-in up to date"
        OLLAMA_CHANGED=false
    else
        sudo install -Dm644 -o root -g root "$OVERRIDE_SRC" "$OVERRIDE_DST" \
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
    $SUDO || say "skipped (no sudo)"
fi

# Wait for the API (fresh start can take a few seconds to init CUDA)
API="http://127.0.0.1:11434"
for _ in $(seq 1 30); do curl -fsS "$API/api/version" &>/dev/null && break; sleep 1; done
if curl -fsS "$API/api/version" &>/dev/null; then
    say "API up: $(curl -fsS "$API/api/version")"
else
    warn "Ollama API not answering on $API (journalctl -u ollama -e)"
fi

# =============================================================================
# 4. Model
# =============================================================================
section "Model"
if ! command -v ollama &>/dev/null; then
    warn "ollama CLI missing — skipped"
elif grep -qxF -e "$MODEL" -e "$MODEL:latest" < <(ollama list 2>/dev/null | awk 'NR>1 {print $1}'); then
    say "$MODEL already pulled"
else
    say "pulling $MODEL (several GB; resumes if interrupted)"
    ollama pull "$MODEL" || warn "pull failed: ollama pull $MODEL"
fi

# =============================================================================
# 5. Python venv (uv-managed Python $PYVER, independent of system python)
# =============================================================================
section "Python venv"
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
    if $VOICE; then
        cp "$REQ" "$REQ_USE"
    else
        grep -E '^ollama' "$REQ" > "$REQ_USE"
    fi
    STAMP="$STATE/requirements.sha256"
    if [[ -x "$VENV/bin/python" ]]; then
        if [[ "$(sha256sum < "$REQ_USE")" == "$(cat "$STAMP" 2>/dev/null)" ]]; then
            say "requirements unchanged"
        else
            say "installing requirements ($(grep -cvE '^\s*(#|$)' "$REQ_USE") packages)"
            if uv pip install --python "$VENV/bin/python" -r "$REQ_USE"; then
                sha256sum < "$REQ_USE" > "$STAMP"
                say "ok"
            else
                warn "uv pip install failed — see log"
            fi
        fi
    fi
fi

# =============================================================================
# 6. Voice assets: Piper voice + openWakeWord models
# =============================================================================
section "Voice assets"
if ! $VOICE; then
    say "skipped (--no-voice)"
elif [[ ! -x "$VENV/bin/python" ]]; then
    warn "no venv — skipped"
else
    TTS_VOICE="$(sed -nE 's/^tts_voice[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$CFG_DIR/config.toml" | head -1)"
    WAKEWORD="$(sed -nE 's/^wakeword[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$CFG_DIR/config.toml" | head -1)"
    VOICES="$DATA/voices"
    mkdir -p "$VOICES"
    if [[ -f "$VOICES/$TTS_VOICE.onnx" && -f "$VOICES/$TTS_VOICE.onnx.json" ]]; then
        say "Piper voice $TTS_VOICE present"
    else
        # piper-tts >= 1.9 is `piper_tts`; older releases are `piper`
        if "$VENV/bin/python" -c 'import piper_tts' 2>/dev/null; then PMOD=piper_tts; else PMOD=piper; fi
        (cd "$VOICES" && "$VENV/bin/python" -m "$PMOD.download_voices" --download-dir "$VOICES" "$TTS_VOICE") \
            && say "downloaded Piper voice $TTS_VOICE" || warn "Piper voice download failed ($TTS_VOICE)"
    fi
    if "$VENV/bin/python" - "$WAKEWORD" <<'PY'
import sys
import openwakeword
from openwakeword.utils import download_models
download_models(model_names=[sys.argv[1]])
PY
    then say "openWakeWord models ready ($WAKEWORD)"
    else warn "openWakeWord model download failed"
    fi
fi

# =============================================================================
# 7. Launcher, Claude Code, SSH/Tailscale, voice service
# =============================================================================
section "Launcher"
chmod +x "$HOME/.local/bin/agent" "$CFG_DIR/agent.py" 2>/dev/null && say "agent launcher executable"
mkdir -p "$STATE/backups"

section "Claude Code"
if command -v claude &>/dev/null; then
    say "claude $(claude --version 2>/dev/null | head -1)"
else
    warn "claude not on PATH — claude_code tool disabled until installed (curl -fsSL https://claude.ai/install.sh | bash)"
fi

section "Laptop link"
LAPTOP="$(sed -nE '/^\[laptop\]/,/^\[/ s/^host[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$CFG_DIR/config.toml" | head -1)"
if command -v tailscale &>/dev/null && tailscale status &>/dev/null; then
    say "tailscale up"
else
    warn "tailscale not logged in: run 'sudo tailscale up' once (prints a login URL)"
fi
if ssh -o BatchMode=yes -o ConnectTimeout=5 "$LAPTOP" true 2>/dev/null; then
    say "ssh $LAPTOP ok (key auth)"
else
    warn "ssh $LAPTOP failed: set [laptop].host in ~/.config/agent/local.toml, then ssh-copy-id $LAPTOP"
fi

section "Voice service"
systemctl --user daemon-reload 2>/dev/null || true
if $ENABLE_VOICE && $VOICE; then
    systemctl --user enable --now agent-voice.service && say "agent-voice enabled + started" \
        || warn "could not enable agent-voice"
elif systemctl --user is-enabled --quiet agent-voice.service 2>/dev/null; then
    say "agent-voice already enabled"
else
    say "not enabled (opt-in): --enable-voice, or try it first: agent --voice"
fi

# =============================================================================
# 8. Health check
# =============================================================================
if $CHECK && [[ -x "$VENV/bin/python" ]]; then
    section "Check"
    if $VOICE; then "$HOME/.local/bin/agent" --check --voice; else "$HOME/.local/bin/agent" --check; fi \
        || warn "agent --check reported failures (above)"
fi

# =============================================================================
section "Done"
if (( ${#WARNED[@]} )); then
    say "Warnings:"
    printf '    - %s\n' "${WARNED[@]}"
fi
say "Text:   agent            (REPL)   |  agent \"check hyprctl configerrors\""
say "Voice:  agent --voice    (wake word: say 'hey jarvis')"
say "Log:    $STATE/actions.jsonl   setup log: $STATE/setup.log"
